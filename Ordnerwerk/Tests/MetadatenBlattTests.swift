import Testing
import Foundation
@testable import Ordnerwerk

/// Block 4: Mehrfachauswahl im Betrachter und Vorschau des Blatts mit echtem ExifTool (es wird nichts geschrieben).
@MainActor @Suite struct MetadatenBlattTests {
    private func vorgaben() -> UserDefaults {
        let n = "ow-blatt-\(UUID().uuidString)"
        let v = UserDefaults(suiteName: n)!
        v.removePersistentDomain(forName: n)
        return v
    }

    @Test func mehrfachauswahlMitBereichUmschaltenUndAlle() async throws {
        let t = try MetadatenTestBilder.ordner(); defer { try? FileManager.default.removeItem(at: t) }
        for n in ["a", "b", "c", "d"] { try MetadatenTestBilder.jpeg(t.appendingPathComponent("\(n).jpg")) }
        let m = BetrachterModell(vorgaben: vorgaben())
        m.zeige(ordner: t)
        await m.aufgabe?.value
        let u = m.dateien.map(\.url)
        #expect(u.count == 4)
        m.waehle(u[0])
        #expect(m.gewaehlteDateien == [u[0]])
        m.waehle(u[2], art: .bereich)
        #expect(m.gewaehlteDateien == Array(u[0...2]))
        #expect(u[1] != m.aktuell && m.istGewaehlt(u[1]) && !m.istGewaehlt(u[3]))
        m.waehle(u[3], art: .umschalten)
        #expect(m.gewaehlteDateien.count == 4)
        m.waehle(u[3], art: .umschalten)          // wieder abwählen: die übrigen drei bleiben gewählt, gezeigt wird die letzte davon
        #expect(m.gewaehlteDateien == Array(u[0...2]) && m.aktuell == u[2] && !m.istGewaehlt(u[3]))
        m.alleWaehlen()
        #expect(m.gewaehlteDateien.count == 4)
        m.waehle(u[1])
        #expect(m.gewaehlteDateien == [u[1]] && !m.istGewaehlt(u[0]))
    }

    @Test func neuesLesenLeertDieAuswahl() async throws {
        let t = try MetadatenTestBilder.ordner(); defer { try? FileManager.default.removeItem(at: t) }
        for n in ["a", "b"] { try MetadatenTestBilder.jpeg(t.appendingPathComponent("\(n).jpg")) }
        let m = BetrachterModell(vorgaben: vorgaben())
        m.zeige(ordner: t)
        await m.aufgabe?.value
        m.alleWaehlen()
        m.waehle(m.dateien[0].url, art: .umschalten)
        m.neuLesen()
        await m.aufgabe?.value
        #expect(m.auswahl.isEmpty)
    }

    private func warten(_ s: MetadatenBlattSteuerung) async {
        for _ in 0..<1500 where s.schritt == .liest || (s.schritt == .eingabe && s.plan == nil && s.lesefehler == nil) {
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    @Test func vorschauMitEchtenDateienSchreibtNichts() async throws {
        let t = try MetadatenTestBilder.ordner(); defer { try? FileManager.default.removeItem(at: t) }
        let a = try MetadatenTestBilder.jpeg(t.appendingPathComponent("a.jpg"), ["-IFD0:Make=Alt", "-XMP-dc:Subject=Eins"])
        let b = try MetadatenTestBilder.jpeg(t.appendingPathComponent("b.jpg"), ["-XMP-dc:Title=Gleich", "-IPTC:CodedCharacterSet=UTF8", "-IPTC:ObjectName=Gleich"])
        let c = t.appendingPathComponent("c.txt"); try Data("x".utf8).write(to: c)
        let l = t.appendingPathComponent("link.jpg"); try FileManager.default.createSymbolicLink(at: l, withDestinationURL: a)
        let vorher = try [a, b].map { try Data(contentsOf: $0) }

        let s = MetadatenBlattSteuerung(urls: [a, b, c, l])
        #expect(!s.vorschauMoeglich)
        s.eingabe.titel = .setzen("Gleich")
        s.eingabe.kamera = .setzen(MetadatenKamera(name: "K", hersteller: "NIKON", modell: "F2"))
        s.eingabe.stichworte = .setzen(["Müller", "Zwei"])
        #expect(s.vorschauMoeglich)
        s.vorschauBerechnen()
        await warten(s)
        let p = try #require(s.plan)
        #expect(s.schritt == .vorschau && p.gesamt == 4)
        #expect(p.dateien[0].wirdGeaendert && p.dateien[1].wirdGeaendert)    // b bekommt Kamera und Stichworte
        #expect(p.dateien[2].uebersprungen != nil)                            // c.txt: nicht lesbar oder nur lesen
        #expect(p.dateien[3].uebersprungen == .verknuepfung)
        let tags = Set(p.dateien[0].aenderungen.map(\.tag))
        #expect(tags.contains("IFD0:Make") && tags.contains("XMP-dc:Subject") && tags.contains("IPTC:ObjectName"))
        #expect(p.dateien[0].aenderungen.first { $0.tag == "IFD0:Make" }?.alt == "Alt")
        #expect(p.dateien[0].aenderungen.first { $0.tag == "XMP-dc:Subject" }?.neu == "Eins, Müller, Zwei")
        #expect(!p.dateien[1].aenderungen.contains { $0.tag == "XMP-dc:Title" })  // schon gleich
        #expect(p.bestaetigen(angezeigteAnzahl: p.zuAendern) != nil)
        // Die Dateien bleiben unverändert.
        #expect(try [a, b].map { try Data(contentsOf: $0) } == vorher)
        s.zurueck()
        #expect(s.schritt == .eingabe && s.plan == nil)
    }

    @Test func satzFuelltDieEingabeUndBehaeltOptionen() {
        var v = MetadatenVoreinstellungen()
        v.kameras = [MetadatenKamera(id: "k", name: "F2", hersteller: "N", modell: "F2")]
        let satz = MetadatenSatz(name: "S", kamera: "k")
        let s = MetadatenBlattSteuerung(urls: [URL(fileURLWithPath: "/t/a.jpg")])
        s.eingabe.optionen.nurXMP = true
        s.satzUebernehmen(satz, vorrat: v)
        #expect(s.eingabe.kamera.aktiv && s.eingabe.optionen.nurXMP)
        #expect(s.eingabe.feldAnzahl == 1)
    }

    @Test func zuVieleDateienSperrenDieVorschau() {
        let urls = (0...MetadatenPlan.obergrenze).map { URL(fileURLWithPath: "/t/\($0).jpg") }
        let s = MetadatenBlattSteuerung(urls: urls)
        s.eingabe.titel = .setzen("T")
        #expect(s.zuViele)
        s.vorschauBerechnen()
        #expect(s.schritt == .eingabe && s.plan == nil)
    }

    @Test func alleWaehlenOhneGezeigteDatei() async throws {
        let t = try MetadatenTestBilder.ordner(); defer { try? FileManager.default.removeItem(at: t) }
        for n in ["a", "b", "c"] { try MetadatenTestBilder.jpeg(t.appendingPathComponent("\(n).jpg")) }
        let m = BetrachterModell(vorgaben: vorgaben())
        m.zeige(ordner: t)
        await m.aufgabe?.value
        #expect(m.aktuell == nil)
        m.alleWaehlen()
        #expect(m.gewaehlteDateien.count == 3 && m.dateien.allSatisfy { m.istGewaehlt($0.url) })
    }

    @Test func blaetternVerwirftDieMehrfachauswahl() async throws {
        let t = try MetadatenTestBilder.ordner(); defer { try? FileManager.default.removeItem(at: t) }
        for n in ["a", "b", "c", "d"] { try MetadatenTestBilder.jpeg(t.appendingPathComponent("\(n).jpg")) }
        let m = BetrachterModell(vorgaben: vorgaben())
        m.zeige(ordner: t)
        await m.aufgabe?.value
        let u = m.dateien.map(\.url)
        m.waehle(u[0]); m.waehle(u[1], art: .bereich)
        #expect(m.gewaehlteDateien.count == 2)
        m.oeffneGross(u[1])
        m.blaettern(1); m.blaettern(-1)       // zurück auf u[1]: die alte Auswahl {u[0], u[1]} darf nicht wiederkehren
        #expect(m.gewaehlteDateien == [u[1]] && !m.istGewaehlt(u[0]))
    }
}
