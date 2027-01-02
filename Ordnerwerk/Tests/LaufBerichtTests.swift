import Foundation
import Testing
@testable import Ordnerwerk

@Suite struct LaufBerichtTests {
    private func e(_ id: Int, _ z: VergleichsEintrag.Zustand, _ art: VergleichsEintrag.Art, _ groesse: Int64) -> VergleichsEintrag {
        VergleichsEintrag(id: id, zustand: z, art: art, pfad: "p\(id)", groesse: groesse)
    }

    @Test func zaehltDateienOhneOrdnerUndRechnetDasTempo() {
        let b = LaufBericht(eintraege: [e(0, .neu, .datei, 100), e(1, .neu, .ordner, 64), e(2, .geaendert, .datei, 300),
                                        e(3, .nurImZiel, .datei, 7), e(4, .nurEigenschaften, .datei, 9)],
                            exakt: true, ergebnis: .ok, dauer: 4)
        #expect(b.neu == 1 && b.geaendert == 1 && b.geloescht == 1 && b.bytes == 400 && b.tempo == 100)
    }

    @Test func ohneDauerKeinTempo() {
        #expect(LaufBericht(eintraege: [e(0, .neu, .datei, 5)], exakt: false, ergebnis: .ok, dauer: 0.2).tempo == nil)
    }

    @Test func keinTempoBeiFehlernOderServern() {
        let l = [e(0, .neu, .datei, 500)]
        #expect(LaufBericht(eintraege: l, exakt: false, ergebnis: .fehler, dauer: 5).tempo == nil)
        #expect(LaufBericht(eintraege: l, exakt: false, ergebnis: .ok, dauer: 5, ssh: true).tempo == nil)
    }

    @Test func markeZaehltNurFuerDenEigenenAuftrag() throws {
        let t = FileManager.default.temporaryDirectory.appendingPathComponent("bericht-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: t) }
        let id = UUID()
        #expect(!Notbremse.hatMarke(ziel: t.path, auftragsID: id))
        try Notbremse.markiere(ziel: t.path, auftragsID: id)
        #expect(Notbremse.hatMarke(ziel: t.path, auftragsID: id) && !Notbremse.hatMarke(ziel: t.path, auftragsID: UUID()))
    }
}
