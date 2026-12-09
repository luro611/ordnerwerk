import Testing
import Foundation
@testable import Ordnerwerk

@Suite struct PlatzbelegungTests {
    private func grosse(_ t: TempOrdner, _ name: String, kb: Int) throws {
        let d = Data(count: kb * 1024)
        FileManager.default.createFile(atPath: t.pfad(name), contents: d)
    }
    private func messen(_ t: TempOrdner) throws -> Platzbelegung.Knoten {
        try Platzbelegung.messen(wurzel: t.url, abbruch: { false })
    }

    @Test func summeUndRangliste() throws {
        let t = try TempOrdner()
        try t.ordner("gross"); try t.ordner("klein")
        try grosse(t, "gross/a.bin", kb: 400); try grosse(t, "klein/b.bin", kb: 40)
        let k = try messen(t)
        #expect(k.dateien == 2)
        #expect(k.kinder.map(\.name) == ["gross", "klein"])
        #expect(k.kinder[0].bytes >= 400 * 1024)
        #expect(k.bytes >= k.kinder[0].bytes + k.kinder[1].bytes)
        #expect(k.kinder[0].kinder.first?.name == "a.bin")
    }

    @Test func hardlinkNurEinmal() throws {
        let t = try TempOrdner()
        try grosse(t, "orig.bin", kb: 400)
        try FileManager.default.linkItem(atPath: t.pfad("orig.bin"), toPath: t.pfad("zweit.bin"))
        let k = try messen(t)
        let a = k.kinder.map(\.bytes).sorted()
        #expect(a[0] == 0)
        #expect(a[1] >= 400 * 1024 && a[1] < 800 * 1024)
    }

    @Test func symlinkWirdNichtVerfolgt() throws {
        let t = try TempOrdner()
        try t.ordner("echt"); try grosse(t, "echt/a.bin", kb: 400)
        try FileManager.default.createSymbolicLink(atPath: t.pfad("link"), withDestinationPath: t.pfad("echt"))
        let k = try messen(t)
        let l = try #require(k.kinder.first { $0.name == "link" })
        #expect(!l.istOrdner)
        #expect(l.bytes < 100 * 1024)
        #expect(k.dateien == 2)   // Datei plus der Link selbst, nicht dessen Ziel
    }

    @Test func paketIstEineZeile() throws {
        let t = try TempOrdner()
        try t.ordner("Test.app"); try grosse(t, "Test.app/x.bin", kb: 200)
        let k = try messen(t)
        let p = try #require(k.kinder.first)
        #expect(p.istPaket && p.kinder.isEmpty)
        #expect(p.bytes >= 200 * 1024)
    }

    @Test func zuVieleEintraegeWerdenZusammengefasst() throws {
        let t = try TempOrdner()
        for i in 0..<(Platzbelegung.maxKinder + 5) { try t.datei("f\(i).txt", "x") }
        let k = try messen(t)
        #expect(k.kinder.count == Platzbelegung.maxKinder)
        #expect(k.rest?.anzahl == 5)
        #expect(k.dateien == Platzbelegung.maxKinder + 5)
    }

    @Test func abbruchStoppt() throws {
        let t = try TempOrdner()
        try t.datei("a.txt")
        #expect(throws: CancellationError.self) { try Platzbelegung.messen(wurzel: t.url, abbruch: { true }) }
    }

    @Test func verandertNichts() throws {
        let t = try TempOrdner()
        try t.datei("a.txt")
        _ = try messen(t)
        #expect(try FileManager.default.contentsOfDirectory(atPath: t.url.path) == ["a.txt"])
    }

    @Test func symlinkAlsWurzelWirdAufgeloest() throws {
        let t = try TempOrdner()
        try t.ordner("echt"); try t.datei("echt/a.bin", String(repeating: "x", count: 20000))
        try FileManager.default.createSymbolicLink(atPath: t.pfad("lnk"), withDestinationPath: t.pfad("echt"))
        let k = try Platzbelegung.messen(wurzel: URL(fileURLWithPath: t.pfad("lnk")), abbruch: { false })
        #expect(k.istOrdner && k.dateien == 1 && k.bytes > 0)
    }
}
