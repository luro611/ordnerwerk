import Testing
import Foundation
@testable import Ordnerwerk

/// Block 3: Voreinstellungen für Bild-Metadaten (Modell, Speicher, Export, Import).
@Suite struct MetadatenVoreinstellungenTests {
    private func ordner() throws -> URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("ow-mvs-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    private func beispiel() -> MetadatenVoreinstellungen {
        var d = MetadatenVoreinstellungen()
        d.kameras = [MetadatenKamera(id: "k1", name: "Nikon F2", hersteller: "NIKON", modell: "F2")]
        d.objektive = [MetadatenObjektiv(id: "o1", name: "Nikkor 50", brennweiteVon: 50, brennweiteBis: 50, blendeKleinste: 1.4, blendeGroesste: 16)]
        d.filme = [MetadatenFilm(id: "f1", name: "HP5", iso: 400)]
        d.entwicklungen = [MetadatenEntwicklung(id: "e1", name: "Rodinal 1+50")]
        var felder = MetadatenSatzFelder()
        felder.urheber = "Erika Muster"
        felder.copyright = "© Erika Muster"
        felder.stichworte = ["Müller", "Köln"]
        felder.ort = MetadatenOrtAngabe(stadt: "Köln")
        d.saetze = [MetadatenSatz(id: "s1", name: "Satz", kamera: "k1", objektiv: "o1", film: "f1", entwicklung: "e1", felder: felder)]
        return d
    }

    // MARK: Speicher

    @Test func speichernUndLadenGleichen() throws {
        let o = try ordner(); defer { try? FileManager.default.removeItem(at: o) }
        let d = beispiel()
        #expect(MetadatenVoreinstellungenSpeicher.speichern(d, ordner: o))
        let e = MetadatenVoreinstellungenSpeicher.laden(ordner: o)
        #expect(e.daten == d)
        #expect(e.defekt.isEmpty && e.zuNeu.isEmpty && e.darfSpeichern)
    }

    @Test func fehlendeOrdnerGebenLeereDaten() throws {
        let o = FileManager.default.temporaryDirectory.appendingPathComponent("ow-mvs-fehlt-\(UUID().uuidString)")
        let e = MetadatenVoreinstellungenSpeicher.laden(ordner: o)
        #expect(e.daten.istLeer && e.defekt.isEmpty)
    }

    @Test func alterStandOhneNeueFelderIstLesbar() throws {
        let o = try ordner(); defer { try? FileManager.default.removeItem(at: o) }
        try Data(#"{"version":1,"eintraege":[{"id":"k1","name":"Alt"}]}"#.utf8).write(to: o.appendingPathComponent("kameras.json"))
        let e = MetadatenVoreinstellungenSpeicher.laden(ordner: o)
        #expect(e.daten.kameras.first?.name == "Alt")
        #expect(e.daten.kameras.first?.hersteller == "")
    }

    @Test func kaputteDateiWirdZurSeiteGelegtNichtUeberschrieben() throws {
        let o = try ordner(); defer { try? FileManager.default.removeItem(at: o) }
        try Data("kein json".utf8).write(to: o.appendingPathComponent("filme.json"))
        let e = MetadatenVoreinstellungenSpeicher.laden(ordner: o)
        #expect(e.defekt == ["filme.json"])
        let inhalt = try FileManager.default.contentsOfDirectory(atPath: o.path)
        #expect(inhalt.contains { $0.hasPrefix("filme.json.") && $0.hasSuffix(".defekt") })
        #expect(!inhalt.contains("filme.json"))
    }

    @Test func neuereVersionBleibtUnangetastetUndSperrtSpeichern() throws {
        let o = try ordner(); defer { try? FileManager.default.removeItem(at: o) }
        let text = #"{"version":99,"eintraege":[{"id":"k1","name":"Zukunft"}]}"#
        try Data(text.utf8).write(to: o.appendingPathComponent("kameras.json"))
        let e = MetadatenVoreinstellungenSpeicher.laden(ordner: o)
        #expect(e.zuNeu == ["kameras.json"] && !e.darfSpeichern && e.daten.kameras.isEmpty)
        #expect(try String(contentsOf: o.appendingPathComponent("kameras.json"), encoding: .utf8) == text)
    }

    @Test func neuereDateiMitUnlesbarerFormBleibtUnangetastet() throws {
        let o = try ordner(); defer { try? FileManager.default.removeItem(at: o) }
        let text = #"{"version":2,"eintraege":"jetzt ganz anders"}"#
        try Data(text.utf8).write(to: o.appendingPathComponent("kameras.json"))
        let e = MetadatenVoreinstellungenSpeicher.laden(ordner: o)
        #expect(e.zuNeu == ["kameras.json"] && e.defekt.isEmpty && !e.darfSpeichern)
        #expect(try String(contentsOf: o.appendingPathComponent("kameras.json"), encoding: .utf8) == text)
    }

    @Test func unbekannterStichwortModusIstNichtAngegeben() throws {
        let json = #"{"id":"s","name":"x","felder":{"stichwortModus":"irgendwas","filmAlsStichwort":false}}"#
        let s = try JSONDecoder().decode(MetadatenSatz.self, from: Data(json.utf8))
        #expect(s.felder.stichwortModus == nil)
        #expect(s.felder.filmAlsStichwort == false)
    }

    // MARK: Verweise

    @Test func geloeschterVerweisBleibtSichtbarUndTraegtNichts() {
        var d = beispiel()
        d.kameras.removeAll()
        let a = d.aufloesen(d.saetze[0])
        #expect(a.kamera == nil)
        #expect(a.fehlend == [.kamera])
        #expect(a.objektiv?.id == "o1" && a.film?.id == "f1" && a.entwicklung?.id == "e1")
    }

    @Test func zoomWirdErkannt() {
        #expect(MetadatenObjektiv(brennweiteVon: 28, brennweiteBis: 70).istZoom)
        #expect(!MetadatenObjektiv(brennweiteVon: 50, brennweiteBis: 50).istZoom)
        #expect(!MetadatenObjektiv().istZoom)
    }

    // MARK: Export

    @Test func exportOhnePersoenlichesEntferntUrheberUndCopyright() throws {
        let data = try MetadatenAustausch.exportieren(beispiel(), persoenlicheAngaben: false)
        let text = String(decoding: data, as: UTF8.self)
        #expect(!text.contains("Erika"))
        let zurueck = try MetadatenAustausch.lesen(data)
        #expect(zurueck.saetze[0].felder.urheber == nil && zurueck.saetze[0].felder.copyright == nil)
        #expect(zurueck.saetze[0].felder.stichworte == ["Müller", "Köln"])
        #expect(zurueck.kameras == beispiel().kameras)
    }

    @Test func exportMitPersoenlichemBehaeltEs() throws {
        let data = try MetadatenAustausch.exportieren(beispiel(), persoenlicheAngaben: true)
        let zurueck = try MetadatenAustausch.lesen(data)
        #expect(zurueck.saetze[0].felder.urheber == "Erika Muster")
    }

    @Test func fremdeUndKaputteDateienWerdenAbgelehnt() {
        #expect(throws: MetadatenAustausch.Fehler.keinJSON) { try MetadatenAustausch.lesen(Data("abc".utf8)) }
        #expect(throws: MetadatenAustausch.Fehler.fremdeDatei) { try MetadatenAustausch.lesen(Data(#"{"a":1}"#.utf8)) }
        #expect(throws: MetadatenAustausch.Fehler.fremdeDatei) { try MetadatenAustausch.lesen(Data(#"{"art":"anderes","version":1}"#.utf8)) }
        #expect(throws: MetadatenAustausch.Fehler.zuNeu(5)) {
            try MetadatenAustausch.lesen(Data(#"{"art":"ordnerwerk-metadaten-voreinstellungen","version":5}"#.utf8))
        }
        #expect(throws: MetadatenAustausch.Fehler.zuGross) {
            try MetadatenAustausch.lesen(Data(count: MetadatenAustausch.maxDateiBytes + 1))
        }
    }

    @Test func zuVieleEintraegeWerdenAbgelehnt() throws {
        var d = MetadatenVoreinstellungen()
        d.kameras = (0..<(MetadatenAustausch.maxEintraege + 1)).map { MetadatenKamera(id: "k\($0)", name: "K\($0)") }
        let data = try MetadatenAustausch.exportieren(d, persoenlicheAngaben: false)
        #expect(throws: MetadatenAustausch.Fehler.zuViele) { try MetadatenAustausch.lesen(data) }
    }

    @Test func importBereinigtTexteUndKennungen() throws {
        let json = """
        {"art":"ordnerwerk-metadaten-voreinstellungen","version":1,
         "kameras":[{"id":"a","name":"Gut\\u0001Ding"},{"id":"a","name":"Doppelt"},{"id":"","name":"Ohne"},{"id":"x","name":"   "}],
         "filme":[{"id":"f","name":"\(String(repeating: "x", count: 10_000))"}]}
        """
        let d = try MetadatenAustausch.lesen(Data(json.utf8))
        #expect(d.kameras.count == 3)
        #expect(d.kameras[0].name == "GutDing")
        #expect(Set(d.kameras.map(\.id)).count == 3 && !d.kameras.contains { $0.id.isEmpty })
        #expect(d.filme[0].name.count == MetadatenAustausch.maxText)
    }

    // MARK: Zusammenführen

    @Test func gleichesWirdNichtDoppeltNeuesKommtDazu() {
        var i = beispiel()
        i.kameras.append(MetadatenKamera(id: "k2", name: "Leica M3"))
        let v = MetadatenAustausch.vorschau(importiert: i, in: beispiel())
        #expect(v.neu == 1 && v.abweichend == 0 && v.gleich == 5)
        let z = MetadatenAustausch.zusammenfuehren(importiert: i, in: beispiel())
        #expect(z.kameras.count == 2 && z.saetze.count == 1 && z.objektive.count == 1)
    }

    @Test func gleicherNameAndereKennungGiltAlsGleichWennInhaltGleich() {
        var i = beispiel()
        i.kameras[0].id = "fremd"
        i.saetze[0].kamera = "fremd"
        let v = MetadatenAustausch.vorschau(importiert: i, in: beispiel())
        #expect(v.abweichend == 0)
        let z = MetadatenAustausch.zusammenfuehren(importiert: i, in: beispiel())
        #expect(z == beispiel())
    }

    @Test func abweichendesWirdStandardmaessigBehaltenNieUeberschrieben() {
        var i = beispiel()
        i.kameras[0].hersteller = "ANDERS"
        let v = MetadatenAustausch.vorschau(importiert: i, in: beispiel())
        #expect(v.abweichend == 1)
        let z = MetadatenAustausch.zusammenfuehren(importiert: i, in: beispiel())
        #expect(z.kameras.count == 1 && z.kameras[0].hersteller == "NIKON")
    }

    @Test func alsKopieLegtNeuenEintragAnUndStelltVerweiseUm() {
        var i = beispiel()
        i.kameras[0].hersteller = "ANDERS"
        i.saetze[0].id = "s2"
        i.saetze[0].name = "Satz Import"
        i.saetze[0].felder.titel = "Neu"
        let z = MetadatenAustausch.zusammenfuehren(importiert: i, in: beispiel(), entscheidungen: ["kamera:k1": .alsKopie])
        #expect(z.kameras.count == 2)
        let kopie = z.kameras.first { $0.name == "Nikon F2 (Import)" }
        #expect(kopie?.hersteller == "ANDERS" && kopie?.id != "k1")
        let satz = z.saetze.first { $0.name == "Satz Import" }
        #expect(satz?.kamera == kopie?.id)
        #expect(z.kameras.first { $0.id == "k1" }?.hersteller == "NIKON")
    }

    @Test func importIstIdempotent() {
        let einmal = MetadatenAustausch.zusammenfuehren(importiert: beispiel(), in: MetadatenVoreinstellungen())
        let zweimal = MetadatenAustausch.zusammenfuehren(importiert: beispiel(), in: einmal)
        #expect(einmal == zweimal)
    }

    @Test func alsKopieBeiWiederholtemImportLegtKeineZweiteKopieAn() {
        var i = beispiel()
        i.kameras[0].hersteller = "ANDERS"
        let e = ["kamera:k1": MetadatenAustausch.Entscheidung.alsKopie]
        let einmal = MetadatenAustausch.zusammenfuehren(importiert: i, in: beispiel(), entscheidungen: e)
        let zweimal = MetadatenAustausch.zusammenfuehren(importiert: i, in: einmal, entscheidungen: e)
        #expect(einmal.kameras.count == 2 && zweimal == einmal)
    }

    @Test func namenMitUmlautenNFCUndNFDGeltenAlsGleich() {
        var v = MetadatenVoreinstellungen()
        v.filme = [MetadatenFilm(id: "a", name: "Agfa Pan\u{00FC}")]
        var i = MetadatenVoreinstellungen()
        i.filme = [MetadatenFilm(id: "b", name: "agfa pan\u{0075}\u{0308}")]
        let z = MetadatenAustausch.zusammenfuehren(importiert: i, in: v)
        #expect(z.filme.count == 1)
    }

    // MARK: Beispiele (mitgelieferte Datei)

    @Test func mitgelieferteBeispieleSindLesbarUndOhneNamen() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/metadaten-beispiele.json")
        let d = try MetadatenAustausch.lesen(Data(contentsOf: url))
        #expect(d.kameras.count == 1 && d.objektive.count == 2 && d.filme.count == 2 && d.saetze.count == 1)
        #expect(!d.saetze[0].felder.hatPersoenliches)
        let a = d.aufloesen(d.saetze[0])
        #expect(a.fehlend.isEmpty && a.kamera != nil && a.objektiv != nil && a.film != nil && a.entwicklung != nil)
    }
}

@MainActor @Suite struct MetadatenVoreinstellungenSteuerungTests {
    private func ordner() throws -> URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("ow-mvs-st-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    @Test func aenderungenWerdenSofortGespeichert() throws {
        let o = try ordner(); defer { try? FileManager.default.removeItem(at: o) }
        let st = MetadatenVoreinstellungenSteuerung(ordner: o)
        st.aendern { $0.kameras.append(MetadatenKamera(id: "k", name: "Test")) }
        let neu = MetadatenVoreinstellungenSteuerung(ordner: o)
        #expect(neu.daten.kameras.map(\.name) == ["Test"])
    }

    @Test func neuereVersionWirdNichtUeberschrieben() throws {
        let o = try ordner(); defer { try? FileManager.default.removeItem(at: o) }
        let text = #"{"version":99,"eintraege":[]}"#
        try Data(text.utf8).write(to: o.appendingPathComponent("filme.json"))
        let st = MetadatenVoreinstellungenSteuerung(ordner: o)
        #expect(st.meldung == .zuNeu(["filme.json"]))
        st.aendern { $0.kameras.append(MetadatenKamera(id: "k", name: "Test")) }
        #expect(try String(contentsOf: o.appendingPathComponent("filme.json"), encoding: .utf8) == text)
        #expect(!FileManager.default.fileExists(atPath: o.appendingPathComponent("kameras.json").path))
    }

    @Test func beispieleLadenZweimalNichtsNeues() throws {
        let o = try ordner(); defer { try? FileManager.default.removeItem(at: o) }
        let st = MetadatenVoreinstellungenSteuerung(ordner: o)
        var b = MetadatenVoreinstellungen()
        b.kameras = [MetadatenKamera(id: "b", name: "Beispiel")]
        #expect(st.beispieleLaden(b) == 1)
        #expect(st.beispieleLaden(b) == 0)
        #expect(st.daten.kameras.count == 1)
    }

    @Test func speicherFehlerMeldungVerschwindetNachErfolg() throws {
        let o = try ordner(); defer { try? FileManager.default.removeItem(at: o) }
        let st = MetadatenVoreinstellungenSteuerung(ordner: o)
        st.meldung = .speichernFehlt
        st.aendern { $0.kameras.append(MetadatenKamera(id: "k", name: "Test")) }
        #expect(st.meldung == nil)
    }
}
