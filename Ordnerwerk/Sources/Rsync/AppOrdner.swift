import Foundation

/// Der eigene Ordner der App in „Application Support“. Beim ersten Start nach einer Umbenennung
/// (rsync Backup Manager → Spiegelwerk → Ordnerwerk) werden die alten Ordner mit Aufträgen und Protokollen übernommen.
enum AppOrdner {
    static let name = "Ordnerwerk"
    /// Frühere Namen, der jüngste zuerst. Daraus wird in dieser Reihenfolge nachgeholt, was im neuen Ordner fehlt.
    static let alteNamen = ["Spiegelwerk", "RsyncBackupManager"]
    /// Bundle-ID der Vorgängerversion (Spiegelwerk), deren Einstellungen übernommen werden.
    static let alteBundleID = "de.lurohome.Spiegelwerk"

    /// Die Übernahme läuft pro Programmstart nur einmal.
    private static let basisURL: URL = {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return uebernehmen(in: support)
    }()

    static var basis: URL { basisURL }

    /// Holt alles aus den alten Ordnern in den neuen, was dort noch fehlt, und löscht nichts, was schon da ist.
    /// Gibt es den neuen Ordner noch nicht, wird der jüngste alte verschoben. Scheitert das (oder gibt es den neuen schon,
    /// z. B. weil ein früherer Versuch scheiterte und die App danach neue Aufträge anlegte), wird einzeln nachgeholt.
    static func uebernehmen(in support: URL) -> URL {
        let fm = FileManager.default
        let neu = support.appendingPathComponent(name)
        for alterName in alteNamen {
            let alt = support.appendingPathComponent(alterName)
            guard fm.fileExists(atPath: alt.path) else { continue }
            if !fm.fileExists(atPath: neu.path), (try? fm.moveItem(at: alt, to: neu)) != nil { continue }
            try? fm.createDirectory(at: neu, withIntermediateDirectories: true)
            let kinder = (try? fm.contentsOfDirectory(atPath: alt.path)) ?? []
            for k in kinder {
                let ziel = neu.appendingPathComponent(k)
                if !fm.fileExists(atPath: ziel.path) {
                    try? fm.moveItem(at: alt.appendingPathComponent(k), to: ziel)
                }
            }
        }
        return neu
    }

    /// Übernimmt die Einstellungen der Vorgängerversion einmalig: Werte aus `alt` landen in `ziel`,
    /// soweit dort noch kein Wert steht. Läuft nur einmal (Merker `einstellungenUebernommen`).
    @discardableResult
    static func einstellungenUebernehmen(von alt: [String: Any]?, in ziel: UserDefaults) -> Bool {
        let merker = "einstellungenUebernommen"
        guard !ziel.bool(forKey: merker) else { return false }
        ziel.set(true, forKey: merker)
        guard let alt else { return false }
        var uebernommen = false
        for (schluessel, wert) in alt where ziel.object(forKey: schluessel) == nil {
            // Systemeinträge (Fenster, Sprache u. Ä.) gehören der alten App und bleiben dort.
            if schluessel.hasPrefix("NS") || schluessel.hasPrefix("Apple") || schluessel.hasPrefix("com.apple") { continue }
            ziel.set(wert, forKey: schluessel)
            uebernommen = true
        }
        return uebernommen
    }

    /// Beim Start aufrufen: holt die Einstellungen der alten Bundle-ID in die der neuen.
    static func einstellungenUebernehmen() {
        einstellungenUebernehmen(von: UserDefaults.standard.persistentDomain(forName: alteBundleID), in: .standard)
    }
}
