import Foundation

/// Der eigene Ordner der App in „Application Support“. Beim ersten Start nach der Umbenennung
/// (rsync Backup Manager → Spiegelwerk) wird der alte Ordner mit Aufträgen und Protokollen übernommen.
enum AppOrdner {
    static let name = "Spiegelwerk"
    static let alterName = "RsyncBackupManager"

    static var basis: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let neu = support.appendingPathComponent(name)
        let alt = support.appendingPathComponent(alterName)
        let fm = FileManager.default
        if !fm.fileExists(atPath: neu.path), fm.fileExists(atPath: alt.path) {
            try? fm.moveItem(at: alt, to: neu)
        }
        return neu
    }
}
