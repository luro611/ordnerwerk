import Testing
import Foundation
@testable import Ordnerwerk

@Suite struct ArchiveTests {
    typealias A = Archive

    final class Ort {
        let t: TempOrdner
        init() throws { t = try TempOrdner() }
        var s: A.ProtokollSpeicher { .init(ordner: t.url.appendingPathComponent("p-ablage")) }
        var korb: URL { t.url.appendingPathComponent("korb") }
        var papierkorb: A.Papierkorb {
            let k = korb
            return { u in
                try FileManager.default.createDirectory(at: k, withIntermediateDirectories: true)
                let z = k.appendingPathComponent(UUID().uuidString + "-" + u.lastPathComponent)
                try FileManager.default.moveItem(at: u, to: z)
                return z
            }
        }
    }

    /// Baut mit bsdtar ein Archiv aus dem Ordner „quelle“ im Testbaum.
    @discardableResult
    private func packe(_ t: TempOrdner, _ args: [String], cwd: String? = nil) throws -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: A.bsdtar)
        p.arguments = args
        p.currentDirectoryURL = URL(fileURLWithPath: cwd ?? t.url.path)
        p.environment = ["LC_ALL": "en_US.UTF-8"]
        p.standardError = FileHandle.nullDevice
        try p.run(); p.waitUntilExit()
        return p.terminationStatus
    }
    private func beispiel(_ t: TempOrdner) throws {
        try t.datei("quelle/a.txt", "hallo"); try t.datei("quelle/sub/b c.txt", "b"); try t.datei("quelle/mit leer/ü x/z.txt", "z")
        try t.datei("quelle/[x].txt", "stern")
        symlink("a.txt", t.pfad("quelle/lnk"))
        try packe(t, ["--format", "zip", "-cf", "t.zip", "-C", "quelle", "."])
        try packe(t, ["-czf", "t.tgz", "-C", "quelle", "."])
        try packe(t, ["-cf", "t.tar", "-C", "quelle", "."])
    }
    private func lesen(_ p: String) throws -> A.Inhalt { try A.lesen(archiv: p, abbruch: { false }) }

    @Test func endungenUndBasisName() {
        for n in ["a.zip", "a.7z", "a.RAR", "a.TAR", "a.tgz", "a.tar.gz", "a.tar.bz2", "a.tar.xz", "a.TBZ2"] { #expect(A.istArchiv(n), Comment(rawValue: n)) }
        for n in ["a.txt", "zip", "a.gz", "a.cab"] { #expect(!A.istArchiv(n), Comment(rawValue: n)) }
        #expect(A.basisName("foo.tar.gz") == "foo" && A.basisName("bar.zip") == "bar" && A.basisName("x.y.tgz") == "x.y")
    }

    @Test func zeilenWerdenGelesen() {
        let d = A.zeile("drwxr-xr-x  0 501    0           0 Dec  9 18:34 ./sub/")
        #expect(d.eintrag?.pfad == "sub" && d.eintrag?.istOrdner == true)
        let f = A.zeile("-rw-r--r--  0 501    0        1234 Dec  9  2024 ./mit leer/ü x/z → 1.txt")
        #expect(f.eintrag?.pfad == "mit leer/ü x/z → 1.txt" && f.eintrag?.groesse == 1234 && f.eintrag?.datum == "Dec 9 2024")
        let l = A.zeile("lrwxr-xr-x  0 501    0           0 Dec  9 18:34 ./lnk -> a.txt")
        #expect(l.eintrag?.istLink == true && l.eintrag?.linkZiel == "a.txt" && l.eintrag?.pfad == "lnk")
        #expect(A.zeile("müll").gelesen == false)
        #expect(A.zeile("-rw-r--r--  0 0 0 5 Dec  9 18:34 ../draussen.txt").eintrag == nil)
        #expect(A.zeile("-rw-r--r--  0 0 0 5 Dec  9 18:34 /abs.txt").eintrag == nil)
    }

    @Test func lesenUndEbenenFuerAlleFormate() throws {
        let t = try TempOrdner(); try beispiel(t)
        for f in ["t.zip", "t.tgz", "t.tar"] {
            let i = try lesen(t.pfad(f))
            let wurzel = A.ebene(i, pfad: "")
            #expect(wurzel.map(\.name) == ["mit leer", "sub", "[x].txt", "a.txt", "lnk"], Comment(rawValue: "\(f): \(wurzel.map(\.name))"))
            #expect(wurzel.first { $0.name == "lnk" }?.istLink == true)
            #expect(A.ebene(i, pfad: "sub").map(\.name) == ["b c.txt"])
            #expect(A.ebene(i, pfad: "mit leer").map(\.name) == ["ü x"] && A.ebene(i, pfad: "mit leer/ü x").map(\.name) == ["z.txt"])
            #expect(wurzel.first { $0.name == "sub" }?.groesse == 1 && wurzel.first { $0.name == "sub" }?.anzahl == 1)
        }
    }

    @Test func fehlendeZwischenordnerWerdenErgaenzt() {
        let i = A.Inhalt(eintraege: [A.Eintrag(pfad: "x/y/z.txt", istOrdner: false, istLink: false, linkZiel: nil, groesse: 3, datum: "")])
        #expect(A.ebene(i, pfad: "").map(\.name) == ["x"] && A.ebene(i, pfad: "").first?.istOrdner == true)
        #expect(A.ebene(i, pfad: "x").map(\.name) == ["y"] && A.ebene(i, pfad: "x/y").map(\.name) == ["z.txt"])
    }

    @Test func kaputtesArchivWirdAbgelehnt() throws {
        let t = try TempOrdner(); try t.datei("kaputt.zip", "das ist kein zip")
        #expect(throws: A.Fehler.self) { try lesen(t.pfad("kaputt.zip")) }
        #expect(throws: A.Fehler.self) { try lesen(t.pfad("gibts-nicht.zip")) }
    }

    @Test func vorschauVeraendertNichtsUndRechnet() throws {
        let t = try TempOrdner(); try beispiel(t); try t.ordner("ziel")
        let i = try lesen(t.pfad("t.zip"))
        let v = A.vorschau(inhalt: i, archiv: t.pfad("t.zip"), zielBasis: t.pfad("ziel"), auswahl: nil)
        #expect(v.zielName == "t" && v.konflikt == nil && v.anzahl == i.eintraege.count && v.groesse == i.gesamtGroesse)
        #expect(try FileManager.default.contentsOfDirectory(atPath: t.pfad("ziel")).isEmpty)
        #expect(v.bestaetigen(angezeigteAnzahl: v.anzahl) != nil && v.bestaetigen(angezeigteAnzahl: v.anzahl + 1) == nil)
        let s = A.vorschau(inhalt: i, archiv: t.pfad("t.zip"), zielBasis: t.pfad("ziel"), auswahl: ["sub"])
        #expect(s.anzahl == 2)                                                      // Ordner und Datei
        #expect(A.vorschau(inhalt: i, archiv: t.pfad("t.zip"), zielBasis: t.pfad("ziel"), auswahl: []).konflikt == .nichtsGewaehlt)
        #expect(A.vorschau(inhalt: i, archiv: t.pfad("t.zip"), zielBasis: t.pfad("nirgends"), auswahl: nil).konflikt == .zielFehlt)
        #expect(A.vorschau(inhalt: i, archiv: t.pfad("t.zip"), zielBasis: t.pfad("ziel"), auswahl: nil, freierPlatz: { _ in 1 }).konflikt == .zuWenigPlatz)
        var zu = i; zu.abgeschnitten = true
        #expect(A.vorschau(inhalt: zu, archiv: t.pfad("t.zip"), zielBasis: t.pfad("ziel"), auswahl: nil).konflikt == .zuViele)
    }

    @Test func entpackenAllesInNeuenOrdnerUndNieUeberschreiben() throws {
        let t = try TempOrdner(), o = try Ort(); try beispiel(t); try t.ordner("ziel")
        for f in ["t.zip", "t.tgz", "t.tar"] {
            let i = try lesen(t.pfad(f))
            let v = A.vorschau(inhalt: i, archiv: t.pfad(f), zielBasis: t.pfad("ziel"), auswahl: nil)
            let b = A.entpacken(v, bestaetigung: try #require(v.bestaetigen(angezeigteAnzahl: v.anzahl)), speicher: o.s)
            #expect(b.ausgang == .fertig, Comment(rawValue: f))
            #expect(try String(contentsOfFile: v.zielPfad + "/a.txt", encoding: .utf8) == "hallo")
            #expect(try String(contentsOfFile: v.zielPfad + "/mit leer/ü x/z.txt", encoding: .utf8) == "z")
            #expect(try String(contentsOfFile: v.zielPfad + "/[x].txt", encoding: .utf8) == "stern")
        }
        // Jeder Lauf bekam einen eigenen Ordner: t, t 2, t 3
        #expect(try FileManager.default.contentsOfDirectory(atPath: t.pfad("ziel")).sorted() == ["t", "t 2", "t 3"])
        // Ein schon vorhandener Zielordner wird nie beschrieben.
        try t.datei("ziel/vorhanden/behalten.txt", "BLEIBT")
        let i = try lesen(t.pfad("t.zip"))
        let v = A.Vorschau(archiv: t.pfad("t.zip"), zielBasis: t.pfad("ziel"), zielName: "vorhanden", auswahl: nil, anzahl: i.eintraege.count, groesse: 0, konflikt: nil)
        let b = A.entpacken(v, bestaetigung: try #require(v.bestaetigen(angezeigteAnzahl: v.anzahl)), speicher: o.s)
        #expect(b.ausgang == .fehler)
        #expect(try FileManager.default.contentsOfDirectory(atPath: t.pfad("ziel/vorhanden")) == ["behalten.txt"])
    }

    @Test func passwortZipWirdNieAlsFertigGemeldet() throws {
        let t = try TempOrdner(), o = try Ort(); try t.datei("w/a.txt", "hallo"); try t.ordner("ziel")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        p.arguments = ["-q", "-P", "geheim", t.pfad("enc.zip"), "a.txt"]
        p.currentDirectoryURL = URL(fileURLWithPath: t.pfad("w"))
        try p.run(); p.waitUntilExit()
        let v = A.vorschau(inhalt: try lesen(t.pfad("enc.zip")), archiv: t.pfad("enc.zip"), zielBasis: t.pfad("ziel"), auswahl: nil)
        let weg = t.url.appendingPathComponent("papierkorb-test")
        let b = A.entpacken(v, bestaetigung: try #require(v.bestaetigen(angezeigteAnzahl: v.anzahl)), speicher: o.s,
                            papierkorb: { u in try FileManager.default.moveItem(at: u, to: weg); return weg })
        #expect(b.ausgang == .fehler && b.protokoll == nil)
        #expect(!FileManager.default.fileExists(atPath: v.zielPfad), "keine halben oder leeren Dateien im Ziel")
    }

    private func passwortArchiv(_ t: TempOrdner, link: String? = nil) throws {
        try t.datei("w/Ord ner/a.txt", "hallo"); try t.datei("w/x[1].txt", "stern"); try t.ordner("ziel")
        if let link { try FileManager.default.createSymbolicLink(atPath: t.pfad("w/Ord ner/raus"), withDestinationPath: link) }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: try #require(Komprimieren.siebenZip(), "7-Zip fehlt"))
        p.arguments = ["a", "-tzip", "-mem=AES256", "-snl", "-pgeheim", t.pfad("aes.zip"), "."]
        p.currentDirectoryURL = URL(fileURLWithPath: t.pfad("w"))
        p.standardOutput = FileHandle.nullDevice
        try p.run(); p.waitUntilExit()
    }

    private func entpacke(_ t: TempOrdner, _ o: Ort, passwort: String?, auswahl: [String]? = nil) throws -> (A.Bericht, A.Vorschau) {
        let i = try lesen(t.pfad("aes.zip"))
        #expect(i.verschluesselt)
        let v = A.vorschau(inhalt: i, archiv: t.pfad("aes.zip"), zielBasis: t.pfad("ziel"), auswahl: auswahl)
        let weg = t.url.appendingPathComponent("papierkorb-test")
        let b = A.entpacken(v, bestaetigung: try #require(v.bestaetigen(angezeigteAnzahl: v.anzahl)), speicher: o.s,
                            papierkorb: { u in try FileManager.default.moveItem(at: u, to: weg); return weg }, passwort: passwort)
        return (b, v)
    }

    @Test func passwortZipMitRichtigemPasswort() throws {
        let t = try TempOrdner(), o = try Ort(); try passwortArchiv(t)
        let (b, v) = try entpacke(t, o, passwort: "geheim")
        #expect(b.ausgang == .fertig, Comment(rawValue: b.hinweise.joined()))
        #expect(try String(contentsOfFile: v.zielPfad + "/Ord ner/a.txt", encoding: .utf8) == "hallo")
        #expect(try String(contentsOfFile: v.zielPfad + "/x[1].txt", encoding: .utf8) == "stern")
    }

    @Test func passwortZipNurAuswahl() throws {
        let t = try TempOrdner(), o = try Ort(); try passwortArchiv(t)
        let (b, v) = try entpacke(t, o, passwort: "geheim", auswahl: ["x[1].txt"])
        #expect(b.ausgang == .fertig)
        #expect(try FileManager.default.contentsOfDirectory(atPath: v.zielPfad) == ["x[1].txt"])
    }

    @Test func passwortZipFalschesOderLeeresPasswortLaesstNichtsStehen() throws {
        for pw in ["falsch", ""] {
            let t = try TempOrdner(), o = try Ort(); try passwortArchiv(t)
            let (b, v) = try entpacke(t, o, passwort: pw)
            #expect(b.ausgang == .fehler && b.protokoll == nil, "\(pw)")
            #expect(!FileManager.default.fileExists(atPath: v.zielPfad), "\(pw)")
        }
    }

    @Test func passwortZipMitLinkNachAussenWirdNieAlsFertigGemeldet() throws {
        let t = try TempOrdner(), o = try Ort(); try passwortArchiv(t, link: "../../../draussen")
        let (b, v) = try entpacke(t, o, passwort: "geheim")
        #expect(b.ausgang == .fehler)
        #expect(!FileManager.default.fileExists(atPath: v.zielPfad))
    }

    @Test func passwortZipFehlendeAuswahlIstNieFertig() throws {
        let t = try TempOrdner(), o = try Ort(); try passwortArchiv(t)
        let i = try lesen(t.pfad("aes.zip"))
        var v = A.vorschau(inhalt: i, archiv: t.pfad("aes.zip"), zielBasis: t.pfad("ziel"), auswahl: ["x[1].txt"])
        v.erwarteteDateien = 2   // wie wenn 7-Zip einen gewählten Namen nicht findet
        let weg = t.url.appendingPathComponent("papierkorb-test")
        let b = A.entpacken(v, bestaetigung: try #require(v.bestaetigen(angezeigteAnzahl: v.anzahl)), speicher: o.s,
                            papierkorb: { u in try FileManager.default.moveItem(at: u, to: weg); return weg }, passwort: "geheim")
        #expect(b.ausgang == .fehler && b.protokoll == nil)
        #expect(!FileManager.default.fileExists(atPath: v.zielPfad))
    }

    @Test func keinZwischenordnerBleibtZurueck() throws {
        for pw in ["geheim", "falsch"] {
            let t = try TempOrdner(), o = try Ort(); try passwortArchiv(t)
            let (b, v) = try entpacke(t, o, passwort: pw)
            #expect(try FileManager.default.contentsOfDirectory(atPath: t.pfad("ziel")) == (pw == "geheim" ? [v.zielName] : []))
            #expect(b.protokoll?.ziel == (pw == "geheim" ? v.zielPfad : nil))
        }
    }

    @Test func umbenennenUeberschreibtNichts() throws {
        let t = try TempOrdner(); try t.datei("a/neu.txt", "n"); try t.ordner("b")
        #expect(!A.umbenennen(t.pfad("a"), nach: t.pfad("b")))
        #expect(t.existiert("a/neu.txt"))
    }

    @Test func prozentAusSiebenZipAusgabe() {
        let p = A.Prozent()
        p.lies(Data("  0M Scan\u{8}\u{8}".utf8)); #expect(p.wert == nil)
        p.lies(Data("  7% 3 - a\u{8} 42% 9 - b".utf8)); #expect(p.wert == 42)
    }

    @Test func ohnePasswortNichtAlsVerschluesseltErkannt() throws {
        let t = try TempOrdner(); try beispiel(t)
        #expect(try lesen(t.pfad("t.zip")).verschluesselt == false)
    }

    @Test func nurUnsicherePfadeSindKeinFehler() {
        #expect(Archive.nurUnsicherePfadeVerweigert("x: Path contains '..'\nbsdtar: Error exit delayed from previous errors.\n"))
        #expect(!Archive.nurUnsicherePfadeVerweigert("a.txt: Too many incorrect passphrases\nbsdtar: Error exit delayed from previous errors."))
        #expect(!Archive.nurUnsicherePfadeVerweigert("x: Path contains '..'\ny: Truncated input file\n"))
        #expect(!Archive.nurUnsicherePfadeVerweigert(""))
    }

    @Test func linkWirdAlsLinkEntpackt() throws {
        let t = try TempOrdner(), o = try Ort(); try beispiel(t); try t.ordner("ziel")
        let v = A.vorschau(inhalt: try lesen(t.pfad("t.tgz")), archiv: t.pfad("t.tgz"), zielBasis: t.pfad("ziel"), auswahl: nil)
        _ = A.entpacken(v, bestaetigung: try #require(v.bestaetigen(angezeigteAnzahl: v.anzahl)), speicher: o.s)
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: v.zielPfad + "/lnk") == "a.txt")
    }

    @Test func auswahlEntpacktNurDasGewaehlteAuchMitSonderzeichen() throws {
        let t = try TempOrdner(), o = try Ort(); try beispiel(t); try t.ordner("ziel")
        let i = try lesen(t.pfad("t.zip"))
        let v = A.vorschau(inhalt: i, archiv: t.pfad("t.zip"), zielBasis: t.pfad("ziel"), auswahl: ["[x].txt", "sub"])
        let b = A.entpacken(v, bestaetigung: try #require(v.bestaetigen(angezeigteAnzahl: v.anzahl)), speicher: o.s)
        #expect(b.ausgang == .fertig)
        #expect(try FileManager.default.contentsOfDirectory(atPath: v.zielPfad).sorted() == ["[x].txt", "sub"])
        #expect(A.muster("a*b?[c]\\") == "a\\*b\\?\\[c\\]\\\\")
    }

    @Test func pfadeMitPunktPunktWerdenNieAusserhalbEntpackt() throws {
        let t = try TempOrdner(), o = try Ort()
        try t.datei("w/innen/ok.txt", "ok"); try t.datei("w/outside.txt", "OUT"); try t.ordner("ziel")
        // „-P“ erlaubt beim Packen Namen mit „..“; die App darf sie weder zeigen noch entpacken.
        try packe(t, ["-cPf", t.pfad("evil.tar"), "../outside.txt", "ok.txt"], cwd: t.pfad("w/innen"))
        let i = try lesen(t.pfad("evil.tar"))
        #expect(i.eintraege.map(\.pfad) == ["ok.txt"] && i.abgelehnt == 1)
        let v = A.vorschau(inhalt: i, archiv: t.pfad("evil.tar"), zielBasis: t.pfad("ziel"), auswahl: nil)
        try FileManager.default.removeItem(atPath: t.pfad("w/outside.txt"))
        _ = A.entpacken(v, bestaetigung: try #require(v.bestaetigen(angezeigteAnzahl: v.anzahl)), speicher: o.s)
        #expect(!t.existiert("w/outside.txt") && !t.existiert("ziel/outside.txt") && !t.existiert("outside.txt"))
        #expect(t.existiert("ziel/evil/ok.txt"))
    }

    @Test func rueckgaengigNurBeiUnveraendertemOrdner() throws {
        let t = try TempOrdner(), o = try Ort(); try beispiel(t); try t.ordner("ziel")
        func lauf() throws -> A.Bericht {
            let v = A.vorschau(inhalt: try lesen(t.pfad("t.zip")), archiv: t.pfad("t.zip"), zielBasis: t.pfad("ziel"), auswahl: nil)
            return A.entpacken(v, bestaetigung: try #require(v.bestaetigen(angezeigteAnzahl: v.anzahl)), speicher: o.s)
        }
        let b1 = try lauf()
        let p1 = try #require(b1.protokoll)
        #expect(A.rueckgaengig(p1, speicher: o.s, papierkorb: o.papierkorb) == .zurueck)
        #expect(!t.existiert("ziel/t") && o.s.alle().first { $0.id == p1.id }?.rueckgaengigAm != nil)
        let erledigt = try #require(o.s.alle().first { $0.id == p1.id })
        #expect(A.rueckgaengig(erledigt, speicher: o.s, papierkorb: o.papierkorb) == .schonErledigt)
        // Zweiter Lauf, dann etwas hinzufügen: bleibt liegen.
        let p2 = try #require(try lauf().protokoll)
        try t.datei("ziel/t/neu.txt", "von Hand")
        #expect(A.rueckgaengig(p2, speicher: o.s, papierkorb: o.papierkorb) == .geaendert)
        #expect(t.existiert("ziel/t/neu.txt") && t.existiert("ziel/t/a.txt"))
        try FileManager.default.removeItem(atPath: t.pfad("ziel/t"))
        #expect(A.rueckgaengig(p2, speicher: o.s, papierkorb: o.papierkorb) == .fehlt)
    }

    @Test func fingerabdruckAendertSichBeiJederAenderung() throws {
        let t = try TempOrdner(); try t.datei("o/a.txt", "1")
        let f1 = A.fingerabdruck(t.pfad("o"))
        #expect(f1 == A.fingerabdruck(t.pfad("o")))
        try t.datei("o/a.txt", "22")
        #expect(A.fingerabdruck(t.pfad("o")) != f1)
        let f2 = A.fingerabdruck(t.pfad("o"))
        try t.datei("o/b/c.txt", "x")
        #expect(A.fingerabdruck(t.pfad("o")) != f2)
    }

    @Test func dsStoreAendertDenFingerabdruckNicht() throws {
        let t = try TempOrdner(); try t.datei("a.txt", "A")
        let vorher = Archive.fingerabdruck(t.url.path)
        try t.datei(".DS_Store", "finder")
        #expect(Archive.fingerabdruck(t.url.path) == vorher)
    }
}

@Suite struct FreierPlatzTests {
    @Test func netzlaufwerkMitNullBeiWichtigerNutzungNimmtDenEinfachenWert() {
        #expect(Archive.freierPlatz(wichtig: 0, einfach: 1_700_000_000_000) == 1_700_000_000_000)
        #expect(Archive.freierPlatz(wichtig: nil, einfach: 5) == 5)
        #expect(Archive.freierPlatz(wichtig: 10, einfach: 5) == 10)
        #expect(Archive.freierPlatz(wichtig: 0, einfach: 0) == nil, "unbekannt darf nicht blockieren")
        #expect(Archive.freierPlatz(wichtig: nil, einfach: nil) == nil)
    }
}
