import Testing
import Foundation
@testable import Spiegelwerk

/// Große Mengen: Die Liste darf bei 100.000 Einträgen nicht zum Engpass werden.
@MainActor @Suite struct TempoTests {
    private func eintraege(_ n: Int) -> [VergleichsEintrag] {
        (0..<n).map { i in
            VergleichsEintrag(id: i, zustand: i % 10 == 0 ? .geaendert : .neu, art: .datei,
                              pfad: "Ordner \((i * 7919) % 997)/Unterordner \(i % 31)/Datei \(i).txt", groesse: Int64(i % 5000))
        }
    }

    @Test func aufbereitenNach100000EintraegenIstSchnell() {
        let alle = eintraege(100_000)
        let start = ContinuousClock.now
        let nachPfad = EintragsListe.aufbereiten(alle, zustand: .neu, suche: "", nachGroesse: false)
        let nachGroesse = EintragsListe.aufbereiten(alle, zustand: .neu, suche: "", nachGroesse: true)
        let gesucht = EintragsListe.aufbereiten(alle, zustand: .neu, suche: "UNTERORDNER 5/", nachGroesse: false)
        let dauer = start.duration(to: .now)
        #expect(nachPfad.count == 90_000)
        #expect(nachGroesse.first!.groesse! >= nachGroesse.last!.groesse!)
        #expect(!gesucht.isEmpty && gesucht.allSatisfy { $0.pfad.lowercased().contains("unterordner 5/") })
        #expect(zip(nachPfad, nachPfad.dropFirst()).allSatisfy { $0.pfad.lowercased() <= $1.pfad.lowercased() })
        #expect(dauer < .seconds(5), "Aufbereiten dauerte \(dauer)")
    }

    @Test func zwischenspeicherRechnetNurBeiAenderung() {
        let alle = eintraege(1000)
        let speicher = ListenZwischenspeicher()
        var aufrufe = 0
        let k = ListenZwischenspeicher.Schluessel(stand: 1, zustand: .neu, suche: "", nachGroesse: false)
        _ = speicher.liste(k) { aufrufe += 1; return alle }
        _ = speicher.liste(k) { aufrufe += 1; return alle }
        #expect(aufrufe == 1)
        var k2 = k; k2.stand = 2
        _ = speicher.liste(k2) { aufrufe += 1; return alle }
        #expect(aufrufe == 2)
    }

    @Test func vergleichVon50000DateienMitRsyncDauertKurz() async throws {
        let fm = FileManager.default
        let t = fm.temporaryDirectory.appendingPathComponent("rbm-tempo-\(UUID().uuidString)")
        let q = t.appendingPathComponent("q"), z = t.appendingPathComponent("z")
        try fm.createDirectory(at: z, withIntermediateDirectories: true)
        for a in 0..<100 {
            for b in 0..<5 {
                let d = q.appendingPathComponent("d\(a)/s\(b)")
                try fm.createDirectory(at: d, withIntermediateDirectories: true)
                for c in 0..<100 { fm.createFile(atPath: d.appendingPathComponent("f\(c).txt").path, contents: Data("x".utf8)) }
            }
        }
        defer { try? fm.removeItem(at: t) }
        let info = try await RsyncLocator.pruefen(pfad: try #require(RsyncLocator.mitgeliefertPfad)).get()
        let args = try RsyncArguments.bauen(.vergleich, .init(quelle: q.path, ziel: z.path, ausnahmen: [],
                                                              gesamtfortschritt: false, art: info.art, papierkorbStempel: "T"))
        let runner = RsyncRunner()
        let start = ContinuousClock.now
        runner.starte(rsync: info, argumente: args)
        while runner.laeuft { try await Task.sleep(for: .milliseconds(20)) }
        let lauf = start.duration(to: .now)
        #expect(runner.exitCode == 0)
        #expect(runner.eintraege.count >= 50_000)
        let l0 = ContinuousClock.now
        let liste = EintragsListe.aufbereiten(runner.eintraege, zustand: .neu, suche: "", nachGroesse: false)
        let liste_dauer = l0.duration(to: .now)
        #expect(liste.count >= 50_000)
        #expect(lauf < .seconds(30), "Lauf dauerte \(lauf)")
        #expect(liste_dauer < .seconds(3), "Liste dauerte \(liste_dauer)")
    }
}
