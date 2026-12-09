import Testing
import Foundation
@testable import Ordnerwerk

@Suite struct AufraeumenTests {
    typealias A = Aufraeumen

    final class Ort {
        let t: TempOrdner
        init() throws { t = try TempOrdner() }
        var s: A.ProtokollSpeicher { .init(ordner: t.url.appendingPathComponent("p-ablage")) }
    }
    private func setzeZeit(_ pfad: String, jahr: Int, monat: Int) {
        var c = DateComponents(); c.year = jahr; c.month = monat; c.day = 15; c.hour = 12
        let d = Calendar(identifier: .gregorian).date(from: c)!
        try? FileManager.default.setAttributes([.modificationDate: d], ofItemAtPath: pfad)
    }
    private func namen(_ t: TempOrdner, _ p: String = "") -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: t.pfad(p))) ?? []).sorted()
    }
    private func sortiere(_ t: TempOrdner, _ m: A.Modus, _ o: Ort) throws -> (A.Vorschau, A.Bericht) {
        let v = try A.sortierVorschau(wurzel: t.url, modus: m, abbruch: { false })
        let b = A.sortieren(v, bestaetigung: try #require(v.bestaetigen(angezeigteAnzahl: v.zeilen.count)), speicher: o.s)
        return (v, b)
    }

    @Test func typErkennung() {
        #expect(A.typ(endung: "JPG") == .bilder)
        #expect(A.typ(endung: "pdf") == .dokumente)
        #expect(A.typ(endung: "mp4") == .filme)
        #expect(A.typ(endung: "flac") == .musik)
        #expect(A.typ(endung: "zip") == .archive)
        #expect(A.typ(endung: "xyz") == .sonstiges)
        #expect(A.typ(endung: "") == .sonstiges)
    }

    @Test func vorschauVeraendertNichts() throws {
        let t = try TempOrdner()
        try t.datei("a.jpg"); try t.datei("b.pdf")
        let v = try A.sortierVorschau(wurzel: t.url, modus: .typ, abbruch: { false })
        #expect(v.zeilen.count == 2)
        #expect(namen(t) == ["a.jpg", "b.pdf"])
    }

    @Test func sortierenNachJahrMonatUndRueckgaengig() throws {
        let t = try TempOrdner(), o = try Ort()
        try t.datei("a.txt"); try t.datei("b.txt")
        setzeZeit(t.pfad("a.txt"), jahr: 2024, monat: 3); setzeZeit(t.pfad("b.txt"), jahr: 2025, monat: 11)
        let (_, b) = try sortiere(t, .jahrMonatGeaendert, o)
        #expect(b.erledigt == 2)
        #expect(namen(t) == ["2024", "2025"])
        #expect(namen(t, "2024/03") == ["a.txt"] && namen(t, "2025/11") == ["b.txt"])
        let r = A.rueckgaengig(b.protokoll, speicher: o.s)
        #expect(r.zurueck == 2)
        #expect(namen(t) == ["a.txt", "b.txt"])   // neu angelegte Ordner sind wieder weg
    }

    @Test func sortierenNachTypUndNamensKonflikt() throws {
        let t = try TempOrdner(), o = try Ort()
        let bilder = A.ordnerName(.bilder)
        try t.ordner(bilder); try t.datei("\(bilder)/a.jpg", "alt")
        try t.datei("a.jpg", "neu"); try t.datei("n.txt")
        let (v, b) = try sortiere(t, .typ, o)
        let z = try #require(v.zeilen.first { $0.eintrag.name == "a.jpg" })
        #expect(z.neuerName == "a 2.jpg")
        #expect(b.erledigt == 2)
        #expect(try String(contentsOfFile: t.pfad("\(bilder)/a.jpg"), encoding: .utf8) == "alt")   // nichts überschrieben
        #expect(namen(t, bilder) == ["a 2.jpg", "a.jpg"])
    }

    @Test func gleicheNamenImLaufBekommenNummern() throws {
        let t = try TempOrdner()
        try t.datei("x.jpg"); try t.ordner("sub"); try t.datei("sub/x.jpg")   // Unterordner wird nicht sortiert
        let v = try A.sortierVorschau(wurzel: t.url, modus: .typ, abbruch: { false })
        #expect(v.zeilen.count == 1)
    }

    @Test func bestaetigungNurBeiPassenderAnzahl() throws {
        let t = try TempOrdner(); try t.datei("a.jpg")
        let v = try A.sortierVorschau(wurzel: t.url, modus: .typ, abbruch: { false })
        #expect(v.bestaetigen(angezeigteAnzahl: 2) == nil)
        #expect(v.bestaetigen(angezeigteAnzahl: 1) != nil)
    }

    @Test func geaenderteDateiBleibt() throws {
        let t = try TempOrdner(), o = try Ort()
        try t.datei("a.jpg", "1")
        let v = try A.sortierVorschau(wurzel: t.url, modus: .typ, abbruch: { false })
        try "länger".write(toFile: t.pfad("a.jpg"), atomically: true, encoding: .utf8)
        let b = A.sortieren(v, bestaetigung: try #require(v.bestaetigen(angezeigteAnzahl: 1)), speicher: o.s)
        #expect(b.erledigt == 0)
        #expect(namen(t) == ["a.jpg"])   // auch der leere Zielordner ist wieder weg
    }

    @Test func rueckgaengigLaesstFremdesStehen() throws {
        let t = try TempOrdner(), o = try Ort()
        try t.datei("a.jpg", "1")
        let (_, b) = try sortiere(t, .typ, o)
        try t.datei("a.jpg", "fremd")   // alter Platz inzwischen belegt
        let r = A.rueckgaengig(b.protokoll, speicher: o.s)
        #expect(r.zurueck == 0)
        #expect(try String(contentsOfFile: t.pfad("a.jpg"), encoding: .utf8) == "fremd")
        #expect(namen(t, A.ordnerName(.bilder)) == ["a.jpg"])
    }

    // MARK: Leere Ordner

    @Test func leereOrdnerFindenNurObersteKette() throws {
        let t = try TempOrdner()
        try t.ordner("leer/innen/tief"); try t.datei("leer/.DS_Store")
        try t.ordner("voll"); try t.datei("voll/x.txt"); try t.ordner("voll/leerdrin")
        try t.ordner("nurDS"); try t.datei("nurDS/.DS_Store")
        let l = try A.leereFinden(wurzel: t.url, abbruch: { false })
        #expect(l.map { ($0.pfad as NSString).lastPathComponent } == ["leer", "nurDS", "leerdrin"])
        #expect(l.first { $0.pfad.hasSuffix("/leer") }?.anzahl == 3)
        #expect(FileManager.default.fileExists(atPath: t.pfad("leer/innen/tief")))   // nichts verändert
    }

    @Test func paketeUndLinksSindNieLeer() throws {
        let t = try TempOrdner()
        try t.ordner("X.app"); try t.ordner("echt")
        try FileManager.default.createSymbolicLink(atPath: t.pfad("lnk"), withDestinationPath: t.pfad("echt"))
        let l = try A.leereFinden(wurzel: t.url, abbruch: { false })
        #expect(l.map { ($0.pfad as NSString).lastPathComponent } == ["echt"])
    }

    @Test func leereInPapierkorbUndZurueck() throws {
        let t = try TempOrdner(), o = try Ort()
        try t.ordner("leer/innen")
        let l = try A.leereFinden(wurzel: t.url, abbruch: { false })
        let fake = t.url.appendingPathComponent("korb"); try FileManager.default.createDirectory(at: fake, withIntermediateDirectories: true)
        let korb: A.Papierkorb = { url in
            let z = fake.appendingPathComponent(url.lastPathComponent)
            try FileManager.default.moveItem(at: url, to: z); return z
        }
        let v = A.LeereVorschau(wurzel: t.url.path, ordner: l)
        let best = try #require(v.bestaetigen(auswahl: l, angezeigteAnzahl: 1))
        let b = A.inPapierkorb(l, wurzel: v.wurzel, bestaetigung: best, speicher: o.s, papierkorb: korb)
        #expect(b.erledigt == 1)
        #expect(!FileManager.default.fileExists(atPath: t.pfad("leer")))
        let r = A.rueckgaengig(b.protokoll, speicher: o.s)
        #expect(r.zurueck == 1)
        #expect(FileManager.default.fileExists(atPath: t.pfad("leer/innen")))
    }

    @Test func nichtMehrLeererOrdnerBleibt() throws {
        let t = try TempOrdner(), o = try Ort()
        try t.ordner("leer")
        let l = try A.leereFinden(wurzel: t.url, abbruch: { false })
        try t.datei("leer/neu.txt")   // inzwischen nicht mehr leer
        let v = A.LeereVorschau(wurzel: t.url.path, ordner: l)
        let b = A.inPapierkorb(l, wurzel: v.wurzel, bestaetigung: try #require(v.bestaetigen(auswahl: l, angezeigteAnzahl: 1)),
                               speicher: o.s, papierkorb: { _ in Issue.record("darf nicht in den Papierkorb"); return nil })
        #expect(b.erledigt == 0 && b.uebersprungen.first?.grund == .geaendert)
    }

    @Test func bestaetigungVerlangtPassendeAuswahl() throws {
        let t = try TempOrdner(); try t.ordner("leer")
        let l = try A.leereFinden(wurzel: t.url, abbruch: { false })
        let v = A.LeereVorschau(wurzel: t.url.path, ordner: l)
        #expect(v.bestaetigen(auswahl: [], angezeigteAnzahl: 0) == nil)
        #expect(v.bestaetigen(auswahl: l, angezeigteAnzahl: 2) == nil)
        #expect(v.bestaetigen(auswahl: [.init(pfad: "/x", anzahl: 1)], angezeigteAnzahl: 1) == nil)
    }

    @Test func rueckgaengigHoltKeinFremdesAusDemPapierkorb() throws {
        let t = try TempOrdner(), o = try Ort()
        try t.ordner("leer")
        let l = try A.leereFinden(wurzel: t.url, abbruch: { false })
        let fake = t.url.appendingPathComponent("korb"); try FileManager.default.createDirectory(at: fake, withIntermediateDirectories: true)
        let korb: A.Papierkorb = { url in
            let z = fake.appendingPathComponent(url.lastPathComponent)
            try FileManager.default.moveItem(at: url, to: z); return z
        }
        let v = A.LeereVorschau(wurzel: t.url.path, ordner: l)
        let b = A.inPapierkorb(l, wurzel: v.wurzel, bestaetigung: try #require(v.bestaetigen(auswahl: l, angezeigteAnzahl: 1)),
                               speicher: o.s, papierkorb: korb)
        // Papierkorb geleert, später liegt dort ein anderer Ordner mit Inhalt unter demselben Namen.
        try FileManager.default.removeItem(atPath: fake.appendingPathComponent("leer").path)
        try t.ordner("korb/leer"); try t.datei("korb/leer/wichtig.txt")
        let r = A.rueckgaengig(b.protokoll, speicher: o.s)
        #expect(r.zurueck == 0)
        #expect(!FileManager.default.fileExists(atPath: t.pfad("leer")))
        #expect(FileManager.default.fileExists(atPath: t.pfad("korb/leer/wichtig.txt")))
    }
}
