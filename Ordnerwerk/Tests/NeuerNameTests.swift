import Testing
import Foundation
@testable import Ordnerwerk

@Suite struct NeuerNameTests {
    typealias U = Umbenennen

    private func regel(_ name: String, alt: Bool = false, stellen: Int = 3, start: Int = 1, trenner: String = "_") -> U.Regel {
        var r = U.Regel(art: .nameUndNummer)
        r.neuerNameText = name; r.alteNummer = alt; r.stellen = stellen; r.start = start; r.trenner = trenner
        return r
    }
    private func neu(_ namen: [String], _ r: U.Regel, mitEndung: Bool = false) -> [String] {
        let e = U.Einlesung(eintraege: namen.map { U.Eintrag(ordner: "/x", name: $0, groesse: 1, geaendertNs: 0, erstelltNs: 0) })
        return U.vorschau(wurzel: "/x", e, optionen: .init(mitEndung: mitEndung, regeln: [r])).zeilen.map(\.neuerName)
    }

    @Test func ganzerNameWirdErsetztUndNeuGezaehlt() {
        #expect(neu(["DSC_0007.jpg", "DSC_0007.NEF", "DSC_0012.jpg"], regel("Urlaub"))
                == ["Urlaub_001.jpg", "Urlaub_001.NEF", "Urlaub_002.jpg"])
        #expect(neu(["a.txt"], regel("Neu", stellen: 2, start: 5, trenner: " ")) == ["Neu 05.txt"])
    }

    @Test func alteNummerBleibtOderBekommtStellen() {
        #expect(neu(["IMG0007.jpg", "IMG0012 b.jpg"], regel("Rom", alt: true, stellen: 0)) == ["Rom_0007.jpg", "Rom_0012.jpg"])
        #expect(neu(["IMG0007.jpg"], regel("Rom", alt: true, stellen: 2)) == ["Rom_07.jpg"])
        // Ohne Nummer bleibt die Datei, wie sie ist.
        #expect(neu(["ohne.jpg"], regel("Rom", alt: true)) == ["ohne.jpg"])
    }

    @Test func ohneNeuenNamenAendertSichNichts() {
        #expect(neu(["a1.jpg", "ohne.jpg"], regel("", alt: true)) == ["a1.jpg", "ohne.jpg"])
        #expect(neu(["a1.jpg"], regel("")) == ["a1.jpg"])
    }

    @Test func endungBleibtAuchMitEndungAendern() {
        #expect(neu(["lied.mp3"], regel("Song"), mitEndung: true) == ["Song_001.mp3"])
    }

    @Test func doppelteEndungBleibtUndErsatztextWirdNichtZumNamen() {
        #expect(neu(["backup.tar.gz"], regel("Sicherung")) == ["Sicherung_001.tar.gz"])
        #expect(neu(["backup.tar.gz"], regel("Sicherung"), mitEndung: true) == ["Sicherung_001.tar.gz"])
        var r = U.Regel(art: .nameUndNummer); r.durch = "-"
        #expect(neu(["a_b.txt"], r) == ["a_b.txt"])
    }

    @Test func alteVorlageOhneNeuesFeldBleibtLesbar() throws {
        var d = try JSONSerialization.jsonObject(with: JSONEncoder().encode(U.Regel())) as! [String: Any]
        d.removeValue(forKey: "alteNummer"); d.removeValue(forKey: "neuerNameText")
        let r = try JSONDecoder().decode(U.Regel.self, from: JSONSerialization.data(withJSONObject: d))
        #expect(r.alteNummer == nil && r.art == .ersetzen)
    }

    @Test func archivNameFreiWaehlbar() throws {
        let t = try TempOrdner()
        try t.ordner("fotos"); try t.ordner("ziel")
        try t.datei("fotos/a.txt", daten: Data("x".utf8))
        func v(_ name: String) -> Komprimieren.Vorschau {
            Komprimieren.vorschau(quellen: [t.pfad("fotos")], zielBasis: t.pfad("ziel"), fuerWindows: true, teilGroesse: nil, name: name)
        }
        #expect(v("").zielName == "fotos.zip")
        #expect(v("  Urlaub 2026.ZIP ").zielName == "Urlaub 2026.zip")
        #expect(v("a/b").konflikt == .nameUngueltig && v(".geheim").konflikt == .nameUngueltig)
        #expect(v(String(repeating: "x", count: 221)).konflikt == .nameUngueltig)
        #expect(v("Fotos: Rom").konflikt == .nameUngueltig && v("Was?").konflikt == .nameUngueltig)
        #expect(Komprimieren.nameGueltig("Was?", fuerWindows: false))
        let gewaehlt = v("-Mein Archiv")
        let b = Komprimieren.packen(gewaehlt, bestaetigung: try #require(gewaehlt.bestaetigen(angezeigteAnzahl: gewaehlt.anzahl)),
                                    speicher: .init(ordner: t.url.appendingPathComponent("p")))
        #expect(b.ausgang == .fertig && b.zielPfad == t.pfad("ziel/-Mein Archiv.zip"))
        #expect(v("-Mein Archiv").zielName == "-Mein Archiv 2.zip")
    }
}
