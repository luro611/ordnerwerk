import Testing
import Foundation
import Darwin
@testable import Ordnerwerk

/// „Packen und Originale löschen“: Im Zweifel bleibt alles stehen.
@Suite struct PackenLoeschenTests {
    typealias P = PackenLoeschen
    typealias K = Komprimieren

    final class Ort {
        let t: TempOrdner
        init() throws {
            t = try TempOrdner()
            try t.datei("q/fotos/a.txt", "hallo"); try t.datei("q/fotos/unter/b.txt", "welt"); try t.ordner("q/fotos/leer")
            symlink("a.txt", t.pfad("q/fotos/lnk"))
            try t.ordner("q/fotos/weg"); symlink("/etc/hosts", t.pfad("q/fotos/weg/abs"))
        }
        var s: K.ProtokollSpeicher { .init(ordner: t.url.appendingPathComponent("p-ablage")) }
        var j: P.JournalSpeicher { .init(ordner: t.url.appendingPathComponent("journal")) }
        var e: P.Einstellung { P.Einstellung(pruefOrdner: t.url.appendingPathComponent("pruef")) }
        var fotos: String { t.pfad("q/fotos") }
        func da(_ p: String) -> Bool { var s = stat(); return lstat(t.pfad(p), &s) == 0 }
    }

    private func plan(_ o: Ort, quellen: [String]? = nil, pw: Bool = false) throws -> P.Plan {
        try P.erfassen(quellen: quellen ?? [o.fotos], zielBasis: nil, fuerWindows: false, zerlegen: false, mitPasswort: pw)
    }
    private func pruefen(_ o: Ort, quellen: [String]? = nil, pw: String? = nil, nachDemPacken: () -> Void = {}) throws -> P.Geprueft {
        try P.packenUndPruefen(try plan(o, quellen: quellen, pw: pw != nil), passwort: pw, speicher: o.s, einstellung: o.e, nachDemPacken: nachDemPacken)
    }
    private func loeschen(_ o: Ort, _ g: P.Geprueft, vorDatei: (String) -> Void = { _ in }, abbruch: () -> Bool = { false }) throws -> P.LoeschBericht {
        let ok = try #require(g.bestaetigen(eingabe: "\(g.plan.dateiAnzahl)"))
        return P.loeschen(g, bestaetigung: ok, speicher: o.s, journal: o.j, vorDatei: vorDatei, abbruch: abbruch)
    }
    private func grund(_ f: () throws -> Void) -> P.Grund? {
        do { try f(); return nil } catch let s as P.Sperre { return s.grund } catch { return nil }
    }

    @Test func packtPrueftUndLoeschtAlles() throws {
        let o = try Ort(); try o.t.datei("q/fotos/.DS_Store", "finder"); try o.t.datei("q/fotos/-C", "kein Schalter")
        let g = try pruefen(o)
        #expect(g.plan.dateiAnzahl == 6 && g.zip == o.t.pfad("q/fotos.zip"))
        #expect(o.da("q/fotos/a.txt") && o.s.alle().first?.originaleGeloescht == nil)
        #expect(try FileManager.default.contentsOfDirectory(atPath: o.e.pruefOrdner.path).isEmpty)   // Prüfkopie weg
        #expect(g.bestaetigen(eingabe: "5") == nil && g.bestaetigen(eingabe: "") == nil && g.bestaetigen(eingabe: " 6 ") != nil)
        let b = try loeschen(o, g)
        #expect(b.ende == .vollstaendig && b.geloescht == 6 && b.uebrig == 0, Comment(rawValue: "\(b)"))
        #expect(!o.da("q/fotos") && o.da("q/fotos.zip") && o.da("q"))
        #expect(FileManager.default.fileExists(atPath: "/etc/hosts"))
        // Fertig, aber erst „gesehen“, wenn der Bericht angezeigt wurde.
        #expect(o.j.alle().first?.fertig == true && o.j.offene().map(\.id) == [b.lauf])
        // Die ZIP-Datei ist jetzt die einzige Kopie: kein Rückgängig.
        let p = try #require(o.s.alle().first)
        #expect(p.originaleGeloescht == true && K.rueckgaengig(p, speicher: o.s) == .einzigeKopie && o.da("q/fotos.zip"))
        // Der Inhalt ist wirklich im ZIP.
        let pfade = Set(try Archive.lesen(archiv: g.zip, abbruch: { false }).eintraege.map(\.pfad))
        #expect(pfade.isSuperset(of: ["fotos/a.txt", "fotos/unter/b.txt", "fotos/leer", "fotos/lnk", "fotos/weg/abs", "fotos/-C"]))
    }

    @Test(.enabled(if: Komprimieren.siebenZip() != nil)) func mitPasswort() throws {
        let o = try Ort(); unlink(o.t.pfad("q/fotos/weg/abs"))
        try o.t.datei("q/[x] b*.txt", "stern"); try o.t.datei("q/@liste", "at")
        let g = try pruefen(o, quellen: [o.fotos, o.t.pfad("q/[x] b*.txt"), o.t.pfad("q/@liste")], pw: "pw 1")
        #expect(Archive.istVerschluesselt(archiv: g.zip))
        let b = try loeschen(o, g)
        #expect(b.ende == .vollstaendig, Comment(rawValue: "\(b)"))
        #expect(!o.da("q/fotos") && !o.da("q/@liste") && o.da("q/Archiv.zip"))
    }

    @Test func umlauteInBeidenSchreibweisenBleibenErhalten() throws {
        let o = try Ort()
        let nfc = "Ördner".precomposedStringWithCanonicalMapping, nfd = "Müll.txt".decomposedStringWithCanonicalMapping
        try o.t.datei("q/\(nfc)/\(nfd)", "x")
        let g = try pruefen(o, quellen: [o.t.pfad("q/" + nfc)])
        #expect(try loeschen(o, g).ende == .vollstaendig)
        if Komprimieren.siebenZip() != nil {
            try o.t.datei("q/\(nfc)/\(nfd)", "x")
            let g2 = try pruefen(o, quellen: [o.t.pfad("q/" + nfc)], pw: "pw")
            #expect(try loeschen(o, g2).ende == .vollstaendig)
        }
    }

    @Test func aenderungWaehrendDesAblaufsBrichtAb() throws {
        for art in 0..<2 {
            let o = try Ort()
            #expect(throws: P.Fehler.self) {
                _ = try pruefen(o, nachDemPacken: {
                    if art == 0 { try? o.t.datei("q/fotos/a.txt", "HALLO") }
                    else {
                        // Gleiche Länge, Änderungszeit zurückgesetzt: nur die Statuszeit verrät es.
                        var s = stat(); lstat(o.t.pfad("q/fotos/a.txt"), &s)
                        let h = FileHandle(forWritingAtPath: o.t.pfad("q/fotos/a.txt"))!; try? h.write(contentsOf: Data("hullo".utf8)); try? h.close()
                        var zeiten = [s.st_atimespec, s.st_mtimespec]
                        utimensat(AT_FDCWD, o.t.pfad("q/fotos/a.txt"), &zeiten, 0)
                    }
                })
            }
            #expect(o.da("q/fotos/a.txt") && !o.da("q/fotos.zip"))
            #expect(try FileManager.default.contentsOfDirectory(atPath: o.t.pfad("q")) == ["fotos"])
        }
    }

    @Test func nachDerPruefungGeaendertesUndNeuesBleibt() throws {
        let o = try Ort(); let g = try pruefen(o)
        try o.t.datei("q/fotos/a.txt", "neu")
        try o.t.datei("q/fotos/unter/dazu.txt", "nach dem Packen")
        let b = try loeschen(o, g)
        #expect(b.ende == .teilweise && b.uebrig == 1 && b.beispiele == ["fotos/a.txt"])
        #expect(o.da("q/fotos/a.txt") && o.da("q/fotos/unter/dazu.txt") && !o.da("q/fotos/unter/b.txt"))
    }

    @Test func ersetzterZwischenordnerWirdNieDurchquert() throws {
        let o = try Ort(); let g = try pruefen(o)
        try o.t.datei("woanders/b.txt", "welt")
        let b = try loeschen(o, g, vorDatei: { rel in
            if rel == "fotos/unter/b.txt" {
                rename(o.t.pfad("q/fotos/unter"), o.t.pfad("q/beiseite"))
                symlink(o.t.pfad("woanders"), o.t.pfad("q/fotos/unter"))
            }
        })
        #expect(b.uebrig == 1 && o.da("woanders/b.txt") && o.da("q/beiseite/b.txt"))
    }

    @Test func verschwundeneZipDateiStopptSofort() throws {
        let o = try Ort(); let g = try pruefen(o)
        var erstes = true
        let b = try loeschen(o, g, vorDatei: { _ in if !erstes { unlink(g.zip) }; erstes = false })
        #expect(b.ende == .zipWeg && b.geloescht == 1)
        let o2 = try Ort(); let g2 = try pruefen(o2)
        unlink(g2.zip)
        #expect(try loeschen(o2, g2).ende == .zipWeg && o2.da("q/fotos/a.txt"))
    }

    @Test func abbruchMittendrinWirdFestgehalten() throws {
        let o = try Ort(); let g = try pruefen(o)
        var n = 0
        let b = try loeschen(o, g, abbruch: { n += 1; return n > 2 })
        #expect(b.ende == .abgebrochen && b.geloescht == 2 && b.uebrig == g.plan.dateiAnzahl - 2)
        let l = try #require(o.j.alle().first)
        #expect(o.j.geloescht(l.id) == 2 && l.dateien.count == g.plan.dateiAnzahl)
        // Wie nach einem Absturz: nicht als fertig vermerkt.
        var offen = l; offen.fertig = false; try o.j.speichern(offen)
        #expect(o.j.offene().count == 1)
        #expect(b.lauf == l.id)
        o.j.alsGesehen(offen)
        #expect(o.j.offene().isEmpty)
    }

    @Test func hardlinks() throws {
        let o = try Ort()
        link(o.t.pfad("q/fotos/a.txt"), o.t.pfad("q/fotos/hart"))
        link(o.t.pfad("q/fotos/unter/b.txt"), o.t.pfad("q/draussen"))
        let g = try pruefen(o)
        #expect(g.mehrfachVerknuepft == 3)
        let b = try loeschen(o, g)
        #expect(b.ende == .vollstaendig, Comment(rawValue: "\(b)"))
        #expect(try String(contentsOfFile: o.t.pfad("q/draussen"), encoding: .utf8) == "welt")
    }

    @Test func geaenderteDateiMitZweitemNamenBleibt() throws {
        let o = try Ort()
        link(o.t.pfad("q/fotos/a.txt"), o.t.pfad("q/fotos/hart"))
        let g = try pruefen(o)
        var erster: String?
        let b = try loeschen(o, g, vorDatei: { rel in
            guard rel == "fotos/a.txt" || rel == "fotos/hart" else { return }
            guard erster != nil else { erster = rel; return }
            // Nach dem Löschen des ersten Namens: gleiche Länge, Änderungszeit zurückgesetzt.
            var s = stat(); lstat(o.t.pfad("q/" + rel), &s)
            let h = FileHandle(forWritingAtPath: o.t.pfad("q/" + rel))!; try? h.write(contentsOf: Data("HALLO".utf8)); try? h.close()
            var zeiten = [s.st_atimespec, s.st_mtimespec]
            utimensat(AT_FDCWD, o.t.pfad("q/" + rel), &zeiten, 0)
        })
        #expect(b.uebrig == 1 && b.ende == .teilweise, Comment(rawValue: "\(b)"))
    }

    @Test func gruendeAusDenEinstellungen() {
        #expect(P.grundAusEinstellungen(quellen: ["/x/a"], fuerWindows: true, zerlegen: false) == .windows)
        #expect(P.grundAusEinstellungen(quellen: ["/x/a"], fuerWindows: false, zerlegen: true) == .teilen)
        #expect(P.grundAusEinstellungen(quellen: ["/x/a", "/y/b"], fuerWindows: false, zerlegen: false) == .verschiedeneOrdner)
        #expect(P.grundAusEinstellungen(quellen: ["/x/a", "/x/A"], fuerWindows: false, zerlegen: false) == .gleicheNamen)
        #expect(P.grundAusEinstellungen(quellen: ["/x/a", "/x/b"], fuerWindows: false, zerlegen: false) == nil)
        #expect(P.gleicheNamen(["é".precomposedStringWithCanonicalMapping, "é".decomposedStringWithCanonicalMapping]) != nil)
    }

    @Test func orteUndDateisysteme() {
        for p in ["/", "/Users", "/Users/x", "/Users/x/Library", "/Users/x/Library/Mail", "/System/a", "/Applications"] {
            #expect(P.istSystemordner(p, home: "/Users/x"), Comment(rawValue: p))
        }
        for p in ["/Users/x/Documents", "/Users/x/Library/CloudStorage/Dropbox/a", "/Volumes/nas/a", "/private/var/folders/x"] {
            #expect(!P.istSystemordner(p, home: "/Users/x"), Comment(rawValue: p))
        }
        #expect(P.dateisystem(art: "apfs") == .gut && P.dateisystem(art: "smbfs") == .gut && P.dateisystem(art: "exfat") == .grob)
        #expect(P.dateisystem(art: "webdav") == .gesperrt && P.dateisystem(art: "afpfs") == .gesperrt && P.dateisystem(art: "ftp") == .gesperrt)
        #expect(P.istMediathek("Fotos.photoslibrary") && P.istMediathek("X.APP") && !P.istMediathek("x.txt"))
    }

    @Test func sperrgruendeAmDateisystem() throws {
        func versuch(_ mach: (Ort) throws -> Void, pw: Bool = false) throws -> P.Grund? {
            let o = try Ort(); if pw { unlink(o.t.pfad("q/fotos/weg/abs")) }
            try mach(o)
            let g = grund { _ = try plan(o, pw: pw) }
            chflags(o.t.pfad("q/fotos/a.txt"), 0); chmod(o.t.pfad("q/fotos/unter"), 0o755)
            return g
        }
        #expect(try versuch({ _ in }) == nil)
        #expect(try versuch({ mkfifo($0.t.pfad("q/fotos/rohr"), 0o600) }) == .sonderdatei)
        #expect(try versuch({ chflags($0.t.pfad("q/fotos/a.txt"), UInt32(UF_IMMUTABLE)) }) == .schreibgeschuetzt)
        #expect(try versuch({ chmod($0.t.pfad("q/fotos/unter"), 0o555) }) == .schreibgeschuetzt)
        #expect(try versuch({ try $0.t.datei("q/fotos/.x.jpg.icloud", "stub") }) == .cloudPlatzhalter)
        #expect(try versuch({ try $0.t.ordner("q/fotos/Test.app") }) == .mediathek)
        #expect(try versuch({ try $0.t.datei("q/fotos/a\nb", "x") }) == .zeilenumbruch)
        for name in ["com.apple.ResourceFork", "com.apple.metadata:_kMDItemUserTags", "user.eigenes"] {
            #expect(try versuch({ _ = setxattr($0.t.pfad("q/fotos/a.txt"), name, "abc", 3, 0, 0) }) == .zusatzdaten, Comment(rawValue: name))
            #expect(try versuch({ _ = setxattr($0.t.pfad("q/fotos/a.txt"), name, "abc", 3, 0, 0) }, pw: true) == .zusatzdaten)
        }
        #expect(try versuch({ _ = setxattr($0.t.pfad("q/fotos/a.txt"), "com.apple.quarantine", "x", 1, 0, 0) }) == nil)
        #expect(try versuch({ _ = setxattr($0.t.pfad("q/fotos/unter"), "user.ordner", "x", 1, 0, 0) }) == .zusatzdaten)
        if Komprimieren.siebenZip() != nil {
            #expect(try versuch({ symlink("/etc/hosts", $0.t.pfad("q/fotos/nachaussen")) }, pw: true) == .linkNachAussen)
        }
        let o = try Ort()
        #expect(grund { _ = try P.erfassen(quellen: [o.fotos], zielBasis: o.t.pfad("q/fotos/unter"), fuerWindows: false, zerlegen: false, mitPasswort: false) } == .zielInQuelle)
        #expect(grund { _ = try P.erfassen(quellen: [o.t.pfad("q/nix")], zielBasis: nil, fuerWindows: false, zerlegen: false, mitPasswort: false) } == .fehlt)
    }

    @Test func zuWenigPlatzWirdGemeldet() throws {
        let o = try Ort()
        var e = o.e; e.freierPlatz = { _ in 10 }
        #expect(grund { _ = try P.packenUndPruefen(try plan(o), passwort: nil, speicher: o.s, einstellung: e) } == .platzZiel)
        e.freierPlatz = { $0.hasSuffix("pruef") ? 10 : 1_000_000_000 }
        #expect(grund { _ = try P.packenUndPruefen(try plan(o), passwort: nil, speicher: o.s, einstellung: e) } == .platzMac)
        #expect(!o.da("q/fotos.zip"))
    }

    @Test func abbruchVorDemLoeschenHinterlaesstNurDieOriginale() throws {
        let o = try Ort()
        let p = try plan(o)
        #expect(throws: P.Fehler.self) { _ = try P.packenUndPruefen(p, passwort: nil, speicher: o.s, einstellung: o.e, abbruch: { true }) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: o.t.pfad("q")) == ["fotos"])
        #expect(try FileManager.default.contentsOfDirectory(atPath: o.e.pruefOrdner.path).isEmpty)
    }

    @Test func windowsNamenWerdenGenannt() throws {
        #expect(P.windowsUntauglich("a/b:c") && P.windowsUntauglich("x.") && P.windowsUntauglich("y ") && !P.windowsUntauglich("ü/a b.txt"))
        let o = try Ort(); try o.t.datei("q/fotos/was?.txt", "x")
        #expect(try pruefen(o).windowsNamen == ["fotos/was?.txt"])
    }

    /// Datei über 4 GB (ZIP64). Braucht Zeit und Platz: nur mit ORDNERWERK_GROSSTEST=1.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ORDNERWERK_GROSSTEST"] == "1")) func dateiUeberVierGigabyte() throws {
        for pw in [nil, "pw"] as [String?] {
            let o = try Ort(); unlink(o.t.pfad("q/fotos/weg/abs"))
            try o.t.datei("q/gross.bin", "")
            truncate(o.t.pfad("q/gross.bin"), 4_400_000_000)
            let g = try pruefen(o, quellen: [o.t.pfad("q/gross.bin")], pw: pw)
            #expect(try loeschen(o, g).ende == .vollstaendig)
        }
    }
}
