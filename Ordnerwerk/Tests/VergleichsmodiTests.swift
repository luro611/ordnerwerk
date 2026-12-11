import Testing
import Foundation
@testable import Ordnerwerk

private func eingabe(pruefsumme: Bool = false, zeittoleranz: Bool = false) -> RsyncArguments.Eingabe {
    .init(quelle: "/q", ziel: "/z", ausnahmen: [], papierkorbStempel: "T", pruefsumme: pruefsumme, zeittoleranz: zeittoleranz)
}

@Suite struct VergleichsmodiTests {
    @Test func standardHatKeineExtraOptionen() throws {
        for m in [RsyncArguments.Modus.vergleich, .kopie, .exakteKopie(maxLoeschungen: 3)] {
            let a = try RsyncArguments.bauen(m, eingabe())
            #expect(!a.contains("--checksum"))
            #expect(!a.contains { $0.hasPrefix("--modify-window") })
        }
    }

    @Test func pruefsummeUndZeittoleranzInAllenModi() throws {
        for m in [RsyncArguments.Modus.vergleich, .kopie, .exakteKopie(maxLoeschungen: 3)] {
            let a = try RsyncArguments.bauen(m, eingabe(pruefsumme: true, zeittoleranz: true))
            #expect(a.contains("--checksum"))
            #expect(a.contains("--modify-window=2"))
        }
    }

    @Test func nurPruefsumme() throws {
        let a = try RsyncArguments.bauen(.vergleich, eingabe(pruefsumme: true))
        #expect(a.contains("--checksum") && !a.contains("--modify-window=2"))
    }

    @Test func alterAuftragOhneFelderLaedtMitAus() throws {
        let json = #"{"id":"6F0C5F0E-1B55-4E6B-9C55-0C3C2F1A9A11","name":"alt","quelle":"/q","ziel":"/z"}"#
        let a = try JSONDecoder().decode(Auftrag.self, from: Data(json.utf8))
        #expect(!a.pruefsumme && !a.zeittoleranz)
        #expect(a.vergleichsKennung == "")
    }

    @Test func auftragBehaeltOptionenBeimSpeichern() throws {
        let a = Auftrag(name: "x", pruefsumme: true, zeittoleranz: true)
        let b = try JSONDecoder().decode(Auftrag.self, from: JSONEncoder().encode(a))
        #expect(b.pruefsumme && b.zeittoleranz)
        #expect(b.vergleichsKennung == "cw")
    }

    @Test func andereOptionenMachenDenVergleichUngueltig() {
        let rsync = RsyncInfo(pfad: "/x", versionsZeile: "", art: .rsync)
        let id = UUID()
        func schluessel(_ k: String) -> VergleichsSchluessel {
            .erstellen(auftragsID: id, quelle: "/q", ziel: "/z", ausnahmen: [], rsync: rsync, vergleichsart: k)
        }
        #expect(schluessel("") == schluessel(""))
        #expect(schluessel("") != schluessel("c"))
        #expect(schluessel("c") != schluessel("cw"))
    }
}

@Suite @MainActor struct ZielWaechterTests {
    private func tempOrdner() throws -> URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("zw-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    @Test func zielNochDaBrauchtOrdnerUndMarkierung() throws {
        let u = try tempOrdner(); defer { try? FileManager.default.removeItem(at: u) }
        #expect(!ZielWaechter.zielNochDa(u.path))
        try Notbremse.markiere(ziel: u.path, auftragsID: UUID())
        #expect(ZielWaechter.zielNochDa(u.path))
        try FileManager.default.removeItem(at: u)
        #expect(!ZielWaechter.zielNochDa(u.path))
    }

    @Test func verschwundenesZielBrichtLaufAb() async throws {
        let u = try tempOrdner(); defer { try? FileManager.default.removeItem(at: u) }
        try Notbremse.markiere(ziel: u.path, auftragsID: UUID())
        let runner = RsyncRunner()
        runner.starte(rsync: RsyncInfo(pfad: "/bin/sleep", versionsZeile: "", art: .openrsync), argumente: ["30"])
        #expect(runner.laeuft)
        let w = ZielWaechter()
        w.starte(ziel: u.path, runner: runner, takt: .milliseconds(100))
        try FileManager.default.removeItem(at: u)   // „Platte abgezogen“
        for _ in 0..<50 where runner.laeuft { try await Task.sleep(for: .milliseconds(100)) }
        #expect(!runner.laeuft)
        #expect(w.verloren)
        #expect(runner.zustand == .abgebrochen)
    }

    @Test func vorhandenesZielLaesstLaufInRuhe() async throws {
        let u = try tempOrdner(); defer { try? FileManager.default.removeItem(at: u) }
        try Notbremse.markiere(ziel: u.path, auftragsID: UUID())
        let runner = RsyncRunner()
        runner.starte(rsync: RsyncInfo(pfad: "/bin/sleep", versionsZeile: "", art: .openrsync), argumente: ["1"])
        let w = ZielWaechter()
        w.starte(ziel: u.path, runner: runner, takt: .milliseconds(100))
        for _ in 0..<60 where runner.laeuft { try await Task.sleep(for: .milliseconds(100)) }
        #expect(!w.verloren)
        #expect(runner.zustand == .fertig)
    }
}
