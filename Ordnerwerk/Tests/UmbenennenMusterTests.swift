import Testing
import Foundation
@testable import Ordnerwerk

@Suite struct UmbenennenMusterTests {
    typealias U = Umbenennen

    private func muster(_ teile: [U.Baustein], serien: [U.Serie] = []) -> U.Regel {
        var r = U.Regel(); r.art = .neuerName; r.bausteine = teile; r.serien = serien; return r
    }
    private func zaehler(_ stellen: Int, jeOrdner: Bool = false) -> U.Baustein {
        var b = U.Baustein(.zaehler); b.stellen = stellen; b.jeOrdner = jeOrdner; return b
    }
    private func text(_ t: String) -> U.Baustein { .init(.text, text: t) }
    private func vorschau(_ t: TempOrdner, _ o: U.Optionen) throws -> U.Vorschau {
        let e = try U.einlesen(wurzel: t.url, optionen: o, abbruch: { false })
        return U.vorschau(wurzel: t.url.path, e, optionen: o)
    }
    private func neu(_ v: U.Vorschau) -> [String] { v.aenderungen.map(\.neuerName) }
    private func namenIn(_ t: TempOrdner, _ p: String = "") -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: t.pfad(p))) ?? []).sorted()
    }
    private func speicher() throws -> (TempOrdner, U.ProtokollSpeicher) {
        let t = try TempOrdner(); return (t, .init(ordner: t.url))
    }
    private func ausfuehren(_ v: U.Vorschau, _ s: U.ProtokollSpeicher) throws -> U.Bericht {
        U.ausfuehren(v, bestaetigung: try #require(v.bestaetigen(angezeigteAnzahl: v.aenderungen.count)), speicher: s)
    }

    @Test func letzteNummerImNamen() {
        #expect(U.nummer("MarjanvanGessel00001-vi.tif") == 1)
        #expect(U.nummer("DSC_0157.NEF") == 157)
        #expect(U.nummer("2004_Bild 12") == 12)
        #expect(U.nummer("ohne.jpg") == nil)
        #expect(U.ziffern("DSC_0007.NEF") == "0007")
    }

    @Test func serienZaehlenNeu() throws {
        let t = try TempOrdner()
        for n in [1, 2, 157, 158, 159, 999] { try t.datei(String(format: "MarjanvanGessel%05d-vi.tif", n)) }
        let r = muster([text("Marjan_"), .init(.serie), text("_"), zaehler(3)],
                       serien: [.init(von: 1, bis: 157, name: "Serie1"), .init(von: 158, bis: 300, name: "Serie2")])
        let v = try vorschau(t, .init(regeln: [r]))
        #expect(neu(v) == ["Marjan_Serie1_001.tif", "Marjan_Serie1_002.tif", "Marjan_Serie1_003.tif",
                           "Marjan_Serie2_001.tif", "Marjan_Serie2_002.tif"])
        #expect(v.zeilen.last?.status == .aus(.ohneSerie))
        #expect(v.konflikte.isEmpty)
    }

    @Test func ordnernameUndZaehlerJeOrdner() throws {
        let t = try TempOrdner()
        try t.datei("2004.10.10 Amsterdam/DSC_0001.NEF"); try t.datei("2004.10.10 Amsterdam/DSC_0009.NEF")
        try t.datei("2005.01.02 Den Haag/DSC_0001.NEF")
        let r = muster([.init(.ordner), text("_"), zaehler(3, jeOrdner: true)])
        let v = try vorschau(t, .init(unterordner: true, regeln: [r]))
        #expect(neu(v) == ["2004-10-10_Amsterdam_001.NEF", "2004-10-10_Amsterdam_002.NEF", "2005-01-02_Den_Haag_001.NEF"])
    }

    @Test func doppelCDMitSerien() throws {
        let t = try TempOrdner()
        for n in 1...20 { try t.datei(String(format: "%02d.mp3", n)) }
        let r = muster([.init(.serie), text("-"), zaehler(2)],
                       serien: [.init(von: 1, bis: 10, name: "1"), .init(von: 11, bis: 20, name: "2")])
        let n = neu(try vorschau(t, .init(regeln: [r])))
        #expect(n.first == "1-01.mp3" && n[9] == "1-10.mp3" && n[10] == "2-01.mp3" && n.last == "2-10.mp3")
    }

    @Test func bereichUndAbgewaehlteBleibenUndBelegenNamen() throws {
        let t = try TempOrdner()
        for n in 1...4 { try t.datei("\(n).txt", "\(n)") }
        let r = muster([text("x"), .init(.alteNummer)])
        var o = U.Optionen(regeln: [r]); o.nummerVon = 2; o.nummerBis = 3; o.abgewaehlt = [t.pfad("3.txt")]
        let v = try vorschau(t, o)
        #expect(neu(v) == ["x2.txt"])
        #expect(v.zeilen.map(\.status) == [.aus(.bereich), .neu, .aus(.abgewaehlt), .aus(.bereich)])
        // Ein abgewählter Name ist belegt.
        var k = U.Optionen(regeln: [muster([text("3")])]); k.abgewaehlt = [t.pfad("3.txt")]; k.nummerVon = 2; k.nummerBis = 3
        #expect(try vorschau(t, k).konflikte.map(\.status) == [.konflikt(.vorhanden)])
    }

    @Test func alteNummerMitStellenUndAlterName() {
        let e = U.Eintrag(ordner: "/x", name: "IMG_0042.jpg", groesse: 0, geaendertNs: 0, erstelltNs: 0)
        var b = U.Baustein(.alteNummer); b.nummerStellen = 6
        #expect(U.neuerName(e, index: 0, optionen: .init(regeln: [muster([b])])) == "000042.jpg")
        #expect(U.neuerName(e, index: 0, optionen: .init(regeln: [muster([.init(.alterName), text("!")])])) == "IMG_0042!.jpg")
        // Ohne Bausteine ändert sich nichts.
        #expect(U.neuerName(e, index: 0, optionen: .init(regeln: [muster([])])) == "IMG_0042.jpg")
    }

    @Test func begleitdateienGehenMitUndZurueck() throws {
        let t = try TempOrdner()
        let (_, s) = try speicher()
        try t.datei("DSC_1.NEF", "raw1"); try t.datei("DSC_1.xmp", "x1"); try t.datei("DSC_1.JPG", "jpg1")
        try t.datei("DSC_2.NEF", "raw2"); try t.datei("DSC_2.NEF.xmp", "x2")
        try t.datei("allein.xmp", "a")
        let v = try vorschau(t, .init(regeln: [muster([text("Foto_"), zaehler(2)])]))
        #expect(v.konflikte.isEmpty)
        #expect(v.anzahlBegleiter == 2)
        _ = try ausfuehren(v, s)
        // RAW und JPEG bekommen dieselbe Zahl; die Begleitdatei ohne Partner ist eine normale Datei.
        #expect(namenIn(t) == ["Foto_01.xmp", "Foto_02.JPG", "Foto_02.NEF", "Foto_02.xmp", "Foto_03.NEF", "Foto_03.NEF.xmp"])
        // Lightroom schreibt die Begleitdatei weiter: Rückgängig nimmt sie trotzdem mit.
        try t.datei("Foto_02.xmp", "geändert und länger")
        _ = U.rueckgaengig(try #require(s.alle().first), speicher: s)
        #expect(namenIn(t) == ["DSC_1.JPG", "DSC_1.NEF", "DSC_1.xmp", "DSC_2.NEF", "DSC_2.NEF.xmp", "allein.xmp"])
    }

    @Test func begleitdateiTrotzEndungsfilterUndKeineVerwaisten() throws {
        let t = try TempOrdner()
        try t.datei("a.nef"); try t.datei("a.xmp"); try t.datei("b.jpg"); try t.datei("b.xmp")
        let v = try vorschau(t, .init(nurEndungen: "nef", regeln: [muster([text("n")])]))
        #expect(v.zeilen.map(\.eintrag.name) == ["a.nef"])
        #expect(v.zeilen.first?.begleiter.map(\.neu) == ["n.xmp"])
    }

    @Test func belegteBegleitdateiSperrtDieHauptdatei() throws {
        let t = try TempOrdner()
        try t.datei("a.nef"); try t.datei("a.xmp"); try t.ordner("n.xmp")
        let v = try vorschau(t, .init(nurEndungen: "nef", regeln: [muster([text("n")])]))
        #expect(v.konflikte.map(\.status) == [.konflikt(.vorhanden)])
    }

    @Test func buendelGehtNurGanz() throws {
        let t = try TempOrdner()
        let (_, s) = try speicher()
        try t.datei("a.nef", "raw"); try t.datei("a.xmp", "x")
        let v = try vorschau(t, .init(regeln: [muster([text("n")])]))
        try t.datei("n.xmp", "fremd")            // taucht nach der Vorschau auf
        let b = try ausfuehren(v, s)
        #expect(b.umbenannt == 0 && b.uebersprungen.count == 2)
        #expect(namenIn(t) == ["a.nef", "a.xmp", "n.xmp"])
    }

    @Test func vorlagenSpeichernUndLaden() throws {
        let t = try TempOrdner()
        let s = U.VorlagenSpeicher(datei: t.url.appendingPathComponent("v.json"))
        let v = U.Vorlage(name: "CD", regeln: [muster([text("a"), zaehler(2)], serien: [.init(von: 1, bis: 2, name: "s")])],
                          mitEndung: true, unterordner: true, nurEndungen: "mp3")
        try s.speichern([v])
        #expect(s.alle() == [v])
        // Unlesbare Datei wird beiseitegelegt, nicht überschrieben.
        try t.datei("v.json", "kaputt")
        try s.speichern([v])
        try t.datei("v.json", "wieder kaputt")
        try s.speichern([v])
        let sicherungen = namenIn(t).filter { $0.hasSuffix(".alt") }
        #expect(sicherungen.count == 2 && s.alle() == [v])
    }

    @MainActor @Test func steuerungVorlageUndAuswahl() async throws {
        let t = try TempOrdner()
        try t.datei("f/1.txt"); try t.datei("f/2.txt")
        let s = UmbenennenSteuerung(speicher: .init(ordner: t.url.appendingPathComponent("p")), sperreOrdner: t.url,
                                    vorlagen: .init(datei: t.url.appendingPathComponent("v.json")))
        s.waehleOrdner(t.url.appendingPathComponent("f"))
        while s.vorschau == nil { try await Task.sleep(for: .milliseconds(20)) }
        s.regeln = [muster([text("x"), .init(.alteNummer)])]
        s.bis = "1"
        #expect(s.vorschau?.aenderungen.map(\.neuerName) == ["x1.txt"])
        s.bis = ""
        s.umschalten(t.pfad("f/1.txt"))
        #expect(s.vorschau?.aenderungen.map(\.neuerName) == ["x2.txt"])
        s.keineWaehlen()
        #expect(s.vorschau?.aenderungen.isEmpty == true)
        s.vorlageSpeichern("  Muster ")
        #expect(s.vorlagen.map(\.name) == ["Muster"])
        s.regeln = []
        s.vorlageLaden(s.vorlagen[0])
        #expect(s.regeln.first?.art == .neuerName)
        s.vorlageLoeschen("Muster")
        #expect(s.vorlagen.isEmpty)
    }

    @Test func rueckgaengigOhneBegleitdateiHoltDieHauptdatei() throws {
        let t = try TempOrdner()
        let (_, s) = try speicher()
        try t.datei("a.nef", "raw"); try t.datei("a.xmp", "x")
        _ = try ausfuehren(try vorschau(t, .init(regeln: [muster([text("n")])])), s)
        try FileManager.default.removeItem(atPath: t.pfad("n.xmp"))
        let r = U.rueckgaengig(try #require(s.alle().first), speicher: s)
        #expect(r.zurueck == 1 && r.uebersprungen.map(\.grund) == [.fehlt])
        #expect(namenIn(t) == ["a.nef"])
        #expect(s.alle().first?.rueckgaengigAm != nil)
    }

    @Test func buendelMeldetNurBeimAusloeserDenGrund() throws {
        let t = try TempOrdner()
        let (_, s) = try speicher()
        try t.datei("a.nef", "raw"); try t.datei("a.xmp", "x")
        let v = try vorschau(t, .init(regeln: [muster([text("n")])]))
        try t.datei("a.xmp", "länger geworden")
        let b = try ausfuehren(v, s)
        #expect(Set(b.uebersprungen.map(\.grund)) == [.geaendert, .bund])
        #expect(b.uebersprungen.first { $0.grund == .geaendert }?.pfad == t.pfad("a.xmp"))
    }

    @Test func scheitertEinTeilUnterwegsGehtDasBuendelZurueck() throws {
        let t = try TempOrdner()
        try t.datei("a.nef", "raw"); try t.datei("a.xmp", "x"); try t.datei("m.xmp", "fremd")
        let a = try #require(DateiStat.lese(t.pfad("a.nef"))), x = try #require(DateiStat.lese(t.pfad("a.xmp")))
        let r = U.umbenennenBuendel([
            .init(von: t.pfad("a.nef"), nach: t.pfad("n.nef"), groesse: a.groesse, geaendertNs: a.geaendertNs, bund: "a"),
            .init(von: t.pfad("a.xmp"), nach: t.pfad("m.xmp"), groesse: x.groesse, geaendertNs: x.geaendertNs, bund: "a", begleiter: true),
        ])
        #expect(r.fertig.isEmpty)
        #expect(Set(r.uebersprungen.map(\.grund)) == [.nameVorhanden, .bund])
        #expect(namenIn(t) == ["a.nef", "a.xmp", "m.xmp"])
    }

    @Test func konfliktzeileBelegtIhrenAltenNamen() {
        // „a“ bekäme einen zu langen Namen und bleibt; „b“ soll dann nicht „a“ heißen dürfen.
        let e = { (n: String) in U.Eintrag(ordner: "/x", name: n, groesse: 0, geaendertNs: 0, erstelltNs: 0) }
        var lang = U.Regel(); lang.art = .ersetzen; lang.suche = "a"; lang.durch = String(repeating: "z", count: 300)
        var um = U.Regel(); um.art = .ersetzen; um.suche = "b"; um.durch = "a"
        let v = U.vorschau(wurzel: "/x", .init(eintraege: [e("a"), e("b")]), optionen: .init(regeln: [lang, um]))
        #expect(v.zeilen.map(\.status) == [.konflikt(.zuLang), .konflikt(.vorhanden)])
    }

    @MainActor @Test func unlesbarerBereichSperrtDasUmbenennen() async throws {
        let t = try TempOrdner()
        try t.datei("f/1.txt")
        let s = UmbenennenSteuerung(speicher: .init(ordner: t.url.appendingPathComponent("p")), sperreOrdner: t.url,
                                    vorlagen: .init(datei: t.url.appendingPathComponent("v.json")))
        s.waehleOrdner(t.url.appendingPathComponent("f"))
        while s.vorschau == nil { try await Task.sleep(for: .milliseconds(20)) }
        s.regeln = [muster([text("x")])]
        s.bis = "1.000"
        #expect(s.bereichUngueltig)
        s.nachfragen()
        #expect(!s.fragtNach)
        s.bis = "1000"
        s.nachfragen()
        #expect(!s.bereichUngueltig && s.fragtNach)
    }

    @Test func zweimalRueckgaengigTrenntBildUndBegleitdateiNicht() throws {
        for loeschen in [false, true] {
            let t = try TempOrdner()
            let (_, s) = try speicher()
            try t.datei("a.nef", "raw"); try t.datei("a.xmp", "x")
            _ = try ausfuehren(try vorschau(t, .init(regeln: [muster([text("n")])])), s)
            if loeschen { try FileManager.default.removeItem(atPath: t.pfad("n.nef")) }
            else { try t.datei("n.nef", "inzwischen bearbeitet") }
            _ = U.rueckgaengig(try #require(s.alle().first), speicher: s)
            if let p = s.alle().first, p.rueckgaengigAm == nil { _ = U.rueckgaengig(p, speicher: s) }
            #expect(namenIn(t) == (loeschen ? ["n.xmp"] : ["n.nef", "n.xmp"]))
        }
    }

    private func nummerRegel(_ start: Int, _ stellen: Int) -> U.Regel {
        var r = U.Regel(); r.art = .nummerAendern; r.start = start; r.stellen = stellen; return r
    }

    @Test func nummerAendernSchliesstLueckenUndLaesstDenRest() throws {
        let t = try TempOrdner()
        for n in [1000, 1001, 1005, 2500] { try t.datei("xxxxx\(n)-vi.tif") }
        try t.datei("ohne.tif")
        var o = U.Optionen(regeln: [nummerRegel(100, 3)]); o.nummerVon = nil
        let v = try vorschau(t, o)
        #expect(neu(v) == ["xxxxx100-vi.tif", "xxxxx101-vi.tif", "xxxxx102-vi.tif", "xxxxx103-vi.tif"])
        #expect(v.zeilen.first { $0.eintrag.name == "ohne.tif" }?.status == .aus(.ohneNummer))
        o.nummerVon = 1000; o.nummerBis = 2000
        #expect(neu(try vorschau(t, o)).count == 3)
    }

    @Test func nummerAendernBreiteWieBisherJeOrdnerUndEndung() throws {
        let t = try TempOrdner()
        try t.datei("a/Bild0007.mp3"); try t.datei("a/Bild0009.mp3"); try t.datei("b/Bild0050.mp3")
        let v = try vorschau(t, .init(unterordner: true, mitEndung: true, regeln: [nummerRegel(1, 0)]))
        #expect(neu(v) == ["Bild0001.mp3", "Bild0002.mp3", "Bild0001.mp3"])
    }

    @Test func nummerAendernUeberlappendUndZurueck() throws {
        // 2→1, 3→2: Die Ziele sind erst belegt; nichts darf überschrieben werden.
        let t = try TempOrdner()
        let (_, s) = try speicher()
        try t.datei("x2", "zwei"); try t.datei("x3", "drei")
        _ = try ausfuehren(try vorschau(t, .init(regeln: [nummerRegel(1, 0)])), s)
        #expect(namenIn(t) == ["x1", "x2"])
        #expect(try String(contentsOfFile: t.pfad("x1"), encoding: .utf8) == "zwei")
        _ = U.rueckgaengig(try #require(s.alle().first), speicher: s)
        #expect(namenIn(t) == ["x2", "x3"])
        #expect(try String(contentsOfFile: t.pfad("x3"), encoding: .utf8) == "drei")
    }
}
