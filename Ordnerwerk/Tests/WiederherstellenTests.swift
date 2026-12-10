import Testing
import Foundation
@testable import Ordnerwerk

@Suite struct WiederherstellenTests {
    private let fm = FileManager.default

    private func temp() throws -> URL {
        let t = fm.temporaryDirectory.appendingPathComponent("rbm-wh-\(UUID().uuidString)")
        try fm.createDirectory(at: t, withIntermediateDirectories: true)
        return t
    }

    private func schreibe(_ text: String, _ u: URL) throws {
        try fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: u, atomically: true, encoding: .utf8)
    }

    @Test func relativePfadeDuerfenNieAusDemStandFuehren() {
        for gut in ["a", "a/b.txt", "Ordner mit Leerzeichen/x", "[x]/y", "-komisch", "ü/ä"] { #expect(Wiederherstellen.sicherRelativ(gut), "\(gut)") }
        for schlecht in ["", "/etc/passwd", "../x", "a/../../x", "a/..", ".", "a//b", "a/./b", "a\0b"] { #expect(!Wiederherstellen.sicherRelativ(schlecht), "\(schlecht)") }
    }

    @Test func inhaltVersteckInterneNamenSortiertUndFolgtKeinenLinks() throws {
        let t = try temp(); defer { try? fm.removeItem(at: t) }
        for n in [Ausnahmen.markierung, Ausnahmen.papierkorb, Staende.ordnerName, Ausnahmen.ueberschrieben] { try schreibe("x", t.appendingPathComponent(n + "/f")) }
        try schreibe("1", t.appendingPathComponent("b.txt")); try schreibe("1", t.appendingPathComponent("A/x.txt"))
        try fm.createSymbolicLink(at: t.appendingPathComponent("link"), withDestinationURL: URL(fileURLWithPath: "/"))
        let l = Wiederherstellen.inhalt(stand: t, unterordner: "")
        #expect(l.map(\.name) == ["A", "b.txt", "link"])
        #expect(l[0].istOrdner && !l[1].istOrdner && l[2].istLink && !l[2].istOrdner)
        #expect(Wiederherstellen.inhalt(stand: t, unterordner: "A").map(\.rel) == ["A/x.txt"])
        #expect(Wiederherstellen.inhalt(stand: t, unterordner: "../").isEmpty)   // kein Ausbruch
        // Interne Namen sind nur auf der obersten Ebene verborgen.
        try schreibe("x", t.appendingPathComponent("A/" + Staende.ordnerName + "/y"))
        #expect(Wiederherstellen.inhalt(stand: t, unterordner: "A").map(\.name).contains(Staende.ordnerName))
    }

    private func args(_ ziel: Wiederherstellen.Ziel, stand: URL, pfade: [String] = ["a"], trocken: Bool = false, art: RsyncInfo.Art = .rsync) throws -> [String] {
        try Wiederherstellen.argumente(stand: stand, pfade: pfade, ziel: ziel, liste: URL(fileURLWithPath: "/tmp/liste"), trocken: trocken, art: art, stempel: "S")
    }

    @Test func argumenteNeuerOrdnerLoeschtNieUndSichertNichts() throws {
        let a = try args(.neuerOrdner(URL(fileURLWithPath: "/ziel")), stand: URL(fileURLWithPath: "/b/Staende/S1"), trocken: true)
        #expect(a.contains("--files-from=/tmp/liste") && a.contains("--from0") && a.contains("--dry-run") && a.contains("-r"))
        #expect(!a.contains { $0.hasPrefix("--delete") || $0.hasPrefix("--backup") })
        #expect(a.suffix(3) == ["--", "/b/Staende/S1/", "/ziel/Wiederhergestellt S/"])
    }

    @Test func argumenteAltOrtSichertUeberschriebenesInDerQuelle() throws {
        let a = try args(.altOrt(URL(fileURLWithPath: "/quelle")), stand: URL(fileURLWithPath: "/b/S1"))
        #expect(a.contains("--backup") && a.contains("--backup-dir=/quelle/.Ordnerwerk-Ueberschrieben/S"))
        #expect(a.last == "/quelle/" && !a.contains { $0.hasPrefix("--delete") })
    }

    @Test func argumenteLehnenGefaehrlichesAb() throws {
        let stand = URL(fileURLWithPath: "/b/Staende/S1")
        #expect(throws: Wiederherstellen.Fehler.unsicherePfade) { try args(.altOrt(URL(fileURLWithPath: "/q")), stand: stand, pfade: ["../x"]) }
        #expect(throws: Wiederherstellen.Fehler.nichtsGewaehlt) { try args(.altOrt(URL(fileURLWithPath: "/q")), stand: stand, pfade: []) }
        #expect(throws: Wiederherstellen.Fehler.rsyncZuAlt) { try args(.altOrt(URL(fileURLWithPath: "/q")), stand: stand, art: .openrsync) }
        #expect(throws: Wiederherstellen.Fehler.zielImStand) { try args(.altOrt(stand), stand: stand) }
        #expect(throws: Wiederherstellen.Fehler.zielImStand) { try args(.altOrt(stand.appendingPathComponent("unter")), stand: stand) }
        #expect(throws: Wiederherstellen.Fehler.zielImStand) { try args(.altOrt(URL(fileURLWithPath: "/b")), stand: stand) }   // Stand liegt im Ziel
        #expect(throws: Wiederherstellen.Fehler.zielImStand) { try args(.neuerOrdner(stand), stand: stand) }
    }

    // MARK: Ganzer Ablauf

    @MainActor private func laufe(_ s: WiederherstellenSteuerung) async throws {
        for _ in 0..<300 where s.laeuft { try await Task.sleep(for: .milliseconds(50)) }
    }

    @MainActor private func rsync() async throws -> RsyncInfo {
        let pfad = try #require(Bundle.main.url(forResource: "rsync", withExtension: nil)?.path)
        return try #require(try? await RsyncLocator.pruefen(pfad: pfad).get())
    }

    @MainActor private func aufbau() throws -> (t: URL, q: URL, z: URL, a: Auftrag, v: VerlaufSpeicher) {
        let t = try temp()
        let q = t.appendingPathComponent("q"), z = t.appendingPathComponent("z")
        try schreibe("alt-im-backup", z.appendingPathComponent("a/b.txt"))
        try schreibe("tief", z.appendingPathComponent("a/sub/c.txt"))
        try schreibe("stern", z.appendingPathComponent("[x]*/y?.txt"))
        try schreibe("nicht-gewaehlt", z.appendingPathComponent("rest.txt"))
        try fm.createDirectory(at: q, withIntermediateDirectories: true)
        return (t, q, z, Auftrag(name: "W", quelle: q.path, ziel: z.path), VerlaufSpeicher(basis: t.appendingPathComponent("app")))
    }

    @MainActor @Test func inNeuenOrdnerMitSonderzeichenOhneWildcardsUndDieVorschauKopiertNichts() async throws {
        let b = try aufbau(); defer { try? fm.removeItem(at: b.t) }
        let info = try await rsync()
        let s = WiederherstellenSteuerung(sperreOrdner: b.t, verlauf: b.v)
        s.waehle(b.a)
        #expect(s.staende.count == 1 && s.stand != nil)
        #expect(Set(s.eintraege.map(\.name)) == ["a", "[x]*", "rest.txt"])
        s.auswahl = ["a", "[x]*/y?.txt"]
        let basis = b.t.appendingPathComponent("raus"); try fm.createDirectory(at: basis, withIntermediateDirectories: true)
        s.neuerOrdnerBasis = basis
        s.vorschau(rsync: info); try await laufe(s)
        #expect(s.vorschauGueltig && s.runner.zaehler[.neu] ?? 0 >= 3)
        #expect((try fm.contentsOfDirectory(atPath: basis.path)).isEmpty)          // Vorschau kopiert nichts
        s.wiederherstellen(rsync: info); try await laufe(s)
        #expect(s.ergebnisText != nil && s.meldung == nil)
        let ziele = try fm.contentsOfDirectory(atPath: basis.path)
        #expect(ziele.count == 1 && ziele[0].hasPrefix("Wiederhergestellt "))
        let r = basis.appendingPathComponent(ziele[0])
        #expect(try String(contentsOf: r.appendingPathComponent("a/b.txt"), encoding: .utf8) == "alt-im-backup")
        #expect(try String(contentsOf: r.appendingPathComponent("a/sub/c.txt"), encoding: .utf8) == "tief")
        #expect(try String(contentsOf: r.appendingPathComponent("[x]*/y?.txt"), encoding: .utf8) == "stern")
        #expect(!fm.fileExists(atPath: r.appendingPathComponent("rest.txt").path))
        // Das Backup bleibt unverändert, der Verlauf kennt den Lauf.
        #expect(try String(contentsOf: b.z.appendingPathComponent("rest.txt"), encoding: .utf8) == "nicht-gewaehlt")
        let e = try #require(b.v.lade().first)
        #expect(e.art == .wiederherstellen && e.ergebnis == .ok && e.stand == Wiederherstellen.aktuellName)
    }

    @MainActor @Test func anDenAltenOrtBrauchtDasWortUeberschreibtMitSicherungUndLoeschtNichts() async throws {
        let b = try aufbau(); defer { try? fm.removeItem(at: b.t) }
        try schreibe("neuere-fassung", b.q.appendingPathComponent("a/b.txt"))
        try schreibe("nur-in-quelle", b.q.appendingPathComponent("a/extra.txt"))
        let info = try await rsync()
        let s = WiederherstellenSteuerung(sperreOrdner: b.t, verlauf: nil)
        s.waehle(b.a); s.zielArt = .altOrt; s.auswahl = ["a"]
        s.vorschau(rsync: info); try await laufe(s)
        #expect(s.vorschauGueltig && s.runner.zaehler[.geaendert] == 1)
        #expect(try String(contentsOf: b.q.appendingPathComponent("a/b.txt"), encoding: .utf8) == "neuere-fassung")   // noch nichts passiert
        s.wiederherstellen(rsync: info)
        #expect(!s.laeuft)                                // ohne Wort startet nichts
        s.wort = WiederherstellenSteuerung.bestaetigungswort
        s.wiederherstellen(rsync: info); try await laufe(s)
        #expect(try String(contentsOf: b.q.appendingPathComponent("a/b.txt"), encoding: .utf8) == "alt-im-backup")
        #expect(fm.fileExists(atPath: b.q.appendingPathComponent("a/extra.txt").path))      // nichts gelöscht
        let sicher = b.q.appendingPathComponent(Ausnahmen.ueberschrieben)
        let stempel = try #require(try fm.contentsOfDirectory(atPath: sicher.path).first)
        #expect(try String(contentsOf: sicher.appendingPathComponent(stempel + "/a/b.txt"), encoding: .utf8) == "neuere-fassung")
    }

    @MainActor @Test func zielImBackupWirdAbgelehntUndNichtsStartet() async throws {
        let b = try aufbau(); defer { try? fm.removeItem(at: b.t) }
        let info = try await rsync()
        let s = WiederherstellenSteuerung(sperreOrdner: b.t, verlauf: nil)
        s.waehle(b.a); s.auswahl = ["a"]; s.neuerOrdnerBasis = b.z.appendingPathComponent("a")
        s.vorschau(rsync: info)
        #expect(!s.laeuft && s.meldung != nil && !s.vorschauGueltig)
    }

    @MainActor @Test func mitStaendenWerdenDieStaendeAngebotenUndGeleseneStaendeBleiben() async throws {
        let t = try temp(); defer { try? fm.removeItem(at: t) }
        let z = t.appendingPathComponent("z")
        for (n, inhalt) in [("2026-12-01_030000Z", "alt"), ("2026-12-02_030000Z", "neu")] {
            try schreibe(inhalt, Staende.staendeOrdner(ziel: z.path).appendingPathComponent(n + "/f.txt"))
        }
        var a = Auftrag(name: "S", quelle: t.appendingPathComponent("q").path, ziel: z.path); a.modus = .staende
        let info = try await rsync()
        let s = WiederherstellenSteuerung(sperreOrdner: t, verlauf: nil)
        s.waehle(a)
        #expect(s.staende.map(\.name) == ["2026-12-02_030000Z", "2026-12-01_030000Z"])
        s.waehleStand(s.staende[1])
        #expect(s.eintraege.map(\.name) == ["f.txt"])
        s.auswahl = ["f.txt"]
        let basis = t.appendingPathComponent("raus"); try fm.createDirectory(at: basis, withIntermediateDirectories: true)
        s.neuerOrdnerBasis = basis
        s.vorschau(rsync: info); try await laufe(s)
        s.wiederherstellen(rsync: info); try await laufe(s)
        let r = basis.appendingPathComponent(try #require(try fm.contentsOfDirectory(atPath: basis.path).first))
        #expect(try String(contentsOf: r.appendingPathComponent("f.txt"), encoding: .utf8) == "alt")
        #expect(Staende.liste(ziel: z.path).count == 2)
    }
}
