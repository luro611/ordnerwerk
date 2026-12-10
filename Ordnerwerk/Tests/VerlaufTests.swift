import Testing
import Foundation
@testable import Ordnerwerk

@Suite struct VerlaufTests {
    private func temp() throws -> URL {
        let t = FileManager.default.temporaryDirectory.appendingPathComponent("rbm-vl-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: t, withIntermediateDirectories: true)
        return t
    }

    private func eintrag(vor tagen: Double, _ protokoll: String? = nil, jetzt: Date) -> LaufEintrag {
        let s = jetzt.addingTimeInterval(-tagen * 86_400)
        return LaufEintrag(auftragID: UUID(), auftragName: "A", art: .kopie, ausloeser: .zeitplan, start: s, ende: s.addingTimeInterval(5),
                           exitCode: 0, ergebnis: .ok, neu: 3, geaendert: 1, bytes: 42, protokoll: protokoll)
    }

    @Test func schreibenUndLadenNeuesteZuerst() throws {
        let t = try temp(); defer { try? FileManager.default.removeItem(at: t) }
        let v = VerlaufSpeicher(basis: t)
        let jetzt = Date()
        let alt = eintrag(vor: 2, jetzt: jetzt), neu = eintrag(vor: 1, jetzt: jetzt)
        try v.schreibe(alt); try v.schreibe(neu)
        let l = v.lade()
        #expect(l.map(\.id) == [neu.id, alt.id])
        #expect(l[0].neu == 3 && l[0].bytes == 42 && l[0].ergebnis == .ok)
        #expect(abs(l[0].dauer - 5) < 1)
    }

    @Test func kaputteDateiWirdUebersprungenNichtGeloescht() throws {
        let t = try temp(); defer { try? FileManager.default.removeItem(at: t) }
        let v = VerlaufSpeicher(basis: t)
        try v.schreibe(eintrag(vor: 0, jetzt: Date()))
        let kaputt = v.ordner.appendingPathComponent("1_kaputt.json")
        try "{ nicht json".write(to: kaputt, atomically: true, encoding: .utf8)
        #expect(v.lade().count == 1)
        v.bereinige(tage: 1)
        #expect(FileManager.default.fileExists(atPath: kaputt.path))
    }

    @Test func bereinigenNachTagenEntferntEintragUndProtokoll() throws {
        let t = try temp(); defer { try? FileManager.default.removeItem(at: t) }
        let v = VerlaufSpeicher(basis: t)
        let jetzt = Date()
        let name = try #require(v.schreibeProtokoll("log", auftragID: UUID(), stempel: "x"))
        let alt = eintrag(vor: 100, name, jetzt: jetzt), neu = eintrag(vor: 1, jetzt: jetzt)
        try v.schreibe(alt); try v.schreibe(neu)
        #expect(v.bereinige(tage: 90, jetzt: jetzt) == 1)
        #expect(v.lade().map(\.id) == [neu.id])
        #expect(!FileManager.default.fileExists(atPath: v.protokollOrdner.appendingPathComponent(name).path))
        #expect(v.bereinige(tage: 0, jetzt: jetzt) == 0)   // 0 = unbegrenzt
    }

    @Test func hoechstzahlBehaeltDieNeuesten() throws {
        let t = try temp(); defer { try? FileManager.default.removeItem(at: t) }
        let v = VerlaufSpeicher(basis: t)
        let jetzt = Date()
        let e = (0..<5).map { eintrag(vor: Double($0), jetzt: jetzt) }
        for x in e { try v.schreibe(x) }
        v.bereinige(tage: 0, hoechstzahl: 2, jetzt: jetzt)
        #expect(v.lade().map(\.id) == [e[0].id, e[1].id])
    }

    @Test func protokollNameMitSchraegstrichWirdNieGeoeffnetOderGeloescht() throws {
        let t = try temp(); defer { try? FileManager.default.removeItem(at: t) }
        let v = VerlaufSpeicher(basis: t)
        let fremd = t.appendingPathComponent("fremd.txt")
        try "x".write(to: fremd, atomically: true, encoding: .utf8)
        let e = eintrag(vor: 200, "../fremd.txt", jetzt: Date())
        try v.schreibe(e)
        #expect(v.protokollURL(e) == nil)
        v.bereinige(tage: 90)
        v.entferne(e)
        #expect(FileManager.default.fileExists(atPath: fremd.path))
    }

    @Test func protokollNamePunktPunktLoeschtNieDenOrdner() throws {
        let t = try temp(); defer { try? FileManager.default.removeItem(at: t) }
        let v = VerlaufSpeicher(basis: t)
        let e = eintrag(vor: 200, "..", jetzt: Date())
        try v.schreibe(e)
        #expect(v.protokollURL(e) == nil)
        v.bereinige(tage: 90)
        #expect(FileManager.default.fileExists(atPath: t.path))
        #expect(!VerlaufSpeicher.istProtokollName("..") && !VerlaufSpeicher.istProtokollName("a.txt") && VerlaufSpeicher.istProtokollName("x_1.log"))
    }
}
