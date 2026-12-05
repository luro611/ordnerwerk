import Testing
import Foundation
@testable import Spiegelwerk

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

    @Test func ohneAltenOrdnerPassiertNichts() throws {
        let s = try support(); defer { try? FileManager.default.removeItem(at: s) }
        let neu = AppOrdner.uebernehmen(in: s)
        #expect(neu.lastPathComponent == "Spiegelwerk")
        #expect(!FileManager.default.fileExists(atPath: neu.path))
    }
}
