import Testing
import Foundation
@testable import Ordnerwerk

@Suite struct NachholenTests {
    private var utc: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }
    private func zeit(_ tag: Int, _ h: Int, _ m: Int = 0, s: Int = 0) -> Date {
        utc.date(from: DateComponents(year: 2026, month: 12, day: tag, hour: h, minute: m, second: s))!
    }
    private func plan(_ art: Zeitplan.Art = .taeglich, stunde: Int = 3, minute: Int = 0) -> Zeitplan {
        var p = Zeitplan(); p.aktiv = true; p.art = art; p.stunde = stunde; p.minute = minute; return p
    }
    private func eintrag(_ start: Date, _ e: LaufEintrag.Ergebnis) -> LaufEintrag {
        LaufEintrag(auftragID: UUID(), auftragName: "A", art: .kopie, ausloeser: .zeitplan, start: start, ende: start, exitCode: nil, ergebnis: e)
    }

    private func plistInhalt(_ p: Zeitplan, id: UUID) throws -> [String: Any] {
        let daten = try #require(LaunchAgents.plist(programm: "/A", auftragID: id, plan: p, fehlerLog: nil))
        return try #require(PropertyListSerialization.propertyList(from: daten, format: nil) as? [String: Any])
    }

    @Test func letzterTerminJeArt() {
        let k = utc
        #expect(Nachholen.letzterTermin(plan: plan(), jetzt: zeit(9, 12), kalender: k) == zeit(9, 3))
        #expect(Nachholen.letzterTermin(plan: plan(), jetzt: zeit(9, 2), kalender: k) == zeit(8, 3))
        #expect(Nachholen.letzterTermin(plan: plan(.stuendlich, minute: 15), jetzt: zeit(9, 12, 40), kalender: k) == zeit(9, 12, 15))
        #expect(Nachholen.letzterTermin(plan: plan(), jetzt: zeit(9, 3, 0), kalender: k) == zeit(9, 3), "genau zum Termin zählt der Termin")
        var w = plan(.woechentlich); w.wochentage = [1]   // Montag; der 9.12.2026 ist ein Mittwoch
        #expect(Nachholen.letzterTermin(plan: w, jetzt: zeit(9, 12), kalender: k) == zeit(7, 3))
        w.wochentage = []
        #expect(Nachholen.letzterTermin(plan: w, jetzt: zeit(9, 12), kalender: k) == nil)
    }

    @Test func nichtsGelaufenHolenWirNach() {
        #expect(Nachholen.entscheide(plan: plan(), jetzt: zeit(9, 12), eintraege: [], kalender: utc) == .laufen(termin: zeit(9, 3), bekannt: []))
    }

    @Test func gelaufenerLaufOderFehlerWirdNichtWiederholt() {
        let k = utc
        for e in [LaufEintrag.Ergebnis.ok, .fehler, .abgebrochen] {
            #expect(Nachholen.entscheide(plan: plan(), jetzt: zeit(9, 12), eintraege: [eintrag(zeit(9, 3, 0, s: 5), e)], kalender: k) == .nichtsTun, "\(e)")
        }
    }

    @Test func zielFehltOderUebersprungenWirdLeiseWiederholt() {
        for e in [LaufEintrag.Ergebnis.zielFehlt, .uebersprungen] {
            #expect(Nachholen.entscheide(plan: plan(), jetzt: zeit(9, 12), eintraege: [eintrag(zeit(9, 3, 0, s: 5), e)], kalender: utc) == .laufen(termin: zeit(9, 3), bekannt: [e]), "\(e)")
        }
    }

    @Test func toleranzUndWiederherstellen() {
        // Lauf eine Sekunde vor dem Termin gestartet: zählt noch.
        #expect(Nachholen.entscheide(plan: plan(), jetzt: zeit(9, 12), eintraege: [eintrag(zeit(9, 2, 59, s: 59), .ok)], kalender: utc) == .nichtsTun)
        // Ein Wiederherstellen ersetzt keinen Sicherungslauf.
        var w = eintrag(zeit(9, 4), .ok); w.art = .wiederherstellen
        #expect(Nachholen.entscheide(plan: plan(), jetzt: zeit(9, 12), eintraege: [w], kalender: utc) == .laufen(termin: zeit(9, 3), bekannt: []))
    }

    @Test func terminKennungAendertSichNurBeiTerminen() {
        var p = plan(); let k = p.terminKennung
        p.mitteilung = .immer; p.nachholen = false
        #expect(p.terminKennung == k)
        p.stunde = 12
        #expect(p.terminKennung != k)
    }

    @Test func eintraegeVorDemTerminZaehlenNicht() {
        #expect(Nachholen.entscheide(plan: plan(), jetzt: zeit(9, 12), eintraege: [eintrag(zeit(9, 2, 50), .ok)], kalender: utc) == .laufen(termin: zeit(9, 3), bekannt: []))
    }

    @Test func nachFensterWirdNichtsMehrNachgeholt() {
        var w = plan(.woechentlich); w.wochentage = [1]
        // Montag 03:00, jetzt Mittwoch 12:00: 57 Stunden, mehr als 36.
        #expect(Nachholen.entscheide(plan: w, jetzt: zeit(9, 12), eintraege: [], kalender: utc) == .nichtsTun)
        // Dienstag 12:00: 33 Stunden, noch im Fenster.
        #expect(Nachholen.entscheide(plan: w, jetzt: zeit(8, 12), eintraege: [], kalender: utc) == .laufen(termin: zeit(7, 3), bekannt: []))
    }

    @Test func termineVorDemEinschaltenWerdenNichtNachgeholt() {
        var p = plan()
        p.aktivSeit = zeit(9, 8)   // erst um 8 Uhr eingeschaltet, der Termin um 3 Uhr war davor
        #expect(Nachholen.entscheide(plan: p, jetzt: zeit(9, 12), eintraege: [], kalender: utc) == .nichtsTun)
        p.aktivSeit = zeit(8, 20)
        #expect(Nachholen.entscheide(plan: p, jetzt: zeit(9, 12), eintraege: [], kalender: utc) == .laufen(termin: zeit(9, 3), bekannt: []))
    }

    @Test func ohneNachholenOderAusgeschaltetNichtsTun() {
        var p = plan(); p.nachholen = false
        #expect(Nachholen.entscheide(plan: p, jetzt: zeit(9, 12), eintraege: [], kalender: utc) == .nichtsTun)
        p = plan(); p.aktiv = false
        #expect(Nachholen.entscheide(plan: p, jetzt: zeit(9, 12), eintraege: [], kalender: utc) == .nichtsTun)
    }

    @Test func altePlaeneOhneNeueFelderLassenSichLesen() throws {
        let json = #"{"aktiv":true,"art":"taeglich","stunde":4,"minute":30}"#.data(using: .utf8)!
        let p = try JSONDecoder().decode(Zeitplan.self, from: json)
        #expect(p.nachholen && p.aktivSeit == nil && p.stunde == 4)
    }

    @Test func plistOhneNachholenBleibtWieBisher() throws {
        var p = Zeitplan(); p.aktiv = true; p.nachholen = false
        let id = UUID()
        let d = try plistInhalt(p, id: id)
        #expect(d["ProgramArguments"] as? [String] == ["/A", "--auftrag", id.uuidString])
        #expect(d["RunAtLoad"] as? Bool == false && d["StartInterval"] == nil)
    }

    @Test func stuendlichBekommtKeinenZusatzintervall() throws {
        var p = Zeitplan(); p.aktiv = true; p.art = .stuendlich
        let d = try plistInhalt(p, id: UUID())
        #expect(d["RunAtLoad"] as? Bool == true && d["StartInterval"] == nil)
    }

    @Test func argumentNachholenLesen() {
        #expect(GeplanterLauf.nachholen(["x", "--auftrag", "y", "--nachholen"]))
        #expect(!GeplanterLauf.nachholen(["x", "--auftrag", "y"]))
    }
}

@Suite struct NetzLaufwerkTests {
    @Test func gueltigeAdressen() {
        #expect(NetzLaufwerk.pruefe("smb://nas.local/Freigabe") != nil)
        #expect(NetzLaufwerk.pruefe("  SMB://192.168.1.5/Backup%20Platte ") != nil)
        #expect(NetzLaufwerk.pruefe("smb://nas/Freigabe/Unterordner") != nil)
    }

    @Test func ungueltigeAdressen() {
        for a in ["", "nas.local/Freigabe", "smb://", "smb://nas.local", "smb://nas.local/",
                  "smb://benutzer@nas.local/Freigabe", "smb://benutzer:geheim@nas.local/Freigabe",
                  "afp://nas.local/Freigabe", "file:///Volumes/x", "https://nas.local/x", "smb://nas local/Freigabe", "smb://nas.local/Frei gabe"] {
            #expect(NetzLaufwerk.pruefe(a) == nil, "\(a)")
        }
    }

    @Test func auftragOhnePasswortFeldKompatibel() throws {
        let a = try JSONDecoder().decode(Auftrag.self, from: #"{"name":"A","quelle":"/q","ziel":"/z"}"#.data(using: .utf8)!)
        #expect(a.netzlaufwerk.isEmpty)
        var b = a; b.netzlaufwerk = "smb://nas/Freigabe"
        let c = try JSONDecoder().decode(Auftrag.self, from: JSONEncoder().encode(b))
        #expect(c.netzlaufwerk == "smb://nas/Freigabe")
    }

    @Test func zugangsdatenWerdenEntfernt() {
        #expect(NetzLaufwerk.ohneZugangsdaten("smb://user:geheim@nas.local/Frei") == "smb://nas.local/Frei")
        #expect(NetzLaufwerk.ohneZugangsdaten("smb://user@nas/Frei") == "smb://nas/Frei")
        #expect(NetzLaufwerk.ohneZugangsdaten("smb://nas.local/Frei@x") == "smb://nas.local/Frei@x", "ein @ im Pfad bleibt")
        #expect(NetzLaufwerk.ohneZugangsdaten("smb://nas.local/Frei") == "smb://nas.local/Frei")
        #expect(NetzLaufwerk.ohneZugangsdaten("irgendwas") == "irgendwas")
    }

    @Test func ungueltigeAdresseVerbindetNie() async {
        #expect(await NetzLaufwerk.verbinden("smb://u:p@nas/x") == .ungueltig)
    }
}

@Suite struct NachholenLaufTests {
    private final class Zaehler: @unchecked Sendable { var n = 0 }

    @MainActor private func aufbau(zielDa: Bool) throws -> (t: URL, a: Auftrag, speicher: AuftragsSpeicher, verlauf: VerlaufSpeicher) {
        let t = FileManager.default.temporaryDirectory.appendingPathComponent("ow-nachholen-\(UUID())")
        let q = t.appendingPathComponent("q"), z = t.appendingPathComponent("z")
        try FileManager.default.createDirectory(at: q, withIntermediateDirectories: true)
        if zielDa { try FileManager.default.createDirectory(at: z, withIntermediateDirectories: true) }
        try "a".write(to: q.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        var a = Auftrag(name: "Plan", quelle: q.path, ziel: z.path)
        // Termin vor etwa 10 Minuten (liegt immer im 36-Stunden-Fenster), Plan seit Langem an.
        let vor = Date().addingTimeInterval(-600)
        let c = Calendar.current.dateComponents([.hour, .minute], from: vor)
        a.zeitplan.aktiv = true; a.zeitplan.stunde = c.hour!; a.zeitplan.minute = c.minute!
        a.zeitplan.aktivSeit = Date().addingTimeInterval(-30 * 86400)
        let s = AuftragsSpeicher(datei: t.appendingPathComponent("auftraege.json"))
        s.auftraege = [a]
        return (t, a, s, VerlaufSpeicher(basis: t.appendingPathComponent("app")))
    }

    @MainActor @Test func schonGelaufenBeendetStillOhneEintrag() async throws {
        let b = try aufbau(zielDa: true); defer { try? FileManager.default.removeItem(at: b.t) }
        let alt = LaufEintrag(auftragID: b.a.id, auftragName: "Plan", art: .kopie, ausloeser: .zeitplan, start: Date(), ende: Date(), exitCode: 0, ergebnis: .ok)
        try b.verlauf.schreibe(alt)
        let r = await GeplanterLauf.ausfuehrenMitErgebnis(auftragID: b.a.id, ausloeser: .zeitplan, speicher: b.speicher, verlauf: b.verlauf,
                                                          sperreOrdner: b.t, meldungen: false, nachholen: true)
        #expect(r.code == 0 && r.ergebnis == nil)
        #expect(b.verlauf.lade().count == 1)
    }

    @MainActor @Test func verpassterLaufWirdNachgeholt() async throws {
        let b = try aufbau(zielDa: true); defer { try? FileManager.default.removeItem(at: b.t) }
        let r = await GeplanterLauf.ausfuehrenMitErgebnis(auftragID: b.a.id, ausloeser: .zeitplan, speicher: b.speicher, verlauf: b.verlauf,
                                                          sperreOrdner: b.t, meldungen: false, nachholen: true)
        #expect(r.code == 0 && r.ergebnis == .ok)
        #expect(FileManager.default.fileExists(atPath: URL(fileURLWithPath: b.a.ziel).appendingPathComponent("a.txt").path))
    }

    @MainActor @Test func zielFehltEinmalGemeldetDannLeiseWiederholt() async throws {
        let b = try aufbau(zielDa: false); defer { try? FileManager.default.removeItem(at: b.t) }
        let erster = await GeplanterLauf.ausfuehrenMitErgebnis(auftragID: b.a.id, ausloeser: .zeitplan, speicher: b.speicher, verlauf: b.verlauf,
                                                               sperreOrdner: b.t, meldungen: false, nachholen: true)
        #expect(erster.code == 1 && erster.ergebnis == .zielFehlt)
        #expect(b.verlauf.lade().count == 1)
        let zweiter = await GeplanterLauf.ausfuehrenMitErgebnis(auftragID: b.a.id, ausloeser: .zeitplan, speicher: b.speicher, verlauf: b.verlauf,
                                                                sperreOrdner: b.t, meldungen: false, nachholen: true)
        #expect(zweiter.code == 0 && zweiter.ergebnis == .zielFehlt)
        #expect(b.verlauf.lade().count == 1, "die stille Wiederholung schreibt nichts")
        // Ziel kommt zurück: der nächste Start holt nach.
        try FileManager.default.createDirectory(atPath: b.a.ziel, withIntermediateDirectories: true)
        let dritter = await GeplanterLauf.ausfuehrenMitErgebnis(auftragID: b.a.id, ausloeser: .zeitplan, speicher: b.speicher, verlauf: b.verlauf,
                                                                sperreOrdner: b.t, meldungen: false, nachholen: true)
        #expect(dritter.ergebnis == .ok)
    }

    @MainActor @Test func netzlaufwerkWirdNurVerbundenWennEtwasFehlt() async throws {
        var b = try aufbau(zielDa: true); defer { try? FileManager.default.removeItem(at: b.t) }
        b.a.netzlaufwerk = "smb://nas/Freigabe"; b.speicher.auftraege = [b.a]
        let z = Zaehler()
        _ = await GeplanterLauf.ausfuehrenMitErgebnis(auftragID: b.a.id, ausloeser: .zeitplan, speicher: b.speicher, verlauf: b.verlauf,
                                                      sperreOrdner: b.t, meldungen: false, netzVerbinden: { _ in z.n += 1; return .verbunden })
        #expect(z.n == 0, "Ziel und Quelle sind da: nichts verbinden")
        try FileManager.default.removeItem(atPath: b.a.ziel)
        let r = await GeplanterLauf.ausfuehrenMitErgebnis(auftragID: b.a.id, ausloeser: .zeitplan, speicher: b.speicher, verlauf: b.verlauf,
                                                          sperreOrdner: b.t, meldungen: false, netzVerbinden: { adresse in z.n += 1; #expect(adresse == "smb://nas/Freigabe"); return .fehler(13) })
        #expect(z.n == 1 && r.ergebnis == .zielFehlt)
    }
}
