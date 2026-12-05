import Foundation

/// Sortierung und Aufbereitung der Panelliste. Rechnet nur bei Änderung von Inhalt, Sortierung oder „Versteckte“,
/// nie bei Cursor, Markierung oder Fenstergröße. Sortierschlüssel werden einmal je Eintrag berechnet.
extension Commander {
    enum Spalte: String, Sendable, CaseIterable { case name, endung, groesse, datum }

    struct Sortierung: Sendable, Equatable {
        var spalte: Spalte = .name
        var aufsteigend = true
        var ordnerZuerst = true
    }

    /// Bytes eines Namens, der für die Sortierung gefaltet ist (Groß-/Kleinschreibung und Akzente ignoriert).
    static func sortierSchluessel(_ name: String) -> [UInt8] {
        Array(name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .precomposedStringWithCanonicalMapping.utf8)
    }

    /// „Natürlicher“ Vergleich auf Schlüsselbytes: Ziffernfolgen zählen als Zahl („2“ vor „10“), sonst bytegenau.
    static func natuerlichVergleich(_ a: [UInt8], _ b: [UInt8]) -> Int {
        var i = 0, j = 0
        while i < a.count && j < b.count {
            let x = a[i], y = b[j]
            if isZiffer(x) && isZiffer(y) {
                var i2 = i, j2 = j
                while i2 < a.count && isZiffer(a[i2]) { i2 += 1 }
                while j2 < b.count && isZiffer(b[j2]) { j2 += 1 }
                var ia = i, jb = j
                while ia < i2 - 1 && a[ia] == 0x30 { ia += 1 }       // führende Nullen
                while jb < j2 - 1 && b[jb] == 0x30 { jb += 1 }
                let la = i2 - ia, lb = j2 - jb
                if la != lb { return la < lb ? -1 : 1 }
                for k in 0..<la where a[ia + k] != b[jb + k] { return a[ia + k] < b[jb + k] ? -1 : 1 }
                i = i2; j = j2
            } else {
                if x != y { return x < y ? -1 : 1 }
                i += 1; j += 1
            }
        }
        if i < a.count { return 1 }
        if j < b.count { return -1 }
        return 0
    }
    private static func isZiffer(_ c: UInt8) -> Bool { c >= 0x30 && c <= 0x39 }

    /// Filtert (Versteckte) und sortiert. Gibt Indizes in `alle` zurück (kein Kopieren der Einträge).
    static func aufbereiten(_ alle: [Eintrag], sortierung: Sortierung, versteckte: Bool) -> [Int] {
        struct Zeiger { var index: Int; var schluessel: [UInt8]; var endung: [UInt8] }
        var liste: [Zeiger] = []
        liste.reserveCapacity(alle.count)
        for (i, e) in alle.enumerated() where versteckte || !e.istVersteckt {
            let k = sortierSchluessel(e.name)
            liste.append(Zeiger(index: i, schluessel: k,
                                endung: sortierung.spalte == .endung ? Array(e.endung.utf8) : []))
        }
        func vorrang(_ a: Eintrag) -> Int { sortierung.ordnerZuerst && a.art == .ordner && !a.istPaket ? 0 : 1 }
        let auf = sortierung.aufsteigend
        liste.sort { l, r in
            let a = alle[l.index], b = alle[r.index]
            let va = vorrang(a), vb = vorrang(b)
            if va != vb { return va < vb }
            var c = 0
            switch sortierung.spalte {
            case .name: c = 0
            case .endung: c = natuerlichVergleich(l.endung, r.endung)
            case .groesse:
                // Ordner haben keine Größe: untereinander nach Name.
                c = a.groesse == b.groesse ? 0 : (a.groesse < b.groesse ? -1 : 1)
            case .datum: c = a.geaendertNs == b.geaendertNs ? 0 : (a.geaendertNs < b.geaendertNs ? -1 : 1)
            }
            if c != 0 { return auf ? c < 0 : c > 0 }
            let n = natuerlichVergleich(l.schluessel, r.schluessel)
            if n != 0 { return auf ? n < 0 : n > 0 }
            // Gleicher Schlüssel (z. B. „a“ und „A“): Rohbytes entscheiden, damit die Reihenfolge stabil bleibt.
            return a.bytes.lexicographicallyPrecedes(b.bytes)
        }
        return liste.map(\.index)
    }
}

/// Die Navigationshistorie eines Panels (letzte 50 Orte), mit „zurück“ und „vor“.
struct CommanderHistorie: Sendable, Equatable {
    private(set) var orte: [String] = []
    private(set) var position = -1
    static let grenze = 50

    var aktuell: String? { orte.indices.contains(position) ? orte[position] : nil }
    var kannZurueck: Bool { position > 0 }
    var kannVor: Bool { position >= 0 && position < orte.count - 1 }

    /// Neuer Ort: alles „vor“ der Position entfällt (wie im Browser). Derselbe Ort zweimal hintereinander zählt einmal.
    mutating func besuche(_ pfad: String) {
        if aktuell == pfad { return }
        if position < orte.count - 1 { orte.removeSubrange((position + 1)...) }
        orte.append(pfad)
        if orte.count > Self.grenze { orte.removeFirst(orte.count - Self.grenze) }
        position = orte.count - 1
    }
    mutating func zurueck() -> String? { guard kannZurueck else { return nil }; position -= 1; return orte[position] }
    mutating func vor() -> String? { guard kannVor else { return nil }; position += 1; return orte[position] }
    /// Der Ort `pfad` gibt es nicht mehr: aus der Historie nehmen.
    /// Entfernt **jedes** Vorkommen (ein Ort kann mehrfach in der Historie stehen: A → B → A).
    mutating func entferne(_ pfad: String) {
        while let i = orte.firstIndex(of: pfad) {
            orte.remove(at: i)
            if position >= i { position = max(-1, position - 1) }
        }
        if position < 0 && !orte.isEmpty { position = 0 }
    }
}
