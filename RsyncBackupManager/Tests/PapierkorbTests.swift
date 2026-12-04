import Testing
import Foundation
@testable import rsync_Backup_Manager

@Suite struct PapierkorbTests {
    let fm = FileManager.default

    /// Ziel mit Markierung und Papierkorb: Stände `alt` (vor 40 Tagen) und `neu` (jetzt).
    private func aufbau(id: UUID = UUID()) throws -> (t: URL, z: URL, id: UUID, alt: String, neu: String) {
        let t = fm.temporaryDirectory.appendingPathComponent("rbm-pk-\(UUID().uuidString)")
        let z = t.appendingPathComponent("ziel")
        try fm.createDirectory(at: z, withIntermediateDirectories: true)
        try Notbremse.markiere(ziel: z.path, auftragsID: id)
        let alt = Papierkorb.stempel(Date().addingTimeInterval(-40 * 86_400))
        let neu = Papierkorb.stempel()
        for n in [alt, neu] {
            let d = z.appendingPathComponent(".rbm-papierkorb/\(n)/sub")
            try fm.createDirectory(at: d, withIntermediateDirectories: true)
            try "daten".write(to: d.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        }
        return (t, z, id, alt, neu)
    }

    private func existiert(_ u: URL) -> Bool { fm.fileExists(atPath: u.path) }

    @Test func stempelWirdErkannt() {
        #expect(Papierkorb.datum(vonName: "2026-12-03_235000") != nil)
        #expect(Papierkorb.datum(vonName: "T1") == nil)
        #expect(Papierkorb.datum(vonName: "2026-12-03_2350") == nil)
        #expect(Papierkorb.datum(vonName: "../2026-12-03_235000") == nil)
        // Stempel der App selbst muss passen.
        #expect(Papierkorb.datum(vonName: Papierkorb.stempel()) != nil)
    }

    @Test func auflistenNurEchteStempelOrdner() throws {
        let a = try aufbau(); defer { try? fm.removeItem(at: a.t) }
        let pk = a.z.appendingPathComponent(".rbm-papierkorb")
        try "x".write(to: pk.appendingPathComponent("lose.txt"), atomically: true, encoding: .utf8)
        try fm.createDirectory(at: pk.appendingPathComponent("fremd"), withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: pk.appendingPathComponent("2020-01-01_000000"), withDestinationURL: a.t)
        let l = Papierkorb.auflisten(ziel: a.z.path)
        #expect(l.map(\.name) == [a.neu, a.alt])
        #expect(l.allSatisfy { $0.eintraege == 2 && $0.bytes > 0 })
    }

    @Test func aelterAlsLoeschtNurAlte() throws {
        let a = try aufbau(); defer { try? fm.removeItem(at: a.t) }
        let r = try Papierkorb.aufraeumen(ziel: a.z.path, auftragsID: a.id, aelterAlsTage: 30)
        #expect(r.geloescht == 1 && r.fehler.isEmpty)
        let pk = a.z.appendingPathComponent(".rbm-papierkorb")
        #expect(!existiert(pk.appendingPathComponent(a.alt)))
        #expect(existiert(pk.appendingPathComponent(a.neu)))
    }

    @Test func alleLoeschenLaesstZielUndMarkierungStehen() throws {
        let a = try aufbau(); defer { try? fm.removeItem(at: a.t) }
        try "wichtig".write(to: a.z.appendingPathComponent("daten.txt"), atomically: true, encoding: .utf8)
        let r = try Papierkorb.aufraeumen(ziel: a.z.path, auftragsID: a.id, aelterAlsTage: nil)
        #expect(r.geloescht == 2)
        #expect(Papierkorb.auflisten(ziel: a.z.path).isEmpty)
        #expect(existiert(a.z.appendingPathComponent("daten.txt")))
        #expect(existiert(a.z.appendingPathComponent(".rbm-ziel")))
    }

    @Test func ohnePassendeMarkierungKeinLoeschen() throws {
        let a = try aufbau(); defer { try? fm.removeItem(at: a.t) }
        #expect(throws: Papierkorb.Fehler.markierungFehlt) {
            try Papierkorb.aufraeumen(ziel: a.z.path, auftragsID: UUID(), aelterAlsTage: nil)
        }
        try fm.removeItem(at: a.z.appendingPathComponent(".rbm-ziel"))
        #expect(throws: Papierkorb.Fehler.markierungFehlt) {
            try Papierkorb.aufraeumen(ziel: a.z.path, auftragsID: a.id, aelterAlsTage: nil)
        }
        #expect(Papierkorb.auflisten(ziel: a.z.path).count == 2)
    }

    @Test func gesperrtesZielUndUngueltigerPfad() {
        #expect(throws: Papierkorb.Fehler.zielGesperrt) {
            try Papierkorb.aufraeumen(ziel: NSHomeDirectory(), auftragsID: UUID(), aelterAlsTage: nil)
        }
        #expect(throws: Papierkorb.Fehler.pfadUngueltig) {
            try Papierkorb.aufraeumen(ziel: "relativ/pfad", auftragsID: UUID(), aelterAlsTage: nil)
        }
    }

    @Test func linkImStandWirdNichtVerfolgt() throws {
        let a = try aufbau(); defer { try? fm.removeItem(at: a.t) }
        let fremd = a.t.appendingPathComponent("fremd")
        try fm.createDirectory(at: fremd, withIntermediateDirectories: true)
        try "bleibt".write(to: fremd.appendingPathComponent("x.txt"), atomically: true, encoding: .utf8)
        try fm.createSymbolicLink(at: a.z.appendingPathComponent(".rbm-papierkorb/\(a.alt)/link"), withDestinationURL: fremd)
        _ = try Papierkorb.aufraeumen(ziel: a.z.path, auftragsID: a.id, aelterAlsTage: nil)
        #expect(existiert(fremd.appendingPathComponent("x.txt")))
    }

    @Test func papierkorbAlsLinkWirdNichtGeleert() throws {
        let a = try aufbau(); defer { try? fm.removeItem(at: a.t) }
        let echt = a.t.appendingPathComponent("echt")
        try fm.moveItem(at: a.z.appendingPathComponent(".rbm-papierkorb"), to: echt)
        try fm.createSymbolicLink(at: a.z.appendingPathComponent(".rbm-papierkorb"), withDestinationURL: echt)
        #expect(Papierkorb.auflisten(ziel: a.z.path).isEmpty)
        #expect(throws: Papierkorb.Fehler.keinOrdner) {
            try Papierkorb.aufraeumen(ziel: a.z.path, auftragsID: a.id, aelterAlsTage: nil)
        }
        #expect(existiert(echt.appendingPathComponent(a.alt)))
    }

    @Test func schreibgeschuetzterOrdnerWirdTrotzdemEntfernt() throws {
        let a = try aufbau(); defer { try? fm.removeItem(at: a.t) }
        let sub = a.z.appendingPathComponent(".rbm-papierkorb/\(a.alt)/sub")
        try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: sub.path)
        let r = try Papierkorb.aufraeumen(ziel: a.z.path, auftragsID: a.id, aelterAlsTage: 30)
        #expect(r.geloescht == 1 && r.fehler.isEmpty)
    }

    @Test func stempelUtcUndAltesLokalesFormat() {
        let d = Date(timeIntervalSince1970: 1_800_000_000)
        let s = Papierkorb.stempel(d)
        #expect(s.hasSuffix("Z") && s.count == 18)
        #expect(Papierkorb.datum(vonName: s) == d)
        // Altes Format ohne „Z“ (lokale Zeit) wird weiter gelesen.
        #expect(Papierkorb.datum(vonName: "2026-12-03_235000") != nil)
        // Kein echtes Datum.
        #expect(Papierkorb.datum(vonName: "2026-13-45_996099") == nil)
        #expect(Papierkorb.datum(vonName: "2026-13-45_996099Z") == nil)
        #expect(Papierkorb.datum(vonName: "2026-12-03_235000ZZ") == nil)
    }

    @Test func altersgrenzeUndZukunft() throws {
        let a = try aufbau(); defer { try? fm.removeItem(at: a.t) }
        let jetzt = Date()
        let pk = a.z.appendingPathComponent(".rbm-papierkorb")
        let zukunft = Papierkorb.stempel(jetzt.addingTimeInterval(10 * 86_400))
        let knapp = Papierkorb.stempel(jetzt.addingTimeInterval(-6.9 * 86_400))
        let gerade = Papierkorb.stempel(jetzt.addingTimeInterval(-7.1 * 86_400))
        for n in [zukunft, knapp, gerade] { try fm.createDirectory(at: pk.appendingPathComponent(n), withIntermediateDirectories: true) }
        _ = try Papierkorb.aufraeumen(ziel: a.z.path, auftragsID: a.id, aelterAlsTage: 7, jetzt: jetzt)
        #expect(existiert(pk.appendingPathComponent(zukunft)))
        #expect(existiert(pk.appendingPathComponent(knapp)))
        #expect(!existiert(pk.appendingPathComponent(gerade)))
        #expect(!existiert(pk.appendingPathComponent(a.alt)))
    }

    @Test func nurBestaetigteStaendeWerdenGeloescht() throws {
        let a = try aufbau(); defer { try? fm.removeItem(at: a.t) }
        let r = try Papierkorb.aufraeumen(ziel: a.z.path, auftragsID: a.id, aelterAlsTage: nil, nurNamen: [a.alt])
        #expect(r.geloescht == 1)
        let pk = a.z.appendingPathComponent(".rbm-papierkorb")
        #expect(!existiert(pk.appendingPathComponent(a.alt)))
        #expect(existiert(pk.appendingPathComponent(a.neu)))
    }

    @Test func markierungAlsLinkOderHardlink() throws {
        let a = try aufbau(); defer { try? fm.removeItem(at: a.t) }
        // Hardlinks im Stand: Löschen entfernt nur den Namen, die Datei außerhalb bleibt.
        let aussen = a.t.appendingPathComponent("aussen.txt")
        try "bleibt".write(to: aussen, atomically: true, encoding: .utf8)
        try fm.linkItem(at: aussen, to: a.z.appendingPathComponent(".rbm-papierkorb/\(a.alt)/hart.txt"))
        _ = try Papierkorb.aufraeumen(ziel: a.z.path, auftragsID: a.id, aelterAlsTage: nil)
        #expect(try String(contentsOf: aussen, encoding: .utf8) == "bleibt")
    }

    @Test func schreibschutzAmLinkZielBleibtUnveraendert() throws {
        let a = try aufbau(); defer { try? fm.removeItem(at: a.t) }
        let fremd = a.t.appendingPathComponent("fremd")
        try fm.createDirectory(at: fremd, withIntermediateDirectories: true)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: fremd.path)
        try fm.createSymbolicLink(at: a.z.appendingPathComponent(".rbm-papierkorb/\(a.alt)/sub/link"), withDestinationURL: fremd)
        _ = try Papierkorb.aufraeumen(ziel: a.z.path, auftragsID: a.id, aelterAlsTage: nil)
        let rechte = try fm.attributesOfItem(atPath: fremd.path)[.posixPermissions] as? Int
        #expect(rechte == 0o700)
    }

    @Test func zielErreichbar() throws {
        let a = try aufbau(); defer { try? fm.removeItem(at: a.t) }
        #expect(Papierkorb.zielErreichbar(a.z.path))
        #expect(!Papierkorb.zielErreichbar(a.t.appendingPathComponent("gibtsnicht").path))
        #expect(!Papierkorb.zielErreichbar("user@host:/x"))
    }
}
