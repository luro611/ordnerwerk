import Testing
import Foundation
import Darwin
import AppKit
@testable import Ordnerwerk

/// Kopieren über die Steuerung (F5, Drop): Bestätigung, Lauf, Bericht, Rückgängig. Mit simuliertem Papierkorb und temporären Ordnern.
@MainActor @Suite struct CommanderKopierenSteuerungTests {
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

    @Test func f5KopiertSofortOhneBlattUndNimmtZurueck() async throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "A"); try w.datei("src/t/b.txt", "B")
        let s = steuerung(w)
        try await bereit(s, w)
        s.aktiviere(.links)
        s.links.markiereAlle()
        s.kopierenVorbereiten()
        // Entscheidung von Lutz (06.12.2026): ohne Konflikt und ohne Warnung kein Blatt, F5 startet sofort.
        #expect(s.blatt == nil || s.lauf.aktiv, "es wurde ein Bestätigungsblatt gezeigt")
        try await warte { s.bericht != nil }
        let b = try #require(s.bericht)
        #expect(b.kopiert == 2 && b.fehler == 0)
        #expect(w.lies(w.b.p("dst/a.txt")) == "A" && w.lies(w.b.p("dst/t/b.txt")) == "B")
        #expect(s.links.markAnzahl == 0, "Markierung blieb nach dem Kopieren")
        // Rückgängig: unveränderte Kopien gehen in den (simulierten) Papierkorb, die Quelle bleibt.
        #expect(b.rueckgaengigMoeglich)
        s.rueckgaengig()
        try await warte { s.bericht?.zurueck != nil }
        #expect(s.bericht?.zurueck?.nein == 0)
        #expect(!w.gibtEs(w.b.p("dst/a.txt")) && !w.gibtEs(w.b.p("dst/t")))
        #expect(w.lies(w.b.p("src/a.txt")) == "A" && w.lies(w.b.p("src/t/b.txt")) == "B")
        #expect(w.inhaltErhalten().isEmpty)
    }

    @Test func veraenderteKopieBleibtBeimRueckgaengigStehen() async throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "A")
        let s = steuerung(w)
        try await bereit(s, w)
        s.links.markiereAlle(); s.kopierenVorbereiten()
        let a = try #require(s.anfrage)
        try await warte { a.freigegeben && !a.plant }
        s.bestaetigen()
        try await warte { s.bericht != nil }
        try "von Hand geändert".write(toFile: w.b.p("dst/a.txt"), atomically: false, encoding: .utf8)
        s.rueckgaengig()
        try await warte { s.bericht?.zurueck != nil }
        #expect(s.bericht?.zurueck?.nein == 1)
        #expect(w.lies(w.b.p("dst/a.txt")) == "von Hand geändert")
    }

    @Test func dropVonAussenKopiertNurUndSofortOhneBlatt() async throws {
        let w = try SWelt()
        let q = try w.datei("elsewhere/x.txt", "X")
        let s = steuerung(w)
        try await bereit(s, w)
        s.ablegen(quellen: [Commander.Pfad(q)], nach: w.dst)
        try await warte { s.bericht != nil }
        #expect(s.bericht?.aktion == .kopieren && s.bericht?.kopiert == 1)
        #expect(w.lies(w.b.p("dst/x.txt")) == "X")
        #expect(w.lies(q) == "X", "Drop von außen verschiebt nie")
    }

    @Test func konfliktZeigtDasBlattUndKopiertErstNachDerEntscheidung() async throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "NEU"); try w.datei("dst/a.txt", "ALT")
        let s = steuerung(w)
        try await bereit(s, w)
        s.aktiviere(.links)
        s.links.markiereAlle()
        s.kopierenVorbereiten()
        let a = try #require(s.anfrage)
        try await warte { !a.plant && !a.direkt }
        #expect(s.blatt != nil, "bei einem Konflikt muss das Blatt kommen")
        #expect(w.lies(w.b.p("dst/a.txt")) == "ALT", "vor der Entscheidung wurde etwas verändert")
        s.anfrageVerwerfen()
        try await Task.sleep(for: .milliseconds(100))
        #expect(w.lies(w.b.p("dst/a.txt")) == "ALT")
    }

    @Test func geaenderteQuelleSeitDerAnzeigeWirdUebersprungen() async throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "A"); try w.datei("src/b.txt", "B")
        let s = steuerung(w)
        try await bereit(s, w)
        s.links.markiereAlle()
        // Zwischen Anzeige und F5 wird a.txt ersetzt (neuer Inode).
        let neu = w.b.p("src/neu.tmp")
        try "A2".write(toFile: neu, atomically: false, encoding: .utf8)
        #expect(rename(neu, w.b.p("src/a.txt")) == 0)
        s.kopierenVorbereiten()
        let a = try #require(s.anfrage)
        try await warte { !a.plant }
        #expect(a.veraltet == 1)
        #expect(a.plan?.zuege.count == 1)
    }

    @Test func f5OhneZielpanelOderMitSystemzielMachtNichts() async throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "A")
        let s = steuerung(w)
        s.kopierenVorbereiten()                           // Panels noch nicht geladen: nichts
        #expect(s.anfrage == nil)
        try await bereit(s, w)
        s.links.markiereAlle(); s.kopierenVorbereiten()
        let a = try #require(s.anfrage)
        a.zielText = "/System"
        s.planNeu()
        try await warte { !a.plant }
        #expect(a.plan?.fehler.isEmpty == false)          // gesperrter Zielort → Planfehler, kein Token
        #expect(a.kannStarten == false)
    }
}
