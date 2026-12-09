import Testing
import Foundation
@testable import Ordnerwerk

@Suite struct SucheTests {
    private func suche(_ t: TempOrdner, _ k: Suche.Kriterien) throws -> (namen: [String], erg: Suche.Ergebnis) {
        var alle: [Suche.Treffer] = []
        let e = try Suche.suchen(wurzel: t.url.path, k, abbruch: { false }) { alle += $0 }
        return (alle.map(\.name).sorted(), e)
    }
    private func k(_ f: (inout Suche.Kriterien) -> Void) -> Suche.Kriterien { var x = Suche.Kriterien(); f(&x); return x }

    @Test func nameTeilOhneGrossKleinUndAkzent() throws {
        let t = try TempOrdner()
        try t.datei("Übersicht Rechnung.pdf"); try t.datei("foto.jpg"); try t.ordner("Rechnungen")
        let r = try suche(t, k { $0.name = "RECHNUNG" })
        #expect(r.namen == ["Rechnungen", "Übersicht Rechnung.pdf"])
        #expect(try suche(t, k { $0.name = "ubersicht" }).namen == ["Übersicht Rechnung.pdf"])
    }

    @Test func musterMitSternUndFragezeichen() throws {
        let t = try TempOrdner()
        try t.datei("a1.txt"); try t.datei("a22.txt"); try t.datei("b1.txt")
        #expect(try suche(t, k { $0.name = "a?.txt" }).namen == ["a1.txt"])
        #expect(try suche(t, k { $0.name = "a*.txt" }).namen == ["a1.txt", "a22.txt"])
    }

    @Test func leereKriterienSuchenNichts() throws {
        let t = try TempOrdner(); try t.datei("a.txt")
        let r = try suche(t, Suche.Kriterien())
        #expect(r.namen.isEmpty && r.erg.gesehen == 0)
    }

    @Test func tiefImBaumUndVersteckteNurAufWunsch() throws {
        let t = try TempOrdner()
        try t.ordner("a/b/c"); try t.datei("a/b/c/ziel.txt"); try t.datei(".versteckt-ziel.txt")
        #expect(try suche(t, k { $0.name = "ziel" }).namen == ["ziel.txt"])
        #expect(try suche(t, k { $0.name = "ziel"; $0.versteckte = true }).namen == [".versteckt-ziel.txt", "ziel.txt"])
    }

    @Test func groesseUndArt() throws {
        let t = try TempOrdner()
        FileManager.default.createFile(atPath: t.pfad("klein.bin"), contents: Data(count: 10))
        FileManager.default.createFile(atPath: t.pfad("gross.bin"), contents: Data(count: 5000))
        try t.ordner("ordner")
        #expect(try suche(t, k { $0.groesseVon = 1000 }).namen == ["gross.bin"])
        #expect(try suche(t, k { $0.groesseBis = 100 }).namen == ["klein.bin"])
        #expect(try suche(t, k { $0.art = .ordner }).namen == ["ordner"])
        #expect(try suche(t, k { $0.art = .dateien }).namen == ["gross.bin", "klein.bin"])
    }

    @Test func datum() throws {
        let t = try TempOrdner()
        try t.datei("alt.txt"); try t.datei("neu.txt")
        let alt = Date(timeIntervalSince1970: 1_000_000_000)
        try FileManager.default.setAttributes([.modificationDate: alt], ofItemAtPath: t.pfad("alt.txt"))
        let grenze = Date(timeIntervalSince1970: 1_500_000_000)
        #expect(try suche(t, k { $0.geaendertBis = grenze }).namen == ["alt.txt"])
        #expect(try suche(t, k { $0.geaendertVon = grenze }).namen == ["neu.txt"])
    }

    @Test func inhaltNurTextdateien() throws {
        let t = try TempOrdner()
        try t.datei("brief.txt", "Hallo Müller, anbei die Rechnung"); try t.datei("leer.txt", "nichts")
        FileManager.default.createFile(atPath: t.pfad("bin.dat"), contents: Data([0, 1, 2]) + Data("Rechnung".utf8))
        try t.ordner("Rechnung-Ordner")
        let r = try suche(t, k { $0.inhalt = "rechnung" })
        #expect(r.namen == ["brief.txt"])   // Binärdatei und Ordner zählen nicht
        #expect(try suche(t, k { $0.inhalt = "muller" }).namen == ["brief.txt"])
    }

    @Test func symlinkWirdNichtVerfolgtUndPaketBleibtZu() throws {
        let t = try TempOrdner()
        try t.ordner("echt"); try t.datei("echt/x.txt")
        try FileManager.default.createSymbolicLink(atPath: t.pfad("link"), withDestinationPath: t.pfad("echt"))
        try t.ordner("P.app"); try t.datei("P.app/innen.txt")
        #expect(try suche(t, k { $0.name = "x.txt" }).namen == ["x.txt"])   // nur einmal, nicht über den Link
        #expect(try suche(t, k { $0.name = "innen" }).namen.isEmpty)
        #expect(try suche(t, k { $0.name = "P.app" }).namen == ["P.app"])
    }

    @Test func obergrenzeUndAbbruch() throws {
        let t = try TempOrdner()
        for i in 0..<(Suche.maxTreffer + 3) { try t.datei("f\(i).txt", "") }
        let r = try suche(t, k { $0.name = "f" })
        #expect(r.erg.abgeschnitten && r.namen.count == Suche.maxTreffer)
        #expect(throws: CancellationError.self) {
            try Suche.suchen(wurzel: t.url.path, k { $0.name = "f" }, abbruch: { true }) { _ in }
        }
    }

    @Test func verandertNichts() throws {
        let t = try TempOrdner(); try t.datei("a.txt", "x")
        _ = try suche(t, k { $0.name = "a"; $0.inhalt = "x" })
        #expect(try FileManager.default.contentsOfDirectory(atPath: t.url.path) == ["a.txt"])
    }
}

@MainActor @Suite struct CommanderSucheSteuerungTests {
    @Test func kriterienAusEingabe() {
        let s = CommanderSucheSteuerung(wurzel: "/tmp")
        s.name = "rechnung"; s.groesseVonMB = "1,5"; s.groesseBisMB = "x"
        let k = s.kriterien
        #expect(k.groesseVon == 1_572_864 && k.groesseBis == nil)
        #expect(k.geaendertVon == nil && k.geaendertBis == nil)
        s.bisAn = true; s.bis = Date(timeIntervalSince1970: 1_700_000_000)
        #expect((s.kriterien.geaendertBis ?? .distantPast) > s.bis)   // bis einschließlich dieses Tages
    }

    @Test func ohneAngabeKeineSuche() {
        let s = CommanderSucheSteuerung(wurzel: "/tmp")
        s.suchen()
        #expect(!s.laeuft && s.meldung != nil && s.treffer.isEmpty)
    }

    @Test func groessenEingabeStuerztNichtAb() {
        #expect(CommanderSucheSteuerung.bytes("inf") == nil)
        #expect(CommanderSucheSteuerung.bytes("nan") == nil)
        #expect(CommanderSucheSteuerung.bytes("-1") == nil)
        #expect(CommanderSucheSteuerung.bytes("1e300") != nil)       // wird begrenzt statt abzustürzen
        #expect(CommanderSucheSteuerung.bytes("1,5") == 1_572_864)
    }
}
