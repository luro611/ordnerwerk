import Testing
import Foundation
@testable import Ordnerwerk

/// Temporärer Ordner für einen Test; verschwindet danach. Nie echte Nutzerordner.
final class TempOrdner {
    let url: URL
    init() throws {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("ow-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        // realpath: „/var“ und „/private/var“ sind derselbe Ort, der Enumerator liefert die echte Schreibweise.
        url = URL(fileURLWithPath: realpath(u.path, nil).map { String(cString: $0) } ?? u.path)
    }
    deinit { try? FileManager.default.removeItem(at: url) }

    @discardableResult
    func datei(_ pfad: String, _ inhalt: String = "", datum: Date? = nil) throws -> URL {
        try datei(pfad, daten: Data(inhalt.utf8), datum: datum)
    }
    @discardableResult
    func datei(_ pfad: String, daten: Data, datum: Date? = nil) throws -> URL {
        let u = url.appendingPathComponent(pfad)
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try daten.write(to: u)
        if let datum { try FileManager.default.setAttributes([.modificationDate: datum], ofItemAtPath: u.path) }
        return u
    }
    func ordner(_ pfad: String) throws {
        try FileManager.default.createDirectory(at: url.appendingPathComponent(pfad), withIntermediateDirectories: true)
    }
    func pfad(_ p: String) -> String { url.appendingPathComponent(p).path }
    func existiert(_ p: String) -> Bool { FileManager.default.fileExists(atPath: pfad(p)) }
}

@Suite struct DuplikateTests {
    private func suche(_ t: TempOrdner, teil: Int64 = Duplikate.teilHashBytes) throws -> Duplikate.Ergebnis {
        try Duplikate.suche(in: t.url, optionen: .init(teilHashBytes: teil), abbruch: { false })
    }
    private func namen(_ g: Duplikate.Gruppe, _ t: TempOrdner) -> [String] {
        g.dateien.map { String($0.pfad.dropFirst(t.url.path.count + 1)) }
    }

    @Test func gleicheDateienBildenEineGruppe() throws {
        let t = try TempOrdner()
        try t.datei("a/eins.txt", "gleich"); try t.datei("b/zwei.txt", "gleich"); try t.datei("c/drei.txt", "gleich")
        try t.datei("c/anders.txt", "anders!")
        let e = try suche(t)
        #expect(e.gruppen.count == 1)
        #expect(namen(e.gruppen[0], t) == ["a/eins.txt", "b/zwei.txt", "c/drei.txt"])
        #expect(e.ersparnis == 12)
        #expect(e.gruppen[0].ersparnis == 12)
    }

    @Test func gleicheGroesseAndererInhaltIstKeinDuplikat() throws {
        let t = try TempOrdner()
        try t.datei("a.txt", "abcdef"); try t.datei("b.txt", "abcdeX")
        #expect(try suche(t).gruppen.isEmpty)
    }

    @Test func hardlinkIstKeinDuplikat() throws {
        let t = try TempOrdner()
        let a = try t.datei("a.txt", "inhalt")
        try FileManager.default.linkItem(at: a, to: t.url.appendingPathComponent("b.txt"))
        #expect(try suche(t).gruppen.isEmpty)
        // Mit einer echten dritten Kopie bleibt eine Gruppe aus genau zwei verschiedenen Dateien.
        try t.datei("c.txt", "inhalt")
        let e = try suche(t)
        #expect(e.gruppen.count == 1)
        #expect(e.gruppen[0].dateien.count == 2)
        #expect(Set(e.gruppen[0].dateien.map(\.inode)).count == 2)
    }

    @Test func symlinkWirdIgnoriert() throws {
        let t = try TempOrdner()
        let a = try t.datei("a.txt", "inhalt")
        try FileManager.default.createSymbolicLink(at: t.url.appendingPathComponent("link.txt"), withDestinationURL: a)
        try t.ordner("dir"); try t.datei("dir/x.txt", "ganz anders")
        try FileManager.default.createSymbolicLink(at: t.url.appendingPathComponent("dirlink"),
                                                   withDestinationURL: t.url.appendingPathComponent("dir"))
        #expect(try suche(t).gruppen.isEmpty)
    }

    @Test func leereDateienWerdenIgnoriert() throws {
        let t = try TempOrdner()
        try t.datei("a", ""); try t.datei("b", ""); try t.datei("c", "")
        #expect(try suche(t).gruppen.isEmpty)
    }

    @Test func paketinhaltUndVersteckteWerdenIgnoriert() throws {
        let t = try TempOrdner()
        try t.datei("Programm.app/Contents/x.txt", "inhalt")
        try t.datei("frei.txt", "inhalt")
        try t.datei(".versteckt.txt", "inhalt")
        #expect(try suche(t).gruppen.isEmpty)
        let mitVersteckten = try Duplikate.suche(in: t.url, optionen: .init(versteckte: true), abbruch: { false })
        #expect(mitVersteckten.gruppen.count == 1)
        #expect(mitVersteckten.gruppen[0].dateien.count == 2)
    }

    @Test func grosseDateienWerdenVollVerglichen() throws {
        let t = try TempOrdner()
        // 24 MB: Anfang und Größe gleich, nur das letzte Byte unterscheidet sich → Teil-Hash reicht nicht.
        var basis = Data(repeating: 7, count: 24 * 1024 * 1024)
        try t.datei("gross1.bin", daten: basis)
        try t.datei("gross2.bin", daten: basis)
        basis[basis.count - 1] = 8
        try t.datei("gross3.bin", daten: basis)
        let e = try suche(t)
        #expect(e.gruppen.count == 1)
        #expect(namen(e.gruppen[0], t) == ["gross1.bin", "gross2.bin"])
        #expect(e.gruppen[0].groesse == 24 * 1024 * 1024)
    }

    @Test func pruefsummeIstStreamendUndBrichtAb() throws {
        let t = try TempOrdner()
        let u = try t.datei("x.bin", daten: Data(repeating: 1, count: 3 * Pruefsumme.stueck))
        var chunks = 0
        let h = try Pruefsumme.sha256(pfad: u.path, gelesen: { _ in chunks += 1 })
        #expect(h != nil)
        #expect(chunks == 3)
        var aufrufe = 0
        #expect(throws: CancellationError.self) {
            _ = try Pruefsumme.sha256(pfad: u.path, abbruch: { aufrufe += 1; return aufrufe > 1 })
        }
        #expect(try Pruefsumme.sha256(pfad: t.pfad("gibtesnicht")) == nil)
    }

    @Test func abbruchBrichtDieSucheAb() throws {
        let t = try TempOrdner()
        try t.datei("a", "x"); try t.datei("b", "x")
        #expect(throws: CancellationError.self) {
            _ = try Duplikate.suche(in: t.url, abbruch: { true })
        }
    }

    @Test func standardBehaltenIstAelteste() throws {
        let t = try TempOrdner()
        try t.datei("neu.txt", "i", datum: Date(timeIntervalSince1970: 2_000_000_000))
        try t.datei("sehr/lang/alt2.txt", "i", datum: Date(timeIntervalSince1970: 1_000_000_000))
        try t.datei("alt1.txt", "i", datum: Date(timeIntervalSince1970: 1_000_000_000))
        let g = try suche(t).gruppen[0]
        #expect(Duplikate.standardBehalten(g).pfad == t.pfad("alt1.txt"))   // gleich alt → kürzerer Pfad
    }

    @Test func viele_DateienBleibenFluessig() throws {
        let t = try TempOrdner()
        for a in 0..<60 {
            for b in 0..<500 {
                let inhalt = b % 100 == 0 ? "gleich" : "Datei \(a) \(b)"
                let u = t.url.appendingPathComponent("d\(a)/f\(b).txt")
                if b == 0 { try t.ordner("d\(a)") }
                FileManager.default.createFile(atPath: u.path, contents: Data(inhalt.utf8))
            }
        }
        let start = ContinuousClock.now
        let e = try suche(t)
        let dauer = start.duration(to: .now)
        #expect(e.dateienGesehen >= 30_000)
        #expect(e.gruppen.count == 1)
        #expect(e.gruppen[0].dateien.count == 60 * 5)
        #expect(dauer < .seconds(30), "Suche dauerte \(dauer)")
    }
}

/// Löschpfad: Plan, Bestätigung, Papierkorb. Das ist das Risiko, deshalb gründlich.
@Suite struct DuplikatPapierkorbTests {
    /// „Papierkorb“ der Tests: verschiebt in einen Temp-Ordner statt in den echten Papierkorb.
    final class FalscherKorb: @unchecked Sendable {
        let ziel: TempOrdner
        var aufrufe: [String] = []
        init() throws { ziel = try TempOrdner() }
        func legeWeg(_ u: URL) throws {
            aufrufe.append(u.path)
            try FileManager.default.moveItem(at: u, to: ziel.url.appendingPathComponent(UUID().uuidString))
        }
    }

    private func aufbau() throws -> (TempOrdner, Duplikate.Ergebnis) {
        let t = try TempOrdner()
        try t.datei("a.txt", "gleich", datum: Date(timeIntervalSince1970: 1_000_000_000))
        try t.datei("b.txt", "gleich", datum: Date(timeIntervalSince1970: 1_100_000_000))
        try t.datei("c.txt", "gleich", datum: Date(timeIntervalSince1970: 1_200_000_000))
        try t.datei("x.txt", "andere", datum: Date(timeIntervalSince1970: 1_000_000_000))
        try t.datei("y.txt", "andere", datum: Date(timeIntervalSince1970: 1_100_000_000))
        return (t, try Duplikate.suche(in: t.url, abbruch: { false }))
    }

    private func standardMarkierung(_ e: Duplikate.Ergebnis) -> [Int: Set<String>] {
        var m: [Int: Set<String>] = [:]
        for g in e.gruppen {
            let b = Duplikate.standardBehalten(g).pfad
            m[g.id] = Set(g.dateien.map(\.pfad).filter { $0 != b })
        }
        return m
    }

    @Test func planLehntAlleMarkiertAb() throws {
        let (_, e) = try aufbau()
        var m = standardMarkierung(e)
        m[0] = Set(e.gruppen[0].dateien.map(\.pfad))
        #expect(throws: DuplikatPlan.Fehler.alleMarkiert(gruppe: 0)) {
            _ = try DuplikatPlan.erstellen(gruppen: e.gruppen, markiert: m)
        }
    }

    @Test func planLehntFremdePfadeAb() throws {
        let (t, e) = try aufbau()
        var m = standardMarkierung(e)
        m[0]?.insert(t.pfad("nicht-in-gruppe.txt"))
        #expect(throws: DuplikatPlan.Fehler.unbekannt(pfad: t.pfad("nicht-in-gruppe.txt"))) {
            _ = try DuplikatPlan.erstellen(gruppen: e.gruppen, markiert: m)
        }
        #expect(throws: DuplikatPlan.Fehler.self) {
            _ = try DuplikatPlan.erstellen(gruppen: e.gruppen, markiert: [99: [t.pfad("a.txt")]])
        }
    }

    @Test func planZaehltAnzahlUndBytes() throws {
        let (_, e) = try aufbau()
        let p = try DuplikatPlan.erstellen(gruppen: e.gruppen, markiert: standardMarkierung(e))
        #expect(p.anzahl == 3)                    // b, c, y
        #expect(p.bytes == 6 + 6 + 6)
        #expect(p.anzahlGruppen == 2)
    }

    @Test func ohneStimmendeBestaetigungGibtEsKeinObjekt() throws {
        let (_, e) = try aufbau()
        let p = try DuplikatPlan.erstellen(gruppen: e.gruppen, markiert: standardMarkierung(e))
        #expect(p.bestaetigen(angezeigteAnzahl: p.anzahl + 1, angezeigteBytes: p.bytes) == nil)
        #expect(p.bestaetigen(angezeigteAnzahl: p.anzahl, angezeigteBytes: p.bytes - 1) == nil)
        #expect(p.bestaetigen(angezeigteAnzahl: p.anzahl, angezeigteBytes: p.bytes) != nil)
        let leer = try DuplikatPlan.erstellen(gruppen: e.gruppen, markiert: [:])
        #expect(leer.bestaetigen(angezeigteAnzahl: 0, angezeigteBytes: 0) == nil)
    }

    @Test func ausfuehrenLegtNurMarkierteWegUndBehaeltMindestensEine() throws {
        let (t, e) = try aufbau()
        let p = try DuplikatPlan.erstellen(gruppen: e.gruppen, markiert: standardMarkierung(e))
        let korb = try FalscherKorb()
        let b = DuplikatPapierkorb.ausfuehren(plan: p, bestaetigung: try #require(p.bestaetigen(angezeigteAnzahl: 3, angezeigteBytes: 18)),
                                              papierkorb: korb.legeWeg)
        #expect(b.verschoben.count == 3)
        #expect(b.bytes == 18)
        #expect(b.uebersprungen.isEmpty)
        #expect(t.existiert("a.txt") && t.existiert("x.txt"))
        #expect(!t.existiert("b.txt") && !t.existiert("c.txt") && !t.existiert("y.txt"))
        #expect(Set(korb.aufrufe) == [t.pfad("b.txt"), t.pfad("c.txt"), t.pfad("y.txt")])
    }

    @Test func geaenderteDateiWirdUebersprungen() throws {
        let (t, e) = try aufbau()
        let p = try DuplikatPlan.erstellen(gruppen: e.gruppen, markiert: standardMarkierung(e))
        try t.datei("b.txt", "gleich, aber verändert")        // andere Größe
        let korb = try FalscherKorb()
        let b = DuplikatPapierkorb.ausfuehren(plan: p, bestaetigung: try #require(p.bestaetigen(angezeigteAnzahl: p.anzahl, angezeigteBytes: p.bytes)),
                                              papierkorb: korb.legeWeg)
        #expect(t.existiert("b.txt"))
        #expect(b.uebersprungen.contains { $0.pfad == t.pfad("b.txt") && $0.grund == .geaendert })
        #expect(b.verschoben.count == 2)
    }

    @Test func gleicheGroesseAberNeueAenderungszeitWirdUebersprungen() throws {
        let (t, e) = try aufbau()
        let p = try DuplikatPlan.erstellen(gruppen: e.gruppen, markiert: standardMarkierung(e))
        try t.datei("c.txt", "gleich", datum: Date(timeIntervalSince1970: 1_500_000_000))
        let korb = try FalscherKorb()
        let b = DuplikatPapierkorb.ausfuehren(plan: p, bestaetigung: try #require(p.bestaetigen(angezeigteAnzahl: p.anzahl, angezeigteBytes: p.bytes)),
                                              papierkorb: korb.legeWeg)
        #expect(t.existiert("c.txt"))
        #expect(b.uebersprungen.map(\.pfad) == [t.pfad("c.txt")])
    }

    @Test func fehltDieBehalteneKopieBleibtDieGruppeUnberuehrt() throws {
        let (t, e) = try aufbau()
        let p = try DuplikatPlan.erstellen(gruppen: e.gruppen, markiert: standardMarkierung(e))
        try FileManager.default.removeItem(atPath: t.pfad("a.txt"))       // die Kopie, die bleiben sollte
        let korb = try FalscherKorb()
        let b = DuplikatPapierkorb.ausfuehren(plan: p, bestaetigung: try #require(p.bestaetigen(angezeigteAnzahl: p.anzahl, angezeigteBytes: p.bytes)),
                                              papierkorb: korb.legeWeg)
        #expect(t.existiert("b.txt") && t.existiert("c.txt"))             // sonst wäre keine Kopie mehr übrig
        #expect(!korb.aufrufe.contains(t.pfad("b.txt")))
        #expect(b.uebersprungen.filter { $0.grund == .keineUnveraenderteKopie }.count == 2)
        #expect(!t.existiert("y.txt"))                                    // andere Gruppe läuft normal
    }

    @Test func veraenderteBehalteneKopieStoppt() throws {
        let (t, e) = try aufbau()
        let p = try DuplikatPlan.erstellen(gruppen: e.gruppen, markiert: standardMarkierung(e))
        try t.datei("a.txt", "ganz etwas anderes")
        let korb = try FalscherKorb()
        _ = DuplikatPapierkorb.ausfuehren(plan: p, bestaetigung: try #require(p.bestaetigen(angezeigteAnzahl: p.anzahl, angezeigteBytes: p.bytes)),
                                          papierkorb: korb.legeWeg)
        #expect(t.existiert("b.txt") && t.existiert("c.txt"))
    }

    @Test func mehrereBehalteneKopienSindErlaubt() throws {
        let (t, e) = try aufbau()
        let g = e.gruppen.first { $0.dateien.count == 3 }!
        let p = try DuplikatPlan.erstellen(gruppen: e.gruppen, markiert: [g.id: [t.pfad("c.txt")]])
        let korb = try FalscherKorb()
        let b = DuplikatPapierkorb.ausfuehren(plan: p, bestaetigung: try #require(p.bestaetigen(angezeigteAnzahl: 1, angezeigteBytes: 6)),
                                              papierkorb: korb.legeWeg)
        #expect(b.verschoben.count == 1)
        #expect(t.existiert("a.txt") && t.existiert("b.txt") && !t.existiert("c.txt"))
    }

    @Test func fehlerBeimVerschiebenWirdGemeldetNichtVerschluckt() throws {
        let (t, e) = try aufbau()
        let p = try DuplikatPlan.erstellen(gruppen: e.gruppen, markiert: standardMarkierung(e))
        struct Kaputt: Error {}
        let b = DuplikatPapierkorb.ausfuehren(plan: p, bestaetigung: try #require(p.bestaetigen(angezeigteAnzahl: p.anzahl, angezeigteBytes: p.bytes)),
                                              papierkorb: { _ in throw Kaputt() })
        #expect(b.verschoben.isEmpty)
        #expect(b.uebersprungen.count == 3)
        #expect(t.existiert("b.txt"))
    }

    @MainActor @Test func steuerungLaesstNieAlleKopienMarkieren() async throws {
        let (t, _) = try aufbau()
        let s = DuplikateSteuerung(sperreOrdner: t.url)
        s.suchen(in: t.url)
        while s.zustand != .fertig { try await Task.sleep(for: .milliseconds(20)) }
        s.nurGleicheNamen = false      // die Testdateien heißen verschieden
        let g = try #require(s.ergebnis?.gruppen.first { $0.dateien.count == 3 })
        #expect(s.markierteAnzahl == 3)
        // a bleibt (älteste). Markiere alle anderen weiter; a lässt sich nicht markieren.
        #expect(!s.darfMarkieren(g.id, t.pfad("a.txt")))
        s.umschalten(g.id, t.pfad("a.txt"))
        #expect(!s.istMarkiert(g.id, t.pfad("a.txt")))
        // b entmarkieren, dann a markieren geht, aber nicht auch noch b und c.
        s.umschalten(g.id, t.pfad("b.txt"))
        s.umschalten(g.id, t.pfad("c.txt"))
        s.umschalten(g.id, t.pfad("a.txt"))
        #expect(s.istMarkiert(g.id, t.pfad("a.txt")))
        s.umschalten(g.id, t.pfad("b.txt"))
        s.umschalten(g.id, t.pfad("c.txt"))
        #expect((s.markiert[g.id]?.count ?? 0) <= 2)
        #expect(!(s.istMarkiert(g.id, t.pfad("a.txt")) && s.istMarkiert(g.id, t.pfad("b.txt")) && s.istMarkiert(g.id, t.pfad("c.txt"))))
        // Ohne vorbereiten() gibt es keine Anfrage und damit keine Löschung.
        s.bestaetigen()
        #expect(t.existiert("a.txt") && t.existiert("b.txt") && t.existiert("c.txt"))
        s.nurBehalten(g.id, t.pfad("b.txt"))
        #expect(s.istMarkiert(g.id, t.pfad("a.txt")) && !s.istMarkiert(g.id, t.pfad("b.txt")))
        s.nichtsWaehlen()
        s.vorbereiten()
        #expect(s.anfrage == nil)          // nichts markiert → keine Übersicht, keine Aktion
    }

    @MainActor @Test func ausgeblendetesWirdNichtGeloescht() async throws {
        let (t, _) = try aufbau()
        let s = DuplikateSteuerung(sperreOrdner: t.url)
        s.suchen(in: t.url)
        while s.zustand != .fertig { try await Task.sleep(for: .milliseconds(20)) }
        s.nurGleicheNamen = false      // die Testdateien heißen verschieden
        s.mindestgroesse = 1_000_000_000          // blendet alles aus
        s.ansicht = .gruppen
        #expect(s.markierteAnzahl == 0 && s.markierteBytes == 0)
        #expect(s.ausgeblendetMarkiert == 3)
        s.vorbereiten()
        #expect(s.anfrage == nil)
        s.vorschlagAnfordern(.uebernehmen)
        #expect(s.anfrage == nil)
        // In der Ordneransicht gibt es keinen Filter: Dort zählt alles.
        s.ansicht = .ordner
        #expect(s.markierteAnzahl == 3 && s.ausgeblendetMarkiert == 0)
        s.vorbereiten()
        #expect(s.anfrage?.anzahl == 3)
    }

    @MainActor @Test func vorschlagFragtBeiEigenerAuswahl() async throws {
        let (t, _) = try aufbau()
        let s = DuplikateSteuerung(sperreOrdner: t.url)
        s.suchen(in: t.url)
        while s.zustand != .fertig { try await Task.sleep(for: .milliseconds(20)) }
        s.nurGleicheNamen = false      // die Testdateien heißen verschieden
        // Unveränderter Vorschlag: keine Rückfrage.
        s.vorschlagAnfordern(.nurWaehlen)
        #expect(s.vorschlagFrage == nil)
        s.nichtsWaehlen()
        s.vorschlagAnfordern(.nurWaehlen)
        #expect(s.vorschlagFrage == .nurWaehlen && s.markierteAnzahl == 0)
        s.vorschlagVerwerfen()
        #expect(s.markierteAnzahl == 0)
        s.vorschlagAnfordern(.uebernehmen)
        s.vorschlagErsetzen(.uebernehmen)
        #expect(s.vorschlagFrage == nil && !s.eigeneAuswahl && s.anfrage?.anzahl == 3)
    }

    @MainActor @Test func abbrechenStopptDieSucheWirklich() async throws {
        let t = try TempOrdner()
        for i in 0..<6000 { try t.datei("d\(i % 40)/f\(i).txt", "x\(i)") }
        let s = DuplikateSteuerung(sperreOrdner: t.url)
        s.suchen(in: t.url)
        s.abbrechen()      // der Hintergrund-Task erbt den Abbruch nicht von allein
        while s.zustand == .sucht { try await Task.sleep(for: .milliseconds(20)) }
        #expect(s.abgebrochen)
        #expect(s.ergebnis == nil)
    }
}
