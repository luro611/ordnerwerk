import Foundation

struct VergleichsEintrag: Identifiable, Equatable, Sendable {
    enum Art: Sendable { case datei, ordner, link, andere }
    enum Zustand: Sendable { case neu, geaendert, nurImZiel, nurEigenschaften }

    let id: Int
    let zustand: Zustand
    let art: Art
    let pfad: String
    let groesse: Int64?
}

/// Liest die Ausgabe von `--out-format=%i|%l|%n`.
///
/// rsync 3.x:   `>f+++++++++|2|name`  und  `*deleting  |0|name`
/// openrsync:   `>f+++++++|2|name`    und  `*deleting ` + Name (10 Zeichen fest, nie trimmen)
enum ItemizeParser {
    static let outFormat = "--out-format=%i|%l|%n"

    static func lesen(zeile: String, art: RsyncInfo.Art, nummer: Int) -> VergleichsEintrag? {
        if zeile.hasPrefix("*deleting") {
            return loeschZeile(zeile, art: art, nummer: nummer)
        }
        let teile = zeile.split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false)
        guard teile.count == 3 else { return nil }
        let kennung = Array(teile[0])
        guard kennung.count >= 9,
              "<>ch.*".contains(kennung[0]), "fdLDS".contains(kennung[1]),
              kennung[0] != "*" else { return nil }
        let eigenschaften = kennung.dropFirst(2)
        let zustand: VergleichsEintrag.Zustand
        if eigenschaften.allSatisfy({ $0 == "+" }) {
            zustand = .neu
        } else if kennung[0] == "." {
            zustand = .nurEigenschaften
        } else {
            zustand = .geaendert
        }
        var name = dekodiere(String(teile[2]))
        var eintragsArt = artVon(kennung[1])
        if name.hasSuffix("/") { name.removeLast(); eintragsArt = .ordner }
        return VergleichsEintrag(
            id: nummer, zustand: zustand, art: eintragsArt, pfad: name,
            groesse: Int64(teile[1].trimmingCharacters(in: .whitespaces))
        )
    }

    private static func loeschZeile(_ zeile: String, art: RsyncInfo.Art, nummer: Int) -> VergleichsEintrag? {
        let roh: String
        switch art {
        case .rsync:
            let teile = zeile.split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false)
            guard teile.count == 3 else { return nil }
            roh = String(teile[2])
        case .openrsync:
            guard zeile.count > 10 else { return nil }
            roh = String(zeile.dropFirst(10))   // nie trimmen: Namen dürfen mit Leerzeichen beginnen
        }
        var name = dekodiere(roh)
        // Löschzeilen verraten die Art nicht; nur der Schrägstrich am Ende zeigt einen Ordner.
        var eintragsArt = VergleichsEintrag.Art.datei
        if name.hasSuffix("/") { name.removeLast(); eintragsArt = .ordner }
        return VergleichsEintrag(id: nummer, zustand: .nurImZiel, art: eintragsArt, pfad: name, groesse: nil)
    }

    private static func artVon(_ zeichen: Character) -> VergleichsEintrag.Art {
        switch zeichen {
        case "f": .datei
        case "d": .ordner
        case "L": .link
        default: .andere
        }
    }

    /// `\#ooo` (drei Oktalziffern) → Byte; z. B. `\#012` für Zeilenumbruch, `\#134` für Backslash.
    static func dekodiere(_ text: String) -> String {
        guard text.contains("\\#") else { return text }
        let bytes = Array(text.utf8)
        var aus: [UInt8] = []
        var i = 0
        while i < bytes.count {
            if bytes[i] == 0x5C, i + 5 <= bytes.count - 0, bytes[i + 1] == 0x23,
               let wert = oktal(bytes[i + 2], bytes[i + 3], bytes[i + 4]) {
                aus.append(wert)
                i += 5
            } else {
                aus.append(bytes[i])
                i += 1
            }
        }
        return String(decoding: aus, as: UTF8.self)
    }

    private static func oktal(_ a: UInt8, _ b: UInt8, _ c: UInt8) -> UInt8? {
        let z = [a, b, c].map { Int($0) - 0x30 }
        guard z.allSatisfy({ (0...7).contains($0) }) else { return nil }
        let v = z[0] * 64 + z[1] * 8 + z[2]
        return v <= 255 ? UInt8(v) : nil
    }
}

/// Teilt einen Byte-Strom an `\n` und `\r` in Zeilen (rsync trennt Fortschritt mit `\r`).
struct ZeilenTeiler {
    private var rest = Data()

    mutating func fuettern(_ daten: Data) -> [String] {
        rest.append(daten)
        var zeilen: [String] = []
        var start = rest.startIndex
        var i = rest.startIndex
        while i < rest.endIndex {
            if rest[i] == 0x0A || rest[i] == 0x0D {
                if i > start { zeilen.append(String(decoding: rest[start..<i], as: UTF8.self)) }
                start = rest.index(after: i)
            }
            i = rest.index(after: i)
        }
        rest = Data(rest[start...])
        return zeilen
    }

    mutating func ende() -> String? {
        defer { rest = Data() }
        return rest.isEmpty ? nil : String(decoding: rest, as: UTF8.self)
    }
}
