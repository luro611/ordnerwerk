import Testing
import Foundation
@testable import Ordnerwerk

@Suite struct StaendeTests {
    private let fm = FileManager.default

    private func temp() throws -> URL {
        let t = fm.temporaryDirectory.appendingPathComponent("rbm-st-\(UUID().uuidString)")
        try fm.createDirectory(at: t, withIntermediateDirectories: true)
        return t
    }

    private func inode(_ u: URL) -> UInt64? {
        var st = stat(); return lstat(u.path, &st) == 0 ? UInt64(st.st_ino) : nil
    }

    @Test func listeNimmtNurFertigeStempelOrdnerNeuesteZuerst() throws {
        let t = try temp(); defer { try? fm.removeItem(at: t) }
        let basis = Staende.staendeOrdner(ziel: t.path)
        for n in ["2026-12-01_030000Z", "2026-12-03_030000Z", "2026-12-02_030000Z", "laufend.unfertig", "irgendwas", "2026-13-99_999999Z"] {
            try fm.createDirectory(at: basis.appendingPathComponent(n), withIntermediateDirectories: true)
        }
        try "x".write(to: basis.appendingPathComponent("2026-12-04_030000Z"), atomically: true, encoding: .utf8)   // Datei, kein Ordner
        try fm.createSymbolicLink(at: basis.appendingPathComponent("2026-12-05_030000Z"), withDestinationURL: t)  // Link
        #expect(Staende.liste(ziel: t.path).map(\.name) == ["2026-12-03_030000Z", "2026-12-02_030000Z", "2026-12-01_030000Z"])
        #expect(Staende.neuester(ziel: t.path)?.name == "2026-12-03_030000Z")
    }

    @Test func hardlinkTestGelingtUndHinterlaesstNichts() throws {
        let t = try temp(); defer { try? fm.removeItem(at: t) }
        #expect(Staende.hardlinksMoeglich(ziel: t.path))
        #expect(Staende.hardlinksMoeglich(ziel: t.appendingPathComponent("gibt/es/noch/nicht").path))   // nächster vorhandener Ordner
        #expect((try fm.contentsOfDirectory(atPath: t.path)).isEmpty)
    }

    @Test func standWirdAuchFertigWennDasLaufwerkKeinRenameExclKennt() throws {
        let t = try temp(); defer { try? fm.removeItem(at: t) }
        try fm.createDirectory(at: Staende.unfertigURL(ziel: t.path), withIntermediateDirectories: true)
        let name = Staende.abschliessen(ziel: t.path, exklusiv: { _, _ in errno = ENOTSUP; return -1 })
        #expect(name != nil && Staende.neuester(ziel: t.path)?.name == name)
        #expect(!fm.fileExists(atPath: Staende.unfertigURL(ziel: t.path).path))
    }

    @Test func exakteKopieLaesstStaendeStehenAuchWennDieQuelleEinenOrdnerStaendeHat() async throws {
        let t = try temp(); defer { try? fm.removeItem(at: t) }
        let q = t.appendingPathComponent("q"), z = t.appendingPathComponent("z")
        try fm.createDirectory(at: q.appendingPathComponent("Staende"), withIntermediateDirectories: true)
        try Data("e".utf8).write(to: q.appendingPathComponent("Staende/eigene.txt"))
        let stand = z.appendingPathComponent("Staende/2026-01-01_000000Z/unter")
        try fm.createDirectory(at: stand, withIntermediateDirectories: true)
        try Data("s".utf8).write(to: stand.appendingPathComponent("a.txt"))
        let pfad = try #require(RsyncLocator.bevorzugterPfad())
        let rsync = try #require(try? await RsyncLocator.pruefen(pfad: pfad).get())
        let args = try RsyncArguments.bauen(.exakteKopie(maxLoeschungen: 100), RsyncArguments.Eingabe(
            quelle: q.path, ziel: z.path, ausnahmen: [], gesamtfortschritt: false, art: rsync.art, papierkorbStempel: "s"))
        let p = Process()
        p.executableURL = URL(fileURLWithPath: rsync.pfad); p.arguments = args
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        try p.run(); p.waitUntilExit()
        #expect(p.terminationStatus == 0)
        #expect(fm.fileExists(atPath: stand.appendingPathComponent("a.txt").path))
        #expect(fm.fileExists(atPath: z.appendingPathComponent("Staende/eigene.txt").path), "der eigene Ordner wird trotzdem gesichert")
    }

    @Test func abschliessenBenenntUmUndUeberschreibtNie() throws {
        let t = try temp(); defer { try? fm.removeItem(at: t) }
        #expect(Staende.abschliessen(ziel: t.path) == nil)   // nichts Unfertiges
        let jetzt = Date()
        let belegt = Staende.staendeOrdner(ziel: t.path).appendingPathComponent(Papierkorb.stempel(jetzt))
        try fm.createDirectory(at: belegt, withIntermediateDirectories: true)
        try "alt".write(to: belegt.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        try fm.createDirectory(at: Staende.unfertigURL(ziel: t.path), withIntermediateDirectories: true)
        try "neu".write(to: Staende.unfertigURL(ziel: t.path).appendingPathComponent("b.txt"), atomically: true, encoding: .utf8)
        let name = try #require(Staende.abschliessen(ziel: t.path, jetzt: jetzt))
        #expect(name != Papierkorb.stempel(jetzt) && Papierkorb.datum(vonName: name) != nil)
        #expect(try String(contentsOf: belegt.appendingPathComponent("a.txt"), encoding: .utf8) == "alt")
        #expect(fm.fileExists(atPath: Staende.staendeOrdner(ziel: t.path).appendingPathComponent(name + "/b.txt").path))
        #expect(!fm.fileExists(atPath: Staende.unfertigURL(ziel: t.path).path))
    }

    // MARK: Argumente

    private func eingabe(staende: Bool, link: String? = nil, art: RsyncInfo.Art = .rsync) -> RsyncArguments.Eingabe {
        RsyncArguments.Eingabe(quelle: "/q", ziel: "/z", ausnahmen: ["*.tmp"], gesamtfortschritt: false, art: art,
                               papierkorbStempel: "T", staende: staende, linkDest: link)
    }

    @Test func standKopieHatLinkDestAberWederLoeschenNochSicherung() throws {
        let a = try RsyncArguments.bauen(.kopie, eingabe(staende: true, link: "/z/Staende/S1"))
        #expect(a.contains("--link-dest=/z/Staende/S1"))
        #expect(!a.contains { $0.hasPrefix("--delete") || $0.hasPrefix("--backup") })
        #expect(a.contains("--exclude=/.Ordnerwerk-Ueberschrieben/") && a.contains("--exclude=*.tmp"))
        let ohne = try RsyncArguments.bauen(.kopie, eingabe(staende: true))
        #expect(!ohne.contains { $0.hasPrefix("--link-dest") })
    }

    @Test func standVergleichLoeschtNichtUndExakteKopieGibtEsNicht() throws {
        let v = try RsyncArguments.bauen(.vergleich, eingabe(staende: true))
        #expect(v.contains("--dry-run") && !v.contains { $0.hasPrefix("--delete") })
        #expect(throws: RsyncArguments.Fehler.exakteKopieNichtMitStaenden) {
            try RsyncArguments.bauen(.exakteKopie(maxLoeschungen: 3), eingabe(staende: true))
        }
    }

    @Test func spiegelSchuetztStaendeOrdnerVorDemLoeschen() throws {
        let v = try RsyncArguments.bauen(.vergleich, eingabe(staende: false))
        #expect(v.contains("--filter=P /Staende/"))
        let e = try RsyncArguments.bauen(.exakteKopie(maxLoeschungen: 3), eingabe(staende: false))
        #expect(e.contains("--filter=P /Staende/") && e.contains("--delete"))
        #expect(!(try RsyncArguments.bauen(.kopie, eingabe(staende: false))).contains("--filter=P /Staende/"))
    }

    @MainActor @Test func exakteKopieImSpiegelLoeschtDenStaendeOrdnerNicht() async throws {
        let t = try temp(); defer { try? fm.removeItem(at: t) }
        let q = t.appendingPathComponent("q"), z = t.appendingPathComponent("z")
        try fm.createDirectory(at: q, withIntermediateDirectories: true)
        try fm.createDirectory(at: Staende.staendeOrdner(ziel: z.path).appendingPathComponent("2026-12-01_030000Z"), withIntermediateDirectories: true)
        let stand = Staende.staendeOrdner(ziel: z.path).appendingPathComponent("2026-12-01_030000Z/wichtig.txt")
        try "w".write(to: stand, atomically: true, encoding: .utf8)
        try "x".write(to: z.appendingPathComponent("nur-im-ziel.txt"), atomically: true, encoding: .utf8)
        try "a".write(to: q.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        let pfad = try #require(Bundle.main.url(forResource: "rsync", withExtension: nil)?.path)
        let rsync = try #require(try? await RsyncLocator.pruefen(pfad: pfad).get())
        let args = try RsyncArguments.bauen(.exakteKopie(maxLoeschungen: 5), RsyncArguments.Eingabe(
            quelle: q.path, ziel: z.path, ausnahmen: [], gesamtfortschritt: false, art: rsync.art, papierkorbStempel: "T"))
        let runner = RsyncRunner()
        runner.starte(rsync: rsync, argumente: args)
        for _ in 0..<200 where runner.laeuft { try await Task.sleep(for: .milliseconds(50)) }
        #expect(runner.exitCode == 0)
        #expect(fm.fileExists(atPath: stand.path))                                  // Stände bleiben
        #expect(!fm.fileExists(atPath: z.appendingPathComponent("nur-im-ziel.txt").path))   // normaler Spiegel löscht
        #expect(fm.fileExists(atPath: z.appendingPathComponent("a.txt").path))
    }

    // MARK: Ganzer Ablauf

    @MainActor private func aufbau() throws -> (t: URL, q: URL, z: URL, a: Auftrag, s: AuftragsSpeicher, v: VerlaufSpeicher) {
        let t = try temp()
        let q = t.appendingPathComponent("q"), z = t.appendingPathComponent("z")
        try fm.createDirectory(at: q, withIntermediateDirectories: true)
        try fm.createDirectory(at: z, withIntermediateDirectories: true)
        try "unveraendert".write(to: q.appendingPathComponent("gleich.txt"), atomically: true, encoding: .utf8)
        try "v1".write(to: q.appendingPathComponent("aendert.txt"), atomically: true, encoding: .utf8)
        var a = Auftrag(name: "Stand", quelle: q.path, ziel: z.path); a.modus = .staende
        let s = AuftragsSpeicher(datei: t.appendingPathComponent("auftraege.json")); s.auftraege = [a]
        return (t, q, z, a, s, VerlaufSpeicher(basis: t.appendingPathComponent("app")))
    }

    @MainActor @Test func zweiLaeufeGebenZweiStaendeMitHardlinksFuerUnveraendertes() async throws {
        let b = try aufbau(); defer { try? fm.removeItem(at: b.t) }
        func lauf() async -> Int32 {
            await GeplanterLauf.ausfuehren(auftragID: b.a.id, ausloeser: .hand, speicher: b.s, verlauf: b.v, sperreOrdner: b.t, meldungen: false)
        }
        #expect(await lauf() == 0)
        try "v2 ist laenger".write(to: b.q.appendingPathComponent("aendert.txt"), atomically: true, encoding: .utf8)
        try "neu".write(to: b.q.appendingPathComponent("neu.txt"), atomically: true, encoding: .utf8)
        #expect(await lauf() == 0)

        let st = Staende.liste(ziel: b.z.path)
        #expect(st.count == 2)
        let (neu, alt) = (st[0], st[1])
        #expect(inode(neu.url.appendingPathComponent("gleich.txt")) == inode(alt.url.appendingPathComponent("gleich.txt")))
        #expect(inode(neu.url.appendingPathComponent("aendert.txt")) != inode(alt.url.appendingPathComponent("aendert.txt")))
        #expect(try String(contentsOf: alt.url.appendingPathComponent("aendert.txt"), encoding: .utf8) == "v1")
        #expect(try String(contentsOf: neu.url.appendingPathComponent("aendert.txt"), encoding: .utf8) == "v2 ist laenger")
        #expect(!fm.fileExists(atPath: alt.url.appendingPathComponent("neu.txt").path))
        #expect(fm.fileExists(atPath: neu.url.appendingPathComponent("neu.txt").path))
        #expect(!fm.fileExists(atPath: Staende.unfertigURL(ziel: b.z.path).path))
        // Nichts im Ziel außerhalb von Staende/ und den internen Dateien.
        #expect(Set(try fm.contentsOfDirectory(atPath: b.z.path)) == [Staende.ordnerName, Ausnahmen.markierung])
        let e = b.v.lade()
        #expect(e.count == 2 && e.allSatisfy { $0.ergebnis == .ok && $0.stand != nil })
        #expect(Set(e.compactMap(\.stand)) == Set(st.map(\.name)))
    }

    @MainActor @Test func steuerungVergleichtGegenNeuestenStandUndLegtKeinenAn() async throws {
        let b = try aufbau(); defer { try? fm.removeItem(at: b.t) }
        let pfad = try #require(Bundle.main.url(forResource: "rsync", withExtension: nil)?.path)
        let rsync = try #require(try? await RsyncLocator.pruefen(pfad: pfad).get())
        let s = VergleichsSteuerung(sperreOrdner: b.t, verlauf: nil)
        s.vergleichen(b.a, rsync: rsync)
        for _ in 0..<200 where s.laeuft { try await Task.sleep(for: .milliseconds(50)) }
        #expect(s.runner.zaehler[.neu] == 2)           // ohne Stand ist alles neu
        #expect(!fm.fileExists(atPath: Staende.staendeOrdner(ziel: b.z.path).path))   // Vergleich legt nichts an
        s.kopieren(b.a, rsync: rsync)
        for _ in 0..<200 where s.laeuft { try await Task.sleep(for: .milliseconds(50)) }
        #expect(s.kopieAbgeschlossen && s.letzterStand != nil)
        #expect(Staende.liste(ziel: b.z.path).map(\.name) == [s.letzterStand!])
        s.vergleichen(b.a, rsync: rsync)
        for _ in 0..<200 where s.laeuft { try await Task.sleep(for: .milliseconds(50)) }
        #expect((s.runner.zaehler[.neu] ?? 0) == 0 && (s.runner.zaehler[.geaendert] ?? 0) == 0)
        s.exakteKopie(b.a, rsync: rsync)
        #expect(s.meldung != nil && !s.laeuft)            // Exakte Kopie gibt es mit Ständen nicht
    }

    @MainActor @Test func zielOhneHardlinksStartetKeinenLauf() async throws {
        let b = try aufbau(); defer { try? fm.removeItem(at: b.t) }
        // Das Ziel ist eine Datei: kein Ordner, also auch kein Hardlink-Test möglich.
        let datei = b.t.appendingPathComponent("datei")
        try "x".write(to: datei, atomically: true, encoding: .utf8)
        var a = b.a; a.ziel = datei.path; b.s.auftraege = [a]
        let code = await GeplanterLauf.ausfuehren(auftragID: a.id, ausloeser: .hand, speicher: b.s, verlauf: b.v, sperreOrdner: b.t, meldungen: false)
        #expect(code == 1)
    }

    @Test func alterAuftragIstSpiegel() throws {
        let json = #"{"id":"6F4C0C9E-0000-4000-8000-000000000001","name":"Alt","quelle":"/a","ziel":"/b"}"#
        #expect(try JSONDecoder().decode(Auftrag.self, from: Data(json.utf8)).modus == .spiegel)
    }

    // MARK: Entfernen

    @Test func entfernenSchuetztDieNeuestenDreiUndFremdes() throws {
        let t = try temp(); defer { try? fm.removeItem(at: t) }
        let basis = Staende.staendeOrdner(ziel: t.path)
        let namen = (1...5).map { "2026-12-0\($0)_030000Z" }
        for n in namen {
            try fm.createDirectory(at: basis.appendingPathComponent(n), withIntermediateDirectories: true)
            try "x".write(to: basis.appendingPathComponent(n + "/f.txt"), atomically: true, encoding: .utf8)
        }
        let alle = Staende.liste(ziel: t.path)
        #expect(Staende.entfernbar(alle).map(\.name) == ["2026-12-02_030000Z", "2026-12-01_030000Z"])
        #expect(!Staende.entferne(alle[0], ziel: t.path))     // neuester
        #expect(!Staende.entferne(alle[2], ziel: t.path))     // dritter
        let falsch = Staende.Stand(name: "2026-12-01_030000Z", url: t.appendingPathComponent("2026-12-01_030000Z"), datum: nil)
        #expect(!Staende.entferne(falsch, ziel: t.path))      // nicht direkt in Staende/
        #expect(Staende.entferne(alle[4], ziel: t.path))
        #expect(!fm.fileExists(atPath: basis.appendingPathComponent("2026-12-01_030000Z").path))
        #expect(fm.fileExists(atPath: basis.appendingPathComponent("2026-12-02_030000Z/f.txt").path))
    }

    @Test func eigeneBytesZaehlenNurDateienMitEinemName() throws {
        let t = try temp(); defer { try? fm.removeItem(at: t) }
        let basis = Staende.staendeOrdner(ziel: t.path)
        let a = basis.appendingPathComponent("2026-12-01_030000Z"), b = basis.appendingPathComponent("2026-12-02_030000Z")
        try fm.createDirectory(at: a, withIntermediateDirectories: true); try fm.createDirectory(at: b, withIntermediateDirectories: true)
        try Data(count: 100_000).write(to: a.appendingPathComponent("gemeinsam"))
        try Data(count: 50_000).write(to: a.appendingPathComponent("nur-a"))
        try fm.linkItem(at: a.appendingPathComponent("gemeinsam"), to: b.appendingPathComponent("gemeinsam"))
        let mitB = Staende.eigeneBytes(Staende.Stand(name: "a", url: a, datum: nil))
        #expect(mitB >= 50_000 && mitB < 100_000)
    }
}
