import Foundation

/// Reine Hilfen für die Darstellung von „Duplikate finden“ (ohne Oberfläche, gut testbar).
/// Hier wird nichts gelöscht und nichts markiert.
enum DuplikateAnsicht {
    /// Zwei Ordner, die gleiche Dateien teilen.
    struct OrdnerPaar: Sendable, Identifiable, Equatable, Hashable {
        let a: String
        let b: String
        /// Anzahl der Dateien (Gruppen), die in beiden Ordnern liegen.
        let anzahl: Int
        /// Größe dieser Dateien (je Gruppe einmal gezählt).
        let bytes: Int64
        var id: String { a + "\u{0}" + b }
    }

    static func ordner(von pfad: String) -> String {
        (pfad as NSString).deletingLastPathComponent
    }

    /// Fasst die Gruppen zu Ordnerpaaren zusammen: je Gruppe zählt jedes Paar verschiedener Ordner einmal.
    /// Sortiert nach Größe (größte zuerst), bei Gleichstand nach Pfad.
    static func ordnerPaare(_ gruppen: [Duplikate.Gruppe]) -> [OrdnerPaar] {
        struct Schluessel: Hashable { let a: String; let b: String }
        var summen: [Schluessel: (anzahl: Int, bytes: Int64)] = [:]
        for g in gruppen {
            let ordner = Set(g.dateien.map { ordner(von: $0.pfad) }).sorted()
            guard ordner.count > 1 else { continue }
            for i in 0..<ordner.count {
                for j in (i + 1)..<ordner.count {
                    let k = Schluessel(a: ordner[i], b: ordner[j])
                    let alt = summen[k] ?? (0, 0)
                    summen[k] = (alt.anzahl + 1, alt.bytes + g.groesse)
                }
            }
        }
        return summen.map { OrdnerPaar(a: $0.key.a, b: $0.key.b, anzahl: $0.value.anzahl, bytes: $0.value.bytes) }
            .sorted { $0.bytes != $1.bytes ? $0.bytes > $1.bytes : $0.id < $1.id }
    }

    /// Liegt mindestens eine Kopie der Gruppe in `a` und eine in `b`?
    static func gruppe(_ g: Duplikate.Gruppe, trifft paar: OrdnerPaar) -> Bool {
        let o = Set(g.dateien.map { ordner(von: $0.pfad) })
        return o.contains(paar.a) && o.contains(paar.b)
    }

    /// Wie viele Dateien insgesamt überflüssig sind (alle Kopien außer einer je Gruppe).
    static func ueberzaehlige(_ gruppen: [Duplikate.Gruppe]) -> Int {
        gruppen.reduce(0) { $0 + $1.dateien.count - 1 }
    }

    /// Kürzt Pfade um den gemeinsamen Anfang (ganze Ordnernamen). Bleibt etwas weggelassen, steht „…/“ davor.
    /// Gibt es keinen gemeinsamen Anfang oder nur einen Pfad, bleibt der Pfad unverändert.
    static func kuerzen(_ pfade: [String]) -> [String] {
        guard pfade.count > 1 else { return pfade }
        let teile = pfade.map { ordner(von: $0).split(separator: "/", omittingEmptySubsequences: true).map(String.init) }
        var gemeinsam = 0
        let kuerzeste = teile.map(\.count).min() ?? 0
        while gemeinsam < kuerzeste, teile.allSatisfy({ $0[gemeinsam] == teile[0][gemeinsam] }) { gemeinsam += 1 }
        guard gemeinsam > 0 else { return pfade }
        return zip(pfade, teile).map { pfad, t in
            let name = (pfad as NSString).lastPathComponent
            return "…/" + (Array(t.dropFirst(gemeinsam)) + [name]).joined(separator: "/")
        }
    }

    /// Ordnerpfad relativ zur Wurzel der Suche, beginnend mit dem Namen der Wurzel; die Wurzel selbst heißt nur so.
    static func relativ(_ pfad: String, zu wurzel: String?) -> String {
        guard let w = wurzel else { return pfad }
        if pfad == w { return (w as NSString).lastPathComponent }
        let mitSlash = w.hasSuffix("/") ? w : w + "/"
        guard pfad.hasPrefix(mitSlash) else { return pfad }
        return (w as NSString).lastPathComponent + "/" + pfad.dropFirst(mitSlash.count)
    }
}
