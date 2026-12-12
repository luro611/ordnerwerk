import Testing
import Foundation
@testable import Ordnerwerk

@Suite struct DuplikateNamenTests {
    private let alt = Date(timeIntervalSince1970: 1_000_000_000)
    private let neu = Date(timeIntervalSince1970: 1_100_000_000)

    @MainActor private func steuerung(_ t: TempOrdner) async throws -> DuplikateSteuerung {
        let s = DuplikateSteuerung(sperreOrdner: t.url)
        s.suchen(in: t.url)
        while s.zustand != .fertig { try await Task.sleep(for: .milliseconds(20)) }
        return s
    }
    private func markierte(_ s: Duplikate.Gruppe) -> Set<String> { Set(s.dateien.map(\.pfad)) }

    @MainActor @Test func standardNurGleicherName() async throws {
        let t = try TempOrdner()
        try t.datei("1/foto.jpg", "gleich", datum: alt)
        try t.datei("2/FOTO.jpg", "gleich", datum: neu)
        try t.datei("3/anders.jpg", "gleich", datum: neu)
        try t.datei("4/einzeln.txt", "zweite", datum: alt)
        try t.datei("5/sonstwie.txt", "zweite", datum: neu)
        let s = try await steuerung(t)
        #expect(s.nurGleicheNamen)
        #expect(s.gruppen.count == 1)
        #expect(s.gruppen[0].dateien.count == 2 && s.gruppen[0].ausgeblendet == 1)
        #expect(s.ausgeblendeteBloecke == 1)
        #expect(s.markierteAnzahl == 1 && s.vorschlagSumme.anzahl == 1)
        // Anders Benanntes ist in keinem Block und lässt sich gar nicht markieren.
        s.umschalten(s.gruppen[0].id, t.pfad("3/anders.jpg"))
        s.nurBehalten(s.gruppen[0].id, t.pfad("3/anders.jpg"))
        s.vorbereiten()
        #expect(s.anfrage?.eintraege.map(\.datei.pfad) == [t.pfad("2/FOTO.jpg")])
        // Schalter aus: alles sichtbar, Vorschlag neu.
        s.anfrageVerwerfen()
        s.nurGleicheNamen = false
        #expect(s.gruppen.count == 2 && s.markierteAnzahl == 3 && s.anfrage == nil)
    }

    @MainActor @Test func eigeneAuswahlUeberstehtDenSchalterAberNieAlle() async throws {
        let t = try TempOrdner()
        try t.datei("1/a.jpg", "gleich", datum: alt)
        try t.datei("2/a.jpg", "gleich", datum: neu)
        try t.datei("3/b.jpg", "gleich", datum: neu)
        let s = try await steuerung(t)
        s.nurGleicheNamen = false
        // Nur die anders benannte Datei bleibt, beide a.jpg sind markiert.
        s.nurBehalten(s.gruppen[0].id, t.pfad("3/b.jpg"))
        s.nurGleicheNamen = true
        // Beide a.jpg wären jetzt der ganze Block: Dann wird nichts markiert.
        #expect(s.markierteAnzahl == 0)
    }

    @MainActor @Test func layoutProjektWirdNichtVonAlleinMarkiert() async throws {
        let t = try TempOrdner()
        try t.datei("Archiv/bild.tif", "gleich", datum: neu)
        try t.datei("Archiv2/bild.tif", "gleich", datum: neu)
        try t.datei("KatalogA/katalog.indd", "a")
        try t.datei("KatalogA/Links/bild.tif", "gleich", datum: alt)
        try t.datei("KatalogB/katalog.INDD", "bb")
        try t.datei("KatalogB/Links/unter/bild.tif", "gleich", datum: alt)
        try t.datei("Ohne/Links/bild.tif", "gleich", datum: neu)      // „Links“ ohne Layoutdatei daneben
        let s = try await steuerung(t)
        let g = try #require(s.gruppen.first { $0.groesse == 6 })
        #expect(g.dateien.count == 5)
        #expect(s.layoutPfade == [t.pfad("KatalogA/Links/bild.tif"), t.pfad("KatalogB/Links/unter/bild.tif")])
        #expect(s.markiert[g.id]?.count == 2)        // von den drei freien bleibt eine
        #expect(s.markiert[g.id]?.isDisjoint(with: s.layoutPfade) == true)
        s.nurBehalten(g.id, t.pfad("Archiv/bild.tif"))
        #expect(s.markiert[g.id] == [t.pfad("Archiv2/bild.tif"), t.pfad("Ohne/Links/bild.tif")])
        // Von Hand geht es weiterhin.
        s.umschalten(g.id, t.pfad("KatalogA/Links/bild.tif"))
        #expect(s.istMarkiert(g.id, t.pfad("KatalogA/Links/bild.tif")))
    }

    @Test func vorschlagNurLayoutMarkiertNichts() {
        let d = { (p: String) in Duplikate.Datei(pfad: p, groesse: 1, geaendertNs: 1, inode: 1, geraet: 1) }
        let g = Duplikate.Gruppe(id: 0, groesse: 1, dateien: [d("/a/x"), d("/b/x")])
        #expect(Duplikate.vorschlag(g, layout: ["/a/x", "/b/x"]).isEmpty)
        #expect(Duplikate.vorschlag(g, layout: ["/a/x"]).isEmpty)
        #expect(Duplikate.vorschlag(g, layout: []) == ["/b/x"])
    }
}
