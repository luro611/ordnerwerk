import Testing
import Foundation
@testable import Ordnerwerk

@Suite struct ZeitplanTests {
    private var utc: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }

    @Test func intervalleJeArt() {
        var p = Zeitplan(); p.aktiv = true; p.stunde = 3; p.minute = 15
        p.art = .taeglich
        #expect(p.intervalle() == [["Hour": 3, "Minute": 15]])
        p.art = .stuendlich
        #expect(p.intervalle() == [["Minute": 15]])
        p.art = .woechentlich; p.wochentage = [7, 1]
        #expect(p.intervalle() == [["Weekday": 1, "Hour": 3, "Minute": 15], ["Weekday": 7, "Hour": 3, "Minute": 15]])
    }

    @Test func wocheOhneTagIstUngueltigUndWertebereichWirdBegrenzt() {
        var p = Zeitplan(); p.art = .woechentlich; p.wochentage = []
        #expect(!p.gueltig)
        p.wochentage = [0, 8]
        #expect(!p.gueltig && p.intervalle().isEmpty)
        p.art = .taeglich; p.stunde = 99; p.minute = -4
        #expect(p.intervalle() == [["Hour": 23, "Minute": 0]])
    }

    @Test func naechsterStart() throws {
        var p = Zeitplan(); p.aktiv = true; p.art = .taeglich; p.stunde = 3; p.minute = 0
        let k = utc
        let mittwoch12 = try #require(k.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 12)))   // Mittwoch
        #expect(p.naechsterStart(nach: mittwoch12, kalender: k) == k.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 3)))
        p.art = .woechentlich; p.wochentage = [1]   // Montag
        #expect(p.naechsterStart(nach: mittwoch12, kalender: k) == k.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 3)))
        p.wochentage = [7]   // Sonntag
        #expect(p.naechsterStart(nach: mittwoch12, kalender: k) == k.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 3)))
        p.aktiv = false
        #expect(p.naechsterStart(nach: mittwoch12, kalender: k) == nil)
    }

    @Test func alterAuftragOhneZeitplanLaesstSichLesen() throws {
        let json = #"{"id":"6F4C0C9E-0000-4000-8000-000000000001","name":"Alt","quelle":"/a","ziel":"/b"}"#
        let a = try JSONDecoder().decode(Auftrag.self, from: Data(json.utf8))
        #expect(a.zeitplan == Zeitplan() && !a.zeitplan.aktiv)
        var b = a; b.zeitplan.aktiv = true; b.zeitplan.art = .stuendlich
        let neu = try JSONDecoder().decode(Auftrag.self, from: JSONEncoder().encode(b))
        #expect(neu.zeitplan.aktiv && neu.zeitplan.art == .stuendlich)
    }

    @Test func mitteilungsRegeln() {
        #expect(!Mitteilungen.soll(.fehler, modus: .nie))
        #expect(Mitteilungen.soll(.fehler, modus: .fehler) && Mitteilungen.soll(.zielFehlt, modus: .fehler))
        #expect(!Mitteilungen.soll(.ok, modus: .fehler) && !Mitteilungen.soll(.uebersprungen, modus: .fehler))
        #expect(Mitteilungen.soll(.ok, modus: .immer))
    }

    // MARK: LaunchAgents

    private func temp() throws -> URL {
        let t = FileManager.default.temporaryDirectory.appendingPathComponent("rbm-zp-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: t, withIntermediateDirectories: true)
        return t
    }

    private final class Aufrufe: @unchecked Sendable { var liste: [[String]] = [] }

    @Test func agentsWerdenGeschriebenUnveraendertNichtNeuGeladenUndEntfernt() throws {
        let t = try temp(); defer { try? FileManager.default.removeItem(at: t) }
        let fremd = t.appendingPathComponent("com.andere.app.plist")
        try "x".write(to: fremd, atomically: true, encoding: .utf8)
        var a = Auftrag(name: "A", quelle: "/Users/x/q", ziel: "/Volumes/z")
        a.zeitplan.aktiv = true
        let r = Aufrufe()
        let ctl: ([String]) -> Void = { r.liste.append($0) }

        LaunchAgents.abgleichen(auftraege: [a], programm: "/App/Ordnerwerk", ordner: t, launchctl: ctl)
        let datei = t.appendingPathComponent(LaunchAgents.label(a.id) + ".plist")
        let d = try #require(try PropertyListSerialization.propertyList(from: Data(contentsOf: datei), format: nil) as? [String: Any])
        #expect(d["Label"] as? String == LaunchAgents.label(a.id))
        #expect(d["ProgramArguments"] as? [String] == ["/App/Ordnerwerk", "--auftrag", a.id.uuidString, "--nachholen"])
        #expect((d["StartCalendarInterval"] as? [[String: Int]]) == [["Hour": 3, "Minute": 0]])
        #expect(d["RunAtLoad"] as? Bool == true)   // Nachholen ist standardmäßig an: auch beim Anmelden prüfen
        #expect(d["StartInterval"] as? Int == LaunchAgents.nachholAbstand)
        #expect(r.liste.contains { $0.first == "bootstrap" })

        r.liste = []
        LaunchAgents.abgleichen(auftraege: [a], programm: "/App/Ordnerwerk", ordner: t, launchctl: ctl)
        #expect(r.liste.isEmpty)   // nichts geändert: nichts neu geladen

        a.zeitplan.aktiv = false
        LaunchAgents.abgleichen(auftraege: [a], programm: "/App/Ordnerwerk", ordner: t, launchctl: ctl)
        #expect(!FileManager.default.fileExists(atPath: datei.path))
        #expect(r.liste.contains { $0.first == "bootout" })
        #expect(FileManager.default.fileExists(atPath: fremd.path))   // fremde Dateien bleiben
    }

    @Test func geloeschterAuftragEntferntSeinenAgent() throws {
        let t = try temp(); defer { try? FileManager.default.removeItem(at: t) }
        var a = Auftrag(name: "A", quelle: "/q", ziel: "/z"); a.zeitplan.aktiv = true
        LaunchAgents.abgleichen(auftraege: [a], programm: "/App/O", ordner: t, launchctl: { _ in })
        LaunchAgents.abgleichen(auftraege: [], programm: "/App/O", ordner: t, launchctl: { _ in })
        #expect((try FileManager.default.contentsOfDirectory(atPath: t.path)).isEmpty)
    }

    @Test func planOhneQuelleOderZielBekommtKeinenAgent() throws {
        let t = try temp(); defer { try? FileManager.default.removeItem(at: t) }
        var a = Auftrag(name: "A"); a.zeitplan.aktiv = true
        LaunchAgents.abgleichen(auftraege: [a], programm: "/App/O", ordner: t, launchctl: { _ in })
        #expect((try FileManager.default.contentsOfDirectory(atPath: t.path)).isEmpty)
    }

    // MARK: Lauf ohne Fenster

    @Test func argumenteLesen() {
        let id = UUID()
        #expect(GeplanterLauf.auftragID(aus: ["x", "--auftrag", id.uuidString]) == id)
        #expect(GeplanterLauf.auftragID(aus: ["x", "--auftrag"]) == nil)
        #expect(GeplanterLauf.auftragID(aus: ["x", "--auftrag", "kaputt"]) == nil)
        #expect(GeplanterLauf.vonHand(["--auftrag", id.uuidString, "--hand"]))
    }

    @MainActor private func aufbau() throws -> (t: URL, q: URL, z: URL, a: Auftrag, speicher: AuftragsSpeicher, verlauf: VerlaufSpeicher) {
        let t = try temp()
        let q = t.appendingPathComponent("q"), z = t.appendingPathComponent("z")
        try FileManager.default.createDirectory(at: q, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: z, withIntermediateDirectories: true)
        try "a".write(to: q.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        let a = Auftrag(name: "Plan", quelle: q.path, ziel: z.path)
        let s = AuftragsSpeicher(datei: t.appendingPathComponent("auftraege.json"))
        s.auftraege = [a]
        return (t, q, z, a, s, VerlaufSpeicher(basis: t.appendingPathComponent("app")))
    }

    @MainActor @Test func geplanterLaufKopiertUndSchreibtVerlauf() async throws {
        let b = try aufbau(); defer { try? FileManager.default.removeItem(at: b.t) }
        let code = await GeplanterLauf.ausfuehren(auftragID: b.a.id, ausloeser: .zeitplan, speicher: b.speicher, verlauf: b.verlauf,
                                                  sperreOrdner: b.t, meldungen: false)
        #expect(code == 0)
        #expect(FileManager.default.fileExists(atPath: b.z.appendingPathComponent("a.txt").path))
        let e = try #require(b.verlauf.lade().first)
        #expect(e.ergebnis == .ok && e.ausloeser == .zeitplan && e.art == .kopie && e.neu >= 1 && e.exitCode == 0)
        #expect(b.verlauf.protokollURL(e) != nil)
    }

    @MainActor @Test func geplanterLaufLoeschtNieImZiel() async throws {
        let b = try aufbau(); defer { try? FileManager.default.removeItem(at: b.t) }
        let nurZiel = b.z.appendingPathComponent("nur-im-ziel.txt")
        try "x".write(to: nurZiel, atomically: true, encoding: .utf8)
        _ = await GeplanterLauf.ausfuehren(auftragID: b.a.id, ausloeser: .zeitplan, speicher: b.speicher, verlauf: b.verlauf,
                                           sperreOrdner: b.t, meldungen: false)
        #expect(FileManager.default.fileExists(atPath: nurZiel.path))
    }

    @MainActor @Test func fehlendesZielKopiertNichtUndLegtNichtsAn() async throws {
        let b = try aufbau(); defer { try? FileManager.default.removeItem(at: b.t) }
        var a = b.a; a.ziel = b.t.appendingPathComponent("platte-fehlt/ziel").path
        b.speicher.auftraege = [a]
        let code = await GeplanterLauf.ausfuehren(auftragID: a.id, ausloeser: .zeitplan, speicher: b.speicher, verlauf: b.verlauf,
                                                  sperreOrdner: b.t, meldungen: false)
        #expect(code == 1)
        #expect(b.verlauf.lade().first?.ergebnis == .zielFehlt)
        #expect(!FileManager.default.fileExists(atPath: b.t.appendingPathComponent("platte-fehlt").path))
    }

    @MainActor @Test func laeuftSchonEineAktionWirdUebersprungen() async throws {
        let b = try aufbau(); defer { try? FileManager.default.removeItem(at: b.t) }
        let halter = AktionsSperrenHalter(ordner: b.t)
        #expect(halter.nehmen())
        let code = await GeplanterLauf.ausfuehren(auftragID: b.a.id, ausloeser: .hand, speicher: b.speicher, verlauf: b.verlauf,
                                                  sperreOrdner: b.t, meldungen: false)
        halter.freigeben()
        #expect(code == 0)
        #expect(b.verlauf.lade().first?.ergebnis == .uebersprungen)
        #expect(!FileManager.default.fileExists(atPath: b.z.appendingPathComponent("a.txt").path))
    }

    @MainActor @Test func unbekannterAuftragMeldetCode2() async throws {
        let b = try aufbau(); defer { try? FileManager.default.removeItem(at: b.t) }
        let code = await GeplanterLauf.ausfuehren(auftragID: UUID(), ausloeser: .zeitplan, speicher: b.speicher, verlauf: b.verlauf,
                                                  sperreOrdner: b.t, meldungen: false)
        #expect(code == 2 && b.verlauf.lade().isEmpty)
    }
}
