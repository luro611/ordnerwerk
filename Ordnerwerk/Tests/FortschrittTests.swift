import Testing
import Foundation
@testable import Ordnerwerk

@Suite struct FortschrittTests {
    typealias K = Komprimieren

    final class Staende: @unchecked Sendable {
        private let schloss = NSLock()
        private var liste: [K.Stand] = []
        func neu(_ s: K.Stand) { schloss.withLock { liste.append(s) } }
        var alle: [K.Stand] { schloss.withLock { liste } }
    }

    @Test func bsdtarListeZaehltFertigeUndLaufende() {
        let l = K.BsdtarListe(groessen: ["f/a": 10, "f/ü b": 20, "f/c: d": 40, "-x": 5])
        l.lies(Data("a f\na f/a".utf8))
        #expect(l.fertigeBytes == 0 && l.laufend?.name == "f/a")
        l.lies(Data("\na f/ü".utf8))
        #expect(l.fertigeBytes == 10 && l.laufend == nil)
        l.lies(Data(" b\na f/c: d\na ./-x\nbsdtar: Warnung\na f/kaputt: Permission denied\n".utf8))
        #expect(l.fertigeBytes == 75)
        #expect(l.meldungen == ["bsdtar: Warnung", "f/kaputt: Permission denied"])
        l.lies(Data("bsdtar: ohne Ende".utf8))
        #expect(l.meldungen.last == "bsdtar: ohne Ende")
    }

    @Test func bsdtarListeVerstehtSonderzeichen() {
        #expect(K.BsdtarListe.name(Data("a q/back\\\\slash".utf8)) == "q/back\\slash")
        #expect(K.BsdtarListe.name(Data("a q/tab\\there".utf8)) == "q/tab\there")
        #expect(K.BsdtarListe.name(Data("a q/zwj\\342\\200\\215x".utf8)) == "q/zwj\u{200D}x")
        let l = K.BsdtarListe(groessen: ["q/a": 7, "q/Projekt : Alt": 0])
        l.lies(Data("a q/Projekt : Alt\na q/absdtar: Couldn't read\n".utf8))
        #expect(l.meldungen == ["bsdtar: Couldn't read"] && l.fertigeBytes == 7)
    }

    @Test func packenMitSchwierigenNamenOhneWarnungen() throws {
        let t = try TempOrdner()
        try t.ordner("q"); try t.ordner("ziel"); try t.ordner("q/Projekt : Alt")
        let namen = ["q/herz \u{2764}\u{FE0F}.txt", "q/back\\slash", "q/tab\there", "q/a : b", "q/zwj\u{200D}x", "q/nbsp\u{A0}x"]
        for n in namen { try t.datei(n, daten: Data("x".utf8)) }
        let v = K.vorschau(quellen: [t.pfad("q")], zielBasis: t.pfad("ziel"), fuerWindows: true, teilGroesse: nil)
        let b = K.packen(v, bestaetigung: try #require(v.bestaetigen(angezeigteAnzahl: v.anzahl)), speicher: .init(ordner: t.url.appendingPathComponent("p")))
        #expect(b.ausgang == .fertig && b.hinweise == [], "\(b.hinweise)")
        // Jeder Name, den bsdtar nennt, wird wiedererkannt: Die Summe stimmt.
        let p = Process(); p.executableURL = URL(fileURLWithPath: K.bsdtar); p.arguments = K.argumente(v, zip: t.pfad("zweites.zip"))
        p.environment = ["LC_ALL": "en_US.UTF-8"]
        let aus = Pipe(); p.standardError = aus; p.standardOutput = FileHandle.nullDevice
        try p.run()
        let liste = K.BsdtarListe(groessen: v.groessen)
        liste.lies(aus.fileHandleForReading.readDataToEndOfFile()); p.waitUntilExit()
        liste.lies(Data("\n".utf8))
        #expect(liste.fertigeBytes == v.groesse, "\(liste.fertigeBytes) von \(v.groesse)")
    }

    @Test func zaehlenMerktGroessenUnterDemNamenImZip() throws {
        let t = try TempOrdner()
        try t.ordner("fotos"); try t.ordner("fotos/unter")
        try t.datei("fotos/unter/b.txt", daten: Data("welt".utf8))
        try t.datei("lose.txt", daten: Data("abc".utf8))
        let z = K.zaehlen([t.pfad("fotos"), t.pfad("lose.txt")], fuerWindows: true)
        #expect(z.groessen == ["fotos": 0, "fotos/unter": 0, "fotos/unter/b.txt": 4, "lose.txt": 3] && z.groesse == 7)
    }

    @Test func restzeitErstWennSieTaugt() {
        var r = Restzeit()
        #expect(r.neu(zeit: 0, bytes: 0, gesamt: 1000) == nil)
        #expect(r.neu(zeit: 2, bytes: 100, gesamt: 1000) == nil)     // noch keine 5 Sekunden
        #expect(r.neu(zeit: 10, bytes: 500, gesamt: 1000) == 10)     // 50 je Sekunde
        #expect(r.neu(zeit: 11, bytes: 1000, gesamt: 1000) == nil)   // fertig
        var klein = Restzeit()
        _ = klein.neu(zeit: 0, bytes: 0, gesamt: 1_000_000)
        #expect(klein.neu(zeit: 10, bytes: 100, gesamt: 1_000_000) == nil)   // unter 2 %
    }

    @Test func prozentNimmtNichtDieZahlImDateinamen() {
        let p = Archive.Prozent()
        p.lies(Data("\u{8}\u{8} 11% 5 + ordner/50%off.txt".utf8))
        #expect(p.wert == 11)
        p.lies(Data("\u{8}    \u{8} 3% 12 + Ordner/Rabatt 100%.pdf".utf8))
        #expect(p.wert == 3)
        p.lies(Data("\u{8}\u{8} 4".utf8)); p.lies(Data("2% 13".utf8))   // mitten in der Zahl geteilt
        #expect(p.wert == 42)
    }

    private func packeMitStaenden(passwort: String?) throws -> (K.Bericht, [K.Stand], Int64) {
        let t = try TempOrdner()
        try t.ordner("quelle"); try t.ordner("ziel")
        // Zufallsdaten, groß genug für mehrere Meldungen (alle halbe Sekunde).
        var block = Data(count: 1 << 20)
        block.withUnsafeMutableBytes { arc4random_buf($0.baseAddress, $0.count) }
        for n in 1...3 {
            let url = t.url.appendingPathComponent("quelle/gross\(n).bin")
            FileManager.default.createFile(atPath: url.path, contents: nil)
            let h = try FileHandle(forWritingTo: url)
            for _ in 0..<100 { try h.write(contentsOf: block) }
            try h.close()
        }
        let v = K.vorschau(quellen: [t.pfad("quelle")], zielBasis: t.pfad("ziel"), fuerWindows: true, teilGroesse: nil, mitPasswort: passwort != nil)
        let s = Staende()
        let b = K.packen(v, bestaetigung: try #require(v.bestaetigen(angezeigteAnzahl: v.anzahl)),
                         speicher: .init(ordner: t.url.appendingPathComponent("p")), passwort: passwort, fortschritt: s.neu)
        return (b, s.alle, v.groesse)
    }

    @Test func packenMeldetZwischenstaende() throws {
        let (b, s, gesamt) = try packeMitStaenden(passwort: nil)
        #expect(b.ausgang == .fertig && b.hinweise == [])
        #expect(s.map(\.fertig) == s.map(\.fertig).sorted())
        #expect(s.contains { $0.fertig > 0 && $0.fertig < gesamt }, "\(s)")
        #expect(s.allSatisfy { $0.gesamt == gesamt })
    }

    @Test(.enabled(if: Komprimieren.siebenZip() != nil)) func packenMitPasswortMeldetZwischenstaende() throws {
        let (b, s, gesamt) = try packeMitStaenden(passwort: "geheim")
        #expect(b.ausgang == .fertig && b.hinweise == [])
        #expect(s.contains { $0.fertig > 0 && $0.fertig < gesamt }, "\(s)")
    }

    @Test func entpackenMeldetProzente() throws {
        final class Werte: @unchecked Sendable { var alle: [Int] = [] }
        let t = try TempOrdner()
        try t.ordner("quelle"); try t.ordner("ziel"); try t.ordner("aus")
        var block = Data(count: 1 << 20)
        block.withUnsafeMutableBytes { arc4random_buf($0.baseAddress, $0.count) }
        for n in 1...6 {
            let url = t.url.appendingPathComponent("quelle/gross\(n).bin")
            FileManager.default.createFile(atPath: url.path, contents: nil)
            let h = try FileHandle(forWritingTo: url)
            for _ in 0..<150 { try h.write(contentsOf: block) }
            try h.close()
        }
        let v = K.vorschau(quellen: [t.pfad("quelle")], zielBasis: t.pfad("ziel"), fuerWindows: true, teilGroesse: nil)
        let b = K.packen(v, bestaetigung: try #require(v.bestaetigen(angezeigteAnzahl: v.anzahl)), speicher: .init(ordner: t.url.appendingPathComponent("p")))
        let ev = Archive.vorschau(inhalt: try Archive.lesen(archiv: b.zielPfad), archiv: b.zielPfad, zielBasis: t.pfad("aus"), auswahl: nil)
        let w = Werte()
        let eb = Archive.entpacken(ev, bestaetigung: try #require(ev.bestaetigen(angezeigteAnzahl: ev.anzahl)),
                                   speicher: .init(ordner: t.url.appendingPathComponent("e")),
                                   fortschritt: { if case .entpacken(let n?) = $0 { w.alle.append(n) } })
        #expect(eb.ausgang == .fertig)
        #expect(w.alle.contains { $0 > 0 && $0 < 99 } && w.alle == w.alle.sorted(), "\(w.alle)")
    }
}
