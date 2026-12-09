import Testing
import Foundation
import Darwin
@testable import Ordnerwerk

@Suite struct LinksTests {
    typealias L = Links

    final class Ort {
        let t: TempOrdner
        init() throws { t = try TempOrdner() }
        var s: L.ProtokollSpeicher { .init(ordner: t.url.appendingPathComponent("p-ablage")) }
        var korb: URL { t.url.appendingPathComponent("korb") }
        /// Ein Papierkorb für Tests: verschiebt in einen Ordner im Testbaum.
        var papierkorb: Zusammenfuehren.Papierkorb {
            let k = korb
            return { u in
                try FileManager.default.createDirectory(at: k, withIntermediateDirectories: true)
                let z = k.appendingPathComponent(UUID().uuidString + "-" + u.lastPathComponent)
                try FileManager.default.moveItem(at: u, to: z)
                return z
            }
        }
    }

    private func plan(_ t: TempOrdner, _ originale: [String], art: L.Art, relativ: Bool = false, name: String? = nil, ordner: String = "links") throws -> L.Vorschau {
        try t.ordner(ordner)
        return L.vorschau(originale: originale.map { t.pfad($0) }, ordner: t.pfad(ordner), art: art, relativ: relativ, name: name)
    }
    private func anlegen(_ v: L.Vorschau, _ o: Ort) throws -> L.Bericht {
        L.anlegen(v, bestaetigung: try #require(v.bestaetigen(angezeigteAnzahl: v.zeilen.count)), speicher: o.s)
    }

    @Test func vorschauVeraendertNichts() throws {
        let t = try TempOrdner(); try t.datei("a.txt", "A")
        let v = try plan(t, ["a.txt"], art: .symlink)
        #expect(v.zeilen.count == 1 && !v.hatKonflikt)
        #expect(try FileManager.default.contentsOfDirectory(atPath: t.pfad("links")).isEmpty)
    }

    @Test func symlinkAbsolutUndRueckgaengig() throws {
        let t = try TempOrdner(), o = try Ort(); try t.datei("a.txt", "A")
        let v = try plan(t, ["a.txt"], art: .symlink, name: "neu")
        let b = try anlegen(v, o)
        #expect(b.erledigt == 1)
        let ziel = try FileManager.default.destinationOfSymbolicLink(atPath: t.pfad("links") + "/neu")
        #expect(ziel == t.pfad("a.txt"))
        #expect(try String(contentsOfFile: t.pfad("links/neu"), encoding: .utf8) == "A")
        let r = L.rueckgaengig(b.protokoll, speicher: o.s, papierkorb: o.papierkorb)
        #expect(r.zurueck == 1 && DateiStat.lese(t.pfad("links/neu")) == nil)
        #expect(t.existiert("a.txt"))                                   // Original unberührt
        #expect(o.s.alle().first?.rueckgaengigAm != nil)
    }

    @Test func symlinkRelativ() throws {
        let t = try TempOrdner(), o = try Ort(); try t.datei("daten/a.txt", "A")
        let v = try plan(t, ["daten/a.txt"], art: .symlink, relativ: true)
        _ = try anlegen(v, o)
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: t.pfad("links/a.txt")) == "../daten/a.txt")
        #expect(try String(contentsOfFile: t.pfad("links/a.txt"), encoding: .utf8) == "A")
    }

    @Test func relativerPfadRechnung() {
        #expect(L.relativerPfad(von: "/a/b", nach: "/a/b/c.txt") == "c.txt")
        #expect(L.relativerPfad(von: "/a/b", nach: "/a/c/d.txt") == "../c/d.txt")
        #expect(L.relativerPfad(von: "/a/b/c", nach: "/x") == "../../../x")
    }

    @Test func symlinkAufOrdnerUndKaputterLinkWirdAngezeigt() throws {
        let t = try TempOrdner(), o = try Ort(); try t.ordner("dir"); try t.datei("weg.txt", "x")
        let v = try plan(t, ["dir", "weg.txt"], art: .symlink)
        _ = try anlegen(v, o)
        try FileManager.default.removeItem(atPath: t.pfad("weg.txt"))
        let e = try L.finden(wurzel: t.url.appendingPathComponent("links"), unterordner: true, versteckte: false, abbruch: { false })
        #expect(e.funde.map(\.art) == [.symlink, .symlink])
        #expect(e.funde.map(\.kaputt) == [false, true])                 // dir ok, weg.txt kaputt
    }

    @Test func hardlinkTeiltDieDatei() throws {
        let t = try TempOrdner(), o = try Ort(); try t.datei("a.txt", "A")
        let v = try plan(t, ["a.txt"], art: .hardlink)
        let b = try anlegen(v, o)
        #expect(b.erledigt == 1)
        #expect(DateiStat.lese(t.pfad("a.txt"))?.inode == DateiStat.lese(t.pfad("links/a.txt"))?.inode)
        #expect(DateiStat.lese(t.pfad("a.txt"))?.verknuepfungen == 2)
        let e = try L.finden(wurzel: t.url, unterordner: true, versteckte: false, abbruch: { false })
        #expect(e.funde.filter { $0.art == .hardlink }.map(\.namen) == [2, 2])
        let r = L.rueckgaengig(b.protokoll, speicher: o.s, papierkorb: o.papierkorb)
        #expect(r.zurueck == 1 && DateiStat.lese(t.pfad("a.txt"))?.verknuepfungen == 2)   // der Name liegt jetzt im Test-Papierkorb, die Datei bleibt
        #expect(try String(contentsOfFile: t.pfad("a.txt"), encoding: .utf8) == "A")
    }

    @Test func hardlinkAufOrdnerOderLinkIstKonflikt() throws {
        let t = try TempOrdner(); try t.ordner("dir")
        let v = try plan(t, ["dir"], art: .hardlink)
        #expect(v.zeilen[0].konflikt == .hardlinkNurDatei)
        #expect(v.bestaetigen(angezeigteAnzahl: 1) == nil)
    }

    @Test func aliasWirdAngelegtUndAufgeloest() throws {
        let t = try TempOrdner(), o = try Ort(); try t.datei("a.txt", "A")
        let v = try plan(t, ["a.txt"], art: .alias, name: "A-Alias")
        let b = try anlegen(v, o)
        #expect(b.erledigt == 1)
        let u = URL(fileURLWithPath: t.pfad("links/A-Alias"))
        #expect((try u.resourceValues(forKeys: [.isAliasFileKey])).isAliasFile == true)
        #expect(try URL(resolvingAliasFileAt: u, options: [.withoutUI, .withoutMounting]).path == t.pfad("a.txt"))
        // keine Hilfsdateien übrig
        #expect(try FileManager.default.contentsOfDirectory(atPath: t.pfad("links")) == ["A-Alias"])
        let e = try L.finden(wurzel: t.url.appendingPathComponent("links"), unterordner: false, versteckte: false, abbruch: { false })
        #expect(e.funde.map(\.art) == [.alias] && e.funde[0].kaputt == false && e.funde[0].ziel == t.pfad("a.txt"))
        let r = L.rueckgaengig(b.protokoll, speicher: o.s, papierkorb: o.papierkorb)
        #expect(r.zurueck == 1 && t.existiert("a.txt") && DateiStat.lese(t.pfad("links/A-Alias")) == nil)
    }

    @Test func ueberschreibtNie() throws {
        let t = try TempOrdner(), o = try Ort(); try t.datei("a.txt", "A"); try t.datei("links/a.txt", "FREMD")
        let v = try plan(t, ["a.txt"], art: .symlink)
        #expect(v.zeilen[0].konflikt == .nameVorhanden)
        #expect(v.bestaetigen(angezeigteAnzahl: 1) == nil)
        // Name wird erst nach der Vorschau belegt: Anlegen überspringt statt zu überschreiben.
        let t2 = try TempOrdner(); try t2.datei("a.txt", "A")
        let v2 = try plan(t2, ["a.txt"], art: .symlink)
        try t2.datei("links/a.txt", "FREMD")
        for art in L.Art.allCases {
            let v3 = L.Vorschau(zeilen: v2.zeilen.map { L.Plan(original: $0.original, ordner: $0.ordner, name: $0.name, art: art, relativ: false, konflikt: nil) })
            let b = try anlegen(v3, o)
            #expect(b.erledigt == 0 && b.uebersprungen.first?.grund == .nameVorhanden, "\(art)")
        }
        #expect(try String(contentsOfFile: t2.pfad("links/a.txt"), encoding: .utf8) == "FREMD")
        #expect(try FileManager.default.contentsOfDirectory(atPath: t2.pfad("links")) == ["a.txt"])
    }

    @Test func bestaetigungNurBeiPassenderAnzahlOhneKonflikt() throws {
        let t = try TempOrdner(); try t.datei("a.txt"); try t.datei("b.txt")
        let v = try plan(t, ["a.txt", "b.txt"], art: .symlink)
        #expect(v.bestaetigen(angezeigteAnzahl: 1) == nil && v.bestaetigen(angezeigteAnzahl: 3) == nil)
        #expect(v.bestaetigen(angezeigteAnzahl: 2) != nil)
        #expect(L.Vorschau(zeilen: []).bestaetigen(angezeigteAnzahl: 0) == nil)
    }

    @Test func namenPruefung() throws {
        let t = try TempOrdner(); try t.datei("a.txt")
        for (n, k) in [("", L.Konflikt.nameLeer), ("  ", .nameLeer), ("a/b", .nameUngueltig), ("..", .nameUngueltig), (String(repeating: "x", count: 300), .nameUngueltig)] {
            let v = try plan(t, ["a.txt"], art: .symlink, name: n)
            // leerer Name heißt „wie das Original“; nur nicht-leere müssen gültig sein
            if n.isEmpty { #expect(v.zeilen[0].konflikt == nil) } else { #expect(v.zeilen[0].konflikt == k, "\(n.prefix(5))") }
        }
    }

    @Test func zweiOriginaleMitGleichemNamenUndFehlendeOrte() throws {
        let t = try TempOrdner(); try t.datei("x/a.txt"); try t.datei("y/A.txt")
        let v = try plan(t, ["x/a.txt", "y/A.txt"], art: .symlink)
        #expect(v.zeilen.map(\.konflikt) == [nil, .nameDoppelt])
        let w = L.vorschau(originale: [t.pfad("gibtsnicht")], ordner: t.pfad("links"), art: .symlink, relativ: false)
        #expect(w.zeilen[0].konflikt == .originalFehlt)
        let o = L.vorschau(originale: [t.pfad("x/a.txt")], ordner: t.pfad("nirgends"), art: .symlink, relativ: false)
        #expect(o.zeilen[0].konflikt == .ordnerFehlt)
    }

    @Test func rueckgaengigLaesstVeraenderteLinksStehen() throws {
        let t = try TempOrdner(), o = try Ort(); try t.datei("a.txt", "A"); try t.datei("b.txt", "B")
        let b = try anlegen(try plan(t, ["a.txt"], art: .symlink), o)
        // Der Link wird durch einen anderen ersetzt (zeigt woandershin).
        unlink(t.pfad("links/a.txt")); symlink(t.pfad("b.txt"), t.pfad("links/a.txt"))
        let r = L.rueckgaengig(b.protokoll, speicher: o.s, papierkorb: o.papierkorb)
        #expect(r.zurueck == 0 && r.uebersprungen.first?.grund == .geaendert)
        #expect(DateiStat.lese(t.pfad("links/a.txt"))?.art == .symlink)
    }

    @Test func anzeigenOhneUnterordnerUndVersteckte() throws {
        let t = try TempOrdner(); try t.datei("a.txt"); try t.datei("unter/b.txt")
        symlink(t.pfad("a.txt"), t.pfad("l1")); symlink(t.pfad("a.txt"), t.pfad(".l2")); symlink(t.pfad("a.txt"), t.pfad("unter/l3"))
        func namen(_ u: Bool, _ v: Bool) throws -> [String] {
            try L.finden(wurzel: t.url, unterordner: u, versteckte: v, abbruch: { false }).funde.map { ($0.pfad as NSString).lastPathComponent }
        }
        #expect(try namen(false, false) == ["l1"])
        #expect(try namen(true, false) == ["l1", "l3"])
        #expect(try namen(true, true).sorted() == [".l2", "l1", "l3"])
    }

    @Test func protokollWirdGespeichertUndGelesen() throws {
        let t = try TempOrdner(), o = try Ort(); try t.datei("a.txt")
        let b = try anlegen(try plan(t, ["a.txt"], art: .symlink), o)
        #expect(o.s.alle().first?.id == b.protokoll.id)
        #expect(o.s.alle().first?.schritte.first?.art == .symlink)
    }
}
