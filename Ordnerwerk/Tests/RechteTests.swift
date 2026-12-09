import Testing
import Foundation
import Darwin
@testable import Ordnerwerk

@Suite struct RechteTests {
    typealias R = Rechte

    final class Ort {
        let t: TempOrdner
        init() throws { t = try TempOrdner() }
        var s: R.ProtokollSpeicher { .init(ordner: t.url.appendingPathComponent("p-ablage")) }
    }
    private func m(_ p: String) -> UInt16 { var st = stat(); lstat(p, &st); return UInt16(st.st_mode & 0o7777) }
    private func g(_ p: String) -> UInt32 { var st = stat(); lstat(p, &st); return st.st_gid }
    private func e(datei: UInt16? = nil, ordner: UInt16? = nil, gruppe: gid_t? = nil, rekursiv: Bool = false) -> R.Einstellung {
        R.Einstellung(dateiModus: datei, ordnerModus: ordner, gruppe: gruppe, rekursiv: rekursiv)
    }
    private func vor(_ pfade: [String], _ x: R.Einstellung, uid: uid_t = geteuid()) throws -> R.Vorschau {
        try R.vorschau(pfade: pfade, einstellung: x, uid: uid, abbruch: { false })
    }
    private func laufe(_ v: R.Vorschau, _ o: Ort, wort: Bool = true, abbruch: @escaping () -> Bool = { false }) throws -> R.Bericht {
        R.anwenden(v, bestaetigung: try #require(v.bestaetigen(angezeigteAnzahl: v.auszufuehren.count, wortOk: wort)), speicher: o.s, abbruch: abbruch)
    }

    @Test func anzeigeHelfer() {
        #expect(R.symbolisch(0o755) == "rwxr-xr-x" && R.symbolisch(0o640) == "rw-r-----" && R.symbolisch(0) == "---------")
        #expect(R.oktal(0o644) == "644" && R.oktal(0o7) == "007" && R.oktal(0o4755) == "755")
    }

    @Test func vorschauVeraendertNichtsUndBehaeltSonderbits() throws {
        let t = try TempOrdner(); let p = try t.datei("a.txt", "A").path
        chmod(p, 0o4755)
        let v = try vor([p], e(datei: 0o600))
        #expect(m(p) == 0o4755)                                               // unverändert
        #expect(v.zeilen.count == 1 && v.auszufuehren.count == 1)
        #expect(v.zeilen[0].altModus == 0o4755 && v.zeilen[0].neuModus == 0o4600)   // setuid bleibt
        #expect(v.bestaetigen(angezeigteAnzahl: 1, wortOk: false) == nil || !v.brauchtWort)
    }

    @Test func aendernUndRueckgaengig() throws {
        let t = try TempOrdner(), o = try Ort(); let p = try t.datei("a.txt", "A").path
        chmod(p, 0o644)
        let b = try laufe(try vor([p], e(datei: 0o600)), o)
        #expect(b.geaendert == 1 && m(p) == 0o600)
        #expect(o.s.alle().first?.abgeschlossen == true)
        let r = R.rueckgaengig(b.protokoll, speicher: o.s)
        #expect(r.zurueck == 1 && m(p) == 0o644)
        #expect(o.s.alle().first?.rueckgaengigAm != nil)
        #expect(R.rueckgaengig(b.protokoll, speicher: o.s).zurueck == 0)       // nur einmal
    }

    @Test func schonSoWirdNichtGeaendert() throws {
        let t = try TempOrdner(); let p = try t.datei("a.txt").path
        chmod(p, 0o600)
        let v = try vor([p], e(datei: 0o600))
        #expect(v.auszufuehren.isEmpty && v.schonSo == 1)
        #expect(v.bestaetigen(angezeigteAnzahl: 0, wortOk: true) == nil)
    }

    @Test func rekursivOhneSymlinksUndPakete() throws {
        let t = try TempOrdner(), o = try Ort()
        try t.datei("top/a.txt"); try t.datei("top/unter/b.txt"); try t.datei("top/App.app/Contents/x"); try t.datei("aussen.txt")
        symlink(t.pfad("aussen.txt"), t.pfad("top/link"))
        chmod(t.pfad("aussen.txt"), 0o644)
        let v = try vor([t.pfad("top")], e(datei: 0o600, ordner: 0o700, rekursiv: true))
        let namen = Set(v.zeilen.map { String($0.pfad.dropFirst(t.pfad("top").count)) })
        #expect(namen == ["", "/a.txt", "/unter", "/unter/b.txt", "/App.app"], Comment(rawValue: "\(namen.sorted())"))        // Link und Paketinneres fehlen
        #expect(v.uebersprungen >= 2)
        #expect(v.brauchtWort)                                                         // Rekursion verlangt das Wort
        #expect(v.bestaetigen(angezeigteAnzahl: v.auszufuehren.count, wortOk: false) == nil)
        let b = try laufe(v, o)
        #expect(b.geaendert == v.auszufuehren.count)
        #expect(m(t.pfad("top/a.txt")) == 0o600 && m(t.pfad("top/unter")) == 0o700)
        #expect(m(t.pfad("aussen.txt")) == 0o644)                                      // über den Link nichts angefasst
        #expect(m(t.pfad("top/App.app/Contents/x")) != 0o600)
        let r = R.rueckgaengig(b.protokoll, speicher: o.s)
        #expect(r.zurueck == b.geaendert)
    }

    @Test func aussperrenIstEinSperrenderKonflikt() throws {
        let t = try TempOrdner(); let a = try t.datei("a.txt").path; try t.ordner("d")
        let v1 = try vor([a], e(datei: 0o044))
        #expect(v1.zeilen[0].konflikt == .ausgesperrt && v1.hatSperrendenKonflikt)
        #expect(v1.bestaetigen(angezeigteAnzahl: 1, wortOk: true) == nil)
        let v2 = try vor([t.pfad("d")], e(ordner: 0o600))                              // Ordner ohne „ausführen“ für den Besitzer
        #expect(v2.zeilen[0].konflikt == .ausgesperrt)
        #expect(try vor([t.pfad("d")], e(ordner: 0o500)).zeilen[0].konflikt == nil)
    }

    @Test func fremdeEintraegeWerdenUebersprungen() throws {
        let t = try TempOrdner(); let p = try t.datei("a.txt").path
        let v = try vor([p], e(datei: 0o600), uid: geteuid() &+ 1)
        #expect(v.zeilen[0].konflikt == .fremderBesitzer && v.fremde == 1)
        #expect(v.auszufuehren.isEmpty && !v.hatSperrendenKonflikt)
    }

    @Test func systemorteSindGesperrt() throws {
        let v = try vor(["/usr/bin"], e(ordner: 0o755))
        #expect(v.zeilen.first?.konflikt == .gesperrterOrt && v.hatSperrendenKonflikt)
        let h = try vor([NSHomeDirectory()], e(ordner: 0o755))
        #expect(h.zeilen.first?.konflikt == .gesperrterOrt)                            // Benutzerordner selbst
    }

    @Test func linksUndFehlendeWerdenGezaehltNichtGeaendert() throws {
        let t = try TempOrdner(); try t.datei("a.txt"); symlink(t.pfad("a.txt"), t.pfad("l"))
        let v = try vor([t.pfad("l"), t.pfad("fehlt")], e(datei: 0o600))
        #expect(v.zeilen.isEmpty && v.uebersprungen == 2)
    }

    @Test func bestaetigungBraeuchtPassendeAnzahlUndWortBeiViel() throws {
        let t = try TempOrdner()
        var pfade: [String] = []
        for i in 0..<R.wortAb { let p = try t.datei("f\(i).txt").path; chmod(p, 0o644); pfade.append(p) }
        let v = try vor(pfade, e(datei: 0o600))
        #expect(v.auszufuehren.count == R.wortAb && v.brauchtWort)
        #expect(v.bestaetigen(angezeigteAnzahl: R.wortAb, wortOk: false) == nil)
        #expect(v.bestaetigen(angezeigteAnzahl: R.wortAb - 1, wortOk: true) == nil)
        #expect(v.bestaetigen(angezeigteAnzahl: R.wortAb, wortOk: true) != nil)
        // Wenige Einträge ohne Warnung: kein Wort nötig.
        let w = try vor(Array(pfade.prefix(3)), e(datei: 0o600))
        #expect(!w.brauchtWort && w.bestaetigen(angezeigteAnzahl: 3, wortOk: false) != nil)
    }

    @Test func schreibbarFuerAndereWarntUndVerlangtWort() throws {
        let t = try TempOrdner(); let p = try t.datei("a.txt").path; chmod(p, 0o644)
        let v = try vor([p], e(datei: 0o666))
        #expect(v.warnungen == [.andereSchreiben] && v.brauchtWort)
    }

    @Test func paketDirektGewaehltWarntUndGehtNichtInsInnere() throws {
        let t = try TempOrdner(); try t.datei("X.app/Contents/y")
        let v = try vor([t.pfad("X.app")], e(ordner: 0o700, rekursiv: true))
        #expect(v.zeilen.count == 1 && v.warnungen.contains(.paket))
    }

    @Test func protokollVorDemAendernUndOhneProtokollKeineAenderung() throws {
        let t = try TempOrdner(); let p = try t.datei("a.txt").path; chmod(p, 0o644)
        let v = try vor([p], e(datei: 0o600))
        // Speicherort nicht beschreibbar: unter einer Datei lässt sich kein Ordner anlegen.
        let kaputt = R.ProtokollSpeicher(ordner: URL(fileURLWithPath: p).appendingPathComponent("nein"))
        let b = R.anwenden(v, bestaetigung: try #require(v.bestaetigen(angezeigteAnzahl: 1, wortOk: true)), speicher: kaputt)
        #expect(b.ohneProtokoll && b.geaendert == 0 && m(p) == 0o644)
    }

    @Test func abbruchMittendrinUndAbsturzSimulationLassenSichZuruecknehmen() throws {
        let t = try TempOrdner(), o = try Ort()
        var pfade: [String] = []
        for i in 0..<4 { let p = try t.datei("f\(i).txt").path; chmod(p, 0o644); pfade.append(p) }
        let v = try vor(pfade, e(datei: 0o600))
        var n = 0
        let b = try laufe(v, o, abbruch: { n += 1; return n > 2 })
        #expect(b.geaendert == 2 && pfade.filter { m($0) == 0o600 }.count == 2)
        #expect(o.s.alle().first?.schritte.count == 2)
        // Absturz: Protokoll mit allen vier Schritten, aber nur der erste ist gelaufen.
        let t2 = try TempOrdner()
        var q: [String] = []
        for i in 0..<3 { let p = try t2.datei("g\(i).txt").path; chmod(p, 0o644); q.append(p) }
        let v2 = try vor(q, e(datei: 0o600))
        let schritte = v2.auszufuehren.map { R.Schritt(pfad: $0.pfad, inode: $0.inode, geraet: $0.geraet, altModus: $0.altModus,
                                                       neuModus: $0.neuModus, altGid: $0.altGid, neuGid: $0.neuGid) }
        chmod(q[0], 0o600)
        let proto = R.Protokoll(id: UUID(), datum: Date(), schritte: schritte, abgeschlossen: false, rueckgaengigAm: nil)
        let r = R.rueckgaengig(proto, speicher: o.s)
        #expect(r.zurueck == 1 && r.uebersprungen.isEmpty && q.allSatisfy { m($0) == 0o644 })
    }

    @Test func rueckgaengigLaesstZwischenzeitlichGeaendertesStehen() throws {
        let t = try TempOrdner(), o = try Ort(); let p = try t.datei("a.txt").path; chmod(p, 0o644)
        let b = try laufe(try vor([p], e(datei: 0o600)), o)
        chmod(p, 0o640)                                                                // jemand ändert dazwischen
        let r = R.rueckgaengig(b.protokoll, speicher: o.s)
        #expect(r.zurueck == 0 && r.uebersprungen.first?.grund == .geaendert && m(p) == 0o640)
    }

    @Test func zwischenzeitlichGeaenderteDateiWirdBeimAendernUebersprungen() throws {
        let t = try TempOrdner(), o = try Ort(); let p = try t.datei("a.txt").path; chmod(p, 0o644)
        let v = try vor([p], e(datei: 0o600))
        chmod(p, 0o664)                                                                // nach der Vorschau
        let b = try laufe(v, o)
        #expect(b.geaendert == 0 && b.uebersprungen.first?.grund == .geaendert && m(p) == 0o664)
    }

    @Test func dateiOhneAlleRechteLaesstSichAendernUndZuruecksetzen() throws {
        let t = try TempOrdner(), o = try Ort(); let p = try t.datei("zu.txt", "x").path; chmod(p, 0o000)
        defer { chmod(p, 0o600) }
        let b = try laufe(try vor([p], e(datei: 0o600)), o)
        #expect(b.geaendert == 1 && m(p) == 0o600)
        #expect(R.rueckgaengig(b.protokoll, speicher: o.s).zurueck == 1 && m(p) == 0o000)
    }

    @Test func gruppeNurAusEigenenGruppen() throws {
        let t = try TempOrdner(), o = try Ort(); let p = try t.datei("a.txt").path
        let fremd = try vor([p], e(gruppe: 4_000_000))
        #expect(fremd.zeilen[0].konflikt == .gruppeNichtErlaubt && fremd.hatSperrendenKonflikt)
        // Wechsel auf eine andere eigene Gruppe (falls der Benutzer in mehreren ist).
        if let andere = R.eigeneGruppen().first(where: { $0 != g(p) }) {
            let alt = g(p)
            let b = try laufe(try vor([p], e(gruppe: andere)), o)
            #expect(b.geaendert == 1 && g(p) == andere)
            #expect(R.rueckgaengig(b.protokoll, speicher: o.s).zurueck == 1 && g(p) == alt)
        }
    }

    @Test func gruppenwechselBehaeltSetgid() throws {
        let t = try TempOrdner(), o = try Ort(); let p = try t.datei("a.txt").path
        chmod(p, 0o2644)
        guard m(p) == 0o2644, let andere = R.eigeneGruppen().first(where: { $0 != g(p) }) else { return }   // sonst nicht prüfbar
        let b = try laufe(try vor([p], e(gruppe: andere)), o)
        #expect(b.geaendert == 1 && g(p) == andere)
        #expect(m(p) == 0o2644)
    }

    @Test func besitzerWirdNieGeaendert() throws {
        let t = try TempOrdner(), o = try Ort(); let p = try t.datei("a.txt").path
        var st = stat(); lstat(p, &st); let uid = st.st_uid
        _ = try laufe(try vor([p], e(datei: 0o600)), o)
        lstat(p, &st)
        #expect(st.st_uid == uid)
    }
}

@Suite struct RechteWortTests {
    private func katalog() throws -> [String: Any] {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../Resources/Localizable.xcstrings").standardized
        return (try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any])["strings"] as! [String: Any]
    }
    private func text(_ k: [String: Any], _ schluessel: String, _ sprache: String) -> String {
        let l = (k[schluessel] as! [String: Any])["localizations"] as! [String: Any]
        return ((l[sprache] as! [String: Any])["stringUnit"] as! [String: Any])["value"] as! String
    }

    @Test func bestaetigungswortIstInJederSpracheAndersGrossUndImHinweis() throws {
        let k = try katalog()
        let worte = SprachenTests.sprachen.map { text(k, "rch.word", $0) }
        #expect(Set(worte).count == worte.count && worte.allSatisfy { $0 == $0.uppercased() })
        #expect(Set(worte).isDisjoint(with: SprachenTests.sprachen.map { text(k, "confirm.word", $0) }))   // nicht das Löschwort
        for s in SprachenTests.sprachen {
            // Der Hinweis nimmt das Wort als Platzhalter %@; die App setzt es ein. Prüfen, dass der Platzhalter da ist.
            #expect(text(k, "rch.confirm.type %@", s).contains("%@"), Comment(rawValue: s))
        }
    }
}
