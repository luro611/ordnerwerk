import Testing
import Foundation
@testable import Ordnerwerk

private func eingabe(_ abgewaehlt: [String], staende: Bool = false) -> RsyncArguments.Eingabe {
    .init(quelle: "/q", ziel: "/z", ausnahmen: [], papierkorbStempel: "T", staende: staende, abgewaehlt: abgewaehlt)
}

@Suite struct AbwahlTests {
    @Test func musterIstVerankertUndMaskiert() {
        #expect(RsyncArguments.musterFuerPfad("a/b.txt") == "/a/b.txt")
        #expect(RsyncArguments.musterFuerPfad("/ordner/") == "/ordner")
        #expect(RsyncArguments.musterFuerPfad("x*y?[z]\\") == "/x\\*y\\?\\[z]\\\\")
        #expect(RsyncArguments.musterFuerPfad("a\\b.txt") == "/a\\b.txt")
    }

    @Test func nurKopierenBekommtAusschluesse() throws {
        let k = try RsyncArguments.bauen(.kopie, eingabe(["a/b.txt", "c"]))
        #expect(k.contains("--exclude=/a/b.txt") && k.contains("--exclude=/c"))
        #expect(!(try RsyncArguments.bauen(.vergleich, eingabe(["a"]))).contains("--exclude=/a"))
        #expect(!(try RsyncArguments.bauen(.exakteKopie(maxLoeschungen: 1), eingabe(["a"]))).contains("--exclude=/a"))
        #expect(!(try RsyncArguments.bauen(.kopie, eingabe(["a"], staende: true))).contains("--exclude=/a"))
    }

    @Test func ausschluesseStehenVorDemTrenner() throws {
        let k = try RsyncArguments.bauen(.kopie, eingabe(["a"]))
        #expect(k.firstIndex(of: "--exclude=/a")! < k.firstIndex(of: "--")!)
    }

    @Test func echterRsyncLaufLaesstAbgewaehltesAus() throws {
        guard let pfad = RsyncLocator.mitgeliefertPfad, FileManager.default.isExecutableFile(atPath: pfad) else { return }
        let fm = FileManager.default
        let basis = fm.temporaryDirectory.appendingPathComponent("ab-" + UUID().uuidString); defer { try? fm.removeItem(at: basis) }
        let q = basis.appendingPathComponent("q"), z = basis.appendingPathComponent("z")
        try fm.createDirectory(at: q.appendingPathComponent("sub"), withIntermediateDirectories: true); try fm.createDirectory(at: z, withIntermediateDirectories: true)
        for n in ["bleibt.txt", "weg*.txt", "sub/auch.txt", "sub/nicht.txt"] { try "x".write(to: q.appendingPathComponent(n), atomically: true, encoding: .utf8) }
        try "y".write(to: q.appendingPathComponent("weg1.txt"), atomically: true, encoding: .utf8)
        var e = RsyncArguments.Eingabe(quelle: q.path, ziel: z.path, ausnahmen: [], papierkorbStempel: "T")
        e.abgewaehlt = ["weg*.txt", "sub/nicht.txt"]
        let args = try RsyncArguments.bauen(.kopie, e)
        let p = Process(); p.executableURL = URL(fileURLWithPath: pfad); p.arguments = args
        p.standardOutput = Pipe(); p.standardError = Pipe()
        try p.run(); p.waitUntilExit()
        #expect(p.terminationStatus == 0)
        #expect(fm.fileExists(atPath: z.appendingPathComponent("bleibt.txt").path))
        #expect(fm.fileExists(atPath: z.appendingPathComponent("sub/auch.txt").path))
        #expect(fm.fileExists(atPath: z.appendingPathComponent("weg1.txt").path))   // Muster mit * war maskiert: nur die Datei „weg*.txt“ fehlt
        #expect(!fm.fileExists(atPath: z.appendingPathComponent("weg*.txt").path))
        #expect(!fm.fileExists(atPath: z.appendingPathComponent("sub/nicht.txt").path))
    }

    @MainActor @Test func abwahlImOrdnerGiltFuerKinder() {
        let s = VergleichsSteuerung(verlauf: nil)
        s.schalteAbwahl("dir/")
        #expect(s.istAbgewaehlt("dir/a.txt") && s.istAbgewaehlt("dir/") && !s.istAbgewaehlt("dir2/a.txt"))
        #expect(s.istSelbstAbgewaehlt("dir") && !s.istSelbstAbgewaehlt("dir/a.txt"))
        s.schalteAbwahl("dir")
        #expect(!s.istAbgewaehlt("dir/a.txt"))
        s.schalteAbwahl("x"); s.alleWiederAnwaehlen()
        #expect(s.abgewaehlt.isEmpty)
    }
}

@Suite @MainActor struct FolgeTests {
    private func auftraege() -> [Auftrag] {
        [Auftrag(name: "A", quelle: "/q", ziel: "/z"), Auftrag(name: "B", quelle: "/q", ziel: "/z"),
         Auftrag(name: "C", quelle: "/q", ziel: "/z"), Auftrag(name: "leer")]
    }

    @Test func leereAuftraegeSindNichtVorgewaehlt() {
        let s = FolgeSteuerung(auftraege: auftraege())
        #expect(s.zeilen.map(\.dabei) == [true, true, true, false])
    }

    @Test func laeuftNacheinanderUndMeldetProbleme() async {
        let s = FolgeSteuerung(auftraege: auftraege())
        let ids = s.zeilen.map(\.id)
        var reihenfolge: [UUID] = []
        await s.starte { id in reihenfolge.append(id); return id == ids[1] ? 1 : 0 }
        #expect(reihenfolge == Array(ids.prefix(3)))
        #expect(s.zeilen.map(\.status) == [.fertig, .problem, .fertig, .uebersprungen])
        #expect(s.fertig && !s.laeuft)
    }

    @Test func stoppNachDemAktuellenLaesstRestAus() async {
        let s = FolgeSteuerung(auftraege: auftraege())
        var n = 0
        await s.starte { _ in n += 1; s.stoppeNachAktuellem(); return 0 }
        #expect(n == 1)
        #expect(s.zeilen.map(\.status) == [.fertig, .uebersprungen, .uebersprungen, .uebersprungen])
    }

    @Test func abgewaehlteWerdenNichtGestartet() async {
        let s = FolgeSteuerung(auftraege: auftraege())
        s.zeilen[0].dabei = false
        var n = 0
        await s.starte { _ in n += 1; return 0 }
        #expect(n == 2)
    }
}
