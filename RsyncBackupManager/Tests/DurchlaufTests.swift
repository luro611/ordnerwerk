import Testing
import Foundation
@testable import rsync_Backup_Manager

/// Echte Läufe in Temp-Ordnern, mit dem mitgelieferten rsync und den rsync-Programmen dieses Macs.
@MainActor @Suite struct DurchlaufTests {
    nonisolated static let programme: [String] =
        (Bundle.main.url(forResource: "rsync", withExtension: nil).map { [$0.path] } ?? [])
        + ["/opt/homebrew/bin/rsync", "/usr/bin/rsync"]

    private func info(_ pfad: String) async throws -> RsyncInfo {
        try #require(try? await RsyncLocator.pruefen(pfad: pfad).get())
    }

    private func laufen(_ runner: RsyncRunner, _ rsync: RsyncInfo, _ modus: RsyncArguments.Modus,
                        q: URL, z: URL, ausnahmen: [String] = []) async throws -> Int32 {
        let args = try RsyncArguments.bauen(modus, .init(quelle: q.path, ziel: z.path, ausnahmen: ausnahmen,
                                                         gesamtfortschritt: rsync.kannGesamtfortschritt, art: rsync.art,
                                                         papierkorbStempel: "T1"))
        runner.starte(rsync: rsync, argumente: args)
        for _ in 0..<400 where runner.laeuft { try await Task.sleep(for: .milliseconds(50)) }
        return try #require(runner.exitCode)
    }

    private func aufbau() throws -> (q: URL, z: URL) {
        let fm = FileManager.default
        let t = fm.temporaryDirectory.appendingPathComponent("rbm-dl-\(UUID().uuidString)")
        let q = t.appendingPathComponent("q"), z = t.appendingPathComponent("z")
        try fm.createDirectory(at: q.appendingPathComponent("sub"), withIntermediateDirectories: true)
        try fm.createDirectory(at: z.appendingPathComponent("alt"), withIntermediateDirectories: true)
        try "neu".write(to: q.appendingPathComponent("neu.txt"), atomically: true, encoding: .utf8)
        try "a".write(to: q.appendingPathComponent("ge.txt"), atomically: true, encoding: .utf8)
        try "n".write(to: q.appendingPathComponent("sub/n.txt"), atomically: true, encoding: .utf8)
        try "bb".write(to: z.appendingPathComponent("ge.txt"), atomically: true, encoding: .utf8)
        try "x".write(to: z.appendingPathComponent("alt/o.txt"), atomically: true, encoding: .utf8)
        try "x".write(to: z.appendingPathComponent(" Leer ü.txt"), atomically: true, encoding: .utf8)
        try "x".write(to: q.appendingPathComponent(".DS_Store"), atomically: true, encoding: .utf8)
        try "x".write(to: z.appendingPathComponent(".DS_Store"), atomically: true, encoding: .utf8)
        return (q, z)
    }

    private func existiert(_ u: URL) -> Bool { FileManager.default.fileExists(atPath: u.path) }

    @Test(arguments: programme)
    func vergleichKopieExakteKopie(_ pfad: String) async throws {
        let rsync = try await info(pfad)
        let (q, z) = try aufbau()
        let runner = RsyncRunner()
        let ausn = Ausnahmen.standard

        // 1. Vergleich ändert nichts
        #expect(try await laufen(runner, rsync, .vergleich, q: q, z: z, ausnahmen: ausn) == 0)
        func pfade(_ s: VergleichsEintrag.Zustand) -> Set<String> { Set(runner.eintraege.filter { $0.zustand == s }.map(\.pfad)) }
        #expect(pfade(.neu).isSuperset(of: ["neu.txt", "sub/n.txt"]))
        #expect(pfade(.geaendert) == ["ge.txt"])
        #expect(pfade(.nurImZiel) == ["alt/o.txt", "alt", " Leer ü.txt"])
        #expect(!existiert(z.appendingPathComponent("neu.txt")))
        #expect(existiert(z.appendingPathComponent("alt/o.txt")))
        let loeschungen = pfade(.nurImZiel).count

        // 2. Kopieren: lässt „nur im Ziel“ stehen, sichert Überschriebenes
        try Notbremse.markiere(ziel: z.path, auftragsID: UUID())
        #expect(try await laufen(runner, rsync, .kopie, q: q, z: z, ausnahmen: ausn) == 0)
        #expect(existiert(z.appendingPathComponent("neu.txt")))
        #expect(existiert(z.appendingPathComponent("alt/o.txt")))
        #expect(try String(contentsOf: z.appendingPathComponent("ge.txt"), encoding: .utf8) == "a")
        #expect(try String(contentsOf: z.appendingPathComponent(".rbm-papierkorb/T1/ge.txt"), encoding: .utf8) == "bb")

        if rsync.art == .openrsync {
            // Altes macOS-rsync: Exakte Kopie wird verweigert (es würde --delete mit --backup verschlucken).
            #expect(throws: RsyncArguments.Fehler.exakteKopieBrauchtRsync3) {
                try RsyncArguments.bauen(.exakteKopie(maxLoeschungen: 1), .init(quelle: q.path, ziel: z.path, ausnahmen: [], art: .openrsync, papierkorbStempel: "T"))
            }
            return
        }

        // 3. max-delete zu klein: Abbruch (25), Ziel behält seine Dateien
        #expect(try await laufen(runner, rsync, .exakteKopie(maxLoeschungen: 1), q: q, z: z, ausnahmen: ausn) == 25)
        #expect(existiert(z.appendingPathComponent(" Leer ü.txt")) || existiert(z.appendingPathComponent("alt/o.txt")))

        // 4. Exakte Kopie mit der Zahl aus dem Vergleich
        #expect(try await laufen(runner, rsync, .vergleich, q: q, z: z, ausnahmen: ausn) == 0)
        let n = runner.eintraege.filter { $0.zustand == .nurImZiel }.count
        #expect(n >= 1 && n <= loeschungen)
        #expect(try await laufen(runner, rsync, .exakteKopie(maxLoeschungen: n), q: q, z: z, ausnahmen: ausn) == 0)
        #expect(!existiert(z.appendingPathComponent("alt")))
        #expect(!existiert(z.appendingPathComponent(" Leer ü.txt")))
        #expect(existiert(z.appendingPathComponent(".DS_Store")), "Ausnahmen werden nie gelöscht")
        #expect(existiert(z.appendingPathComponent(Ausnahmen.markierung)), "Markierung bleibt")
        #expect(existiert(z.appendingPathComponent(".rbm-papierkorb")), "Papierkorb bleibt")

        // 5. Nach der Exakten Kopie gibt es nichts mehr zu tun
        #expect(try await laufen(runner, rsync, .vergleich, q: q, z: z, ausnahmen: ausn) == 0)
        #expect(runner.eintraege.filter { $0.zustand != .nurEigenschaften }.isEmpty)
    }

    @Test(arguments: programme)
    func papierkorbUeberstehtZweitenLauf(_ pfad: String) async throws {
        let rsync = try await info(pfad)
        guard rsync.art == .rsync else { return }   // openrsync: keine Exakte Kopie
        let (q, z) = try aufbau()
        let runner = RsyncRunner()
        try Notbremse.markiere(ziel: z.path, auftragsID: UUID())
        _ = try await laufen(runner, rsync, .exakteKopie(maxLoeschungen: 5), q: q, z: z)
        #expect(existiert(z.appendingPathComponent(".rbm-papierkorb/T1")))
        let args = try RsyncArguments.bauen(.exakteKopie(maxLoeschungen: 5), .init(quelle: q.path, ziel: z.path, ausnahmen: [], papierkorbStempel: "T2"))
        runner.starte(rsync: rsync, argumente: args)
        for _ in 0..<200 where runner.laeuft { try await Task.sleep(for: .milliseconds(50)) }
        #expect(existiert(z.appendingPathComponent(".rbm-papierkorb/T1")), "alter Papierkorb darf nicht gelöscht werden")
    }

    @Test(arguments: programme)
    func nichtLesbareQuelleLiefertFehlercode(_ pfad: String) async throws {
        let rsync = try await info(pfad)
        let (q, z) = try aufbau()
        let sperre = q.appendingPathComponent("sub")
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: sperre.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: sperre.path) }
        let runner = RsyncRunner()
        let code = try await laufen(runner, rsync, .vergleich, q: q, z: z)
        #expect(code != 0, "Vergleich mit Fehler darf nicht als sauber gelten")
        let stand = VergleichsStand(schluessel: VergleichsSchluessel(auftragsID: UUID(), quelle: "a", ziel: "b", ausnahmen: [], rsyncPfad: pfad, rsyncArt: rsync.art, quelleVolume: nil, zielVolume: nil),
                                    zeitpunkt: Date(), exitCode: code, loeschPfade: [])
        #expect(!stand.istGueltig(fuer: stand.schluessel))
    }

    /// Abbruch mitten in der Exakten Kopie: Wegen `--delete-delay` wird erst am Ende gelöscht,
    /// ein früher Abbruch lässt alles „nur im Ziel“ stehen.
    @Test func abbruchMitteninExakterKopieLoeschtNichts() async throws {
        let rsync = try await info("/opt/homebrew/bin/rsync")
        let (q, z) = try aufbau()
        // Große (dünn besetzte) Datei, damit der Lauf lange genug dauert, um ihn abzubrechen.
        let gross = q.appendingPathComponent("gross.bin")
        FileManager.default.createFile(atPath: gross.path, contents: nil)
        let h = try FileHandle(forWritingTo: gross)
        try h.truncate(atOffset: 4_000_000_000)
        try h.close()
        try Notbremse.markiere(ziel: z.path, auftragsID: UUID())
        let runner = RsyncRunner()
        let args = try RsyncArguments.bauen(.exakteKopie(maxLoeschungen: 5), .init(
            quelle: q.path, ziel: z.path, ausnahmen: Ausnahmen.standard,
            gesamtfortschritt: rsync.kannGesamtfortschritt, art: rsync.art, papierkorbStempel: "T1"))
        runner.starte(rsync: rsync, argumente: args)
        try await Task.sleep(for: .milliseconds(300))
        runner.abbrechen()
        for _ in 0..<200 where runner.laeuft { try await Task.sleep(for: .milliseconds(50)) }
        #expect(runner.zustand == .abgebrochen, "Der Lauf war zu schnell fertig, Test nicht aussagekräftig")
        #expect(existiert(z.appendingPathComponent("alt/o.txt")))
        #expect(existiert(z.appendingPathComponent(" Leer ü.txt")))
        try? FileManager.default.removeItem(at: q.deletingLastPathComponent())
    }
}
