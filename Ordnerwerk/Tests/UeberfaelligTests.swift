import Testing
import Foundation
@testable import Ordnerwerk

@Suite struct UeberfaelligTests {
    private let jetzt = Date(timeIntervalSince1970: 1_800_000_000)
    private func vor(_ stunden: Double) -> Date { jetzt.addingTimeInterval(-stunden * 3600) }
    private func plan(_ art: Zeitplan.Art = .taeglich, seit: Double? = 1000) -> Zeitplan {
        var p = Zeitplan(); p.aktiv = true; p.art = art; p.aktivSeit = seit.map { vor($0) }; return p
    }
    private func lauf(_ id: UUID, _ ende: Date, _ e: LaufEintrag.Ergebnis = .ok, art: LaufEintrag.Art = .kopie) -> LaufEintrag {
        LaufEintrag(auftragID: id, auftragName: "A", art: art, ausloeser: .zeitplan, start: ende, ende: ende, exitCode: nil, ergebnis: e)
    }

    @Test func schwellenJeArt() {
        #expect(Ueberfaellig.schwelle(.stuendlich) == 24 * 3600)
        #expect(Ueberfaellig.schwelle(.taeglich) == 2 * 86400)
        #expect(Ueberfaellig.schwelle(.woechentlich) == 14 * 86400)
    }

    @Test func taeglichNachZweiTagenUeberfaellig() {
        #expect(!Ueberfaellig.istUeberfaellig(plan: plan(), letzterErfolg: vor(47), jetzt: jetzt))
        #expect(Ueberfaellig.istUeberfaellig(plan: plan(), letzterErfolg: vor(49), jetzt: jetzt))
    }

    @Test func stuendlichErstNach24Stunden() {
        #expect(!Ueberfaellig.istUeberfaellig(plan: plan(.stuendlich), letzterErfolg: vor(5), jetzt: jetzt))
        #expect(Ueberfaellig.istUeberfaellig(plan: plan(.stuendlich), letzterErfolg: vor(25), jetzt: jetzt))
    }

    @Test func frischEingeschalteterPlanIstNichtSofortUeberfaellig() {
        // Letzter Erfolg vor 10 Tagen, aber der Plan ist erst seit 3 Stunden an.
        #expect(!Ueberfaellig.istUeberfaellig(plan: plan(seit: 3), letzterErfolg: vor(240), jetzt: jetzt))
        // Ohne jeden Lauf zählt das Einschalten.
        #expect(!Ueberfaellig.istUeberfaellig(plan: plan(seit: 30), letzterErfolg: nil, jetzt: jetzt))
        #expect(Ueberfaellig.istUeberfaellig(plan: plan(seit: 60), letzterErfolg: nil, jetzt: jetzt))
    }

    @Test func unbekannterBeginnGibtKeineWarnung() {
        #expect(!Ueberfaellig.istUeberfaellig(plan: plan(seit: nil), letzterErfolg: nil, jetzt: jetzt))
    }

    @Test func ausgeschaltetOderAbbestelltOderUngueltigNie() {
        var p = plan(); p.aktiv = false
        #expect(!Ueberfaellig.istUeberfaellig(plan: p, letzterErfolg: vor(500), jetzt: jetzt))
        p = plan(); p.warnenUeberfaellig = false
        #expect(!Ueberfaellig.istUeberfaellig(plan: p, letzterErfolg: vor(500), jetzt: jetzt))
        p = plan(.woechentlich); p.wochentage = []
        #expect(!Ueberfaellig.istUeberfaellig(plan: p, letzterErfolg: vor(500), jetzt: jetzt))
    }

    @Test func nurErfolgUndKeinWiederherstellenZaehlt() {
        let id = UUID()
        let e = [lauf(id, vor(100), .ok), lauf(id, vor(5), .fehler), lauf(id, vor(4), .zielFehlt), lauf(id, vor(3), .ok, art: .wiederherstellen), lauf(UUID(), vor(1), .ok)]
        #expect(Ueberfaellig.letzterErfolg(auftragID: id, eintraege: e) == vor(100))
        #expect(Ueberfaellig.letzterErfolg(auftragID: UUID(), eintraege: []) == nil)
    }

    @Test func listeNennetNurUeberfaellige() {
        var a = Auftrag(name: "Alt", quelle: "/q", ziel: "/z"); a.zeitplan = plan()
        var b = Auftrag(name: "Neu", quelle: "/q", ziel: "/z"); b.zeitplan = plan()
        let c = Auftrag(name: "OhnePlan", quelle: "/q", ziel: "/z")
        let l = Ueberfaellig.ueberfaellige(auftraege: [a, b, c], eintraege: [lauf(a.id, vor(100)), lauf(b.id, vor(2))], jetzt: jetzt)
        #expect(l.map(\.name) == ["Alt"] && l.first?.letzterErfolg == vor(100))
    }

    @Test func hoechstensEineMeldungProTag() {
        var k = Calendar(identifier: .gregorian); k.timeZone = TimeZone(identifier: "UTC")!
        let morgens = Date(timeIntervalSince1970: 1_800_000_000 - 8 * 3600), abends = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(Ueberfaellig.darfMelden(zuletzt: nil, jetzt: abends, kalender: k))
        #expect(!Ueberfaellig.darfMelden(zuletzt: abends.addingTimeInterval(-60), jetzt: abends, kalender: k))
        _ = morgens
        #expect(Ueberfaellig.darfMelden(zuletzt: abends.addingTimeInterval(-86400), jetzt: abends, kalender: k))
    }

    @Test func altePlaeneOhneNeuesFeldWarnenStandardmaessig() throws {
        let p = try JSONDecoder().decode(Zeitplan.self, from: #"{"aktiv":true}"#.data(using: .utf8)!)
        #expect(p.warnenUeberfaellig)
    }

    @MainActor @Test func statusZaehltUeberfaelligeUndFehler() {
        var a = Auftrag(name: "A", quelle: "/q", ziel: "/z"); a.zeitplan = plan()
        var b = Auftrag(name: "B", quelle: "/q", ziel: "/z"); b.zeitplan = plan()
        let s = UeberfaelligStatus()
        s.aktualisieren(auftraege: [a, b], eintraege: [lauf(a.id, vor(100)), lauf(b.id, vor(10)), lauf(b.id, vor(2), .fehler)], jetzt: jetzt)
        #expect(s.anzahl == 1 && s.letzteFehler == [b.id] && s.warnt)
        s.aktualisieren(auftraege: [a, b], eintraege: [lauf(a.id, vor(1)), lauf(b.id, vor(2))], jetzt: jetzt)
        #expect(!s.warnt)
    }
}

@Suite struct MenueLeisteTests {
    private let jetzt = Date(timeIntervalSince1970: 1_800_000_000)
    private func lauf(_ id: UUID, _ vorStunden: Double, _ e: LaufEintrag.Ergebnis) -> LaufEintrag {
        let t = jetzt.addingTimeInterval(-vorStunden * 3600)
        return LaufEintrag(auftragID: id, auftragName: "A", art: .kopie, ausloeser: .zeitplan, start: t, ende: t, exitCode: nil, ergebnis: e)
    }

    @Test func nurAuftraegeMitZeitplanUndRichtigerStand() {
        var a = Auftrag(name: "Gut", quelle: "/q", ziel: "/z"); a.zeitplan.aktiv = true; a.zeitplan.aktivSeit = jetzt.addingTimeInterval(-1000 * 3600)
        var b = Auftrag(name: "Kaputt", quelle: "/q", ziel: "/z"); b.zeitplan.aktiv = true; b.zeitplan.aktivSeit = jetzt.addingTimeInterval(-1000 * 3600)
        var c = Auftrag(name: "Alt", quelle: "/q", ziel: "/z"); c.zeitplan.aktiv = true; c.zeitplan.aktivSeit = jetzt.addingTimeInterval(-1000 * 3600)
        var d = Auftrag(name: "Neu", quelle: "/q", ziel: "/z"); d.zeitplan.aktiv = true; d.zeitplan.aktivSeit = jetzt.addingTimeInterval(-1 * 3600)
        let aus = Auftrag(name: "Aus", quelle: "/q", ziel: "/z")
        let z = MenueLeiste.zeilen(auftraege: [a, b, c, d, aus], eintraege: [lauf(a.id, 3, .ok), lauf(b.id, 3, .fehler), lauf(b.id, 30, .ok), lauf(c.id, 100, .ok)], jetzt: jetzt)
        #expect(z.map(\.name) == ["Gut", "Kaputt", "Alt", "Neu"])
        #expect(z.map(\.stand) == [.ok, .fehler, .ueberfaellig, .offen])
    }

    @MainActor @Test func standardIstAus() {
        let name = TestVorgaben.name("ow-mb")
        let v = UserDefaults(suiteName: name)!
        defer { v.removePersistentDomain(forName: name) }
        let e = MenueLeisteEinstellung(vorgaben: v)
        #expect(e.an == false)
        e.an = true
        #expect(v.bool(forKey: MenueLeiste.schluessel) == true)
    }
}
