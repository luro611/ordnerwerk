import Testing
import Foundation
@testable import Ordnerwerk

/// Was Nutzer von 1.7.0 („Packen und Originale löschen“) behalten.
@Suite struct AlterLoeschlaufTests {
    typealias K = Komprimieren

    @Test func einzigeZipWirdNieWeggeraeumt() throws {
        let t = try TempOrdner()
        try t.datei("q/fotos.zip", "zip")
        let s = K.ProtokollSpeicher(ordner: t.url.appendingPathComponent("ablage"))
        var p = K.Protokoll(id: UUID(), datum: Date(), quellen: [t.pfad("q/fotos")], ziel: t.pfad("q/fotos.zip"), istOrdner: false,
                            anzahl: 1, fingerabdruck: try #require(K.dateiAbdruck(t.pfad("q/fotos.zip"))), rueckgaengigAm: nil)
        p.originaleGeloescht = true
        try s.speichern(p)
        let geladen = try #require(s.alle().first)
        #expect(geladen.originaleGeloescht == true)
        #expect(K.rueckgaengig(geladen, speicher: s, papierkorb: { _ in Issue.record("darf nicht in den Papierkorb"); return nil }) == .einzigeKopie)
        #expect(FileManager.default.fileExists(atPath: p.ziel))
    }

    @Test func unterbrochenerLaufWirdEinmalGemeldet() throws {
        let t = try TempOrdner()
        let j = AlterLoeschlauf.JournalSpeicher(ordner: t.url.appendingPathComponent("journal"))
        let id = UUID()
        // So hat 1.7.0 gespeichert.
        try t.datei("journal/\(id.uuidString).json", """
            {"id":"\(id.uuidString)","datum":"2026-12-12T10:00:00Z","basis":"/q","zip":"/q/fotos.zip","zipSumme":"ab",\
            "dateien":["fotos/a","fotos/b","fotos/c"],"fertig":false,"gesehen":false}
            """)
        try t.datei("journal/\(id.uuidString).log", "fotos/a\n")
        let l = try #require(j.offene().first)
        #expect(l.dateien.count == 3 && j.geloescht(l.id) == 1 && l.zip == "/q/fotos.zip")
        j.alsGesehen(l)
        #expect(j.offene().isEmpty)
    }
}
