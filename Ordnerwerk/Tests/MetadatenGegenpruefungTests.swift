import Testing
import Foundation
import Darwin
@testable import Ordnerwerk

/// Befunde der Gegenprüfung von Block 5 (Entwurf 18.2). Alles mit erfundenen Dateien in Wegwerf-Ordnern.
@Suite("Metadaten: Gegenprüfung Block 5", .serialized)
struct MetadatenGegenpruefungTests {
    typealias WA = MetadatenWiederanlauf
    typealias MR = MetadatenRueckgaengig

    private final class Zaehler: @unchecked Sendable { var n = 0 }

    private func rueckOptionen(_ w: PWelt) throws -> MR.Optionen {
        let o = w.b.p("sperre")
        try FileManager.default.createDirectory(atPath: o, withIntermediateDirectories: true)
        var x = MR.Optionen()
        x.sperreOrdner = URL(fileURLWithPath: o)
        x.testFreigabeOrdner = w.b.pfad
        return x
    }

    private func geschrieben(_ m: PWelt.Modus) throws -> PWelt {
        let w = try PWelt(m)
        let r = try w.lauf()
        #expect(r.istGeaendert, "\(m): \(r)")
        try w.journal.fest(Commander.JournalZeile(t: "ende"))
        w.ds.zuruecksetzen()
        return w
    }

    private func rueck(_ w: PWelt) throws -> MR.Bericht {
        try MR.ausfuehren(journal: w.journalURL, auftraege: [.init(nr: 1)], fs: w.ds, volumes: w.vol, optionen: try rueckOptionen(w)).get()
    }

    private func sicherung(_ w: PWelt) -> String? {
        w.journalInhalt.zeilen.last { $0.t == "fertig" && $0.s == "tausch" }?.pfade?["sicherung"]?.text
    }

    /// Schreibt **in** die Datei (gleiche Inode).
    private func inDatei(_ pfad: String, _ text: String) {
        let fd = open(pfad, O_WRONLY | O_TRUNC)
        _ = text.withCString { write(fd, $0, strlen($0)) }
        close(fd)
    }

    /// Ersetzt die Datei (neue Inode), wie ein Programm, das neben die Datei schreibt und umbenennt.
    private func ersetzeDatei(_ pfad: String, _ text: String) {
        let tmp = pfad + ".neu"
        FileManager.default.createFile(atPath: tmp, contents: Data(text.utf8))
        rename(tmp, pfad)
    }

    // MARK: Rechte

    @Test("Gruppe scheitert: verworfen nur, wenn Gruppen- und Welt-Rechte sich unterscheiden (0644 zählt nur)")
    func gruppeNurWennEsEtwasAendert() throws {
        let b = try TestBaum()
        let p = try b.datei("g.bin", "x")
        let fd = open(p, O_RDONLY)
        defer { close(fd) }
        for m: mode_t in [0o644, 0o600, 0o755, 0o666] {
            chmod(p, m)
            #expect(SystemDateisystem.gruppeFehlgeschlagen(fd: fd, modus: m, errno: EPERM) == nil, "\(String(m, radix: 8))")
            var s = stat(); lstat(p, &s)
            #expect(s.st_mode & 0o777 == m)
        }
        for m: mode_t in [0o640, 0o664, 0o604] {
            chmod(p, m)
            #expect(SystemDateisystem.gruppeFehlgeschlagen(fd: fd, modus: m, errno: EPERM) != nil, "\(String(m, radix: 8))")
        }
    }

    // MARK: Lange Listen

    @Test("Die Warnung zu Listen über 1000 Einträge ist erlaubt, jede andere bleibt ein Fehler")
    func langeListenWarnung() {
        func ergebnis(_ stderr: String) -> MetadatenSchreibAufruf.Ergebnis {
            MetadatenSchreibAufruf.auswerten(ExifToolAusgabe(stdout: Data((MetadatenSchreibAufruf.erfolgsZeile + "\n").utf8), stderr: stderr, status: 0),
                                             zulassen: false)
        }
        #expect(ergebnis("Warning: [minor] Excessive number of items for crs:Dabs. Processing may be slow - x.xmp\n") == .ok)
        #expect(ergebnis("Warning: [minor] Something else - x.xmp\n") != .ok)
    }

    @Test("Ein XMP mit 1500 Listeneinträgen wird vollständig gelesen (sonst gingen Einträge beim Zurückschreiben verloren)")
    func langeListeVollstaendig() throws {
        let b = try TestBaum()
        let items = (0..<1500).map { "<rdf:li>w\($0)</rdf:li>" }.joined()
        let x = "<?xpacket begin=\"\" id=\"W5M0MpCehiHzreSzNTczkc9d\"?><x:xmpmeta xmlns:x=\"adobe:ns:meta/\">"
            + "<rdf:RDF xmlns:rdf=\"http://www.w3.org/1999/02/22-rdf-syntax-ns#\"><rdf:Description rdf:about=\"\" xmlns:dc=\"http://purl.org/dc/elements/1.1/\">"
            + "<dc:subject><rdf:Bag>\(items)</rdf:Bag></dc:subject></rdf:Description></rdf:RDF></x:xmpmeta><?xpacket end=\"w\"?>"
        let p = try b.datei("lang.xmp", x)
        let a = try MetadatenLeser.lesenSynchron([URL(fileURLWithPath: p)]).get()
        let werte = a.first?.felder.first { $0.name == "Subject" }?.wert ?? ""
        #expect(werte.contains("w1499"), "Liste abgeschnitten")
        #expect(a.first?.warnungen.contains(where: MetadatenLesen.istKuerzungsWarnung) == false)
    }

    // MARK: Identität vor dem Lesen

    @Test("Begleitdatei: Ändert sie sich während des Lesens, trägt der Plan den alten Stand (die Vorabprüfung überspringt dann)")
    func identitaetVorDemLesen() throws {
        let w = try PWelt(.xmpSwap)
        let xmp = w.zielPfad
        let vorher = MetadatenDateiMerkmale.lesen(URL(fileURLWithPath: xmp), umgebung: w.umgebung)
        var m = MetadatenDateiMerkmale.lesen(URL(fileURLWithPath: w.bildPfad), umgebung: w.umgebung)
        m.begleitdateiAnzahl = 1
        let q = MetadatenPlaner.Quelle(ansicht: MetadatenLesen.ansicht(pfad: w.bildPfad, objekt: ["File:File:FileType": "NEF"]), merkmale: m)
        let aus = MetadatenBegleitQuellen.ergaenzen([q], nurBegleitdatei: true, umgebung: w.umgebung) { urls in
            inDatei(xmp, "WAEHREND DES LESENS VON EINEM ANDEREN PROGRAMM GEAENDERT")
            return .success(urls.map { MetadatenLesen.ansicht(pfad: $0.path, objekt: [:]) })
        }
        let gemerkt = try #require(aus.first?.begleit.first?.merkmale)
        #expect(gemerkt.identitaet == vorher.identitaet)
        #expect(gemerkt.identitaet != MetadatenDateiMerkmale.lesen(URL(fileURLWithPath: xmp), umgebung: w.umgebung).identitaet)
    }

    // MARK: Austausch ohne RENAME_SWAP

    @Test("Ersetzen: Verschwindet die Sicherungskopie vor dem Austausch, wird das Original nicht überschrieben")
    func ohneSicherungKeinUeberschreiben() throws {
        let w = try PWelt(.ersetzenKopie)
        let ordner = w.ordner + "/.ordnerwerk-sicherung"
        w.ds.hookNach["attributeOhneZeiten"] = {
            for l in (try? FileManager.default.contentsOfDirectory(atPath: ordner)) ?? [] {
                for n in (try? FileManager.default.contentsOfDirectory(atPath: ordner + "/" + l)) ?? [] where !n.hasPrefix(".") {
                    unlink(ordner + "/" + l + "/" + n)
                }
            }
        }
        let r = try w.lauf()
        #expect(!r.istGeaendert, "\(r)")
        #expect(w.inhalt(w.bildPfad) == w.original)
    }

    @Test("Ersetzen (SMB): Scheitert das rename und das Ziel ist weg, stoppt der Lauf; Arbeitskopie und Sicherung bleiben")
    func halbesUmbenennenStoppt() throws {
        let w = try PWelt(.ersetzenKopie)
        let ziel = w.bildPfad
        let z = Zaehler()
        w.ds.hookVor["umbenennen"] = {
            z.n += 1
            if z.n == 2 { unlink(ziel); mkdir(ziel, 0o700) }     // der Server hat das Ziel entfernt, das rename scheitert
        }
        let r = try w.lauf()
        guard case .gestoppt = r else { Issue.record("\(r)"); return }
        let arbeit = (try? FileManager.default.contentsOfDirectory(atPath: w.ordner + "/.ordnerwerk-tmp")) ?? []
        #expect(!arbeit.isEmpty, "die Arbeitskopie bleibt liegen")
        #expect(w.alleDateien().contains { $0.inhalt == w.original }, "das Original bleibt (als Sicherung)")
        #expect(!w.journalInhalt.zeilen.contains { $0.t == "fehler" }, "der Wiederanlauf sieht die Datei noch")
        let b = try WA.analysiere(w.journalURL, fs: w.ds, volumes: w.vol)
        let d = try #require(b.offene.first)
        #expect(d.gesichert != nil && d.originalLiegtUnter == nil, "\(d.status) \(String(describing: d.hinweis))")
        #expect(!b.kannAbschliessen && b.kannMitBestaetigungAbschliessen)
    }

    // MARK: Wiederanlauf

    private func abgestuerztNachSwap() throws -> PWelt {
        let basis = try PWelt(.swapKlon); _ = try basis.lauf()
        let i = try #require(basis.ds.namen.firstIndex(of: "tauschen")) + 1
        let w = try PWelt(.swapKlon)
        w.ds.absturzNach = i
        do { _ = try w.lauf(); Issue.record("kein Absturz") } catch is Commander.SimulierterAbsturz {}
        w.ds.zuruecksetzen()
        return w
    }

    @Test("Wiederanlauf: Wurde die Datei nach dem Absturz selbst bearbeitet, wird „Zurücktauschen“ nicht angeboten")
    func nachAbsturzBearbeitet() throws {
        let w = try abgestuerztNachSwap()
        inDatei(w.bildPfad, "NACH DEM ABSTURZ BEARBEITET, ANDERE GROESSE ALS VORHER")
        let d = try #require(try WA.analysiere(w.journalURL, fs: w.ds, volumes: w.vol).offene.first)
        #expect(!d.angebote.contains(.zurueckTauschen(nr: 1)), "\(d.angebote)")
        #expect(d.originalLiegtUnter != nil)
    }

    @Test("Wiederanlauf: Wurde die Datei nach dem Absturz ersetzt, nennt er das Original und lässt nicht abschließen")
    func nachAbsturzErsetzt() throws {
        let w = try abgestuerztNachSwap()
        ersetzeDatei(w.bildPfad, "VON EINEM ANDEREN PROGRAMM ERSETZT")
        let b = try WA.analysiere(w.journalURL, fs: w.ds, volumes: w.vol)
        let d = try #require(b.offene.first)
        #expect(d.originalLiegtUnter != nil, "\(d.status) \(String(describing: d.hinweis))")
        #expect(d.angebote.contains(.originalInSicherung(nr: 1)), "\(d.angebote)")
        #expect(!b.kannAbschliessen && !b.kannMitBestaetigungAbschliessen)
        // In die Sicherung verschoben: keine harte Sperre mehr, Abschließen nach Bestätigung.
        try WA.Werkzeug(fs: w.ds, volumes: w.vol).originalInSicherung(b, nr: 1)
        let n = try WA.analysiere(w.journalURL, fs: w.ds, volumes: w.vol)
        let e = try #require(n.offene.first)
        #expect(e.originalLiegtUnter == nil, "\(e.status)")
        #expect(w.inhalt(try #require(e.gesichert).text) == w.original)
        #expect(!n.kannAbschliessen && n.kannMitBestaetigungAbschliessen)
        try WA.Werkzeug(fs: w.ds, volumes: w.vol).abschliessen(n, fremdeBestaetigt: true)
        #expect(w.inhalt(w.bildPfad) == "VON EINEM ANDEREN PROGRAMM ERSETZT")
        #expect(w.journalInhalt.zeilen.last { $0.t == "ende" }?.grund == "originalBestaetigt")
    }

    @Test("Wiederanlauf: Ist der Sicherungsname belegt, geht das Original an einen freien Ausweichort; das Belegende bleibt")
    func sicherungsnameBelegt() throws {
        let w = try abgestuerztNachSwap()
        ersetzeDatei(w.bildPfad, "ERSETZT")
        let vorher = try #require(try WA.analysiere(w.journalURL, fs: w.ds, volumes: w.vol).offene.first?.sicherungSoll)
        try FileManager.default.createDirectory(atPath: vorher.eltern.text, withIntermediateDirectories: true)
        try Data("BELEGT".utf8).write(to: URL(fileURLWithPath: vorher.text))
        let b = try WA.analysiere(w.journalURL, fs: w.ds, volumes: w.vol)
        let d = try #require(b.offene.first)
        let soll = try #require(d.sicherungSoll)
        #expect(soll != vorher && d.angebote.contains(.originalInSicherung(nr: 1)), "\(soll.text) \(d.angebote)")
        try WA.Werkzeug(fs: w.ds, volumes: w.vol).originalInSicherung(b, nr: 1)
        #expect(w.inhalt(vorher.text) == "BELEGT")
        #expect(w.inhalt(soll.text) == w.original)
    }

    @Test("Wiederanlauf: Datei ersetzt und Original nirgends: die Karte merkt es an, Abschließen nur nach Bestätigung")
    func originalNirgends() throws {
        let w = try abgestuerztNachSwap()
        let unterW = try #require(try WA.analysiere(w.journalURL, fs: w.ds, volumes: w.vol).offene.first?.originalLiegtUnter)
        ersetzeDatei(w.bildPfad, "ERSETZT")
        try FileManager.default.removeItem(atPath: unterW.text)
        let b = try WA.analysiere(w.journalURL, fs: w.ds, volumes: w.vol)
        let d = try #require(b.offene.first)
        #expect(d.originalFehlt && d.gesichert == nil, "\(d.status) \(d.hinweis)")
        #expect(!b.kannAbschliessen && b.kannMitBestaetigungAbschliessen)
        #expect(throws: (any Error).self) { try WA.Werkzeug(fs: w.ds, volumes: w.vol).abschliessen(b) }
    }

    @Test("Wiederanlauf: Ziel ist unsere Fassung, Original nirgends → Abschließen nur nach Bestätigung")
    func unsereAmZielOriginalWeg() throws {
        let w = try abgestuerztNachSwap()
        let unterW = try #require(try WA.analysiere(w.journalURL, fs: w.ds, volumes: w.vol).offene.first?.originalLiegtUnter)
        try FileManager.default.removeItem(atPath: unterW.text)
        let b = try WA.analysiere(w.journalURL, fs: w.ds, volumes: w.vol)
        let d = try #require(b.offene.first)
        #expect(d.originalFehlt && d.hinweis == .originalNichtGefunden, "\(d.status) \(d.hinweis)")
        #expect(!b.kannAbschliessen && b.kannMitBestaetigungAbschliessen)
    }

    @Test("Wiederanlauf: Austausch nie geschehen und Datei ersetzt → nennt die bearbeitete Fassung statt nur „Original weg“")
    func nieGetauschtUndErsetzt() throws {
        let basis = try PWelt(.swapKlon); _ = try basis.lauf()
        let i = try #require(basis.ds.namen.firstIndex(of: "tauschen")) + 1
        let w = try PWelt(.swapKlon)
        w.ds.absturzVor = i      // die Absicht steht im Protokoll, getauscht wurde nicht
        do { _ = try w.lauf(); Issue.record("kein Absturz") } catch is Commander.SimulierterAbsturz {}
        w.ds.zuruecksetzen()
        ersetzeDatei(w.bildPfad, "ERSETZT")
        let d = try #require(try WA.analysiere(w.journalURL, fs: w.ds, volumes: w.vol).offene.first)
        let f = try #require(d.bearbeiteteFassung, "\(d.status) \(d.hinweis) \(d.originalFehlt)")
        #expect(w.inhalt(f.text) == w.neueFassung)
    }

    @Test("Wiederanlauf: Sicherungsordner nicht lesbar → das steht da, statt nur „nicht gefunden“")
    func sicherungUnlesbar() throws {
        let w = try abgestuerztNachSwap()
        let a = try #require(try WA.analysiere(w.journalURL, fs: w.ds, volumes: w.vol).offene.first)
        let unterW = try #require(a.originalLiegtUnter), soll = try #require(a.sicherungSoll)
        try FileManager.default.removeItem(atPath: unterW.text)
        try FileManager.default.createDirectory(atPath: soll.eltern.text, withIntermediateDirectories: true)
        #expect(chmod(soll.eltern.text, 0) == 0)
        defer { chmod(soll.eltern.text, 0o700) }
        let d = try #require(try WA.analysiere(w.journalURL, fs: w.ds, volumes: w.vol).offene.first)
        #expect(d.originalFehlt && d.nichtLesbar == soll, "\(d.status) \(String(describing: d.nichtLesbar))")
    }

    @Test("Wiederanlauf: Sind die ersten Ausweichorte alle belegt, gibt es trotzdem einen freien")
    func vieleBelegt() throws {
        let w = try abgestuerztNachSwap()
        ersetzeDatei(w.bildPfad, "ERSETZT")
        let soll = try #require(try WA.analysiere(w.journalURL, fs: w.ds, volumes: w.vol).offene.first?.sicherungSoll)
        let wurzel = soll.eltern.eltern.text, lauf = String(decoding: soll.eltern.name, as: UTF8.self)
        for n in [""] + (2...25).map({ "-\($0)" }) {
            try FileManager.default.createDirectory(atPath: wurzel + "/" + lauf + n, withIntermediateDirectories: true)
            try Data("BELEGT".utf8).write(to: URL(fileURLWithPath: wurzel + "/" + lauf + n + "/" + String(decoding: soll.name, as: UTF8.self)))
        }
        let b = try WA.analysiere(w.journalURL, fs: w.ds, volumes: w.vol)
        #expect(b.offene.first?.angebote.contains(.originalInSicherung(nr: 1)) == true)
        try WA.Werkzeug(fs: w.ds, volumes: w.vol).originalInSicherung(b, nr: 1)
        #expect(w.alleDateien().contains { $0.pfad.hasSuffix("-26/" + String(decoding: soll.name, as: UTF8.self)) && $0.inhalt == w.original })
    }

    @Test("Wiederanlauf: Arbeitsordner nicht lesbar → Abschließen gesperrt, auch mit Bestätigung")
    func arbeitUnlesbar() throws {
        let w = try abgestuerztNachSwap()
        let unterW = try #require(try WA.analysiere(w.journalURL, fs: w.ds, volumes: w.vol).offene.first?.originalLiegtUnter)
        #expect(chmod(unterW.eltern.text, 0) == 0)
        defer { chmod(unterW.eltern.text, 0o700) }
        let b = try WA.analysiere(w.journalURL, fs: w.ds, volumes: w.vol)
        let d = try #require(b.offene.first)
        #expect(d.arbeitNichtLesbar && d.nichtLesbar == unterW, "\(d.status) \(d.hinweis)")
        #expect(!b.kannAbschliessen && !b.kannMitBestaetigungAbschliessen)
    }

    @Test("Wiederanlauf: Datei fehlt und Original weg → unsere Fassung wird genannt, nicht zum Weglegen angeboten")
    func zielFehltEinzigeFassung() throws {
        let basis = try PWelt(.swapKlon); _ = try basis.lauf()
        let i = try #require(basis.ds.namen.firstIndex(of: "tauschen")) + 1
        let w = try PWelt(.swapKlon)
        w.ds.absturzVor = i
        do { _ = try w.lauf(); Issue.record("kein Absturz") } catch is Commander.SimulierterAbsturz {}
        w.ds.zuruecksetzen()
        try FileManager.default.removeItem(atPath: w.bildPfad)
        let d = try #require(try WA.analysiere(w.journalURL, fs: w.ds, volumes: w.vol).offene.first)
        let f = try #require(d.einzigeFassung, "\(d.status) \(d.hinweis)")
        #expect(w.inhalt(f.text) == w.neueFassung)
        #expect(d.bearbeiteteFassung == nil && !d.angebote.contains(.resteInPapierkorb(nr: 1)))
    }

    @Test("Wiederanlauf: fertige Datei, Arbeitsordner nicht lesbar → Abschließen bleibt möglich")
    func fertigTrotzUnlesbar() throws {
        let w = try PWelt(.swapKlon); _ = try w.lauf()
        let a = w.b.p("bilder/.ordnerwerk-tmp")
        try FileManager.default.createDirectory(atPath: a, withIntermediateDirectories: true)
        #expect(chmod(a, 0) == 0)
        defer { chmod(a, 0o700) }
        let b = try WA.analysiere(w.journalURL, fs: w.ds, volumes: w.vol)
        #expect(!b.dateien.contains { $0.arbeitNichtLesbar })
        #expect(b.kannAbschliessen, "\(b.dateien.map { "\($0.status)" })")
    }

    @Test("Eine halbe letzte Journalzeile wird vor dem Anhängen abgeschnitten")
    func halbeZeile() throws {
        let b = try TestBaum()
        let url = URL(fileURLWithPath: b.p("j.jsonl"))
        let s = Commander.JournalSchreiber(senke: try Commander.DateiJournalSenke(url: url))
        try s.fest(Commander.JournalZeile(t: "kopf"))
        let h = try FileHandle(forWritingTo: url); try h.seekToEnd(); try h.write(contentsOf: Data("{\"t\":\"fer".utf8)); try h.close()
        let t = Commander.JournalSchreiber(senke: try Commander.DateiJournalSenke(vorhandene: url))
        try t.fest(Commander.JournalZeile(t: "ende"))
        let j = try Commander.Journal.lesen(url: url)
        #expect(!j.beschaedigt && !j.abgeschnitten && j.zeilen.map(\.t) == ["ende"])
    }

    // MARK: Rückgängig

    @Test("Rückgängig (Swap): Wird während der Prüfung in die Datei geschrieben oder sie ersetzt, wird zurückgetauscht")
    func rueckgaengigAenderungImFenster() throws {
        for ersetzen in [false, true] {
            let w = try geschrieben(.swapKlon)
            let ziel = w.bildPfad
            let text = "WAEHREND DES RUECKGAENGIG GEAENDERT, LAENGER ALS VORHER"
            let z = Zaehler()
            w.ds.hookVor["tauschen"] = {
                z.n += 1
                if z.n == 1 { if ersetzen { ersetzeDatei(ziel, text) } else { inDatei(ziel, text) } }
            }
            let b = try rueck(w)
            #expect(b.zeilen.first?.ausgang == .uebersprungen(.geaendertSeitdem), "ersetzen=\(ersetzen): \(String(describing: b.zeilen.first?.ausgang))")
            #expect(w.inhalt(ziel) == text, "die Änderung bleibt am Namen")
            #expect(w.inhalt(try #require(sicherung(w))) == w.original, "die Sicherung bleibt das Original")
            #expect(try WA.analysiere(w.journalURL, fs: w.ds, volumes: w.vol).offene.isEmpty)
        }
    }

    @Test("Rückgängig (Kopie): Solange der Zielname leer ist, ist im Protokoll immer ein Schritt offen")
    func kopieOhneLuecke() throws {
        let w = try geschrieben(.ersetzenKopie)
        let b = try rueck(w)
        guard case .zurueckgenommen = b.zeilen.first?.ausgang else { Issue.record("\(String(describing: b.zeilen.first?.ausgang))"); return }
        let z = w.journalInhalt.zeilen
        let einsetzen = try #require(z.firstIndex { $0.t == "zurueckAbsicht" && $0.s == "rueck.einsetzen" })
        let weg = try #require(z.firstIndex { $0.t == "zurueckFertig" && $0.s == "rueck.weglegen" })
        #expect(einsetzen < weg)
    }

    @Test("Wiederanlauf nach Rückgängig: Eine andere Datei unter dem Sicherungsnamen wird genannt, nie als „unsere“ weggelegt")
    func fremdesUnterSicherungsname() throws {
        let basis = try geschrieben(.swapKlon); _ = try rueck(basis)
        let i = try #require(basis.ds.namen.firstIndex(of: "tauschen")) + 1
        let w = try geschrieben(.swapKlon)
        w.ds.absturzNach = i
        do { _ = try rueck(w); Issue.record("kein Absturz") } catch is Commander.SimulierterAbsturz {}
        w.ds.zuruecksetzen()
        let s = try #require(sicherung(w))
        ersetzeDatei(s, "NEUERE DATEI EINES ANDEREN PROGRAMMS")
        let d = try #require(try WA.analysiere(w.journalURL, fs: w.ds, volumes: w.vol).offene.first)
        #expect(d.fremde.map(\.text) == [s], "\(d.fremde)")
        #expect(!d.angebote.contains(.rueckDateiInPapierkorb(nr: 1)), "\(d.angebote)")
    }

    // MARK: IPTC-Prüfsumme (gefunden beim ersten Handtest)

    @Test("Schreiben: Eine passende IPTC-Prüfsumme wird nachgeführt, eine veraltete bleibt")
    func iptcPruefsumme() throws {
        for veraltet in [false, true] {
            let t = try MetadatenTestBilder.ordner()
            defer { try? FileManager.default.removeItem(at: t) }
            let u = try MetadatenTestBilder.jpeg(t.appendingPathComponent("a.jpg"),
                                                 ["-IPTC:City=Alt", veraltet ? "-Photoshop:IPTCDigest=00112233445566778899aabbccddeeff" : "-Photoshop:IPTCDigest=new"])
            let w = try PWelt(.swapKlon, daten: Data(contentsOf: u))
            w.echt = ExifToolWerkzeug()
            let d = try w.planDateiEcht { $0.titel = .setzen("Haus") }
            let r = try w.pipeline(d, gruendlich: true).ausfuehren()
            #expect(r.istGeaendert, "veraltet=\(veraltet): \(r)")
            let a = try MetadatenTestBilder.lesen(URL(fileURLWithPath: w.zielPfad))
            #expect(MetadatenSchreibAufruf.digestAktuell(a) == !veraltet)
        }
    }

    @Test("Schreiben: Prüfsumme vorhanden, aber noch kein IPTC (Photoshop-Scans): der erste IPTC-Block wird geschrieben, die Prüfsumme passt danach")
    func iptcPruefsummeOhneIPTC() throws {
        for art in [MBaum.Art.tiff, .jpeg] {
            for summe in ["d41d8cd98f00b204e9800998ecf8427e", "00000000000000000000000000000000"] {
                let m = try MBaum()
                let u = try m.bild(art == .tiff ? "a.tif" : "a.jpg", art: art, tags: ["-Photoshop:IPTCDigest=\(summe)", "-XMP-dc:Creator=Test"])
                let w = try PWelt(.swapKlon, name: u.lastPathComponent, daten: Data(contentsOf: u))
                w.echt = ExifToolWerkzeug()
                let d = try w.planDateiEcht { $0.titel = .setzen("Haus") }
                let r = try w.pipeline(d, gruendlich: true).ausfuehren()
                #expect(r.istGeaendert, "\(art) \(summe): \(r)")
                let a = try m.lies(URL(fileURLWithPath: w.zielPfad))
                #expect(a.feld("IPTC:ObjectName")?.wert == "Haus")
                #expect(MetadatenSchreibAufruf.digestAktuell(a), "\(art) \(summe)")
                #expect(a.warnungen.isEmpty, "\(a.warnungen)")
            }
        }
    }

    @Test("Schreiben (TIFF): passende Prüfsumme wird nachgeführt, auch wenn das letzte IPTC-Feld entfernt wird")
    func iptcPruefsummeTIFF() throws {
        for leeren in [false, true] {
            let m = try MBaum()
            let u = try m.bild("a.tif", art: .tiff, tags: ["-IPTC:ObjectName=Alt", "-XMP-dc:Title=Alt", "-Photoshop:IPTCDigest=new"])
            let w = try PWelt(.swapKlon, name: "a.tif", daten: Data(contentsOf: u))
            w.echt = ExifToolWerkzeug()
            let d = try w.planDateiEcht { $0.titel = leeren ? .leeren : .setzen("Neu") }
            let r = try w.pipeline(d, gruendlich: true).ausfuehren()
            #expect(r.istGeaendert, "leeren=\(leeren): \(r)")
            #expect(MetadatenSchreibAufruf.digestAktuell(try m.lies(URL(fileURLWithPath: w.zielPfad))), "leeren=\(leeren)")
        }
    }

    @Test("Schreiben „Schnell“: TIFF und JPEG mit Vorschaubild gelingen, der Bild-Hash wird nachgeholt")
    func schnellMitOffsets() throws {
        for art in [MBaum.Art.tiff, .jpeg] {
            let m = try MBaum()
            let vorschau = try m.bild("v.jpg", breite: 16, hoehe: 12)
            let tags = art == .tiff ? ["-XMP-dc:Creator=Test"] : ["-XMP-dc:Creator=Test", "-ThumbnailImage<=\(vorschau.path)"]
            let u = try m.bild(art == .tiff ? "a.tif" : "a.jpg", art: art, tags: tags)
            let w = try PWelt(.swapKlon, name: u.lastPathComponent, daten: Data(contentsOf: u))
            w.echt = ExifToolWerkzeug()
            let d = try w.planDateiEcht { $0.urheber = .setzen("Jemand mit langem erfundenen Namen") }
            let r = try w.pipeline(d, gruendlich: false).ausfuehren()
            #expect(r.istGeaendert, "\(art): \(r)")
        }
    }

    // MARK: Rechte mit wirklich fremder Gruppe

    @Test("Rechte übernehmen: Eine Gruppe, die sich nicht setzen lässt, öffnet die Datei nie weiter; 0644 wird übernommen")
    func rechteFremdeGruppe() throws {
        let b = try TestBaum()
        // In `/private/tmp` angelegte Dateien erben die Gruppe `wheel`; ein normaler Benutzer kann sie anderswo nicht setzen.
        let quelle = "/private/tmp/ordnerwerk-test-\(UUID().uuidString)"
        guard FileManager.default.createFile(atPath: quelle, contents: Data("q".utf8)) else { return }
        defer { unlink(quelle) }
        let ziel = try b.datei("ziel.bin", "z")
        var q = stat(), z = stat()
        lstat(quelle, &q); lstat(ziel, &z)
        guard q.st_gid != z.st_gid, chown(ziel, uid_t.max, q.st_gid) != 0 else { return }   // Voraussetzung fehlt (z. B. root)
        let fs = SystemDateisystem()
        for m: mode_t in [0o640, 0o664] {
            chmod(quelle, m); chmod(ziel, 0o600)
            #expect(throws: (any Error).self) { try fs.rechteUebernehmen(von: Commander.Pfad(quelle), auf: Commander.Pfad(ziel)) }
            lstat(ziel, &z)
            #expect(z.st_mode & 0o777 == 0o600, "\(String(m, radix: 8))")
        }
        chmod(quelle, 0o644); chmod(ziel, 0o600)
        #expect(try fs.rechteUebernehmen(von: Commander.Pfad(quelle), auf: Commander.Pfad(ziel)) == EPERM)
        lstat(ziel, &z)
        #expect(z.st_mode & 0o777 == 0o644)
    }
}
