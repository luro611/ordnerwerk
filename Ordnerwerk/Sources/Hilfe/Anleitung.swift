import Foundation

/// Liest die Anleitung (`docs/ANLEITUNG.md`, beim Bauen ins Paket kopiert) in einfache Blöcke.
/// Kein vollständiges Markdown: nur das, was die Anleitung benutzt.
enum Anleitung {
    enum Block: Equatable {
        case ueberschrift(ebene: Int, text: String)
        case absatz(String)
        case punkt(einzug: Int, zeichen: String, text: String)
        case hinweis(String)
        case bild(datei: String, beschreibung: String)
        case tabelle(zeilen: [[String]])
    }

    /// Ordner mit `ANLEITUNG.md` und `bilder/` im Programmpaket.
    static var ordner: URL? { Bundle.main.resourceURL?.appendingPathComponent("Anleitung", isDirectory: true) }

    static func laden() -> [Block] {
        guard let url = ordner?.appendingPathComponent("ANLEITUNG.md"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return lesen(text)
    }

    static func lesen(_ markdown: String) -> [Block] {
        var bloecke: [Block] = []
        var absatz: [String] = []
        var tabelle: [[String]] = []

        func abschliessen() {
            if !absatz.isEmpty { bloecke.append(.absatz(absatz.joined(separator: " "))); absatz = [] }
            if !tabelle.isEmpty { bloecke.append(.tabelle(zeilen: tabelle)); tabelle = [] }
        }

        for roh in markdown.components(separatedBy: .newlines) {
            let z = roh.trimmingCharacters(in: .whitespaces)
            if z.isEmpty || z == "---" { abschliessen(); continue }

            if z.hasPrefix("|") {
                if !absatz.isEmpty { abschliessen() }
                // `\|` ist ein Strich im Text, keine Spaltengrenze.
                let zellen = z.replacingOccurrences(of: "\\|", with: "\u{1}")
                    .split(separator: "|", omittingEmptySubsequences: false)
                    .map { $0.replacingOccurrences(of: "\u{1}", with: "|").trimmingCharacters(in: .whitespaces) }
                    .dropFirst().dropLast()
                let trennzeile = zellen.allSatisfy { !$0.isEmpty && $0.allSatisfy { "-: ".contains($0) } }
                if !trennzeile { tabelle.append(Array(zellen)) }
                continue
            }
            if !tabelle.isEmpty { abschliessen() }

            let rauten = z.prefix { $0 == "#" }.count
            if rauten > 0, z.dropFirst(rauten).hasPrefix(" ") {
                abschliessen()
                bloecke.append(.ueberschrift(ebene: rauten, text: String(z.dropFirst(rauten + 1))))
            } else if z.hasPrefix("!["), z.hasSuffix(")"), let mitte = z.range(of: "](") {
                abschliessen()
                bloecke.append(.bild(datei: String(z[mitte.upperBound..<z.index(before: z.endIndex)]),
                                     beschreibung: String(z[z.index(z.startIndex, offsetBy: 2)..<mitte.lowerBound])))
            } else if z.hasPrefix("> ") {
                abschliessen()
                bloecke.append(.hinweis(String(z.dropFirst(2))))
            } else if let (zeichen, rest) = listenpunkt(z) {
                abschliessen()
                bloecke.append(.punkt(einzug: roh.prefix { $0 == " " }.count / 2, zeichen: zeichen, text: rest))
            } else if roh.hasPrefix("  "), absatz.isEmpty, case .punkt(let e, let m, let t)? = bloecke.last {
                // Eingerückte Fortsetzung eines Listenpunkts.
                bloecke[bloecke.count - 1] = .punkt(einzug: e, zeichen: m, text: t + " " + z)
            } else {
                absatz.append(z)
            }
        }
        abschliessen()
        return bloecke
    }

    private static func listenpunkt(_ z: String) -> (String, String)? {
        if z.hasPrefix("- ") || z.hasPrefix("* ") { return ("•", String(z.dropFirst(2))) }
        let ziffern = z.prefix { $0.isNumber }
        guard !ziffern.isEmpty, z.dropFirst(ziffern.count).hasPrefix(". ") else { return nil }
        return (ziffern + ".", String(z.dropFirst(ziffern.count + 2)))
    }
}
