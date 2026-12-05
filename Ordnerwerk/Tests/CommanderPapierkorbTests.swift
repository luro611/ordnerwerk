import Testing
import Foundation
import Darwin
import AppKit
@testable import Ordnerwerk

/// Muss-Tests Schritt 5 (ENTWURF 10.13): F8 (Papierkorb), ⌘Z/F10 nur Sitzung, Verlauf mit Aufbewahrung 50/30 Tage,
/// Wiederanlauf-Oberfläche („Unterbrochene Aktion“: nichts geschieht automatisch, nur Papierkorb/Zurückholen).
/// Alles auf temporären Ordnern mit simuliertem Papierkorb; der Papierkorb des Nutzers bleibt unberührt.
@MainActor @Suite struct CommanderPapierkorbTests {
    func steuerung(_ w: SWelt) -> CommanderSteuerung {
        let d = UserDefaults(suiteName: "cmd-test-\(UUID().uuidString)")!
        return CommanderSteuerung(defaults: d, volumes: w.vol, umgebung: { w.umgebung }, dateisystem: w.ds, journalOrdner: w.journal)
    }

    func warte(_ bedingung: () -> Bool, _ sek: Double = 8) async throws {
        let ende = Date().addingTimeInterval(sek)
        while !bedingung(), Date() < ende { try await Task.sleep(for: .milliseconds(20)) }
    }

    func bereit(_ s: CommanderSteuerung, _ w: SWelt) async throws {
        s.links.gehe(zu: w.src); s.rechts.gehe(zu: w.dst)
        try await warte { s.links.zustand == .fertig && s.rechts.zustand == .fertig && s.links.pfad == w.src && s.rechts.pfad == w.dst }
    }

    /// F8 über die Steuerung: markiert alles im linken Panel, bestätigt und wartet auf den Bericht.
    func f8(_ s: CommanderSteuerung) async throws {
        s.aktiviere(.links)
        s.links.markiereAlle()
        s.papierkorbVorbereiten()
        let a = try #require(s.anfrage)
        try await warte { a.freigegeben && !a.plant }
        s.bestaetigen()
        try await warte { s.bericht != nil || s.hinweisText != nil }
    }

    // MARK: F8

    @Test func f8ZeigtErstDieBestaetigungUndLegtNurNachBestaetigungWegDerOrtStehtImJournal() async throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "A"); try w.datei("src/t/b.txt", "B"); try w.datei("src/t/c.txt", "C")
        let s = steuerung(w)
        try await bereit(s, w)
        s.links.markiereAlle()
        s.papierkorbVorbereiten()
        let a = try #require(s.anfrage)
        try await warte { !a.plant }
        #expect(a.plan?.aktion == .papierkorb)
        // Ordner nur als Ganzes: zwei Züge (Datei, Ordner), Inhalte gezählt (a, t, b, c).
        #expect(a.plan?.zuege.count == 2 && a.plan?.anzahl == 4)
        #expect(w.lies(w.b.p("src/a.txt")) == "A", "vor der Bestätigung wurde weggelegt")
        s.bestaetigen()                                    // innerhalb der ersten 400 ms: wirkt nicht
        #expect(s.anfrage != nil && !s.lauf.aktiv)
        try await warte { a.freigegeben }
        s.bestaetigen()
        try await warte { s.bericht != nil }
        let b = try #require(s.bericht)
        #expect(b.weggelegt == 2 && b.fehler == 0 && b.rueckgaengigMoeglich)
        #expect(!w.gibtEs(w.b.p("src/a.txt")) && !w.gibtEs(w.b.p("src/t")))
        // Der Ordner liegt als Ganzes im Papierkorb, Inhalt unversehrt, nicht verstreut.
        #expect(w.lies(w.b.p("trash/t/b.txt")) == "B" && w.lies(w.b.p("trash/t/c.txt")) == "C" && w.lies(w.b.p("trash/a.txt")) == "A")
        // Papierkorbort im Journal.
        let j = try #require(w.letztesJournal())
        let fertig = j.zeilen.filter { $0.t == "fertig" && $0.s == "trashQuelle" }
        #expect(fertig.count == 2 && fertig.allSatisfy { $0.papierkorb != nil && $0.stat != nil })
        #expect(w.inhaltErhalten().isEmpty)
    }

    @Test func f8NimmtSichMitRueckgaengigUndMitCmdZZurueckNurDerOrtIstWiederFrei() async throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "A"); try w.datei("src/t/b.txt", "B")
        let s = steuerung(w)
        try await bereit(s, w)
        try await f8(s)
        #expect(s.letzteAktion != nil)
        s.rueckgaengig()                                   // ⌘Z / F10 laufen über dieselbe Funktion
        try await warte { s.bericht?.zurueck != nil }
        #expect(s.bericht?.zurueck?.nein == 0)
        #expect(w.lies(w.b.p("src/a.txt")) == "A" && w.lies(w.b.p("src/t/b.txt")) == "B")
        #expect(!w.gibtEs(w.b.p("trash/a.txt")))
        #expect(s.letzteAktion == nil)
    }

    @Test func papierkorbAusfallLoeschtNichtsUndMeldetFehler() async throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "A")
        w.ds.fehlerBei["papierkorb"] = Commander.DateiFehler.sys(EACCES)
        let s = steuerung(w)
        try await bereit(s, w)
        try await f8(s)
        let b = try #require(s.bericht)
        #expect(b.weggelegt == 0 && b.fehler == 1)
        #expect(w.lies(w.b.p("src/a.txt")) == "A")
        #expect(w.inhaltErhalten().isEmpty)
        #expect(s.letzteAktion == nil, "nichts Zurücknehmbares")
    }

    @Test func volumeOhnePapierkorbVerweigertF8UndLegtNichtsWeg() async throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "A")
        w.vol.aendere(0) { $0.papierkorb = .nein }
        let s = steuerung(w)
        try await bereit(s, w)
        s.links.markiereAlle()
        s.papierkorbVorbereiten()
        let a = try #require(s.anfrage)
        try await warte { !a.plant }
        #expect(a.plan?.zuege.isEmpty == true)
        #expect(a.plan?.uebersprungen.first?.grund == .keinPapierkorb)
        #expect(!a.kannStarten)
        s.bestaetigen()
        #expect(!s.lauf.aktiv && w.lies(w.b.p("src/a.txt")) == "A")
    }

    @Test func f8ImPapierkorbIstGesperrt() async throws {
        let w = try SWelt()
        try w.datei("home/.Trash/x.txt", "X")
        let s = steuerung(w)
        s.links.gehe(zu: w.b.p("home/.Trash")); s.rechts.gehe(zu: w.dst)
        try await warte { s.links.zustand == .fertig && s.links.pfad == w.b.p("home/.Trash") }
        s.aktiviere(.links)
        s.links.markiereAlle()
        s.papierkorbVorbereiten()
        #expect(s.anfrage == nil && s.hinweisText == tr("cmd.trash.gesperrt"))
        #expect(w.lies(w.b.p("home/.Trash/x.txt")) == "X")
        // Auch auf Plan-Ebene: ein Eintrag im Papierkorb wird nie weggelegt.
        let p = try w.plan(.papierkorb, quellen: [w.b.p("home/.Trash/x.txt")])
        #expect(p.zuege.isEmpty && p.uebersprungen.first?.grund == .papierkorb)
    }

    @Test func tastenF8UndF10MeldenDieBefehle() {
        let t = CommanderTabelle()
        var gemeldet: [String] = []
        t.befehl = { b in
            switch b {
            case .papierkorb: gemeldet.append("f8")
            case .rueckgaengig: gemeldet.append("f10")
            default: break
            }
        }
        func taste(_ code: UInt16) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                             characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!
        }
        t.keyDown(with: taste(100)); t.keyDown(with: taste(109))
        #expect(gemeldet == ["f8", "f10"])
    }

    // MARK: ⌘Z und F10: nur Aktionen dieser Sitzung, nur die letzte

    @Test func rueckgaengigGiltNurFuerDieLetzteAktionDieserSitzungAeltereNurUeberDenVerlauf() async throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "A"); try w.datei("src/b.txt", "B")
        let s = steuerung(w)
        try await bereit(s, w)
        // Eine Aktion „aus früherer Sitzung“: läuft über einen eigenen Ausführer, die Steuerung kennt sie nicht.
        _ = try w.lauf(try w.plan(.kopieren, quellen: [w.b.p("src/a.txt")], ziel: w.dst))
        s.rueckgaengig()
        #expect(s.hinweisText == tr("cmd.undo.keine"))
        try await Task.sleep(for: .milliseconds(150))
        #expect(w.lies(w.b.p("dst/a.txt")) == "A", "ältere Aktion wurde ohne Verlauf zurückgenommen")
        // Aktion dieser Sitzung: b.txt kopieren.
        let zb = (0..<s.links.zeilenAnzahl).first { s.links.eintrag(zeile: $0)?.name == "b.txt" }
        s.links.umschalten(zeile: try #require(zb))
        s.kopierenVorbereiten()
        let a = try #require(s.anfrage)
        try await warte { a.freigegeben && !a.plant }
        s.bestaetigen()
        try await warte { s.bericht != nil }
        #expect(w.lies(w.b.p("dst/b.txt")) == "B")
        #expect(s.letzteAktion == s.bericht?.journal)
        s.rueckgaengig()
        try await warte { s.bericht?.zurueck != nil }
        #expect(!w.gibtEs(w.b.p("dst/b.txt")))
        #expect(w.lies(w.b.p("dst/a.txt")) == "A", "nur die letzte Aktion wird zurückgenommen")
        // Ein zweites ⌘Z nimmt nichts mehr zurück.
        s.hinweisText = nil
        s.rueckgaengig()
        #expect(s.hinweisText == tr("cmd.undo.keine"))
        try await Task.sleep(for: .milliseconds(150))
        #expect(w.lies(w.b.p("dst/a.txt")) == "A")
        // Die ältere Aktion nimmt der Verlauf zurück.
        s.ladeVerlauf()
        try await warte { !s.verlauf.isEmpty }
        let alt = try #require(s.verlauf.first { $0.kannZurueck })
        s.verlaufZuruecknehmen(alt)
        try await warte { s.verlaufErgebnis[alt.url] != nil }
        #expect(!w.gibtEs(w.b.p("dst/a.txt")))
        #expect(w.lies(w.b.p("src/a.txt")) == "A")
    }

    // MARK: Verlauf: Aufbewahrung 50 Journale / 30 Tage

    /// Schreibt ein Journal mit Kopf und (optional) Ende, ohne Datei-Sync, nur für die Aufbewahrungstests.
    func journal(_ ordner: URL, start: Date, ende: Bool, aktion: String = "kopieren") throws -> URL {
        try FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
        let url = ordner.appendingPathComponent(Commander.Journal.dateiname(UUID()))
        var kopf = Commander.JournalZeile(t: "kopf")
        kopf.version = 1; kopf.aktion = aktion; kopf.start = ISO8601DateFormatter().string(from: start)
        let e = JSONEncoder(); e.outputFormatting = [.sortedKeys]
        var d = try e.encode(kopf); d.append(0x0a)
        if ende {
            var z = Commander.JournalZeile(t: "ende"); z.ergebnis = "fertig"
            d.append(try e.encode(z)); d.append(0x0a)
        }
        try d.write(to: url)
        return url
    }

    @Test func aufbewahrungBehaeltDieLetzten50UndEntferntAelteresAlsDreissigTage() throws {
        let b = try TestBaum(); defer { b.aufraeumen() }
        let ordner = URL(fileURLWithPath: b.p("j"))
        let jetzt = Date()
        var neue: [URL] = []
        for i in 0..<60 { neue.append(try journal(ordner, start: jetzt.addingTimeInterval(-Double(i) * 60), ende: true)) }
        let alt = try journal(ordner, start: jetzt.addingTimeInterval(-31 * 86_400), ende: true)
        let altOffen = try journal(ordner, start: jetzt.addingTimeInterval(-90 * 86_400), ende: false)   // unterbrochen: bleibt immer
        let entfernt = CommanderVerlauf.aufraeumen(in: ordner, jetzt: jetzt)
        #expect(entfernt.count == 11)                                      // 10 jenseits der 50, 1 älter als 30 Tage
        #expect(entfernt.contains(alt))
        #expect(FileManager.default.fileExists(atPath: altOffen.path), "ein Journal ohne ende wurde gelöscht")
        let rest = CommanderVerlauf.eintraege(in: ordner)
        #expect(rest.count == 50)
        #expect(rest.first?.url == neue[0] && rest.last?.url == neue[49])  // neueste zuerst
        #expect(!rest.contains { $0.url == altOffen }, "unterbrochene Aktion gehört nicht in den Verlauf")
    }

    @Test func verlaufEintragNenntAktionEndeUndZurueckgenommenes() async throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "A")
        let b = try w.lauf(try w.plan(.kopieren, quellen: [w.b.p("src/a.txt")], ziel: w.dst))
        var e = try #require(CommanderVerlauf.eintrag(b.journal))
        #expect(e.aktion == "kopieren" && e.ende == "fertig" && e.kannZurueck && !e.zurueckgenommen)
        _ = try CommanderRueckgaengig(fs: w.ds, volumes: w.vol).ausfuehren(journal: b.journal)
        e = try #require(CommanderVerlauf.eintrag(b.journal))
        #expect(!e.kannZurueck && e.zurueckgenommen)
    }

    // MARK: Wiederanlauf-Oberfläche

    /// Absturz nach dem Anlegen der Zwischendatei beim Kopieren.
    func abgestuerzteKopie(_ w: SWelt) throws {
        let dry = try SWelt()
        try dry.datei("src/a.txt")
        _ = try dry.lauf(try dry.plan(.kopieren, quellen: [dry.b.p("src/a.txt")], ziel: dry.dst))
        let pos = try #require(dry.ds.namen.firstIndex(of: "zwischendateiKopieren")) + 1
        let p = try w.plan(.kopieren, quellen: [w.b.p("src/a.txt")], ziel: w.dst)
        w.ds.zuruecksetzen(); w.ds.absturzNach = pos
        do { _ = try w.lauf(p); Issue.record("kein Absturz") } catch is Commander.SimulierterAbsturz {}
        w.ds.zuruecksetzen()
    }

    @Test func unterbrochenerLaufWirdAngezeigtTutNichtsAutomatischUndBietetNurPapierkorbAn() async throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "A")
        try abgestuerzteKopie(w)
        let s = steuerung(w)
        s.start()
        try await warte { !s.unterbrochene.isEmpty }
        let befund = try #require(s.unterbrochene.first)
        #expect(s.unterbrochene.count == 1 && befund.zwischendateien.count == 1 && befund.aktion == "kopieren" && befund.start != nil)
        try await Task.sleep(for: .milliseconds(200))
        #expect(w.ds.anzahlSchritte == 0, "der Wiederanlauf hat von selbst etwas verändert")
        // Angeboten wird nichts, was löscht: nur Eintragen, Zurücknehmen, Zwischendatei in den Papierkorb, (halb) zwei Wege.
        for a in befund.angebote {
            switch a {
            case .erledigtesEintragen, .rueckgaengigDesErledigten, .zwischendateienInPapierkorb, .ersetzenFertigstellen, .alteFassungZurueckholen: break
            }
        }
        // Erst auf Wunsch: Zwischendatei in den Papierkorb, nie `unlink`.
        s.wiederanlauf(.zwischendateien, fuer: befund.url)
        try await warte { s.wiederanlaufMeldung != nil }
        #expect(s.wiederanlaufMeldung == tr("cmd.wa.ok"))
        let tmps = ((try? FileManager.default.contentsOfDirectory(atPath: w.dst)) ?? []).filter { $0.hasPrefix(Commander.zwischenPraefix) }
        #expect(tmps.isEmpty)
        #expect(w.ds.namen.contains("papierkorb") && !w.ds.namen.contains("zwischendateiEntfernen"))
        #expect(w.lies(w.b.p("src/a.txt")) == "A")
        // Abschließen schreibt `ende`: danach ist die Aktion nicht mehr offen.
        s.wiederanlauf(.abschliessen, fuer: befund.url)
        try await warte { s.unterbrochene.isEmpty }
        #expect(Commander.Journal.offene(in: w.journal).isEmpty)
        #expect(w.inhaltErhalten().isEmpty)
    }

    @Test func halbesErsetzenWirdAngezeigtUndAlteFassungKommtNurAufWunschZurueck() async throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "neu"); try w.datei("dst/a.txt", "alt")
        let p = try w.plan(.kopieren, quellen: [w.b.p("src/a.txt")], ziel: w.dst, entscheidung: .ersetzen, ersetzen: true)
        let dry = try SWelt()
        try dry.datei("src/a.txt", "neu"); try dry.datei("dst/a.txt", "alt")
        _ = try dry.lauf(try dry.plan(.kopieren, quellen: [dry.b.p("src/a.txt")], ziel: dry.dst, entscheidung: .ersetzen, ersetzen: true), ersetzen: true)
        let pos = try #require(dry.ds.namen.firstIndex(of: "papierkorb")) + 1
        w.ds.zuruecksetzen(); w.ds.absturzNach = pos
        do { _ = try w.lauf(p, ersetzen: true); Issue.record("kein Absturz") } catch is Commander.SimulierterAbsturz {}
        w.ds.zuruecksetzen()
        let s = steuerung(w)
        s.start()
        try await warte { !s.unterbrochene.isEmpty }
        let befund = try #require(s.unterbrochene.first)
        #expect(befund.halbe.count == 1)
        #expect(befund.offene.contains { $0.status == .halb })
        #expect(w.ds.anzahlSchritte == 0 && !w.gibtEs(w.b.p("dst/a.txt")), "von selbst verändert")
        s.wiederanlauf(.alteFassung(nr: try #require(befund.halbe.first).nr), fuer: befund.url)
        try await warte { s.wiederanlaufMeldung != nil }
        #expect(w.lies(w.b.p("dst/a.txt")) == "alt")
        #expect(w.inhaltErhalten().isEmpty)
    }

    @Test func wiederanlaufUeberschreibtNieEineBelegteStelle() async throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "neu"); try w.datei("dst/a.txt", "alt")
        let p = try w.plan(.kopieren, quellen: [w.b.p("src/a.txt")], ziel: w.dst, entscheidung: .ersetzen, ersetzen: true)
        let dry = try SWelt()
        try dry.datei("src/a.txt", "neu"); try dry.datei("dst/a.txt", "alt")
        _ = try dry.lauf(try dry.plan(.kopieren, quellen: [dry.b.p("src/a.txt")], ziel: dry.dst, entscheidung: .ersetzen, ersetzen: true), ersetzen: true)
        w.ds.zuruecksetzen(); w.ds.absturzNach = try #require(dry.ds.namen.firstIndex(of: "papierkorb")) + 1
        do { _ = try w.lauf(p, ersetzen: true) } catch is Commander.SimulierterAbsturz {}
        w.ds.zuruecksetzen()
        let s = steuerung(w)
        s.start()
        try await warte { !s.unterbrochene.isEmpty }
        let befund = try #require(s.unterbrochene.first)
        // Jemand legt inzwischen eine eigene Datei an den Zielnamen.
        try "fremd".write(toFile: w.b.p("dst/a.txt"), atomically: false, encoding: .utf8)
        s.wiederanlauf(.fertigstellen(nr: try #require(befund.halbe.first).nr), fuer: befund.url)
        try await warte { s.wiederanlaufMeldung != nil }
        #expect(s.wiederanlaufMeldung != tr("cmd.wa.ok"))
        #expect(w.lies(w.b.p("dst/a.txt")) == "fremd")
        #expect(w.inhaltErhalten().isEmpty)
    }

    @Test func eigenesLaufendesJournalErscheintNichtAlsUnterbrochen() async throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "A")
        // Eine Aktion läuft (Sperre gehalten, Journal ohne ende): die Suche bleibt leer.
        let sperre = try CommanderSperre.nehmen(in: w.journal)
        _ = try journal(w.journal, start: Date(), ende: false)
        let s = steuerung(w)
        s.start()
        try await Task.sleep(for: .milliseconds(300))
        #expect(s.unterbrochene.isEmpty)
        sperre.freigeben()
    }
}
