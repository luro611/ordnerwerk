import Testing
import Foundation
@testable import Ordnerwerk

@Suite struct DuplikateAnsichtTests {
    private func datei(_ p: String, _ g: Int64 = 100) -> Duplikate.Datei {
        .init(pfad: p, groesse: g, geaendertNs: 1, inode: UInt64(p.hashValue & 0xffff), geraet: 1)
    }
    private func gruppe(_ id: Int, _ g: Int64, _ pfade: [String]) -> Duplikate.Gruppe {
        .init(id: id, groesse: g, dateien: pfade.map { datei($0, g) })
    }

    @Test func ordnerPaareZaehlenDateienUndGroesse() {
        let gr = [
            gruppe(0, 100, ["/w/A/1.jpg", "/w/B/1.jpg"]),
            gruppe(1, 50, ["/w/A/2.jpg", "/w/B/2copy.jpg"]),
            gruppe(2, 10, ["/w/A/3.jpg", "/w/C/3.jpg"]),
        ]
        let p = DuplikateAnsicht.ordnerPaare(gr)
        #expect(p.count == 2)
        #expect(p[0] == .init(a: "/w/A", b: "/w/B", anzahl: 2, bytes: 150))
        #expect(p[1] == .init(a: "/w/A", b: "/w/C", anzahl: 1, bytes: 10))
    }

    @Test func gruppeMitDreiOrdnernGibtDreiPaareUndGleicherOrdnerKeins() {
        let drei = DuplikateAnsicht.ordnerPaare([gruppe(0, 5, ["/A/x", "/B/x", "/C/x"])])
        #expect(drei.count == 3)
        #expect(drei.allSatisfy { $0.anzahl == 1 })
        // zwei Kopien im selben Ordner ergeben kein Paar
        #expect(DuplikateAnsicht.ordnerPaare([gruppe(0, 5, ["/A/x", "/A/y"])]).isEmpty)
        // zwei Kopien in A, eine in B: das Paar zählt die Gruppe einmal
        #expect(DuplikateAnsicht.ordnerPaare([gruppe(0, 5, ["/A/x", "/A/y", "/B/x"])]).first?.anzahl == 1)
    }

    @Test func gruppeTrifftPaarUndUeberzaehlige() {
        let g = gruppe(0, 5, ["/A/x", "/B/x", "/C/x"])
        #expect(DuplikateAnsicht.gruppe(g, trifft: .init(a: "/A", b: "/C", anzahl: 1, bytes: 5)))
        #expect(!DuplikateAnsicht.gruppe(g, trifft: .init(a: "/A", b: "/D", anzahl: 1, bytes: 5)))
        #expect(DuplikateAnsicht.ueberzaehlige([g, gruppe(1, 1, ["/a/1", "/b/1"])]) == 3)
    }

    @Test func kuerzenLaesstGemeinsamenAnfangWeg() {
        let k = DuplikateAnsicht.kuerzen(["/Volumes/Bilder/2020/Urlaub/a.jpg", "/Volumes/Bilder/2021/Urlaub/a.jpg"])
        #expect(k == ["…/2020/Urlaub/a.jpg", "…/2021/Urlaub/a.jpg"])
    }

    @Test func kuerzenSchneidetNurGanzeOrdnerAb() {
        // „/x/Bild“ und „/x/Bilder“ sind verschiedene Ordner: nur „x“ ist gemeinsam.
        let k = DuplikateAnsicht.kuerzen(["/x/Bild/a.jpg", "/x/Bilder/a.jpg"])
        #expect(k == ["…/Bild/a.jpg", "…/Bilder/a.jpg"])
    }

    @Test func kuerzenOhneGemeinsamkeitUndMitEinemPfad() {
        #expect(DuplikateAnsicht.kuerzen(["/A/a", "/B/a"]) == ["/A/a", "/B/a"])
        #expect(DuplikateAnsicht.kuerzen(["/A/B/a"]) == ["/A/B/a"])
        // Datei in übergeordnetem Ordner: der Name bleibt sichtbar
        #expect(DuplikateAnsicht.kuerzen(["/A/a.txt", "/A/B/a.txt"]) == ["…/a.txt", "…/B/a.txt"])
    }

    @Test func relativZurWurzel() {
        #expect(DuplikateAnsicht.relativ("/Volumes/Bilder/2020", zu: "/Volumes/Bilder") == "Bilder/2020")
        #expect(DuplikateAnsicht.relativ("/Volumes/Bilder", zu: "/Volumes/Bilder") == "Bilder")
        #expect(DuplikateAnsicht.relativ("/andere/x", zu: "/Volumes/Bilder") == "/andere/x")
    }
}
