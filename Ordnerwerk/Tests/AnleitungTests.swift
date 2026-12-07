import Testing
import Foundation
@testable import Ordnerwerk

@Suite struct AnleitungTests {
    @Test func liestDieBenutztenBausteine() {
        let b = Anleitung.lesen("""
        # Titel

        Erste Zeile
        zweite Zeile.
        1. Eins
           - Unterpunkt
        > Merke
        ![Bild](bilder/a.png)
        | Taste | Wirkung |
        |---|---|
        | **a\\|b** | x |
        """)
        #expect(b == [
            .ueberschrift(ebene: 1, text: "Titel"),
            .absatz("Erste Zeile zweite Zeile."),
            .punkt(einzug: 0, zeichen: "1.", text: "Eins"),
            .punkt(einzug: 1, zeichen: "•", text: "Unterpunkt"),
            .hinweis("Merke"),
            .bild(datei: "bilder/a.png", beschreibung: "Bild"),
            .tabelle(zeilen: [["Taste", "Wirkung"], ["**a|b**", "x"]]),
        ])
    }

    @Test func anleitungUndAlleBilderSindImPaket() throws {
        let ordner = try #require(Anleitung.ordner)
        let bloecke = Anleitung.laden()
        #expect(bloecke.count > 100)
        var bilder = 0
        for b in bloecke {
            if case .bild(let datei, _) = b {
                bilder += 1
                #expect(FileManager.default.fileExists(atPath: ordner.appendingPathComponent(datei).path), "\(datei) fehlt")
            }
        }
        #expect(bilder >= 10)
    }
}
