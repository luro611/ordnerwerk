import Testing
import Foundation
import CryptoKit
@testable import Ordnerwerk

@Suite struct PruefsummenLogikTests {
    private let abc = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"   // SHA-256 von „abc“

    @Test func normalisiertVerschiedeneSchreibweisen() {
        #expect(PruefsummenLogik.normalisiere(abc) == abc)
        #expect(PruefsummenLogik.normalisiere("  " + abc.uppercased() + "\n") == abc)
        #expect(PruefsummenLogik.normalisiere("sha256:" + abc) == abc)
        #expect(PruefsummenLogik.normalisiere(abc + "  datei.iso") == abc)
        #expect(PruefsummenLogik.normalisiere(abc + " *datei.iso") == abc)
        #expect(PruefsummenLogik.normalisiere("SHA256 (datei.iso) = " + abc) == abc)
    }

    @Test func lehntUngueltigesAb() {
        #expect(PruefsummenLogik.normalisiere("") == nil)
        #expect(PruefsummenLogik.normalisiere("abc") == nil)
        #expect(PruefsummenLogik.normalisiere(String(abc.dropLast())) == nil)               // 63 Zeichen
        #expect(PruefsummenLogik.normalisiere(String(abc.dropLast()) + "g") == nil)         // kein Hex
        #expect(PruefsummenLogik.normalisiere(abc + "0") == nil)                            // 65 Zeichen
    }

    @Test func vergleichUndGleichheit() {
        #expect(PruefsummenLogik.vergleiche(summe: abc, mit: "SHA256:" + abc.uppercased()) == .gleich)
        #expect(PruefsummenLogik.vergleiche(summe: abc, mit: String(repeating: "0", count: 64)) == .verschieden)
        #expect(PruefsummenLogik.vergleiche(summe: abc, mit: "quatsch") == .ungueltig)
        #expect(PruefsummenLogik.alleGleich([abc]) == nil)
        #expect(PruefsummenLogik.alleGleich([abc, abc]) == true)
        #expect(PruefsummenLogik.alleGleich([abc, abc, String(repeating: "0", count: 64)]) == false)
    }

    @Test func hexMitFuehrendenNullen() {
        #expect(PruefsummenLogik.hex(Data([0x00, 0x0a, 0xff])) == "000aff")
    }
}

@MainActor @Suite struct PruefsummenSteuerungTests {
    private let abc = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"

    private func warte(_ s: CommanderPruefsummenSteuerung) async throws {
        let ende = Date().addingTimeInterval(8)
        while !s.fertig, Date() < ende { try await Task.sleep(for: .milliseconds(20)) }
    }

    @Test func berechnetUndVergleichtZweiDateien() async throws {
        let t = try TempOrdner()
        try t.datei("a.txt", "abc"); try t.datei("b.txt", "abc"); try t.datei("c.txt", "abd")
        func datei(_ n: String) -> CommanderPruefsummenSteuerung.Datei { .init(pfad: t.url.appendingPathComponent(n).path, name: n, groesse: 3) }
        let gleich = CommanderPruefsummenSteuerung(dateien: [datei("a.txt"), datei("b.txt")], uebersprungen: 0)
        gleich.berechnen(); try await warte(gleich)
        #expect(gleich.dateien.map(\.summe) == [abc, abc])
        #expect(gleich.untereinander == true)
        let anders = CommanderPruefsummenSteuerung(dateien: [datei("a.txt"), datei("c.txt")], uebersprungen: 0)
        anders.berechnen(); try await warte(anders)
        #expect(anders.untereinander == false)
        // erwartete Summe für eine Datei
        anders.erwartet = "sha256:" + abc
        #expect(anders.vergleich(anders.dateien[0]) == .gleich)
        #expect(anders.vergleich(anders.dateien[1]) == .verschieden)
        #expect(anders.alsText == "\(abc)  a.txt\n\(anders.dateien[1].summe!)  c.txt")
        // nichts verändert
        #expect(try String(contentsOfFile: t.url.appendingPathComponent("a.txt").path, encoding: .utf8) == "abc")
    }

    @Test func nichtLesbareDateiWirdGemeldetStattAbzustuerzen() async throws {
        let s = CommanderPruefsummenSteuerung(dateien: [.init(pfad: "/gibt/es/nicht", name: "nicht", groesse: 0)], uebersprungen: 0)
        s.berechnen(); try await warte(s)
        #expect(s.dateien[0].fehler && s.dateien[0].summe == nil && s.fertig)
    }

    @Test func sammeltNurDateienUndZaehltDenRest() async throws {
        let w = try SWelt(); try w.datei("src/a.txt", "A"); try w.datei("src/b.txt", "B"); try w.datei("src/unter/c.txt", "C")
        let d = UserDefaults(suiteName: "cmd-test-\(UUID().uuidString)")!
        let s = CommanderSteuerung(defaults: d, volumes: w.vol, umgebung: { w.umgebung }, dateisystem: w.ds, journalOrdner: w.journal, oeffner: TestOeffner())
        s.links.gehe(zu: w.src); s.rechts.gehe(zu: w.dst)
        let ende = Date().addingTimeInterval(8)
        while !(s.links.zustand == .fertig && s.links.pfad == w.src), Date() < ende { try await Task.sleep(for: .milliseconds(20)) }
        s.aktiviere(.links); s.links.markiereAlle()
        let (dateien, weg) = s.pruefsummenDateien()
        #expect(Set(dateien.map(\.name)) == ["a.txt", "b.txt"] && weg == 1)
        s.pruefsummenOeffnen()
        #expect(s.pruefsummen != nil && s.blattOffen)
        s.pruefsummen?.abbrechen()
    }

    @Test func schliessenDesBlattsBrichtDieBerechnungAb() {
        let ds = CommanderPruefsummenSteuerung(dateien: [.init(pfad: "/nichts", name: "x", groesse: 1)], uebersprungen: 0)
        let st = CommanderSteuerung(defaults: UserDefaults(suiteName: "pf-\(UUID().uuidString)")!)
        st.pruefsummen = ds
        ds.berechnen()
        #expect(ds.laeuft)
        st.pruefsummen = nil
        #expect(!ds.laeuft)
    }
}
