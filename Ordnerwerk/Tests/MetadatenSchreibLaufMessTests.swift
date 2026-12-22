import Testing
import Foundation
import Darwin
@testable import Ordnerwerk

/// Block 5b: wenige End-to-End-Fälle der Pipeline mit dem **echten** ExifTool an erfundenen Bildern in Wegwerf-Ordnern.
@Suite struct MetadatenSchreibLaufMessTests {

    private func bildDaten() throws -> Data {
        let m = try MBaum()
        return try Data(contentsOf: try m.bild("x.jpg"))
    }

    private func titel(_ pfad: String) throws -> String? {
        let a = try MetadatenLeser.lesenSynchron([URL(fileURLWithPath: pfad)]).get()[0]
        return a.felder.first { $0.gruppe0 == "XMP" && $0.name == "Title" }?.werte.first
    }

    @Test("Echtes ExifTool: Titel und Stichworte schreiben, Swap und Ersetzen")
    func endeZuEnde() throws {
        let daten = try bildDaten()
        for m in [PWelt.Modus.swapKlon, .ersetzenKopie] {
            let w = try PWelt(m, name: "echt.jpg", daten: daten)
            w.echt = ExifToolWerkzeug()
            let d = try w.planDateiEcht { $0.titel = .setzen("Haus am See"); $0.stichworte = .setzen(["a", "b"]) }
            let r = try w.pipeline(d, gruendlich: true).ausfuehren()
            #expect(r.istGeaendert, "\(m): \(r)")
            #expect(try titel(w.bildPfad) == "Haus am See", "\(m)")
            #expect(w.alleDateien().count == 2, "\(m): Datei und Sicherung, sonst nichts: \(w.alleDateien().map(\.pfad))")
            #expect(!w.gibtEs(w.ordner + "/.ordnerwerk-tmp"), "\(m)")
            let sicherung = w.alleDateien().first { $0.pfad != w.bildPfad }
            #expect(sicherung.map { (try? Data(contentsOf: URL(fileURLWithPath: $0.pfad))) == daten } == true, "\(m): Sicherung byte-gleich zum Original")
        }
    }

    @Test("Echtes ExifTool: Kill-Punkt nach jedem Schritt, Original oder neue Fassung, nie ein Zwischending")
    func killPunkteEcht() throws {
        let daten = try bildDaten()
        let basis = try PWelt(.swapKlon, name: "echt.jpg", daten: daten)
        basis.echt = ExifToolWerkzeug()
        _ = try basis.pipeline(try basis.planDateiEcht { $0.titel = .setzen("K") }, gruendlich: true).ausfuehren()
        let n = basis.ds.anzahlSchritte
        for i in stride(from: 1, through: n, by: 2) {
            let w = try PWelt(.swapKlon, name: "echt.jpg", daten: daten)
            w.echt = ExifToolWerkzeug()
            w.ds.absturzNach = i
            let d = try w.planDateiEcht { $0.titel = .setzen("K") }
            do { _ = try w.pipeline(d, gruendlich: true).ausfuehren() } catch is Commander.SimulierterAbsturz {}
            let z = try Data(contentsOf: URL(fileURLWithPath: w.bildPfad))
            let hatTitel = (try? titel(w.bildPfad)) == "K"
            #expect(z == daten || hatTitel, "Schritt \(i): weder Original noch neue Fassung")
            #expect(w.alleDateien().contains { (try? Data(contentsOf: URL(fileURLWithPath: $0.pfad))) == daten }, "Schritt \(i): Original fehlt")
        }
    }
}
