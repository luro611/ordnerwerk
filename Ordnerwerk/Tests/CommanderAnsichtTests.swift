import Testing
import Foundation
@testable import Ordnerwerk

@Suite struct CommanderAnsichtTests {
    private func e(_ name: String, art: Commander.Art = .datei, groesse: Int64 = 0, zeit: Int64 = 0, inode: UInt64 = 0, paket: Bool = false) -> Commander.Eintrag {
        Commander.Eintrag(bytes: Commander.rohbytes(name), name: name, art: art, groesse: groesse, geaendertNs: zeit,
                          inode: inode == 0 ? UInt64(abs(name.hashValue % 1_000_000)) : inode, geraet: 1, modus: 0o644, flags: 0, istPaket: paket)
    }
    private func namen(_ alle: [Commander.Eintrag], _ s: Commander.Sortierung = .init(), versteckte: Bool = true) -> [String] {
        Commander.aufbereiten(alle, sortierung: s, versteckte: versteckte).map { alle[$0].name }
    }

    @Test func zahlenWerdenNatuerlichSortiert() {
        let a = [e("datei 10.txt"), e("datei 2.txt"), e("datei 1.txt"), e("datei 100.txt"), e("datei 02.txt")]
        #expect(namen(a) == ["datei 1.txt", "datei 02.txt", "datei 2.txt", "datei 10.txt", "datei 100.txt"])
    }

    @Test func umlauteUndGrossKleinschreibung() {
        let a = [e("zebra"), e("Äpfel"), e("apfel"), e("Banane"), e("Ärger"), e("ärmel"), e("Zeder")]
        let n = namen(a)
        // Ä sortiert bei A (Akzent und Groß-/Kleinschreibung werden ignoriert), nicht hinter Z.
        #expect(n.firstIndex(of: "Äpfel")! < n.firstIndex(of: "Banane")!)
        #expect(n.firstIndex(of: "ärmel")! < n.firstIndex(of: "Banane")!)
        #expect(n.last == "zebra" || n.last == "Zeder")
        #expect(n.firstIndex(of: "Zeder")! < n.firstIndex(of: "zebra")! || n.firstIndex(of: "zebra")! < n.firstIndex(of: "Zeder")!)
        #expect(n.firstIndex(of: "Banane")! < n.firstIndex(of: "zebra")!)
        // Gleiche Schlüssel (apfel/Äpfel unterscheiden sich im Namen, nicht im Schlüssel? „Äpfel“ ≠ „apfel“) bleiben stabil.
        #expect(namen(a) == namen(a.reversed()))
    }

    @Test func ordnerZuerstUndAus() {
        let a = [e("b.txt"), e("A", art: .ordner), e("c", art: .ordner), e("a.txt")]
        #expect(namen(a) == ["A", "c", "a.txt", "b.txt"])
        #expect(namen(a, .init(spalte: .name, aufsteigend: true, ordnerZuerst: false)) == ["A", "a.txt", "b.txt", "c"])
    }

    @Test func paketeSortierenWieDateien() {
        let a = [e("Z.app", art: .ordner, paket: true), e("Ordner", art: .ordner), e("a.txt")]
        #expect(namen(a) == ["Ordner", "a.txt", "Z.app"])
    }

    @Test func nachGroesseDatumUndEndung() {
        let a = [e("m.zip", groesse: 5, zeit: 30), e("a.txt", groesse: 50, zeit: 10), e("z.csv", groesse: 1, zeit: 20)]
        #expect(namen(a, .init(spalte: .groesse)) == ["z.csv", "m.zip", "a.txt"])
        #expect(namen(a, .init(spalte: .groesse, aufsteigend: false)) == ["a.txt", "m.zip", "z.csv"])
        #expect(namen(a, .init(spalte: .datum)) == ["a.txt", "z.csv", "m.zip"])
        #expect(namen(a, .init(spalte: .endung)) == ["z.csv", "a.txt", "m.zip"])
    }

    @Test func versteckteWerdenGefiltert() {
        let a = [e(".versteckt"), e("sichtbar"), e(".DS_Store")]
        #expect(namen(a, versteckte: false) == ["sichtbar"])
        #expect(namen(a, versteckte: true).count == 3)
    }

    @Test func historieZurueckVorUndGrenze() {
        var h = CommanderHistorie()
        h.besuche("/a"); h.besuche("/b"); h.besuche("/c")
        #expect(h.aktuell == "/c" && h.kannZurueck && !h.kannVor)
        #expect(h.zurueck() == "/b"); #expect(h.zurueck() == "/a"); #expect(h.zurueck() == nil)
        #expect(h.vor() == "/b")
        h.besuche("/x")                       // Neuer Ort kappt „vor“
        #expect(!h.kannVor && h.orte == ["/a", "/b", "/x"])
        h.besuche("/x")                       // derselbe Ort zählt einmal
        #expect(h.orte.count == 3)
        for i in 0..<80 { h.besuche("/p\(i)") }
        #expect(h.orte.count == CommanderHistorie.grenze && h.aktuell == "/p79")
        h.entferne("/p79")
        #expect(h.aktuell == "/p78")
    }

    /// Opus-Prüfung: ein verschwundener Ort fällt überall aus der Historie, nicht nur beim ersten Vorkommen.
    @Test func historieEntferntJedesVorkommen() {
        var h = CommanderHistorie()
        for p in ["/a", "/weg", "/b", "/weg", "/c"] { h.besuche(p) }
        h.entferne("/weg")
        #expect(h.orte == ["/a", "/b", "/c"])
        #expect(h.aktuell == "/c")
        #expect(h.zurueck() == "/b"); #expect(h.zurueck() == "/a")
    }
}
