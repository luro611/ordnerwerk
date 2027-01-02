import Testing
import Foundation
@testable import Ordnerwerk

/// Nach einem erfolgreichen Kopieren gilt die Liste des Vergleichs nicht mehr.
@MainActor @Suite struct KopieAbschlussTests {
    @Test func nachKopierenIstDieVergleichslisteUeberholt() async throws {
        let pfad = try #require(Bundle.main.url(forResource: "rsync", withExtension: nil)?.path)
        let rsync = try #require(try? await RsyncLocator.pruefen(pfad: pfad).get())
        let fm = FileManager.default
        let t = fm.temporaryDirectory.appendingPathComponent("rbm-ka-\(UUID().uuidString)")
        let q = t.appendingPathComponent("q"), z = t.appendingPathComponent("z")
        try fm.createDirectory(at: q, withIntermediateDirectories: true)
        try fm.createDirectory(at: z, withIntermediateDirectories: true)
        try "a".write(to: q.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        defer { try? fm.removeItem(at: t) }
        let auftrag = Auftrag(name: "T", quelle: q.path, ziel: z.path)
        let s = VergleichsSteuerung(sperreOrdner: t, verlauf: nil)

        #expect(!s.kopieAbgeschlossen)
        s.vergleichen(auftrag, rsync: rsync)
        for _ in 0..<200 where s.laeuft { try await Task.sleep(for: .milliseconds(50)) }
        #expect(!s.kopieAbgeschlossen)   // Vergleich ist kein Kopieren
        #expect(s.markierungFehlt && s.bericht == nil)   // neues Ziel: Exakte Kopie noch gesperrt

        s.kopieren(auftrag, rsync: rsync)
        for _ in 0..<200 where s.laeuft { try await Task.sleep(for: .milliseconds(50)) }
        #expect(s.kopieAbgeschlossen)
        #expect(s.bericht?.neu == 1 && s.bericht?.bytes == 1 && s.bericht?.ergebnis == .ok)
        #expect(fm.fileExists(atPath: z.appendingPathComponent("a.txt").path))

        s.vergleichen(auftrag, rsync: rsync)   // neuer Vergleich: wieder Liste statt Abschlusshinweis
        #expect(!s.kopieAbgeschlossen && s.bericht == nil)
        for _ in 0..<200 where s.laeuft { try await Task.sleep(for: .milliseconds(50)) }
        #expect(!s.markierungFehlt)   // nach dem Kopieren freigeschaltet
    }
}
