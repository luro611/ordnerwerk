import Foundation

/// Der eigene Ordner der App in „Application Support“. Beim ersten Start nach der Umbenennung
/// (rsync Backup Manager → Spiegelwerk) wird der alte Ordner mit Aufträgen und Protokollen übernommen.
enum AppOrdner {
    static let name = "Spiegelwerk"
    static let alterName = "RsyncBackupManager"

    /// Die Übernahme läuft pro Programmstart nur einmal.
    private static let basisURL: URL = {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return uebernehmen(in: support)
    }()

    static var basis: URL { basisURL }

    /// Holt alles aus dem alten Ordner in den neuen, was dort noch fehlt, und löscht nichts, was schon da ist.
    /// Gibt es den neuen Ordner noch nicht, wird der alte verschoben. Scheitert das (oder gibt es den neuen schon,
    /// z. B. weil ein früherer Versuch scheiterte und die App danach neue Aufträge anlegte), wird einzeln nachgeholt.
    static func uebernehmen(in support: URL) -> URL {
        let fm = FileManager.default
        let neu = support.appendingPathComponent(name)
        let alt = support.appendingPathComponent(alterName)
        guard fm.fileExists(atPath: alt.path) else { return neu }
        if !fm.fileExists(atPath: neu.path), (try? fm.moveItem(at: alt, to: neu)) != nil { return neu }
        try? fm.createDirectory(at: neu, withIntermediateDirectories: true)
        let kinder = (try? fm.contentsOfDirectory(atPath: alt.path)) ?? []
        for k in kinder {
            let ziel = neu.appendingPathComponent(k)
            if !fm.fileExists(atPath: ziel.path) {
                try? fm.moveItem(at: alt.appendingPathComponent(k), to: ziel)
            }
        }
        return neu
    }
}
