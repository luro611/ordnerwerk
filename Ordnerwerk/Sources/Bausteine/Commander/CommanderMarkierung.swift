import Foundation

/// Markierungen eines Panels (Schritt 2). Rein rechnerisch, ohne Dateizugriff.
///
/// Schlüssel ist der **exakte Dateiname als Rohbytes** (nicht gefaltet: `a`/`A` und NFC/NFD sind verschiedene Dateien),
/// dazu der Inode der Zeile zum Zeitpunkt der Markierung. Ist der Inode später ein anderer (Datei ersetzt), gilt die
/// Markierung nicht mehr. Markierungen gelten nur im aktuellen Ordner und nur für **sichtbare** Einträge.
extension Commander {
    struct Markierung: Sendable, Equatable {
        private(set) var inodes: [[UInt8]: UInt64] = [:]

        var istLeer: Bool { inodes.isEmpty }
        var anzahlGesamt: Int { inodes.count }

        func istMarkiert(_ e: Eintrag) -> Bool { inodes[e.bytes] == e.inode }

        mutating func setze(_ e: Eintrag, markiert: Bool) {
            if markiert { inodes[e.bytes] = e.inode } else { inodes[e.bytes] = nil }
        }
        mutating func umschalten(_ e: Eintrag) { setze(e, markiert: !istMarkiert(e)) }

        mutating func alleLoeschen() { inodes.removeAll() }

        /// Alle sichtbaren Einträge markieren.
        mutating func alle<S: Sequence>(_ sichtbar: S) where S.Element == Eintrag {
            for e in sichtbar { inodes[e.bytes] = e.inode }
        }

        /// Markierung umkehren (nur sichtbare Einträge).
        mutating func umkehren<S: Sequence>(_ sichtbar: S) where S.Element == Eintrag {
            for e in sichtbar { umschalten(e) }
        }

        /// Nach Muster markieren oder aufheben. Wirkt nur auf Nicht-Ordner (Dateien, Links, Pakete).
        mutating func nachMuster<S: Sequence>(_ muster: String, markieren: Bool, in sichtbar: S) where S.Element == Eintrag {
            let m = Muster(muster)
            guard !m.istLeer else { return }
            for e in sichtbar where !e.istOrdner && m.passt(e.name) { setze(e, markiert: markieren) }
        }

        /// Entfernt, was nicht mehr gilt: unsichtbar gewordene (Versteckte aus, anderer Ordner), verschwundene
        /// und solche, deren Inode sich geändert hat.
        mutating func bereinigen<S: Sequence>(sichtbar: S) where S.Element == Eintrag {
            guard !inodes.isEmpty else { return }
            var gueltig: [[UInt8]: UInt64] = [:]
            for e in sichtbar where inodes[e.bytes] == e.inode { gueltig[e.bytes] = e.inode }
            inodes = gueltig
        }

        /// Die markierten, sichtbaren Einträge (Reihenfolge der Liste).
        func markierte<S: Sequence>(in sichtbar: S) -> [Eintrag] where S.Element == Eintrag {
            sichtbar.filter { istMarkiert($0) }
        }

        /// Anzahl und Größe (Summe der Dateigrößen; Ordner zählen 0) der markierten sichtbaren Einträge.
        func summe<S: Sequence>(in sichtbar: S) -> (anzahl: Int, bytes: Int64) where S.Element == Eintrag {
            var n = 0, b: Int64 = 0
            for e in sichtbar where istMarkiert(e) { n += 1; b += e.groesse }
            return (n, b)
        }
    }

    /// Suchmuster mit `*` (beliebig viele Zeichen) und `?` (genau ein Zeichen), ohne Unterschied bei Groß-/Kleinschreibung
    /// und bei der Unicode-Form (é als ein oder zwei Zeichen).
    struct Muster: Sendable, Equatable {
        private let zeichen: [Unicode.Scalar]
        init(_ text: String) { zeichen = Self.falten(text.trimmingCharacters(in: .whitespaces)) }
        var istLeer: Bool { zeichen.isEmpty }

        private static func falten(_ s: String) -> [Unicode.Scalar] {
            Array(s.precomposedStringWithCanonicalMapping.folding(options: .caseInsensitive, locale: nil).unicodeScalars)
        }

        func passt(_ name: String) -> Bool {
            let n = Self.falten(name)
            var p = 0, i = 0, stern = -1, rueck = 0
            while i < n.count {
                if p < zeichen.count, zeichen[p] == "*" { stern = p; rueck = i; p += 1 }
                else if p < zeichen.count, zeichen[p] == "?" || zeichen[p] == n[i] { p += 1; i += 1 }
                else if stern >= 0 { p = stern + 1; rueck += 1; i = rueck }
                else { return false }
            }
            while p < zeichen.count, zeichen[p] == "*" { p += 1 }
            return p == zeichen.count
        }
    }
}
