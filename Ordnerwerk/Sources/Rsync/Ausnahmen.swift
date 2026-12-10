import Foundation

/// Ausnahmen (`--exclude`) für Vergleich und Kopie. Zeilen werden geprüft, weil
/// rsync Vorsilben wie `+ ` oder `!` als Regeln liest und damit den Löschschutz aushebeln könnte.
enum Ausnahmen {
    static let standard = [
        ".DS_Store", ".Trash", ".Spotlight-V100", ".fseventsd",
        ".TemporaryItems", ".DocumentRevisions-V100",
    ]

    /// Interne Namen der App im Ziel; werden nie gelöscht und nie verglichen.
    static let markierung = ".rbm-ziel"
    static let papierkorb = ".rbm-papierkorb"
    /// Beim Wiederherstellen an den alten Ort landet Überschriebenes hier (in der Quelle, nie gesichert, nie gelöscht).
    static let ueberschrieben = ".Ordnerwerk-Ueberschrieben"

    static var standardText: String { standard.joined(separator: "\n") }

    private static let verboteneAnfaenge = ["+ ", "- ", "!", "P ", "R ", "H ", "S ", ":"]

    enum Fehler: Error, Equatable {
        case ungueltig(String)
    }

    /// Text (eine Zeile je Muster) → geprüfte Muster. Leere Zeilen entfallen.
    static func lesen(_ text: String) throws -> [String] {
        var ergebnis: [String] = []
        for roh in text.split(whereSeparator: \.isNewline) {
            let zeile = roh.trimmingCharacters(in: .whitespaces)
            if zeile.isEmpty { continue }
            // Vorsilben auch ohne Leerzeichen am Anfang prüfen (z. B. "+ x" nach dem Trimmen).
            if verboteneAnfaenge.contains(where: { zeile.hasPrefix($0) }) || zeile == "+" || zeile == "-" {
                throw Fehler.ungueltig(zeile)
            }
            ergebnis.append(zeile)
        }
        return ergebnis
    }

    /// Passt ein Name der obersten Ebene auf ein Muster? (für „Quelle leer“ und Zählungen)
    static func passt(name: String, muster: String) -> Bool {
        var m = muster
        if m.hasPrefix("/") { m.removeFirst() }
        if m.hasSuffix("/") { m.removeLast() }
        // Muster mit „/“ in der Mitte: nur nach dem letzten Teil prüfen. Das nimmt eher zu viel aus
        // (Grundzahl kleiner, „LÖSCHEN tippen“ eher verlangt), nie zu wenig.
        if let letzter = m.split(separator: "/").last, m.contains("/") { m = String(letzter) }
        return fnmatch(m, name, 0) == 0
    }

    static func istAusgenommen(name: String, muster: [String]) -> Bool {
        if name == markierung || name == papierkorb || name == ueberschrieben { return true }
        return muster.contains { passt(name: name, muster: $0) }
    }
}
