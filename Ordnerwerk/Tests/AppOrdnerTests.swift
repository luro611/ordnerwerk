import Testing
import Foundation
@testable import Ordnerwerk

/// Datenübernahme beim ersten Start nach der Umbenennung.
@Suite struct AppOrdnerTests {
    private func support() throws -> URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("sw-ao-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    private func schreibe(_ text: String, _ url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    @Test func alterOrdnerWirdVerschoben() throws {
        let s = try support(); defer { try? FileManager.default.removeItem(at: s) }
        try schreibe("alt", s.appendingPathComponent("RsyncBackupManager/auftraege.json"))
        let neu = AppOrdner.uebernehmen(in: s)
        #expect(try String(contentsOf: neu.appendingPathComponent("auftraege.json"), encoding: .utf8) == "alt")
        #expect(!FileManager.default.fileExists(atPath: s.appendingPathComponent("RsyncBackupManager").path))
    }

    @Test func fehlendesWirdNachgeholtVorhandenesBleibt() throws {
        let s = try support(); defer { try? FileManager.default.removeItem(at: s) }
        try schreibe("alt", s.appendingPathComponent("RsyncBackupManager/auftraege.json"))
        try schreibe("alt-log", s.appendingPathComponent("RsyncBackupManager/Protokolle/a.log"))
        try schreibe("neu", s.appendingPathComponent("Spiegelwerk/auftraege.json"))
        let neu = AppOrdner.uebernehmen(in: s)
        #expect(try String(contentsOf: neu.appendingPathComponent("auftraege.json"), encoding: .utf8) == "neu")
        #expect(try String(contentsOf: neu.appendingPathComponent("Protokolle/a.log"), encoding: .utf8) == "alt-log")
        // Zweiter Aufruf ändert nichts mehr.
        _ = AppOrdner.uebernehmen(in: s)
        #expect(try String(contentsOf: neu.appendingPathComponent("auftraege.json"), encoding: .utf8) == "neu")
    }

    @Test func spiegelwerkOrdnerWirdVerschoben() throws {
        let s = try support(); defer { try? FileManager.default.removeItem(at: s) }
        try schreibe("sw", s.appendingPathComponent("Spiegelwerk/auftraege.json"))
        try schreibe("log", s.appendingPathComponent("RsyncBackupManager/Protokolle/a.log"))
        let neu = AppOrdner.uebernehmen(in: s)
        #expect(neu.lastPathComponent == "Ordnerwerk")
        #expect(try String(contentsOf: neu.appendingPathComponent("auftraege.json"), encoding: .utf8) == "sw")
        #expect(try String(contentsOf: neu.appendingPathComponent("Protokolle/a.log"), encoding: .utf8) == "log")
        #expect(!FileManager.default.fileExists(atPath: s.appendingPathComponent("Spiegelwerk").path))
    }

    @Test func einstellungenWerdenEinmaligUebernommen() throws {
        let name = "sw-test-\(UUID().uuidString)"
        let d = try #require(UserDefaults(suiteName: name)); defer { d.removePersistentDomain(forName: name) }
        d.set("/neu", forKey: "vorhanden")
        let alt: [String: Any] = ["rsyncPfad": "/usr/bin/rsync", "vorhanden": "/alt", "NSWindow Frame": "x"]
        #expect(AppOrdner.einstellungenUebernehmen(von: alt, in: d))
        #expect(d.string(forKey: "rsyncPfad") == "/usr/bin/rsync")
        #expect(d.string(forKey: "vorhanden") == "/neu")
        #expect(d.object(forKey: "NSWindow Frame") == nil)
        // Zweiter Aufruf übernimmt nichts mehr, auch wenn der Wert inzwischen gelöscht wurde.
        d.removeObject(forKey: "rsyncPfad")
        #expect(!AppOrdner.einstellungenUebernehmen(von: alt, in: d))
        #expect(d.object(forKey: "rsyncPfad") == nil)
    }

    @Test func ohneAltenOrdnerPassiertNichts() throws {
        let s = try support(); defer { try? FileManager.default.removeItem(at: s) }
        let neu = AppOrdner.uebernehmen(in: s)
        #expect(neu.lastPathComponent == "Ordnerwerk")
        #expect(!FileManager.default.fileExists(atPath: neu.path))
    }
}
