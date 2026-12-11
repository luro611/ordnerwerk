import Testing
import Foundation
@testable import Ordnerwerk

@Suite struct BetrachterTests {
    private let liste = ["a", "b", "c"].map { URL(fileURLWithPath: "/t/\($0).jpg") }

    @Test func blaettertVorUndZurueckOhneUmbruch() {
        #expect(Betrachter.nachbar(in: liste, von: liste[0], schritt: 1) == liste[1])
        #expect(Betrachter.nachbar(in: liste, von: liste[1], schritt: -1) == liste[0])
        #expect(Betrachter.nachbar(in: liste, von: liste[2], schritt: 1) == liste[2], "am Ende bleibt es stehen")
        #expect(Betrachter.nachbar(in: liste, von: liste[0], schritt: -1) == liste[0], "am Anfang bleibt es stehen")
    }

    @Test func unbekannteDateiNimmtDieErste() {
        #expect(Betrachter.nachbar(in: liste, von: nil, schritt: 1) == liste[0])
        #expect(Betrachter.nachbar(in: liste, von: URL(fileURLWithPath: "/andere.jpg"), schritt: 1) == liste[0])
        #expect(Betrachter.nachbar(in: [], von: nil, schritt: 1) == nil)
    }

    @Test func positionZaehltAbEins() {
        let p = Betrachter.position(in: liste, von: liste[1])
        #expect(p?.nummer == 2 && p?.von == 3)
        #expect(Betrachter.position(in: liste, von: nil) == nil)
    }

    @Test func normaleDateiIstNichtNurInICloud() throws {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("betrachter-\(UUID()).txt")
        try "x".write(to: u, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: u) }
        #expect(!Betrachter.liegtNurInICloud(u))
        #expect(!Betrachter.liegtNurInICloud(URL(fileURLWithPath: "/gibt/es/nicht")))
    }
}

@Suite struct BetrachterOrdnerTests {
    private func ordner() throws -> URL {
        let t = FileManager.default.temporaryDirectory.appendingPathComponent("ow-btr-\(UUID())")
        try FileManager.default.createDirectory(at: t.appendingPathComponent("unter"), withIntermediateDirectories: true)
        for n in ["b10.txt", "b2.txt", "a.txt", ".versteckt"] { try "x".write(to: t.appendingPathComponent(n), atomically: true, encoding: .utf8) }
        return t
    }
    private func vorgaben() -> UserDefaults { let d = UserDefaults(suiteName: "ow-test-\(UUID())")!; return d }

    @Test func ordnerlisteOhneUnterordnerUndVersteckteInFinderReihenfolge() throws {
        let t = try ordner(); defer { try? FileManager.default.removeItem(at: t) }
        #expect(Betrachter.dateien(imOrdner: t).map(\.lastPathComponent) == ["a.txt", "b2.txt", "b10.txt"])
        #expect(Betrachter.dateien(imOrdner: t.appendingPathComponent("gibtsnicht")).isEmpty)
    }

    @MainActor @Test func ordnerWaehlenMerktUndStartetBeiDerErstenDatei() throws {
        let t = try ordner(); defer { try? FileManager.default.removeItem(at: t) }
        let v = vorgaben()
        let s = BetrachterSteuerung(vorgaben: v)
        #expect(s.ordner == nil && !s.folgtCommander)
        s.zeige(ordner: t)
        #expect(s.aktuell?.lastPathComponent == "a.txt" && s.position?.nummer == 1 && s.position?.von == 3)
        s.blaettern(1); s.blaettern(1); s.blaettern(1)
        #expect(s.aktuell?.lastPathComponent == "b10.txt")
        // Neuer Start: der Ordner kommt aus dem Gedächtnis.
        let neu = BetrachterSteuerung(vorgaben: v)
        #expect(neu.ordner?.standardizedFileURL.path == t.standardizedFileURL.path)
        neu.ausSeitenleisteOeffnen()
        #expect(neu.aktuell?.lastPathComponent == "a.txt")
    }

    @MainActor @Test func gemerkterOrdnerDerFehltWirdIgnoriert() {
        let v = vorgaben(); v.set("/gibt/es/nicht", forKey: BetrachterSteuerung.merkSchluessel)
        let s = BetrachterSteuerung(vorgaben: v)
        s.ausSeitenleisteOeffnen()
        #expect(s.ordner == nil && s.aktuell == nil && v.string(forKey: BetrachterSteuerung.merkSchluessel) == nil)
    }

    @MainActor @Test func ablegenOrdnerOderDatei() throws {
        let t = try ordner(); defer { try? FileManager.default.removeItem(at: t) }
        let s = BetrachterSteuerung(vorgaben: vorgaben())
        #expect(s.ablegen([t]))
        #expect(s.aktuell?.lastPathComponent == "a.txt")
        #expect(s.ablegen([t.appendingPathComponent("b2.txt")]))
        #expect(s.aktuell?.lastPathComponent == "b2.txt" && s.position?.nummer == 2)
        #expect(!s.ablegen([t.appendingPathComponent("gibtsnicht.txt")]))
        #expect(!s.ablegen([]))
        #expect(!s.ablegen([URL(string: "https://example.com/x")!]))
    }

    @MainActor @Test func ohneCommanderKannManNichtFolgen() throws {
        let t = try ordner(); defer { try? FileManager.default.removeItem(at: t) }
        let s = BetrachterSteuerung(vorgaben: vorgaben())
        s.zeige(ordner: t)
        s.folgen(true)
        #expect(!s.folgtCommander && s.kennung.isEmpty)
    }
}
