import Testing
import Foundation
@testable import Ordnerwerk

@Suite struct UmbenennenTests {
    typealias U = Umbenennen

    private func regel(_ art: U.Regel.Art, _ f: (inout U.Regel) -> Void = { _ in }) -> U.Regel {
        var r = U.Regel(); r.art = art; f(&r); return r
    }
    private func vorschau(_ t: TempOrdner, _ o: U.Optionen) throws -> U.Vorschau {
        let e = try U.einlesen(wurzel: t.url, optionen: o, abbruch: { false })
        return U.vorschau(wurzel: t.url.path, e, optionen: o)
    }
    private func lauf(_ t: TempOrdner, _ o: U.Optionen, speicher: ProtokollOrt) throws -> (U.Vorschau, U.Bericht) {
        let v = try vorschau(t, o)
        let b = U.ausfuehren(v, bestaetigung: try #require(v.bestaetigen(angezeigteAnzahl: v.aenderungen.count)), speicher: speicher.s)
        return (v, b)
    }
    final class ProtokollOrt {
        let t: TempOrdner
        init() throws { t = try TempOrdner() }
        var s: U.ProtokollSpeicher { .init(ordner: t.url.appendingPathComponent("p")) }
    }
    private func namenIn(_ t: TempOrdner, _ p: String = "") -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: t.pfad(p))) ?? []).sorted()
    }

    @Test func vorschauVeraendertNichts() throws {
        let t = try TempOrdner()
        try t.datei("a b.txt", "1"); try t.datei("c.txt", "2")
        let v = try vorschau(t, .init(regeln: [regel(.leerzeichen)]))
        #expect(v.aenderungen.map(\.neuerName) == ["a_b.txt"])
        #expect(namenIn(t) == ["a b.txt", "c.txt"])
    }

    @Test func endungBleibtStandardmaessig() throws {
        let t = try TempOrdner()
        try t.datei("Foto.JPG", "1")
        let o = U.Optionen(regeln: [regel(.schreibweise) { $0.schreibweise = .klein }])
        #expect(try vorschau(t, o).zeilen.first?.neuerName == "foto.JPG")
        var mit = o; mit.mitEndung = true
        #expect(try vorschau(t, mit).zeilen.first?.neuerName == "foto.jpg")
    }

    @Test func ersetzenNummerierenTextUndReihenfolge() throws {
        let t = try TempOrdner()
        try t.datei("IMG 2.png"); try t.datei("IMG 10.png"); try t.datei("IMG 1.png")
        let o = U.Optionen(regeln: [
            regel(.ersetzen) { $0.suche = "img "; $0.durch = "Urlaub" },
            regel(.nummer) { $0.start = 5; $0.schritt = 5; $0.stellen = 3; $0.trenner = "-"; $0.vorn = true },
            regel(.text) { $0.textHinten = "!" },
        ])
        // natürliche Reihenfolge: 1, 2, 10
        #expect(try vorschau(t, o).zeilen.map(\.neuerName) == ["005-Urlaub1!.png", "010-Urlaub2!.png", "015-Urlaub10!.png"])
    }

    @Test func ersetzenMitGrossKleinBeachten() {
        let e = U.Eintrag(ordner: "/x", name: "Aa.txt", groesse: 0, geaendertNs: 0, erstelltNs: 0)
        let r = regel(.ersetzen) { $0.suche = "a"; $0.durch = "_"; $0.gleichGrossKlein = true }
        #expect(U.neuerName(e, index: 0, optionen: .init(regeln: [r])) == "A_.txt")
    }

    @Test func schreibweisen() {
        func s(_ w: U.Schreibweise, _ n: String) -> String {
            let e = U.Eintrag(ordner: "/x", name: n, groesse: 0, geaendertNs: 0, erstelltNs: 0)
            return U.neuerName(e, index: 0, optionen: .init(regeln: [regel(.schreibweise) { $0.schreibweise = w }]))
        }
        #expect(s(.gross, "ab cd.txt") == "AB CD.txt")
        #expect(s(.wortanfang, "ab cD.txt") == "Ab Cd.txt")
        #expect(s(.satzanfang, "aB cD.txt") == "Ab cd.txt")
    }

    @Test func datumAusDerAenderungszeit() throws {
        let t = try TempOrdner()
        let tag = Date(timeIntervalSince1970: 1_700_000_000)  // 14.11.2023 (UTC), in der Zeitzone des Tests
        try t.datei("a.txt", "1", datum: tag)
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyyMMdd"
        let o = U.Optionen(regeln: [regel(.datum) { $0.datumFormat = .kompakt; $0.trenner = " "; $0.vorn = true }])
        #expect(try vorschau(t, o).zeilen.first?.neuerName == "\(f.string(from: tag)) a.txt")
    }

    @Test func konflikteSperrenDieBestaetigung() throws {
        let t = try TempOrdner()
        try t.datei("a1.txt"); try t.datei("a2.txt"); try t.datei("b.txt")
        // beide a? werden zu „a.txt“: doppelt
        let doppelt = try vorschau(t, .init(regeln: [regel(.ersetzen) { $0.suche = "1"; $0.durch = "" }, regel(.ersetzen) { $0.suche = "2"; $0.durch = "" }]))
        #expect(doppelt.konflikte.count == 2)
        #expect(doppelt.konflikte.allSatisfy { $0.status == .konflikt(.doppelt) })
        #expect(doppelt.bestaetigen(angezeigteAnzahl: doppelt.aenderungen.count) == nil)
        // Der neue Name trifft einen Ordner, der nicht zum Lauf gehört: vorhanden.
        try t.ordner("b2.txt"); try t.datei("c.txt")
        let vorh = try vorschau(t, .init(regeln: [regel(.ersetzen) { $0.suche = "c"; $0.durch = "b2" }]))
        #expect(vorh.zeilen.first { $0.eintrag.name == "c.txt" }?.status == .konflikt(.vorhanden))
    }

    @Test func leerUndSchraegstrich() throws {
        let t = try TempOrdner()
        try t.datei("a.txt")
        let leer = try vorschau(t, .init(mitEndung: true, regeln: [regel(.ersetzen) { $0.suche = "a.txt"; $0.durch = "" }]))
        #expect(leer.zeilen.first?.status == .konflikt(.leer))
        let schraeg = try vorschau(t, .init(regeln: [regel(.text) { $0.textVorn = "x/" }]))
        #expect(schraeg.zeilen.first?.status == .konflikt(.zeichen))
        let punkt = try vorschau(t, .init(regeln: [regel(.text) { $0.textVorn = "." }]))
        #expect(punkt.zeilen.first?.status == .konflikt(.punkt))
    }

    @Test func filterUnterordnerUndVersteckte() throws {
        let t = try TempOrdner()
        try t.datei("a.jpg"); try t.datei("b.txt"); try t.datei("sub/c.JPG"); try t.datei(".h.jpg"); try t.datei(".DS_Store")
        let r = [regel(.text) { $0.textVorn = "x" }]
        #expect(try vorschau(t, .init(nurEndungen: ".jpg, png", regeln: r)).zeilen.map(\.eintrag.name) == ["a.jpg"])
        #expect(try vorschau(t, .init(unterordner: true, nurEndungen: "jpg", regeln: r)).zeilen.map(\.eintrag.name) == ["a.jpg", "c.JPG"])
        #expect(try vorschau(t, .init(versteckte: true, nurEndungen: "jpg", regeln: r)).zeilen.count == 2)
    }

    @Test func umbenennenUndRueckgaengig() throws {
        let t = try TempOrdner(), ort = try ProtokollOrt()
        try t.datei("a b.txt", "A"); try t.datei("c d.txt", "C")
        let o = U.Optionen(regeln: [regel(.leerzeichen)])
        let (_, b) = try lauf(t, o, speicher: ort)
        #expect(b.umbenannt == 2 && b.uebersprungen.isEmpty)
        #expect(namenIn(t) == ["a_b.txt", "c_d.txt"])
        #expect(try String(contentsOfFile: t.pfad("a_b.txt"), encoding: .utf8) == "A")
        let p = try #require(ort.s.alle().first)
        let r = U.rueckgaengig(p, speicher: ort.s)
        #expect(r.zurueck == 2)
        #expect(namenIn(t) == ["a b.txt", "c d.txt"])
        #expect(ort.s.alle().first?.rueckgaengigAm != nil)
    }

    @Test func tauschenUeberKreis() throws {
        let t = try TempOrdner()
        try t.datei("a.txt", "A"); try t.datei("b.txt", "B")
        let a = try #require(DateiStat.lese(t.pfad("a.txt"))), b = try #require(DateiStat.lese(t.pfad("b.txt")))
        let r = U.umbenennenBatch([
            .init(von: t.pfad("a.txt"), nach: t.pfad("b.txt"), groesse: a.groesse, geaendertNs: a.geaendertNs),
            .init(von: t.pfad("b.txt"), nach: t.pfad("a.txt"), groesse: b.groesse, geaendertNs: b.geaendertNs),
        ])
        #expect(r.fertig.count == 2 && r.uebersprungen.isEmpty)
        #expect(try String(contentsOfFile: t.pfad("a.txt"), encoding: .utf8) == "B")
        #expect(try String(contentsOfFile: t.pfad("b.txt"), encoding: .utf8) == "A")
        #expect(namenIn(t) == ["a.txt", "b.txt"])
    }

    @Test func nurGrossKleinschreibungAendern() throws {
        let t = try TempOrdner(), ort = try ProtokollOrt()
        try t.datei("abc.txt", "x")
        let (_, b) = try lauf(t, .init(regeln: [regel(.schreibweise) { $0.schreibweise = .gross }]), speicher: ort)
        #expect(b.umbenannt == 1)
        #expect(namenIn(t) == ["ABC.txt"])
    }

    @Test func kettePasstReihenfolge() throws {
        // 1→2, 2→3: die 2 muss zuerst weg, sonst wird überschrieben.
        let t = try TempOrdner(), ort = try ProtokollOrt()
        try t.datei("1.txt", "eins"); try t.datei("2.txt", "zwei")
        let o = U.Optionen(regeln: [regel(.ersetzen) { $0.suche = "2"; $0.durch = "3" }, regel(.ersetzen) { $0.suche = "1"; $0.durch = "2" }])
        // Regeln wirken nacheinander auf denselben Namen: 1→2 (zweite Regel), 2→3 (erste Regel).
        let (_, b) = try lauf(t, o, speicher: ort)
        #expect(b.umbenannt == 2)
        #expect(try String(contentsOfFile: t.pfad("2.txt"), encoding: .utf8) == "eins")
        #expect(try String(contentsOfFile: t.pfad("3.txt"), encoding: .utf8) == "zwei")
    }

    @Test func geaenderteOderBelegteDateienWerdenUebersprungen() throws {
        let t = try TempOrdner(), ort = try ProtokollOrt()
        try t.datei("a b.txt", "A"); try t.datei("c d.txt", "C")
        let v = try vorschau(t, .init(regeln: [regel(.leerzeichen)]))
        // Nach der Vorschau: eine Datei wird verändert, ein Zielname taucht auf.
        try t.datei("a b.txt", "VERÄNDERT-LÄNGER")
        try t.datei("c_d.txt", "FREMD")
        let b = U.ausfuehren(v, bestaetigung: try #require(v.bestaetigen(angezeigteAnzahl: 2)), speicher: ort.s)
        #expect(b.umbenannt == 0)
        #expect(Set(b.uebersprungen.map(\.grund)) == [.geaendert, .nameVorhanden])
        #expect(try String(contentsOfFile: t.pfad("c_d.txt"), encoding: .utf8) == "FREMD")
        #expect(try String(contentsOfFile: t.pfad("c d.txt"), encoding: .utf8) == "C")
    }

    @Test func rueckgaengigLaesstFremdesUnberuehrt() throws {
        let t = try TempOrdner(), ort = try ProtokollOrt()
        try t.datei("a b.txt", "A"); try t.datei("c d.txt", "C")
        _ = try lauf(t, .init(regeln: [regel(.leerzeichen)]), speicher: ort)
        try FileManager.default.removeItem(atPath: t.pfad("a_b.txt"))     // verschwunden
        try t.datei("c d.txt", "NEU")                                      // alter Name belegt
        let r = U.rueckgaengig(try #require(ort.s.alle().first), speicher: ort.s)
        #expect(r.zurueck == 0)
        #expect(Set(r.uebersprungen.map(\.grund)) == [.fehlt, .nameVorhanden])
        #expect(try String(contentsOfFile: t.pfad("c d.txt"), encoding: .utf8) == "NEU")
        // Die belegte Datei bleibt im Protokoll (später noch einmal versuchen), die verschwundene fällt heraus.
        #expect(ort.s.alle().first?.schritte.map(\.nach) == [t.pfad("c_d.txt")])
        #expect(ort.s.alle().first?.rueckgaengigAm == nil)
    }

    @Test func bestaetigungVerlangtPassendeAnzahl() throws {
        let t = try TempOrdner()
        try t.datei("a b.txt")
        let v = try vorschau(t, .init(regeln: [regel(.leerzeichen)]))
        #expect(v.bestaetigen(angezeigteAnzahl: 0) == nil)
        #expect(v.bestaetigen(angezeigteAnzahl: 2) == nil)
        #expect(v.bestaetigen(angezeigteAnzahl: 1) != nil)
        let leer = try vorschau(t, .init(regeln: []))
        #expect(leer.bestaetigen(angezeigteAnzahl: 0) == nil)
    }

    @Test func nummerMitRiesigenWertenStuerztNichtAb() {
        let e = U.Eintrag(ordner: "/x", name: "a.txt", groesse: 0, geaendertNs: 0, erstelltNs: 0)
        let r = regel(.nummer) { $0.start = Int.max; $0.schritt = Int.max; $0.stellen = 3 }
        _ = U.anwenden(r, auf: "a", e, index: 5)                          // darf nicht abstürzen
        let gross = regel(.nummer) { $0.start = 3_000_000_000; $0.stellen = 3; $0.trenner = "-" }
        #expect(U.anwenden(gross, auf: "a", e, index: 0) == "a-3000000000")   // kein 32-Bit-Abschneiden
    }

    @Test func rueckgaengigBehaeltSchritteMitFehler() throws {
        let t = try TempOrdner(), ort = try ProtokollOrt()
        try t.datei("a b.txt", "A"); try t.datei("c d.txt", "C")
        _ = try lauf(t, .init(regeln: [regel(.leerzeichen)]), speicher: ort)
        // Ordner nicht beschreibbar: das Zurückbenennen scheitert mit einem Fehler (kein „fehlt“/„geändert“).
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: t.url.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: t.url.path) }
        let r = U.rueckgaengig(try #require(ort.s.alle().first), speicher: ort.s)
        #expect(r.zurueck == 0)
        #expect(ort.s.alle().first?.schritte.count == 2)
        #expect(ort.s.alle().first?.rueckgaengigAm == nil)
    }
}
