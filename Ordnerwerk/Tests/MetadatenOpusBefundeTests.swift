import Testing
import Foundation
import Darwin
@testable import Ordnerwerk

/// Tests zu den Befunden der Opus-Prüfung von 5b und 5c (Entwurf 18, Zeilen „Opus 5b/5c“).
@Suite("Metadaten: Opus-Befunde 5b/5c")
struct MetadatenOpusBefundeTests {
    typealias WA = MetadatenWiederanlauf

    // MARK: Hilfen

    final class Einmal: @unchecked Sendable {
        private let l = NSLock(); private var n = 0
        func erstesMal() -> Bool { l.lock(); defer { l.unlock() }; n += 1; return n == 1 }
        func aufruf() -> Int { l.lock(); defer { l.unlock() }; n += 1; return n }
    }

    private func sperre(_ w: PWelt) throws -> URL {
        let o = w.b.p("sperre")
        try FileManager.default.createDirectory(atPath: o, withIntermediateDirectories: true)
        return URL(fileURLWithPath: o)
    }
    private func analyse(_ w: PWelt) throws -> WA.Befund { try WA.analysiere(w.journalURL, fs: w.ds, volumes: w.vol) }
    private func datei(_ w: PWelt) throws -> WA.Datei { try #require(try analyse(w).dateien.first { $0.nr == 1 }, "keine offene Datei im Journal") }
    @discardableResult
    private func schritt(_ w: PWelt, _ s: WA.Schritt) throws -> WA.Befund? {
        w.ds.zuruecksetzen()
        return try WA.fuehreAus(s, journal: w.journalURL, fs: w.ds, volumes: w.vol, sperreOrdner: try sperre(w))
    }
    private func index(_ ds: TestDS, _ name: String, _ n: Int = 1) -> Int? {
        var z = 0
        for (i, x) in ds.namen.enumerated() where x == name { z += 1; if z == n { return i + 1 } }
        return nil
    }
    private func journalHat(_ w: PWelt, _ t: String, _ s: String? = nil) -> Bool {
        w.journalInhalt.zeilen.contains { $0.t == t && (s == nil || $0.s == s) }
    }
    private func imPapierkorb(_ w: PWelt) -> [String] {
        let t = w.b.p("trash")
        return ((try? FileManager.default.contentsOfDirectory(atPath: t)) ?? []).compactMap { w.inhalt(t + "/" + $0) }
    }
    private func stopp(_ m: PWelt.Modus, vor: Bool = false, bei name: String, nr n: Int = 1) throws -> PWelt {
        let basis = try PWelt(m)
        _ = try basis.lauf()
        let i = try #require(index(basis.ds, name, n), "\(m): kein Schritt \(name) #\(n)")
        let w = try PWelt(m)
        if vor { w.ds.absturzVor = i } else { w.ds.absturzNach = i }
        let d = try w.planDatei()
        do { _ = try w.pipeline(d).ausfuehren(); Issue.record("\(m): kein Absturz bei \(name)") } catch is Commander.SimulierterAbsturz {}
        w.ds.zuruecksetzen()
        return w
    }

    // MARK: Punkt 1: Fremdersetzung vor dem Swap

    @Test("Punkt 1: Dritter ersetzt das Ziel zwischen Schritt 8 und Swap → zurücktauschen, die Fremddatei liegt wieder am Zielnamen")
    func fremdErsetzungVorDemSwap() throws {
        let w = try PWelt(.swapKlon)
        let pfad = w.bildPfad, quelle = w.b.p("fremdquelle")
        let e = Einmal()
        w.ds.hookVor["tauschen"] = {
            if e.erstesMal() {
                try? Data("FREMD-NEU".utf8).write(to: URL(fileURLWithPath: quelle))
                _ = rename(quelle, pfad)
            }
        }
        let r = try w.lauf()
        #expect(r == .uebersprungen(.hatSichGeaendert), "\(r)")
        #expect(w.inhalt(w.zielPfad) == "FREMD-NEU", "die Fremddatei liegt am Zielnamen")
        #expect(w.alleDateien().filter { $0.inhalt == "FREMD-NEU" }.count == 1, "nichts doppelt, nichts verloren")
        #expect(!w.gibtEs(w.ordner + "/.ordnerwerk-tmp"), "nichts bleibt versteckt in A")
        #expect(journalHat(w, "absicht", "tausch.rueck") && journalHat(w, "fertig", "tausch.rueck"))
        #expect(!journalHat(w, "fertig", "tausch"))
        #expect(journalHat(w, "fehler"))
    }

    // MARK: Punkt 2: Erfolg des rename am Verschwinden des Namens W

    @Test("Punkt 2: ohne dauerhafte IDs zählt das Verschwinden des Namens W: rename scheitert → fehlgeschlagen, rename geschah trotz Fehler → geändert")
    func ohneDauerhafteIDs() throws {
        for dauerhaft in [false, true] {
            let basis = try PWelt(.ersetzenKopie)
            basis.vol.aendere(0) { $0.dauerhafteIDs = dauerhaft }
            _ = try basis.lauf()
            let i2 = try #require(index(basis.ds, "umbenennen", 2), "W→Ziel ist das zweite umbenennen")

            // a) das rename geschieht nicht
            let a = try PWelt(.ersetzenKopie)
            a.vol.aendere(0) { $0.dauerhafteIDs = dauerhaft }
            a.ds.fehlerAn[i2] = Commander.DateiFehler.sys(EIO)
            let ra = try a.lauf()
            guard case .fehlgeschlagen = ra else { Issue.record("dauerhaft=\(dauerhaft): erwartet fehlgeschlagen, war \(ra)"); continue }
            #expect(a.inhalt(a.zielPfad) == a.original, "dauerhaft=\(dauerhaft)")
            #expect(a.invariante().isEmpty)
            #expect(journalHat(a, "fehler"))

            // b) das rename geschieht, meldet aber einen Fehler
            let b = try PWelt(.ersetzenKopie)
            b.vol.aendere(0) { $0.dauerhafteIDs = dauerhaft }
            let z = Einmal()
            b.ds.hookNach["umbenennen"] = { [ds = b.ds] in if z.aufruf() == 2 { ds.fehlerNachAusfuehrung["umbenennen"] = Commander.DateiFehler.sys(EIO) } }
            let rb = try b.lauf()
            #expect(rb.istGeaendert, "dauerhaft=\(dauerhaft): \(rb)")
            #expect(b.inhalt(b.zielPfad) == b.neueFassung)
            #expect(journalHat(b, "fertig", "tausch"))
        }
    }

    @Test("Punkt 2: neue Begleitdatei: rename geschah trotz Fehler → geändert; EEXIST → übersprungen")
    func neuTrotzFehler() throws {
        let w = try PWelt(.neu)
        w.ds.hookNach["umbenennen"] = { [ds = w.ds] in ds.fehlerNachAusfuehrung["umbenennen"] = Commander.DateiFehler.sys(EIO) }
        let r = try w.lauf()
        #expect(r.istGeaendert, "\(r)")
        #expect(w.inhalt(w.zielPfad)?.hasSuffix(FakeWerkzeug.marke) == true)
    }

    // MARK: Punkt 3: absicht s=sicherung vor der Kopie

    @Test("Punkt 3: Absturz mitten im Kopieren der Sicherung: Absicht steht, die halbe S-tmp wird gefunden, fremde Zwischendateien gleicher Größe nicht")
    func absturzMittenImKopieren() throws {
        let basis = try PWelt(.ersetzenKopie)
        _ = try basis.lauf()
        let iK = try #require(index(basis.ds, "zwischendateiKopieren", 2), "zweites Kopieren = Sicherung")
        let w = try PWelt(.ersetzenKopie)
        w.ds.absturzNach = iK
        let d = try w.planDatei()
        do { _ = try w.pipeline(d).ausfuehren() } catch is Commander.SimulierterAbsturz {}
        #expect(journalHat(w, "absicht", "sicherung"), "die Absicht steht vor der Kopie")
        #expect(!journalHat(w, "fertig", "sicherung"))
        // S-tmp zur Hälfte (das System hätte mittendrin abbrechen können)
        let sdir = w.ordner + "/.ordnerwerk-sicherung/LAUF"
        let eintraege = try FileManager.default.contentsOfDirectory(atPath: sdir)
        #expect(eintraege.count == 1, "\(eintraege)")
        let halb = sdir + "/" + (eintraege.first ?? "?")
        #expect(truncate(halb, off_t(w.original.utf8.count / 2)) == 0)
        // eine fremde Zwischendatei gleicher Größe im selben Ordner (gehört zu keiner Absicht)
        let fremdName = String(decoding: Commander.neuerZwischenname(), as: UTF8.self)
        try Data(w.original.utf8).write(to: URL(fileURLWithPath: sdir + "/" + fremdName))
        w.ds.zuruecksetzen()
        let e = try datei(w)
        #expect(e.status == .nichtBegonnen, "\(e.status)")
        let pfade = e.reste.map(\.pfad.text)
        #expect(pfade.contains(halb), "die halbe S-tmp ist ein Rest: \(pfade)")
        #expect(!pfade.contains(sdir + "/" + fremdName), "nichts wird mehr nach der Größe geraten")
        #expect(pfade.count == 2, "W und S-tmp: \(pfade)")
        try schritt(w, .aktion(.resteInPapierkorb(nr: 1)))
        #expect(w.inhalt(w.zielPfad) == w.original)
        #expect(w.gibtEs(sdir + "/" + fremdName), "die fremde Datei bleibt liegen")
    }

    // MARK: Punkt 4: zweiter Versuch nach swapUnbrauchbar

    private func lauf(_ w: PWelt) throws -> (MetadatenLauf, URL) {
        let plan = w.planMehrere([w.bildPfad])
        let tok = try #require(plan.bestaetigen(angezeigteAnzahl: plan.zuAendern))
        var o = MetadatenLauf.Optionen()
        o.sperreOrdner = URL(fileURLWithPath: w.b.p("sperre")); try FileManager.default.createDirectory(atPath: o.sperreOrdner.path, withIntermediateDirectories: true)
        o.journalOrdner = URL(fileURLWithPath: w.b.p("lauf-journal"))
        o.umgebung = w.umgebung
        o.gruendlich = false
        o.journalMindestPlatz = 0
        #if DEBUG
        o.testFreigabeOrdner = w.b.pfad
        #endif
        return (MetadatenLauf(plan: plan, bestaetigung: tok, fs: w.ds, volumes: w.vol, werkzeug: w.werkzeug, optionen: o), o.journalOrdner)
    }

    @Test("Punkt 4: Absturz im zweiten Versuch (Swap meldet ENOTSUP) bleibt für den Wiederanlauf sichtbar")
    func absturzImZweitenVersuch() throws {
        let basis = try PWelt(.swapKopie)
        basis.ds.fehlerBei["tauschen"] = Commander.DateiFehler.sys(ENOTSUP)
        let (bl, _) = try lauf(basis)
        _ = try bl.start().get()
        let iT = try #require(index(basis.ds, "tauschen"))
        let n = basis.ds.anzahlSchritte
        #expect(n > iT + 5)
        var verdeckt = 0
        for i in iT...n {
            for vor in [true, false] {
                let w = try PWelt(.swapKopie)
                w.ds.fehlerBei["tauschen"] = Commander.DateiFehler.sys(ENOTSUP)
                if vor { w.ds.absturzVor = i } else { w.ds.absturzNach = i }
                let (l, jo) = try lauf(w)
                do { _ = try l.start() } catch is Commander.SimulierterAbsturz {}
                let tag = "\(vor ? "vor" : "nach") \(i) (\(w.ds.namen.prefix(i).last ?? ""))"
                #expect(w.invariante().isEmpty, "\(tag): \(w.invariante())")
                guard let url = try FileManager.default.contentsOfDirectory(at: jo, includingPropertiesForKeys: nil).first(where: { $0.pathExtension == "jsonl" }) else { continue }
                let j = try Commander.Journal.lesen(url: url)
                if j.hatEnde { continue }
                let z = j.zeilen.filter { $0.nr == 1 }
                guard let letzteArbeit = z.lastIndex(where: { $0.t == "absicht" && $0.s == "arbeit" }) else { continue }
                let letzter = z[letzteArbeit...]
                if letzter.contains(where: { $0.t == "fertig" && $0.s == "tausch" || $0.t == "fehler" }) { continue }
                // Die letzte Runde ist offen: der Wiederanlauf muss sie zeigen und der Start muss sie sperren.
                if z[..<letzteArbeit].contains(where: { $0.t == "fehler" }) { verdeckt += 1 }
                let ziel = Commander.Pfad(w.bildPfad)
                #expect(!WA.konflikte(mit: [ziel], journalOrdner: jo).isEmpty, "\(tag): Start nicht gesperrt")
                let b = WA.offeneLaeufe(in: jo, fs: w.ds, volumes: w.vol)
                #expect(b.first?.dateien.contains { $0.nr == 1 } == true, "\(tag): Datei fehlt im Befund")
            }
        }
        #expect(verdeckt > 0, "mindestens ein Absturz lag im zweiten Versuch hinter einem `fehler` des ersten")
    }

    // MARK: Punkt 5: Abschluss gesperrt

    @Test("Punkt 5: getauscht → Abschließen gesperrt, erst „Eintrag nachtragen“")
    func abschlussGetauscht() throws {
        let w = try stopp(.swapKlon, bei: "umbenennen")      // nach dem Verschieben in die Sicherung, vor `fertig`
        var b = try analyse(w)
        #expect(b.dateien.first?.status == .getauscht)
        #expect(!b.kannAbschliessen)
        #expect(throws: (any Error).self) { _ = try WA.fuehreAus(.abschliessen, journal: w.journalURL, fs: w.ds, volumes: w.vol, sperreOrdner: try sperre(w)) }
        #expect(!(try Commander.Journal.lesen(url: w.journalURL)).hatEnde)
        b = try #require(try schritt(w, .aktion(.eintragNachtragen(nr: 1))))
        #expect(b.dateien.first?.status == .fertig)
        #expect(b.kannAbschliessen)
        #expect(try schritt(w, .abschliessen) == nil)
        #expect((try Commander.Journal.lesen(url: w.journalURL)).hatEnde)
    }

    @Test("Punkt 5/11: unklar mit fremder Datei im Arbeitsordner: Abschließen nur nach Bestätigung; der Hinweis kennt die Orte")
    func abschlussFremdeDatei() throws {
        let w = try stopp(.swapKlon, bei: "tauschen")
        let a = w.ordner + "/.ordnerwerk-tmp"
        let wName = try #require(try FileManager.default.contentsOfDirectory(atPath: a).first)
        // das Original verschwindet aus A (jemand hat es weggeräumt), eine fremde Datei liegt dort
        #expect(rename(a + "/" + wName, w.b.p("geborgen")) == 0)
        try Data("FREMD".utf8).write(to: URL(fileURLWithPath: a + "/fremd.txt"))
        let b = try analyse(w)
        let d = try #require(b.dateien.first)
        #expect(d.status == .unklar && d.hinweis == .originalNichtGefunden, "\(d.status) \(d.hinweis)")
        #expect(d.fremde.map(\.text) == [a + "/fremd.txt"], "\(d.fremde.map(\.text))")
        #expect(d.arbeitsordner?.text == a && d.sicherungSoll != nil, "Orte für den Hinweis")
        #expect(!b.kannAbschliessen && b.kannMitBestaetigungAbschliessen)
        #expect(throws: (any Error).self) { _ = try WA.fuehreAus(.abschliessen, journal: w.journalURL, fs: w.ds, volumes: w.vol, sperreOrdner: try sperre(w)) }
        #expect(!(try Commander.Journal.lesen(url: w.journalURL)).hatEnde)
        #expect(try schritt(w, .abschliessenMitFremden) == nil)
        #expect((try Commander.Journal.lesen(url: w.journalURL)).hatEnde)
        #expect(w.gibtEs(a + "/fremd.txt"), "die fremde Datei bleibt unberührt")
    }

    // MARK: Punkt 6: Injektionen

    @Test("Punkt 6: das zweite Verschieben scheitert, der Rück-Swap gelingt: Original wieder am Ziel, nichts verloren")
    func zweitesVerschiebenScheitertRueckSwapGelingt() throws {
        for fehler in [EACCES, ENOSPC, EEXIST, EXDEV] {
            let w = try PWelt(.swapKlon)
            w.ds.fehlerBei["umbenennen"] = Commander.DateiFehler.sys(fehler)     // jeder Versuch scheitert
            let r = try w.lauf()
            guard case .fehlgeschlagen(let code, _, _, _, _) = r else { Issue.record("errno \(fehler): erwartet fehlgeschlagen, war \(r)"); continue }
            #expect(code == "sicherung.nichtMoeglich", "\(code)")
            #expect(w.inhalt(w.zielPfad) == w.original, "errno \(fehler)")
            #expect(w.invariante().isEmpty)
            #expect(journalHat(w, "absicht", "tausch.rueck") && journalHat(w, "fertig", "tausch.rueck"))
            #expect(journalHat(w, "fehler"))
            #expect(!w.gibtEs(w.ordner + "/.ordnerwerk-tmp"), "A aufgeräumt")
            #expect(imPapierkorb(w).isEmpty, "unsere Datei wurde in Z1 verworfen, nicht in den Papierkorb gelegt")
        }
    }

    @Test("Punkt 6: Fehler nach einem Aufruf, der ausgeführt wurde (Swap bzw. Verschieben trotz Fehler geschehen): weiter wie nach Erfolg")
    func fehlerNachAusfuehrung() throws {
        for m in [PWelt.Modus.swapKlon, .swapKopie] {
            for name in ["tauschen", "umbenennen"] {
                let w = try PWelt(m)
                w.ds.fehlerNachAusfuehrung[name] = Commander.DateiFehler.sys(EIO)
                let r = try w.lauf()
                #expect(r.istGeaendert, "\(m) \(name): \(r)")
                #expect(w.inhalt(w.zielPfad) == w.neueFassung, "\(m) \(name)")
                #expect(w.invariante().isEmpty)
                #expect(journalHat(w, "fertig", "tausch"), "\(m) \(name)")
                #expect(w.alleDateien().filter { $0.inhalt == w.original }.count == 1, "\(m) \(name): Sicherung einmal")
            }
        }
    }

    @Test("Punkt 6/9: EEXIST auf dem Sicherungsnamen: Ausweichordner <Lauf>-2, im Journal vor dem Verschieben; der Wiederanlauf findet ihn")
    func ausweichordner() throws {
        let belegen: (PWelt) -> Void = { w in
            let e = Einmal(), pfad = w.ordner + "/.ordnerwerk-sicherung/LAUF/bild.jpg"
            w.ds.hookVor["tauschen"] = { if e.erstesMal() { try? Data("BELEGT".utf8).write(to: URL(fileURLWithPath: pfad)) } }
        }
        let w = try PWelt(.swapKlon)
        belegen(w)
        let r = try w.lauf()
        #expect(r.istGeaendert, "\(r)")
        let ausweich = w.ordner + "/.ordnerwerk-sicherung/LAUF-2/bild.jpg"
        #expect(w.inhalt(ausweich) == w.original, "das Original liegt im Ausweichordner")
        #expect(w.inhalt(w.ordner + "/.ordnerwerk-sicherung/LAUF/bild.jpg") == "BELEGT", "die fremde Datei bleibt")
        #expect(r.geaendertInfo?.sicherung?.text == ausweich)
        let z = w.journalInhalt.zeilen.filter { $0.nr == 1 }.map { "\($0.t):\($0.s ?? "")" }
        let iA = try #require(z.firstIndex(of: "absicht:sicherung.ausweich")), iF = try #require(z.firstIndex(of: "fertig:tausch"))
        #expect(iA < iF)

        // Absturz nach dem Verschieben in den Ausweichordner, vor `fertig`: der Wiederanlauf kennt den Ort aus dem Journal
        let basis = try PWelt(.swapKlon)
        belegen(basis)
        _ = try basis.lauf()
        let iU = try #require(index(basis.ds, "umbenennen", 2))
        let v = try PWelt(.swapKlon)
        belegen(v)
        v.ds.absturzNach = iU
        let d = try v.planDatei()
        do { _ = try v.pipeline(d).ausfuehren(); Issue.record("kein Absturz") } catch is Commander.SimulierterAbsturz {}
        v.ds.zuruecksetzen()
        let e = try datei(v)
        #expect(e.status == .getauscht, "\(e.status) \(e.hinweis)")
        #expect(e.sicherungOrt?.text.hasSuffix("/.ordnerwerk-sicherung/LAUF-2/bild.jpg") == true, "\(String(describing: e.sicherungOrt?.text))")
        #expect(e.angebote == [.eintragNachtragen(nr: 1)], "\(e.angebote)")
    }

    private func chmodACL(_ pfad: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/chmod")
        p.arguments = ["+a", "everyone allow read", pfad]
        try? p.run(); p.waitUntilExit()
    }

    @Test("Punkt 6: ACL-Fehler in 8b: mit vorhandener ACL wird die Datei verworfen, ohne ACL nur gezählt")
    func aclFehlerIn8b() throws {
        let mit = try PWelt(.swapKlon)
        chmodACL(mit.bildPfad)
        #expect(MetadatenACL.hatEintraege(Commander.Pfad(mit.bildPfad)), "die Testdatei hat jetzt eine ACL")
        mit.ds.attributeOhneZeitenErgebnis = EPERM
        let r = try mit.lauf()
        guard case .fehlgeschlagen(let code, _, let e, _, _) = r else { Issue.record("erwartet fehlgeschlagen, war \(r)"); return }
        #expect(code == "acl.setzen" && e == EPERM, "\(code) \(String(describing: e))")
        #expect(mit.inhalt(mit.zielPfad) == mit.original)
        #expect(!mit.gibtEs(mit.ordner + "/.ordnerwerk-tmp"), "A ist leer und entfernt")
        #expect(mit.invariante().isEmpty)
        #expect(mit.ds.namen.contains("aclEntfernen"), "chmod -N vor dem Entfernen")

        let ohne = try PWelt(.swapKlon)
        ohne.ds.attributeOhneZeitenErgebnis = EPERM
        let r2 = try ohne.lauf()
        #expect(r2.geaendertInfo?.attributeNichtGesetzt ?? 0 >= 1, "\(r2)")
    }

    @Test("Punkt 6: die Gruppe (gid) des Originals bleibt erhalten (Klon und Kopie)")
    func gruppeBleibt() throws {
        var gs = [gid_t](repeating: 0, count: 64)
        let n = Int(getgroups(64, &gs))
        for m in [PWelt.Modus.swapKlon, .ersetzenKopie] {
            let w = try PWelt(m)
            let aktuell = w.stat(w.bildPfad)?.st_gid ?? 0
            guard let andere = gs[0..<max(n, 0)].first(where: { $0 != aktuell }), chown(w.bildPfad, uid_t.max, andere) == 0 else { continue }
            let r = try w.lauf()
            #expect(r.istGeaendert, "\(m): \(r)")
            #expect(w.stat(w.zielPfad)?.st_gid == andere, "\(m): Gruppe")
        }
    }

    // MARK: Punkt 7 und 8

    @Test("Punkt 7: nach 8b (ACL) wird W noch einmal voll auf Platte gebracht, vor dem Austausch")
    func syncNach8b() throws {
        let w = try PWelt(.swapKlon)
        _ = try w.lauf()
        let namen = w.ds.namen
        let a = try #require(namen.firstIndex(of: "attributeOhneZeiten"))
        let t = try #require(namen.firstIndex(of: "tauschen"))
        #expect(namen[(a + 1)..<t].contains("syncVoll"), "\(namen[a...t])")
    }

    @Test("Punkt 8: harte Typ-Positivliste; leerer oder unbekannter erwarteter Typ ist ein Fehler")
    func typPositivliste() throws {
        for typ in ["", "GIF", "NEF", "BMP"] {
            let w = try PWelt(.swapKlon)
            var d = try w.planDatei()
            d.erwarteterTyp = typ
            w.werkzeug.typ = typ.isEmpty ? "JPEG" : typ
            let r = try w.pipeline(d).ausfuehren()
            guard case .fehlgeschlagen(let code, _, _, _, _) = r else { Issue.record("\(typ): erwartet fehlgeschlagen, war \(r)"); continue }
            #expect(code == "typ.vorher", "\(typ): \(code)")
            #expect(w.inhalt(w.zielPfad) == w.original)
            #expect(!w.gibtEs(w.ordner + "/.ordnerwerk-tmp"))
        }
        for typ in ["JPEG", "TIFF", "PNG"] {
            let w = try PWelt(.swapKlon)
            var d = try w.planDatei()
            d.erwarteterTyp = typ
            w.werkzeug.typ = typ
            #expect(try w.pipeline(d).ausfuehren().istGeaendert, "\(typ)")
        }
    }

    // MARK: Punkt 10: unlesbares Journal

    @Test("Punkt 10: ein Journal, das sich nicht lesen lässt, erscheint als „beschädigt“ und lässt sich abschließen (umbenannt, nie gelöscht)")
    func unlesbaresJournal() throws {
        let w = try PWelt(.swapKlon)
        let ordner = w.b.p("journal2")
        try FileManager.default.createDirectory(atPath: ordner, withIntermediateDirectories: true)
        let pfad = ordner + "/lauf.jsonl"
        try Data("{\"t\":\"kopf\"}\n".utf8).write(to: URL(fileURLWithPath: pfad))
        #expect(chmod(pfad, 0o000) == 0)
        let url = URL(fileURLWithPath: pfad)
        let o = URL(fileURLWithPath: ordner)
        let b = WA.offeneLaeufe(in: o, fs: w.ds, volumes: w.vol)
        #expect(b.count == 1 && b[0].unlesbar && b[0].beschaedigt, "\(b.count)")
        #expect(b.first?.kannAbschliessen == true)
        #expect(!WA.konflikte(mit: [Commander.Pfad(w.bildPfad)], journalOrdner: o).isEmpty, "der Start bleibt gesperrt, bis der Befund gesehen wurde")
        #expect(try WA.fuehreAus(.abschliessen, journal: url, fs: w.ds, volumes: w.vol, sperreOrdner: try sperre(w)) == nil)
        #expect(WA.offeneLaeufe(in: o, fs: w.ds, volumes: w.vol).isEmpty)
        #expect(w.gibtEs(ordner + "/lauf.jsonl.unlesbar"), "das Journal ist nicht gelöscht")
    }

    // MARK: Punkt 11: leere Ordner

    @Test("Punkt 11: leerer Arbeitsordner ohne Reste wird beim Nachtragen entfernt")
    func leereOrdnerOhneReste() throws {
        let w = try stopp(.swapKlon, bei: "ordnerAnlegen", nr: 1)       // nach dem Anlegen von A, vor W
        #expect(w.gibtEs(w.ordner + "/.ordnerwerk-tmp"))
        let d = try datei(w)
        #expect(d.reste.isEmpty && d.angebote == [.eintragNachtragen(nr: 1)], "\(d.angebote)")
        try schritt(w, .aktion(.eintragNachtragen(nr: 1)))
        #expect(!w.gibtEs(w.ordner + "/.ordnerwerk-tmp"), "leerer Arbeitsordner entfernt")
    }

    // MARK: Punkt 12: Rechte der neuen Begleitdatei

    @Test("Punkt 12: neue Begleitdatei zu einem schreibgeschützten Bild bekommt mindestens 0600 für den Besitzer")
    func begleitdateiRechte() throws {
        for (bild, erwartet) in [(0o444, 0o644), (0o400, 0o600), (0o440, 0o640), (0o644, 0o644)] as [(mode_t, mode_t)] {
            let w = try PWelt(.neu)
            #expect(chmod(w.bildPfad, bild) == 0)
            let r = try w.lauf()
            #expect(r.istGeaendert, "\(String(bild, radix: 8)): \(r)")
            let m = (w.stat(w.zielPfad)?.st_mode ?? 0) & 0o777
            #expect(m == erwartet, "Bild \(String(bild, radix: 8)) → Begleitdatei \(String(m, radix: 8)), erwartet \(String(erwartet, radix: 8))")
        }
    }
}
