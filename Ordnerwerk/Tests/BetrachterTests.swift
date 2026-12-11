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
