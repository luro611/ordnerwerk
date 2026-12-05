import Testing
import Foundation
import Darwin
import AppKit
@testable import Ordnerwerk

/// Muss-Tests Schritt 6 (ENTWURF 10.13): Umbenennen (F2) und Ordner anlegen (F7) mit Journal und Rückgängig, dazu die vier
/// kleinen Befunde der Opus-Prüfung (a: Wiederanlauf prüft Identität, b: EXDEV-Umweg schließt die Absicht,
/// c: Aufräumen unter Sperre, d: `trashItem`-Fehlercode). Alles auf temporären Ordnern.
@MainActor @Suite struct CommanderUmbenennenTests {
    func namen(_ ordner: String) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: ordner)) ?? []).sorted() }
    func bytes(_ s: String) -> [UInt8] { Array(s.utf8) }

    // MARK: Namensregeln

    @Test func ungueltigeNamenGebenEinenFehlerUndNichtsGeschieht() throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "A")
        let zuLang = String(repeating: "x", count: 256)
        let zweiByteZeichen = String(repeating: "ä", count: 128)          // 256 Byte
        for n in ["", ".", "..", "a/b", "a:b", "/", zuLang, zweiByteZeichen, "a\0b"] {
            let p = try w.plan(.umbenennen, quellen: [w.b.p("src/a.txt")], name: n)
            #expect(p.fehler.contains(.nameUngueltig), "\(n.debugDescription)")
            #expect(p.zuege.isEmpty && p.bestaetigen(angezeigteAnzahl: p.anzahl) == nil)
            let q = try w.plan(.ordnerAnlegen, quellen: [String](), ziel: w.dst, name: n)
            #expect(q.fehler.contains(.nameUngueltig), "\(n.debugDescription)")
            #expect(q.zuege.isEmpty)
        }
        // 255 Byte sind erlaubt.
        let ok = try w.plan(.umbenennen, quellen: [w.b.p("src/a.txt")], name: String(repeating: "x", count: 255))
        #expect(ok.fehler.isEmpty && ok.zuege.count == 1)
        #expect(w.ds.anzahlSchritte == 0 && namen(w.src) == ["a.txt"])
    }

    @Test func existierenderNameIstEinFehlerNichtsWirdErsetzt() throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "A"); try w.datei("src/b.txt", "B"); try w.ordner("src/ordner")
        for ziel in ["b.txt", "ordner", "B.TXT"] {
            let p = try w.plan(.umbenennen, quellen: [w.b.p("src/a.txt")], name: ziel)
            // Auf einem Volume, das Groß-/Kleinschreibung unterscheidet, ist „B.TXT“ frei; dort ist das kein Fehler.
            if ziel == "B.TXT", !w.gibtEs(w.b.p("src/B.TXT")) { continue }
            #expect(p.fehler.contains(.nameBelegt), "\(ziel)")
            #expect(p.zuege.isEmpty)
        }
        let m = try w.plan(.ordnerAnlegen, quellen: [String](), ziel: w.src, name: "ordner")
        #expect(m.fehler.contains(.nameBelegt) && m.zuege.isEmpty)
        let m2 = try w.plan(.ordnerAnlegen, quellen: [String](), ziel: w.src, name: "b.txt")      // gegen eine Datei
        #expect(m2.fehler.contains(.nameBelegt))
        #expect(w.lies(w.b.p("src/a.txt")) == "A" && w.lies(w.b.p("src/b.txt")) == "B")
    }

    @Test func hardlinkGeschwisterSindKeinGleichesObjekt() throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "A")
        try FileManager.default.linkItem(atPath: w.b.p("src/a.txt"), toPath: w.b.p("src/b.txt"))
        let p = try w.plan(.umbenennen, quellen: [w.b.p("src/a.txt")], name: "b.txt")
        // `rename(2)` täte bei zwei Namen desselben Inodes nichts und meldete Erfolg: der Plan lässt das nicht zu.
        #expect(p.fehler.contains(.nameBelegt) && p.zuege.isEmpty)
    }

    @Test func gleicherNameIstNichtsZuTun() throws {
        let w = try SWelt()
        try w.datei("src/a.txt")
        let p = try w.plan(.umbenennen, quellen: [w.b.p("src/a.txt")], name: "a.txt")
        #expect(p.fehler.isEmpty && p.zuege.isEmpty && p.bestaetigen(angezeigteAnzahl: p.anzahl) == nil)
    }

    @Test func umbenennenLaeuftDurchJournalUndMeldetSichSoWieDieAnderen() throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "A")
        let p = try w.plan(.umbenennen, quellen: [w.b.p("src/a.txt")], name: "neu.txt")
        #expect(p.fehler.isEmpty && p.zuege.count == 1 && p.anzahl == 1)
        let b = try w.lauf(p)
        #expect(b.ende == .fertig)
        #expect(namen(w.src) == ["neu.txt"] && w.lies(w.b.p("src/neu.txt")) == "A")
        let j = try #require(w.letztesJournal())
        #expect(j.kopf?.aktion == "umbenennen" && j.hatEnde)
        let z = j.zeilen.filter { $0.s == "umbenennen" }.map(\.t)
        #expect(z == ["absicht", "fertig"], "\(z)")                       // Absicht vor dem Schritt
        #expect(w.ds.namen.filter { $0 == "umbenennen" }.count == 1 && !w.ds.namen.contains("papierkorb"))
    }

    @Test func nurGrossKleinIstEinEinzelnesRenameOhneZwischenname() throws {
        let w = try SWelt()
        try w.datei("src/abc.txt", "A")
        let p = try w.plan(.umbenennen, quellen: [w.b.p("src/abc.txt")], name: "ABC.txt")
        #expect(p.fehler.isEmpty && p.zuege.count == 1)
        let unempfindlich = w.gibtEs(w.b.p("src/ABC.txt"))               // Volume ohne Unterscheidung von Groß/Klein (APFS-Standard)
        _ = try w.lauf(p)
        #expect(namen(w.src) == ["ABC.txt"] && w.lies(w.b.p("src/ABC.txt")) == "A")
        // Ein einziger Aufruf; auf einem unterscheidungslosen Volume ist er ein einfaches `rename(2)` (nie `RENAME_EXCL`, das gäbe EEXIST).
        #expect(w.ds.namen == ["umbenennen", "sync"] || w.ds.namen == ["umbenennen"], "\(w.ds.namen)")
        #expect(w.ds.umbenennenModi == (unempfindlich ? [.einfach] : [.exklusiv]))
    }

    @Test func normalisierungNFDzuNFCBleibtByteGenau() throws {
        let w = try SWelt()
        let nfd = "e\u{301}.txt", nfc = "\u{e9}.txt"
        #expect(Array(nfd.utf8) != Array(nfc.utf8))
        try w.datei("src/" + nfd, "E")
        guard w.gibtEs(w.b.p("src/" + nfc)) else { return }               // Volume normalisiert nicht (kein APFS): Test entfällt
        let p = try w.plan(.umbenennen, quellen: [w.b.p("src/" + nfd)], name: nfc)
        #expect(p.fehler.isEmpty && p.zuege.count == 1)
        // Der Plan baut den Namen nicht über `String` um: die Bytes sind genau die der Eingabe.
        #expect(p.zuege.first?.ziel?.name == bytes(nfc))
        _ = try w.lauf(p)
        let roh = namen(w.src).map { Array($0.utf8) }
        #expect(roh == [bytes(nfc)], "\(roh)")
        #expect(w.ds.umbenennenModi == [.einfach])
        // Und der neue Name wird auch dann nicht normalisiert, wenn er neu ist.
        let p2 = try w.plan(.umbenennen, quellen: [w.b.p("src/" + nfc)], name: "x" + nfd)
        #expect(p2.zuege.first?.ziel?.name == bytes("x" + nfd))
    }

    // MARK: Schutz

    @Test func paketInneresStufeAUndBSindGesperrt() throws {
        let w = try SWelt()
        try w.datei("src/Foo.app/Contents/Info.txt", "I")
        // Im Inneren eines Pakets: nicht umbenennen, nichts anlegen.
        let a = try w.plan(.umbenennen, quellen: [w.b.p("src/Foo.app/Contents/Info.txt")], name: "x.txt")
        #expect(a.fehler == [.geschuetzt("paket")] && a.zuege.isEmpty)
        let b = try w.plan(.ordnerAnlegen, quellen: [String](), ziel: w.b.p("src/Foo.app/Contents"), name: "neu")
        #expect(b.fehler.contains { if case .zielGesperrt = $0 { true } else { false } } && b.zuege.isEmpty)
        // Das Paket selbst ist für den Nutzer ein Objekt: umbenennen darf er es.
        let c = try w.plan(.umbenennen, quellen: [w.b.p("src/Foo.app")], name: "Bar.app")
        #expect(c.fehler.isEmpty && c.zuege.count == 1)
        // Stufe A (unantastbare Wurzeln und Benutzerordner), Stufe B (Systembereich).
        for pfad in ["/System", "/Applications", "/usr", w.b.p("home"), w.b.p("home/Documents")] {
            if pfad.hasSuffix("Documents") { try w.ordner("home/Documents") }
            let p = try w.plan(.umbenennen, quellen: [pfad], name: "x")
            #expect(p.zuege.isEmpty && !p.fehler.isEmpty, "\(pfad)")
        }
        for pfad in ["/", "/System", "/usr/bin"] {
            let p = try w.plan(.ordnerAnlegen, quellen: [String](), ziel: pfad, name: "ordnerwerk-test-nie-anlegen")
            #expect(p.zuege.isEmpty && !p.fehler.isEmpty, "\(pfad)")
        }
        #expect(w.ds.anzahlSchritte == 0)
    }

    @Test func imPapierkorbSindUmbenennenUndAnlegenGesperrt() throws {
        let w = try SWelt()
        try w.datei("home/.Trash/x.txt")
        let p = try w.plan(.umbenennen, quellen: [w.b.p("home/.Trash/x.txt")], name: "y.txt")
        #expect(p.fehler == [.geschuetzt("papierkorb")])
        let q = try w.plan(.ordnerAnlegen, quellen: [String](), ziel: w.b.p("home/.Trash"), name: "neu")
        #expect(!q.fehler.isEmpty && q.zuege.isEmpty)
    }

    // MARK: Ordner anlegen

    @Test func ordnerAnlegenMitUeblichenRechtenUndImJournal() throws {
        let w = try SWelt()
        let p = try w.plan(.ordnerAnlegen, quellen: [String](), ziel: w.dst, name: "Neuer Ordner")
        #expect(p.fehler.isEmpty && p.zuege.count == 1 && p.anzahl == 1)
        let b = try w.lauf(p)
        #expect(b.ende == .fertig)
        var s = stat()
        #expect(lstat(w.b.p("dst/Neuer Ordner"), &s) == 0 && s.st_mode & S_IFMT == S_IFDIR)
        let alt = umask(0o022); umask(alt)
        #expect(s.st_mode & 0o777 == 0o777 & ~alt, "Rechte \(String(s.st_mode & 0o777, radix: 8)): kein privater 0700-Ordner")
        let j = try #require(w.letztesJournal())
        #expect(j.kopf?.aktion == "ordnerAnlegen" && j.hatEnde)
        #expect(j.zeilen.filter { $0.s == "mkdir" }.map(\.t) == ["absicht", "fertig"])
    }

    @Test func ordnerAnlegenOhneZielordnerOderSchreibrecht() throws {
        let w = try SWelt()
        let fehlt = try w.plan(.ordnerAnlegen, quellen: [String](), ziel: w.b.p("gibtsnicht"), name: "x")
        #expect(fehlt.fehler.contains(.zielFehlt))
        try w.datei("src/datei.txt")
        let keinOrdner = try w.plan(.ordnerAnlegen, quellen: [String](), ziel: w.b.p("src/datei.txt"), name: "x")
        #expect(keinOrdner.fehler.contains(.zielKeinOrdner))
        if getuid() != 0 {
            try w.ordner("src/ro"); chmod(w.b.p("src/ro"), 0o555)
            let ro = try w.plan(.ordnerAnlegen, quellen: [String](), ziel: w.b.p("src/ro"), name: "x")
            #expect(ro.fehler.contains(.zielNichtSchreibbar))
            let rn = try w.plan(.umbenennen, quellen: [w.b.p("src/ro/gibts")], name: "y")
            #expect(!rn.fehler.isEmpty)
            try w.datei("src/ro2/a.txt"); chmod(w.b.p("src/ro2"), 0o555)
            let r2 = try w.plan(.umbenennen, quellen: [w.b.p("src/ro2/a.txt")], name: "b.txt")
            #expect(r2.fehler.contains(.zielNichtSchreibbar) && r2.zuege.isEmpty)
        }
    }

    // MARK: Veraltete Plan-Annahmen (Das Dateisystem entscheidet)

    @Test func quelleHatSichGeaendertOderNameWurdeBelegtDanachUebersprungenNieErsetzt() throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "A"); try w.datei("src/c.txt", "C")
        let p1 = try w.plan(.umbenennen, quellen: [w.b.p("src/a.txt")], name: "b.txt")
        try "anders und länger".write(toFile: w.b.p("src/a.txt"), atomically: false, encoding: .utf8)
        let b1 = try w.lauf(p1)
        #expect(b1.ergebnisse.values.contains { if case .uebersprungen = $0 { true } else { false } })
        #expect(namen(w.src) == ["a.txt", "c.txt"])
        let p2 = try w.plan(.umbenennen, quellen: [w.b.p("src/c.txt")], name: "d.txt")
        try w.datei("src/d.txt", "fremd")                                // erst nach dem Plan entstanden
        let b2 = try w.lauf(p2)
        #expect(b2.ergebnisse.values.contains(.uebersprungen("Name ist belegt")))
        #expect(w.lies(w.b.p("src/d.txt")) == "fremd" && w.lies(w.b.p("src/c.txt")) == "C")
        // Ordner anlegen: der Name wurde zwischen Plan und Lauf belegt.
        let p3 = try w.plan(.ordnerAnlegen, quellen: [String](), ziel: w.dst, name: "neu")
        try w.datei("dst/neu", "fremde Datei")
        let b3 = try w.lauf(p3)
        #expect(b3.ergebnisse.values.contains(.uebersprungen("Ziel ist inzwischen belegt")))
        #expect(w.lies(w.b.p("dst/neu")) == "fremde Datei")
    }

    @Test func einLinkWirdSelbstUmbenanntNichtSeinZiel() throws {
        let w = try SWelt()
        try w.datei("src/ziel.txt", "Z")
        try w.b.link("src/l", auf: "ziel.txt")
        _ = try w.lauf(try w.plan(.umbenennen, quellen: [w.b.p("src/l")], name: "l2"))
        #expect(namen(w.src) == ["l2", "ziel.txt"])
        #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: w.b.p("src/l2"))) == "ziel.txt")
    }

    // MARK: Rückgängig

    @Test func umbenennenRueckgaengigNurWennUnveraendertUndAltenNamenFrei() throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "A")
        _ = try w.lauf(try w.plan(.umbenennen, quellen: [w.b.p("src/a.txt")], name: "b.txt"))
        let r = CommanderRueckgaengig(fs: w.ds, volumes: w.vol)
        let j = try #require(w.journalDateien().last)
        let erg = try r.ausfuehren(journal: j)
        #expect(erg.nichtZurueck.isEmpty && namen(w.src) == ["a.txt"] && w.lies(w.b.p("src/a.txt")) == "A")
        // Ist der alte Name inzwischen belegt, bleibt der Eintrag stehen, mit Grund, und nichts wird überschrieben.
        let w2 = try SWelt()
        try w2.datei("src/a.txt", "A")
        _ = try w2.lauf(try w2.plan(.umbenennen, quellen: [w2.b.p("src/a.txt")], name: "b.txt"))
        try w2.datei("src/a.txt", "fremd")
        let e2 = try CommanderRueckgaengig(fs: w2.ds, volumes: w2.vol).ausfuehren(journal: try #require(w2.journalDateien().last))
        #expect(e2.nichtZurueck.count == 1 && e2.nichtZurueck.first?.grund.contains("belegt") == true)
        #expect(w2.lies(w2.b.p("src/a.txt")) == "fremd" && w2.lies(w2.b.p("src/b.txt")) == "A")
    }

    @Test func ordnerAnlegenRueckgaengigLegtNurLeerenOrdnerInDenPapierkorb() throws {
        let w = try SWelt()
        _ = try w.lauf(try w.plan(.ordnerAnlegen, quellen: [String](), ziel: w.dst, name: "neu"))
        let j = try #require(w.journalDateien().last)
        let erg = try CommanderRueckgaengig(fs: w.ds, volumes: w.vol).ausfuehren(journal: j)
        #expect(erg.nichtZurueck.isEmpty && !w.gibtEs(w.b.p("dst/neu")) && w.gibtEs(w.b.p("trash/neu")))
        // Liegt etwas darin, bleibt der Ordner stehen.
        let w2 = try SWelt()
        _ = try w2.lauf(try w2.plan(.ordnerAnlegen, quellen: [String](), ziel: w2.dst, name: "neu"))
        try w2.datei("dst/neu/meine.txt", "wichtig")
        let e2 = try CommanderRueckgaengig(fs: w2.ds, volumes: w2.vol).ausfuehren(journal: try #require(w2.journalDateien().last))
        #expect(e2.nichtZurueck.count == 1 && w2.lies(w2.b.p("dst/neu/meine.txt")) == "wichtig")
    }

    // MARK: Sperre und Journal

    @Test func zweiterLaufBeiGehaltenerSperreWirdAbgewiesen() throws {
        let w = try SWelt()
        try w.datei("src/a.txt")
        let p = try w.plan(.umbenennen, quellen: [w.b.p("src/a.txt")], name: "b.txt")
        let sperre = try CommanderSperre.nehmen(in: w.journal)
        defer { sperre.freigeben() }
        #expect(throws: CommanderSperre.Fehler.self) { _ = try w.lauf(p) }
        #expect(namen(w.src) == ["a.txt"] && w.ds.anzahlSchritte == 0)
    }

    @Test func journalSchreibfehlerMachtKeinenVeraendernderSchritt() throws {
        for ab in [1, 2] {                                              // Kopf bzw. Absicht lässt sich nicht schreiben
            let w = try SWelt()
            try w.datei("src/a.txt")
            let p = try w.plan(.umbenennen, quellen: [w.b.p("src/a.txt")], name: "b.txt")
            let senke = SpeicherSenke(); senke.fehlerAbAnhaengen = ab
            let t = try #require(p.bestaetigen(angezeigteAnzahl: p.anzahl))
            _ = try? w.ausfuehrer(senke: { _ in senke }).ausfuehren(p, bestaetigung: t)
            #expect(namen(w.src) == ["a.txt"], "Journal-Fehler ab Zeile \(ab)")
            #expect(!w.ds.namen.contains("umbenennen"))
        }
    }

    // MARK: Oberfläche (Steuerung, Tasten)

    func steuerung(_ w: SWelt) -> CommanderSteuerung {
        let d = UserDefaults(suiteName: "cmd-test-\(UUID().uuidString)")!
        return CommanderSteuerung(defaults: d, volumes: w.vol, umgebung: { w.umgebung }, dateisystem: w.ds, journalOrdner: w.journal)
    }
    func warte(_ bedingung: () -> Bool, _ sek: Double = 8) async throws {
        let ende = Date().addingTimeInterval(sek)
        while !bedingung(), Date() < ende { try await Task.sleep(for: .milliseconds(20)) }
    }
    func bereit(_ s: CommanderSteuerung, _ w: SWelt) async throws {
        s.links.gehe(zu: w.src); s.rechts.gehe(zu: w.dst)
        try await warte { s.links.zustand == .fertig && s.rechts.zustand == .fertig && s.links.pfad == w.src && s.rechts.pfad == w.dst }
    }

    @Test func f2UmbenenntNachBestaetigungUndSetztDenCursorAufDenNeuenNamen() async throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "A"); try w.datei("src/m.txt", "M"); try w.datei("src/z.txt", "Z")
        let s = steuerung(w)
        try await bereit(s, w)
        s.aktiviere(.links)
        s.links.cursor = try #require(s.links.zeile(fuerName: bytes("a.txt")))
        s.umbenennenVorbereiten()
        let a = try #require(s.anfrage)
        #expect(a.aktion == .umbenennen && a.neuerName == "a.txt")
        a.neuerName = "zz.txt"; s.planNeu()
        try await warte { !a.plant && a.geplanterName == "zz.txt" && a.plan != nil }
        #expect(w.gibtEs(w.b.p("src/a.txt")), "vor der Bestätigung geschah nichts")
        s.bestaetigen()                                                // zu früh (400 ms) und ohne Bestätigung: wirkt nicht
        #expect(s.anfrage != nil)
        try await warte { a.freigegeben }
        s.bestaetigen()
        try await warte { s.bericht != nil }
        let b = try #require(s.bericht)
        #expect(b.umbenannt == 1 && b.fehler == 0 && b.rueckgaengigMoeglich)
        #expect(namen(w.src) == ["m.txt", "z.txt", "zz.txt"])
        try await warte { s.links.zeile(fuerName: bytes("zz.txt")).map { s.links.cursor == $0 } == true }
        #expect(s.links.zeile(fuerName: bytes("zz.txt")).map { s.links.cursor == $0 } == true, "Cursor steht nicht auf dem neuen Namen")
        // ⌘Z nimmt es zurück.
        s.rueckgaengig()
        try await warte { s.bericht?.zurueck != nil }
        #expect(namen(w.src) == ["a.txt", "m.txt", "z.txt"])
    }

    @Test func einVeralteterNamePlanStartetNieDerNameImFeldGiltAuchBeiSchnellemEnter() async throws {
        let w = try SWelt()
        try w.datei("src/a.txt")
        let s = steuerung(w)
        try await bereit(s, w)
        s.links.cursor = try #require(s.links.zeile(fuerName: bytes("a.txt")))
        s.umbenennenVorbereiten()
        let a = try #require(s.anfrage)
        a.neuerName = "b.txt"; s.planNeu()
        try await warte { !a.plant && a.plan != nil }
        try await warte { a.freigegeben }
        a.neuerName = "c.txt"                                          // getippt, der Plan zu „b.txt“ liegt noch vor
        #expect(!a.kannStarten)
        s.bestaetigen()
        #expect(namen(w.src) == ["a.txt"])
        s.anfrageVerwerfen()
    }

    @Test func f7LegtDenOrdnerImAktivenPanelAnUndMarkierungBleibt() async throws {
        let w = try SWelt()
        try w.datei("src/a.txt")
        let s = steuerung(w)
        try await bereit(s, w)
        s.aktiviere(.links)
        s.links.markiereAlle()
        s.ordnerAnlegenVorbereiten()
        let a = try #require(s.anfrage)
        #expect(a.aktion == .ordnerAnlegen && a.zielText == w.src)
        a.neuerName = "Fotos"; s.planNeu()
        try await warte { a.freigegeben && !a.plant && a.geplanterName == "Fotos" && a.plan != nil }
        s.bestaetigen()
        try await warte { s.bericht != nil }
        #expect(s.bericht?.angelegt == 1 && w.gibtEs(w.b.p("src/Fotos")))
        try await warte { s.links.zeile(fuerName: bytes("Fotos")).map { s.links.cursor == $0 } == true }
        #expect(s.links.zeile(fuerName: bytes("Fotos")).map { s.links.cursor == $0 } == true)
        #expect(s.links.markAnzahl == 1, "die Markierung bleibt beim Ordner anlegen")
    }

    @Test func umbenennenMitFehlernameZeigtFehlerUndStartetNicht() async throws {
        let w = try SWelt()
        try w.datei("src/a.txt"); try w.datei("src/b.txt")
        let s = steuerung(w)
        try await bereit(s, w)
        s.links.cursor = try #require(s.links.zeile(fuerName: bytes("a.txt")))
        s.umbenennenVorbereiten()
        let a = try #require(s.anfrage)
        a.neuerName = "b.txt"; s.planNeu()
        try await warte { !a.plant && a.geplanterName == "b.txt" && a.plan != nil }
        try await warte { a.freigegeben }
        #expect(a.plan?.fehler.contains(.nameBelegt) == true && !a.kannStarten)
        s.bestaetigen()
        #expect(w.lies(w.b.p("src/a.txt")) != nil && w.lies(w.b.p("src/b.txt")) != nil && w.ds.anzahlSchritte == 0)
        s.anfrageVerwerfen()
    }

    @Test func tastenF2ShiftF6F7UndF9MeldenDieBefehle() {
        let t = CommanderTabelle()
        var gemeldet: [String] = []
        t.befehl = { b in
            switch b {
            case .umbenennen: gemeldet.append("umbenennen")
            case .ordnerAnlegen: gemeldet.append("anlegen")
            case .vergleichen: gemeldet.append("vergleichen")
            case .verschieben: gemeldet.append("verschieben")
            default: break
            }
        }
        func taste(_ code: UInt16, _ m: NSEvent.ModifierFlags = []) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: m, timestamp: 0, windowNumber: 0, context: nil,
                             characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!
        }
        t.keyDown(with: taste(120)); t.keyDown(with: taste(97, .shift)); t.keyDown(with: taste(98)); t.keyDown(with: taste(101)); t.keyDown(with: taste(97))
        #expect(gemeldet == ["umbenennen", "umbenennen", "anlegen", "vergleichen", "verschieben"])
    }

    // MARK: Befund a: Wiederanlauf prüft Identität

    /// Lässt `ordnerAnlegen` bzw. das Kopieren eines Links vor dem ersten verändernden Aufruf abstürzen (die Absicht steht im Journal).
    func abgestuerzt(_ w: SWelt, _ plan: Commander.Plan) throws {
        w.ds.zuruecksetzen(); w.ds.absturzVor = 1
        do { _ = try w.lauf(plan); Issue.record("kein Absturz") } catch is Commander.SimulierterAbsturz {}
        w.ds.zuruecksetzen()
    }
    func status(_ w: SWelt, _ schritt: String) throws -> CommanderWiederanlauf.Status {
        let befund = try #require(CommanderWiederanlauf.offeneAktionen(in: w.journal, fs: w.ds, volumes: w.vol).first)
        return try #require(befund.offene.first { $0.s == schritt }).status
    }

    @Test func wiederanlaufHaeltEinenFremdenEintragUnterDemNamenNichtFuerDenAngelegtenOrdner() throws {
        // Es liegt etwas anderes als ein Ordner unter dem Namen.
        let w = try SWelt()
        try abgestuerzt(w, try w.plan(.ordnerAnlegen, quellen: [String](), ziel: w.dst, name: "neu"))
        #expect(try status(w, "mkdir") == .nichtBegonnen)
        try w.datei("dst/neu", "fremde Datei")
        #expect(try status(w, "mkdir") == .unklar)
        // Ein Ordner, der älter ist als die Aktion, ist nicht unser Ergebnis.
        let w2 = try SWelt()
        try abgestuerzt(w2, try w2.plan(.ordnerAnlegen, quellen: [String](), ziel: w2.dst, name: "neu"))
        try w2.ordner("dst/neu")
        var alt = [timeval(tv_sec: Int(Date().timeIntervalSince1970) - 3600, tv_usec: 0), timeval(tv_sec: Int(Date().timeIntervalSince1970) - 3600, tv_usec: 0)]
        #expect(utimes(w2.b.p("dst/neu"), &alt) == 0)
        #expect(try status(w2, "mkdir") == .unklar)
        // Ein frischer Ordner unter dem Namen ist das Ergebnis der Aktion.
        let w3 = try SWelt()
        try abgestuerzt(w3, try w3.plan(.ordnerAnlegen, quellen: [String](), ziel: w3.dst, name: "neu"))
        try w3.ordner("dst/neu")
        #expect(try status(w3, "mkdir") == .vollendet)
    }

    @Test func wiederanlaufPruefDenAngelegtenLinkAufArtUndInhalt() throws {
        func aufbau() throws -> SWelt {
            let w = try SWelt()
            try w.datei("src/ziel.txt")
            try w.b.link("src/l", auf: "ziel.txt")
            try abgestuerzt(w, try w.plan(.kopieren, quellen: [w.b.p("src/l")], ziel: w.dst))
            return w
        }
        let a = try aufbau()
        #expect(try status(a, "link") == .nichtBegonnen)
        try a.datei("dst/l", "eine Datei, kein Link")
        #expect(try status(a, "link") == .unklar)
        let b = try aufbau()
        try b.b.link("dst/l", auf: "ganz-woanders.txt")
        #expect(try status(b, "link") == .unklar)
        let c = try aufbau()
        try c.b.link("dst/l", auf: "ziel.txt")
        #expect(try status(c, "link") == .vollendet)
    }

    // MARK: Befund b: EXDEV-Umweg schließt die Absicht

    @Test func exdevUmwegHinterlaesstKeineOffeneAbsichtImJournal() throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "A")
        w.ds.fehlerAn[1] = Commander.DateiFehler.sys(EXDEV)          // `rename` meldet EXDEV: Weg „anderes Volume“
        let p = try w.plan(.verschieben, quellen: [w.b.p("src/a.txt")], ziel: w.dst)
        let b = try w.lauf(p)
        #expect(b.ende == .fertig)
        #expect(w.lies(w.b.p("dst/a.txt")) == "A" && !w.gibtEs(w.b.p("src/a.txt")) && w.gibtEs(w.b.p("trash/a.txt")))
        let url = try #require(w.journalDateien().last)
        let j = try Commander.Journal.lesen(url: url)
        let ab = j.zeilen.filter { $0.t == "absicht" && $0.s == "verschieben" }
        #expect(ab.count == 1)
        #expect(j.zeilen.contains { $0.t == "fehler" && $0.s == "verschieben" && $0.nr == ab.first?.nr }, "die Absicht „verschieben“ blieb ohne Abschluss")
        // Der Wiederanlauf sähe keine offene Absicht.
        let befund = try CommanderWiederanlauf.analysiere(url, fs: w.ds, volumes: w.vol)
        #expect(befund.offene.isEmpty, "\(befund.offene)")
        // Rückgängig kennt den Schritt „verschieben“ nicht als erledigt (er ist es nie geworden), nur Kopie und Papierkorb.
        #expect(!CommanderRueckgaengig.schritte(aus: j).contains { $0.s == "verschieben" })
        let erg = try CommanderRueckgaengig(fs: w.ds, volumes: w.vol).ausfuehren(journal: url)
        #expect(erg.nichtZurueck.isEmpty, "\(erg.nichtZurueck)")
        #expect(w.lies(w.b.p("src/a.txt")) == "A" && !w.gibtEs(w.b.p("dst/a.txt")))
    }

    // MARK: Befund c: Aufräumen unter Sperre

    @Test func aufraeumenAlterJournaleGeschiehtNurUnterDerAktionssperre() throws {
        let b = try TestBaum(); defer { b.aufraeumen() }
        let ordner = URL(fileURLWithPath: b.p("j"))
        try FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
        func altesJournal() throws -> URL {
            let url = ordner.appendingPathComponent(Commander.Journal.dateiname(UUID()))
            var kopf = Commander.JournalZeile(t: "kopf")
            kopf.version = 1; kopf.aktion = "kopieren"
            kopf.start = ISO8601DateFormatter().string(from: Date().addingTimeInterval(-90 * 86_400))
            var ende = Commander.JournalZeile(t: "ende"); ende.ergebnis = "fertig"
            let e = JSONEncoder()
            var d = try e.encode(kopf); d.append(0x0a); d.append(try e.encode(ende)); d.append(0x0a)
            try d.write(to: url)
            return url
        }
        let alt = try altesJournal()
        let sperre = try CommanderSperre.nehmen(in: ordner)           // eine Aktion läuft
        #expect(CommanderVerlauf.aufraeumenUnterSperre(in: ordner) == nil)
        #expect(FileManager.default.fileExists(atPath: alt.path), "während einer laufenden Aktion wurde aufgeräumt")
        sperre.freigeben()
        let entfernt = CommanderVerlauf.aufraeumenUnterSperre(in: ordner)
        #expect(entfernt == [alt] && !FileManager.default.fileExists(atPath: alt.path))
    }

    // MARK: Befund d: `trashItem`-Fehlercode

    @Test func trashItemFehlerBekommenEinenEchtenErrnoStattDesCocoaCodes() {
        func code(_ e: NSError) -> Int32 { SystemDateisystem.fehlerCode(aus: e) }
        #expect(code(NSError(domain: NSCocoaErrorDomain, code: NSFileNoSuchFileError)) == ENOENT)          // 4, nicht EINTR
        #expect(code(NSError(domain: NSCocoaErrorDomain, code: NSFileWriteNoPermissionError)) == EACCES)
        #expect(code(NSError(domain: NSCocoaErrorDomain, code: NSFileWriteOutOfSpaceError)) == ENOSPC)
        #expect(code(NSError(domain: NSCocoaErrorDomain, code: NSFileWriteVolumeReadOnlyError)) == EROFS)
        #expect(code(NSError(domain: NSPOSIXErrorDomain, code: Int(EPERM))) == EPERM)
        let unten = NSError(domain: NSCocoaErrorDomain, code: 512, userInfo: [NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(EBUSY))])
        #expect(code(unten) == EBUSY)
        #expect(code(NSError(domain: NSCocoaErrorDomain, code: 99_999)) == EIO)
        #expect(code(NSError(domain: "irgendwas", code: 4)) == EIO)
    }
}
