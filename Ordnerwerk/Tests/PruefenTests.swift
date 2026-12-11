import Testing
import Foundation
@testable import Ordnerwerk

@Suite struct PruefenTests {
    private func tmp() throws -> URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("pr-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    private func schreibe(_ t: String, _ u: URL, _ zeit: Date? = nil) throws {
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try t.write(to: u, atomically: true, encoding: .utf8)
        if let zeit { try FileManager.default.setAttributes([.modificationDate: zeit], ofItemAtPath: u.path) }
    }

    @Test func listeWirdGelesen() {
        let text = """
        drwxr-xr-x          160 2024/11/20 12:00:00 .
        -rw-r--r--        1,234 2024/11/20 12:00:00 a.txt
        -rw-r--r--           10 2024/11/20 12:00:00 mit Leerzeichen/b c.pdf
        lrwxr-xr-x            5 2024/11/20 12:00:00 link -> a.txt
        drwxr-xr-x          128 2024/11/20 12:00:00 mit Leerzeichen
        """
        let d = Pruefen.parseListe(text)
        #expect(d == [.init(rel: "a.txt", groesse: 1234), .init(rel: "mit Leerzeichen/b c.pdf", groesse: 10)])
    }

    @Test func gleicheDateienSindInOrdnung() throws {
        let q = try tmp(), b = try tmp(); defer { try? FileManager.default.removeItem(at: q); try? FileManager.default.removeItem(at: b) }
        try schreibe("hallo", q.appendingPathComponent("a.txt")); try schreibe("hallo", b.appendingPathComponent("a.txt"))
        let e = Pruefen.pruefe(dateien: [.init(rel: "a.txt", groesse: 5)], quelle: q.path, backup: b.path, abbruch: { false })
        #expect(e.geprueft == 1 && e.gleich == 1 && e.problemeGesamt == 0)
    }

    @Test func fehlendeDateiUndQuelleWeg() throws {
        let q = try tmp(), b = try tmp(); defer { try? FileManager.default.removeItem(at: q); try? FileManager.default.removeItem(at: b) }
        try schreibe("x", q.appendingPathComponent("nur-quelle.txt")); try schreibe("y", b.appendingPathComponent("nur-backup.txt"))
        let e = Pruefen.pruefe(dateien: [.init(rel: "nur-quelle.txt", groesse: 1), .init(rel: "nur-backup.txt", groesse: 1)], quelle: q.path, backup: b.path, abbruch: { false })
        #expect(e.zaehler[.fehlt] == 1)
        #expect(e.zaehler[.quelleWeg] == 1)
    }

    @Test func gleicheGroesseAndererInhaltGleicheZeitIstVerdacht() throws {
        let q = try tmp(), b = try tmp(); defer { try? FileManager.default.removeItem(at: q); try? FileManager.default.removeItem(at: b) }
        let zeit = Date(timeIntervalSince1970: 1_700_000_000)
        try schreibe("aaaa", q.appendingPathComponent("f.txt"), zeit); try schreibe("aaab", b.appendingPathComponent("f.txt"), zeit)
        let e = Pruefen.pruefe(dateien: [.init(rel: "f.txt", groesse: 4)], quelle: q.path, backup: b.path, abbruch: { false })
        #expect(e.zaehler[.verdacht] == 1)
        #expect(e.probleme.first?.befund == .verdacht)
    }

    @Test func neuereQuelleIstNurNichtAktuell() throws {
        let q = try tmp(), b = try tmp(); defer { try? FileManager.default.removeItem(at: q); try? FileManager.default.removeItem(at: b) }
        try schreibe("neu!", q.appendingPathComponent("f.txt"), Date(timeIntervalSince1970: 1_700_001_000))
        try schreibe("alt", b.appendingPathComponent("f.txt"), Date(timeIntervalSince1970: 1_700_000_000))
        let e = Pruefen.pruefe(dateien: [.init(rel: "f.txt", groesse: 4)], quelle: q.path, backup: b.path, abbruch: { false })
        #expect(e.zaehler[.geaendertSeither] == 1)
        #expect(e.zaehler[.verdacht] == nil)
    }

    @Test func backupWirdNieVerändert() throws {
        let q = try tmp(), b = try tmp(); defer { try? FileManager.default.removeItem(at: q); try? FileManager.default.removeItem(at: b) }
        try schreibe("eins", q.appendingPathComponent("f.txt")); try schreibe("zwei", b.appendingPathComponent("f.txt"))
        let vorher = try Data(contentsOf: b.appendingPathComponent("f.txt"))
        _ = Pruefen.pruefe(dateien: [.init(rel: "f.txt", groesse: 4)], quelle: q.path, backup: b.path, abbruch: { false })
        #expect(try Data(contentsOf: b.appendingPathComponent("f.txt")) == vorher)
        #expect(try FileManager.default.contentsOfDirectory(atPath: b.path) == ["f.txt"])
    }

    @Test func abbruchStopptUndMeldetEs() throws {
        let q = try tmp(), b = try tmp(); defer { try? FileManager.default.removeItem(at: q); try? FileManager.default.removeItem(at: b) }
        var ds: [Pruefen.Datei] = []
        for i in 0..<10 { try schreibe("x", q.appendingPathComponent("\(i).txt")); try schreibe("x", b.appendingPathComponent("\(i).txt")); ds.append(.init(rel: "\(i).txt", groesse: 1)) }
        var n = 0
        let e = Pruefen.pruefe(dateien: ds, quelle: q.path, backup: b.path, abbruch: { n += 1; return n > 6 })
        #expect(e.abgebrochen)
        #expect(e.geprueft < 10)
    }

    @Test func stichprobeHatDieGewuenschteGroesse() {
        let alle = (0..<100).map { Pruefen.Datei(rel: "\($0)", groesse: 1) }
        var g = SystemRandomNumberGenerator()
        #expect(Pruefen.stichprobe(alle, anzahl: 10, mit: &g).count == 10)
        #expect(Set(Pruefen.stichprobe(alle, anzahl: 10, mit: &g).map(\.rel)).count == 10)
        #expect(Pruefen.stichprobe(alle, anzahl: 500, mit: &g).count == 100)
        #expect(Pruefen.stichprobe(alle, anzahl: nil, mit: &g).count == 100)
    }

    @Test func problemlisteIstBegrenztAberZaehltAlles() throws {
        let q = try tmp(), b = try tmp(); defer { try? FileManager.default.removeItem(at: q); try? FileManager.default.removeItem(at: b) }
        let ds = (0..<(Pruefen.maxProbleme + 20)).map { Pruefen.Datei(rel: "f\($0)", groesse: 0) }
        let e = Pruefen.pruefe(dateien: ds, quelle: q.path, backup: b.path, abbruch: { false })
        #expect(e.problemeGesamt == ds.count)
        #expect(e.probleme.count == Pruefen.maxProbleme)
    }

    @Test func backupOrdnerSpiegelUndStaende() throws {
        let z = try tmp(); defer { try? FileManager.default.removeItem(at: z) }
        #expect(Pruefen.backupOrdner(Auftrag(name: "x", ziel: z.path)) == z.path)
        #expect(Pruefen.backupOrdner(Auftrag(name: "x", ziel: "")) == nil)
        #expect(Pruefen.backupOrdner(Auftrag(name: "x", ziel: z.path, modus: .staende)) == nil)
    }

    @Test func listeMitMitgeliefertemRsyncRespektiertAusnahmen() throws {
        guard let pfad = RsyncLocator.mitgeliefertPfad as String?, FileManager.default.isExecutableFile(atPath: pfad) else { return }
        let q = try tmp(); defer { try? FileManager.default.removeItem(at: q) }
        try schreibe("a", q.appendingPathComponent("ok.txt")); try schreibe("b", q.appendingPathComponent("weg.tmp"))
        try schreibe("c", q.appendingPathComponent("Ünter ordner/ä.txt")); try schreibe("m", q.appendingPathComponent(Ausnahmen.markierung))
        let info = RsyncInfo(pfad: pfad, versionsZeile: "", art: .rsync)
        let l = try Pruefen.liste(quelle: q.path, ausnahmen: ["*.tmp"], rsync: info)
        #expect(Set(l.map(\.rel)) == ["ok.txt", "Ünter ordner/ä.txt"])
    }
}
