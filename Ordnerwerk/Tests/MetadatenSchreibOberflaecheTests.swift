import Testing
import Foundation
import Darwin
@testable import Ordnerwerk

/// Block 5f: Bestätigung, Fortschritt, Bericht, Rückgängig-Oberfläche und Einstellungen (Entwurf 11). Getestet wird die Logik hinter den
/// Ansichten (Regeln, Steuerung, Einstellungen, Sicherungssumme, Texte); der Lauf selbst läuft mit Fake-Werkzeug im Wegwerf-Ordner.
@Suite("Metadaten: Oberfläche des Schreibens (5f)", .serialized)
@MainActor
struct MetadatenSchreibOberflaecheTests {
    typealias Regeln = MetadatenBestaetigungsRegeln

    // MARK: Hilfen

    private func einstellungen() -> MetadatenSchreibEinstellungen {
        MetadatenSchreibEinstellungen(vorgaben: UserDefaults(suiteName: "ordnerwerk-test-\(UUID().uuidString)")!)
    }

    /// Ein Weg in die Testwelt: Lauf und Rückgängig mit dem Test-Dateisystem und dem Fake-Werkzeug, nur unter dem Wegwerf-Ordner freigegeben.
    private func anbindung(_ w: PWelt, vorWerkzeug: (@Sendable () -> Void)? = nil) throws -> MetadatenLaufAnbindung {
        let sperre = URL(fileURLWithPath: w.b.p("sperre"))
        try FileManager.default.createDirectory(at: sperre, withIntermediateDirectories: true)
        let jo = URL(fileURLWithPath: w.b.p("lauf-journal"))
        let frei = w.b.pfad
        @Sendable func lauf(_ o: MetadatenLauf.Optionen) -> MetadatenLauf.Optionen {
            var o = o
            o.sperreOrdner = sperre; o.journalOrdner = jo; o.umgebung = w.umgebung; o.journalMindestPlatz = 0
            #if DEBUG
            o.testFreigabeOrdner = frei
            #endif
            return o
        }
        return MetadatenLaufAnbindung(
            freigegeben: { plan, o in MetadatenLauf.istFreigegeben(plan: plan, optionen: lauf(o)) },
            schreiben: { plan, tok, o, abbruch, fortschritt in
                vorWerkzeug?()
                return try MetadatenLauf(plan: plan, bestaetigung: tok, fs: w.ds, volumes: w.vol, werkzeug: w.werkzeug, optionen: lauf(o))
                    .start(abbruch: abbruch, fortschritt: fortschritt)
            },
            rueckVorschau: { MetadatenRueckgaengig.vorschau(journal: $0, fs: w.ds, volumes: w.vol) },
            rueckAusfuehren: { url, auftraege, abbruch in
                var o = MetadatenRueckgaengig.Optionen()
                o.sperreOrdner = sperre
                #if DEBUG
                o.testFreigabeOrdner = frei
                #endif
                return try MetadatenRueckgaengig.ausfuehren(journal: url, auftraege: auftraege, fs: w.ds, volumes: w.vol, optionen: o, abbruch: abbruch)
            })
    }

    private func steuerung(_ w: PWelt, bilder: Int = 1, register: CommanderLaufRegister = CommanderLaufRegister(),
                           vorWerkzeug: (@Sendable () -> Void)? = nil) throws -> (MetadatenSchreibSteuerung, [String]) {
        var pfade = [w.bildPfad]
        for i in 1..<max(bilder, 1) { pfade.append(try w.zusaetzlich("zusatz\(i).jpg")) }
        let plan = w.planMehrere(pfade)
        var basis = MetadatenLauf.Optionen()
        basis.umgebung = w.umgebung
        let e = einstellungen()
        e.pruefstufeLokal = .schnell
        return (MetadatenSchreibSteuerung(plan: plan, anbindung: try anbindung(w, vorWerkzeug: vorWerkzeug), einstellungen: e,
                                          basisOptionen: basis, register: register), pfade)
    }

    private func katalog() throws -> [String: [String: String]] {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../Resources/Localizable.xcstrings").standardized
        let d = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        let s = d["strings"] as! [String: Any]
        var r: [String: [String: String]] = [:]
        for (k, v) in s where k.hasPrefix("mbs.") || k.hasPrefix("mse.") {
            let l = (v as! [String: Any])["localizations"] as! [String: Any]
            r[k] = l.mapValues { (((($0 as! [String: Any])["stringUnit"]) as? [String: Any])?["value"] as? String) ?? "" }
        }
        return r
    }

    // MARK: Tasten: Enter, 400 ms, Wiederholung

    @Test("Enter wählt „Abbrechen“ bei Warnungen, sonst „Schreiben“")
    func enterRegel() {
        #expect(Regeln.enterWaehlt(hatWarnungen: true) == .abbrechen)
        #expect(Regeln.enterWaehlt(hatWarnungen: false) == .schreiben)
    }

    @Test("Enter und Leertaste werden in den ersten 400 ms und bei Wiederholung verschluckt")
    func tastenSperre() {
        for code in [CommanderTasten.Code.rueckgabe, CommanderTasten.Code.enter, CommanderTasten.Code.leer] {
            #expect(Regeln.tasteVerschluckt(keyCode: code, wiederholung: false, seit: 0.0))
            #expect(Regeln.tasteVerschluckt(keyCode: code, wiederholung: false, seit: 0.399))
            #expect(!Regeln.tasteVerschluckt(keyCode: code, wiederholung: false, seit: 0.4))
            #expect(!Regeln.tasteVerschluckt(keyCode: code, wiederholung: false, seit: 3))
            #expect(Regeln.tasteVerschluckt(keyCode: code, wiederholung: true, seit: 3), "gehalten bestätigt nie")
        }
        #expect(!Regeln.tasteVerschluckt(keyCode: 0, wiederholung: true, seit: 0), "andere Tasten bleiben")
        #expect(Regeln.sperrzeit == 0.4)
    }

    // MARK: Token

    @Test("Das Token ist einmalig: ein zweiter Druck auf „Schreiben“ startet keinen zweiten Lauf")
    func tokenEinmalig() async throws {
        let w = try PWelt(.swapKlon)
        let (s, _) = try steuerung(w)
        #expect(s.tokenVorhanden && s.kannSchreiben)
        s.schreiben()
        #expect(!s.tokenVorhanden, "ab dem Beginn verbraucht")
        s.schreiben()
        await s.warten()
        #expect(s.phase == .bericht)
        #expect(w.werkzeug.auftraege.count == 1)
        s.schreiben()
        #expect(w.werkzeug.auftraege.count == 1, "auch nach dem Ende kein neuer Lauf")
        #expect(try String(contentsOfFile: w.bildPfad, encoding: .utf8) == w.neueFassung)
    }

    @Test("Ohne Token (Plan ohne Änderungen) gibt es nichts zu schreiben")
    func keinTokenOhneAenderung() throws {
        let w = try PWelt(.swapKlon)
        let leer = MetadatenPlaner.planen(MetadatenEingabe(), quellen: [], aktuellesJahr: 2026)
        let s = MetadatenSchreibSteuerung(plan: leer, anbindung: try anbindung(w), einstellungen: einstellungen())
        #expect(!s.tokenVorhanden && !s.kannSchreiben)
        s.schreiben()
        #expect(s.phase == .bestaetigung)
    }

    @Test("Ein Start, der nicht begann, bringt ein neues Token und eine neue Tastensperre; geschrieben wurde nichts")
    func nichtBegonnen() async throws {
        let w = try PWelt(.swapKlon)
        w.werkzeug.bereitWert = false
        let (s, _) = try steuerung(w)
        s.schreiben()
        await s.warten()
        #expect(s.phase == .bestaetigung)
        #expect(s.hinweis == .exifToolFehlt)
        #expect(s.tokenVorhanden && s.seitSekunden() < 1)
        #expect(try String(contentsOfFile: w.bildPfad, encoding: .utf8) == w.original)
        w.werkzeug.bereitWert = true
        s.schreiben()
        await s.warten()
        #expect(s.phase == .bericht)
    }

    // MARK: Sperre bei schreibenFreigegeben == false

    @Test("schreibenFreigegeben ist aus, und die Oberfläche zeigt einen ehrlichen Hinweis, statt zu schreiben")
    func sperreOhneFreigabe() async throws {
        #expect(MetadatenSchalter.schreibenFreigegeben == false)
        let w = try PWelt(.swapKlon)
        let plan = w.planMehrere([w.bildPfad])
        var basis = MetadatenLauf.Optionen()
        basis.umgebung = w.umgebung
        // Der echte Weg, **ohne** die Test-Ausnahme: nichts darf geschrieben werden.
        let s = MetadatenSchreibSteuerung(plan: plan, anbindung: .echt, einstellungen: einstellungen(), basisOptionen: basis,
                                          register: CommanderLaufRegister())
        s.schreiben()
        await s.warten()
        #expect(s.hinweis == .nichtFreigeschaltet)
        #expect(s.phase == .bestaetigung)
        #expect(s.tokenVorhanden, "nichts begann, das Token bleibt gültig")
        #expect(try String(contentsOfFile: w.bildPfad, encoding: .utf8) == w.original)
        #expect(w.werkzeug.auftraege.isEmpty)
        let t = MetadatenSchreibTexte.hinweis(.nichtFreigeschaltet)
        #expect(t.localizedCaseInsensitiveContains("freigeschaltet") || t.localizedCaseInsensitiveContains("enabled"))
    }

    @Test("Auch ein Lauf, der direkt gestartet wird, bleibt ohne Freigabe gesperrt (die Sperre sitzt unten, nicht in der Oberfläche)")
    func untereSchichtSperrt() throws {
        let w = try PWelt(.swapKlon)
        let plan = w.planMehrere([w.bildPfad])
        let tok = try #require(plan.bestaetigen(angezeigteAnzahl: plan.zuAendern))
        let r = try MetadatenLauf(plan: plan, bestaetigung: tok, fs: w.ds, volumes: w.vol, werkzeug: w.werkzeug).start()
        #expect(r.isFailure(.gesperrt))
        #expect(MetadatenSchreibSteuerung.hinweis(.gesperrt) == .nichtFreigeschaltet)
    }

    // MARK: Fortschritt, Abbruch, ⌘Q

    @Test("Der Lauf meldet sich beim Register an (⌘Q-Rückfrage) und danach wieder ab; Fortschritt zählt die zu schreibenden Dateien")
    func registerAnmeldung() async throws {
        let w = try PWelt(.swapKlon)
        let register = CommanderLaufRegister()
        let box = Box<Int>(-1)
        let (s, _) = try steuerung(w, bilder: 3, register: register) { box.wert = register.stand?.gesamt ?? -1 }
        #expect(register.stand == nil)
        s.schreiben()
        await s.warten()
        #expect(box.wert == 3, "während des Laufs steht das Register")
        #expect(register.stand == nil, "danach abgemeldet")
        #expect(s.bericht?.geaendert == 3)
        #expect(s.aktuelleDatei == 3 && s.gesamtZuSchreiben == 3)
    }

    @Test("⌘Q: Abbruch über das Register erreicht den Lauf; „Abbrechen“ im Fortschritt auch")
    func abbruchWege() async throws {
        for ueberRegister in [true, false] {
            let w = try PWelt(.swapKlon)
            let register = CommanderLaufRegister()
            let (s, _) = try steuerung(w, bilder: 2, register: register)
            let gesehen = Box<Bool>(false)
            // Der Lauf prüft den Abbruch zwischen zwei Dateien; hier wartet das Werkzeug, bis das Zeichen gesetzt ist.
            w.werkzeug.imSchreiben = { _ in
                if register.stand?.erledigt == 0 {
                    for _ in 0..<500 { if gesehen.wert { break }; usleep(10_000) }
                }
            }
            s.schreiben()
            #expect(s.phase == .laeuft)
            if ueberRegister { register.abbrechenUndMelden {} } else { s.abbrechenLauf(); #expect(s.abbrechend) }
            gesehen.wert = true
            await s.warten()
            let b = try #require(s.bericht)
            #expect(b.abgebrochen, "ueberRegister=\(ueberRegister)")
            #expect(b.geaendert + b.offen == 2 && b.offen >= 1, "bricht spätestens zwischen zwei Dateien ab: \(b.geaendert)/\(b.offen)")
            #expect(register.stand == nil)
            // Die zweite Datei blieb unberührt.
            let zweite = try String(contentsOfFile: w.b.p("bilder/zusatz1.jpg"), encoding: .utf8)
            #expect(!zweite.hasSuffix(FakeWerkzeug.marke))
        }
    }

    @Test("Läuft schon eine andere Aktion (Register belegt), startet der Lauf nicht und lässt das Register in Ruhe")
    func andereAktionLaeuft() async throws {
        let w = try PWelt(.swapKlon)
        let register = CommanderLaufRegister()
        register.beginne(abbruch: Abbruchzeichen(), gesamt: 7)
        let (s, _) = try steuerung(w, register: register)
        s.schreiben()
        #expect(s.hinweis == .laeuftSchon && s.phase == .bestaetigung)
        #expect(register.stand?.gesamt == 7)
        #expect(w.werkzeug.auftraege.isEmpty)
    }

    // MARK: Bericht und Rückgängig

    @Test("Bericht: Zähler, Hinweise, Rückgängig ist angeboten, und die Texte sagen nirgends „auf Platte geprüft“")
    func berichtUndRueckgaengig() async throws {
        let w = try PWelt(.swapKlon)
        let (s, _) = try steuerung(w, bilder: 2)
        s.schreiben()
        await s.warten()
        let b = try #require(s.bericht)
        #expect(b.geaendert == 2 && b.fehlgeschlagen == 0)
        #expect(s.rueckgaengigMoeglich)
        s.rueckgaengigVorschau()
        await s.warten()
        guard case .vorschau(let e) = s.rueck else { Issue.record("keine Vorschau: \(s.rueck)"); return }
        #expect(e.count == 2 && e.allSatisfy { $0.status == .moeglich })
        #expect(s.rueckAuftraege.map(\.nr).sorted() == [1, 2])
        s.rueckgaengigAusfuehren()
        await s.warten()
        guard case .bericht(let rb) = s.rueck else { Issue.record("kein Rückgängig-Bericht: \(s.rueck)"); return }
        #expect(rb.zurueckgenommen == 2)
        #expect(try String(contentsOfFile: w.bildPfad, encoding: .utf8) == w.original)
        #expect(s.rueckAbgeschlossen)
        s.rueckgaengigVerwerfen()
        #expect(!s.rueckgaengigMoeglich, "ein zweites Rückgängig desselben Laufs wird nicht angeboten")
    }

    @Test("Rückgängig ohne Freigabe: ehrlicher Hinweis, nichts wird verändert")
    func rueckgaengigGesperrt() async throws {
        let w = try PWelt(.swapKlon)
        let (s, _) = try steuerung(w)
        s.schreiben(); await s.warten()
        let geschrieben = try String(contentsOfFile: w.bildPfad, encoding: .utf8)
        // Ohne Test-Ausnahme (wie im Release): gesperrt.
        let r = try MetadatenRueckgaengig.ausfuehren(journal: try #require(s.bericht?.journal), auftraege: [.init(nr: 1)], fs: w.ds, volumes: w.vol)
        #expect(r.isFailure(.gesperrt))
        #expect(try String(contentsOfFile: w.bildPfad, encoding: .utf8) == geschrieben)
        #expect(MetadatenSchreibTexte.hinweis(.nichtFreigeschaltet).isEmpty == false)
    }

    @Test("Bericht-Texte je Ausgang: Grund, ExifTool-Meldung (höchstens 300 Zeichen, Steuerzeichen weg), keine Aussage „auf Platte geprüft“")
    func berichtTexte() {
        let lang = String(repeating: "x", count: 500) + "\u{07}"
        let f = MetadatenSchreibTexte.ergebnis(.fehlgeschlagen(code: "exiftool.exit", meldung: "Error: bad\nthing " + lang, errno: nil, journal: false, reste: []))
        #expect(f.art == .fehlgeschlagen)
        let m = try! #require(f.exifTool)
        #expect(m.count <= 301)
        #expect(!m.contains("\n") && !m.contains("\u{07}"))
        #expect(MetadatenSchreibTexte.meldungVonExifTool("   ") == nil)
        let alle: [MetadatenDateiAusgang] = [
            .geaendert(MetadatenAusgangInfo(betriebsart: .swap, sicherung: nil, attributeNichtGesetzt: 2, quarantaeneErneuert: true, journalDefekt: false, reste: ["a"])),
            .geaendert(MetadatenAusgangInfo(betriebsart: .neu)),
            .unveraendert, .uebersprungen(.schreibgeschuetzt), .uebersprungenIntern("arbeitsordner.unbrauchbar"),
            .fehlgeschlagen(code: "pruefung.felder", meldung: "", errno: nil, journal: false, reste: []),
            .fehlgeschlagen(code: "irgendwas", meldung: "", errno: nil, journal: false, reste: []),
            .abgebrochen, .gestoppt(code: "tausch.unklar", hinweis: "x"), .swapUnbrauchbar]
        for a in alle {
            let e = MetadatenSchreibTexte.ergebnis(a)
            for t in [e.text] + e.zusatz { #expect(!Self.sagtAufPlatteGeprueft(t), "\(t)") }
        }
        #expect(MetadatenSchreibTexte.ergebnis(.geaendert(MetadatenAusgangInfo(betriebsart: .swap, quarantaeneErneuert: true))).zusatz.count == 1)
        for c in ["dreiFehler", "ENOSPC", "journal", "laufwerk", "x"] { #expect(!MetadatenSchreibTexte.notbremse(c).isEmpty) }
    }

    nonisolated static let verboten = ["auf platte geprüft", "auf der platte", "auf dem datenträger geprüft", "verified on disk", "checked on disk",
                                       "verified on the disk", "vérifié sur le disque", "vérifiés sur le disque", "verificado en el disco",
                                       "comprobado en el disco", "verificato su disco", "verificato sul disco"]
    nonisolated static func sagtAufPlatteGeprueft(_ t: String) -> Bool {
        let k = t.lowercased()
        return verboten.contains { k.contains($0) }
    }

    @Test("Alle Texte der Oberfläche gibt es in fünf Sprachen, und keiner behauptet „auf Platte geprüft“")
    func katalogTexte() throws {
        let k = try katalog()
        #expect(k.count > 80)
        for (schluessel, l) in k {
            for sprache in ["de", "en", "fr", "es", "it"] {
                let v = try #require(l[sprache], "\(schluessel): \(sprache) fehlt")
                #expect(!v.isEmpty, "\(schluessel): \(sprache) leer")
                #expect(!Self.sagtAufPlatteGeprueft(v), "\(schluessel) (\(sprache)): \(v)")
            }
        }
        // Der Satz zur Sicherung (Entwurf 11 Nr. 2) steht in allen Sprachen mit Ordnername und „nie automatisch“.
        let s = try #require(k["mbs.b.sicherung %@"])
        for sprache in ["de", "en", "fr", "es", "it"] { #expect(s[sprache]?.contains(".ordnerwerk-sicherung") == true) }
        #expect(s["de"]?.contains("nie automatisch gelöscht") == true)
    }

    // MARK: Bestätigungssumme

    @Test("Summe fürs Bestätigungsblatt: Dateien, Größe, Laufwerk, Warnungen, Sicherungsplatz")
    func summe() throws {
        let w = try PWelt(.swapKlon)
        let plan = w.planMehrere([w.bildPfad, try w.zusaetzlich("b.jpg", String(repeating: "x", count: 4000))])
        let s = MetadatenBestaetigungsSumme(plan: plan)
        #expect(s.dateien == 2)
        #expect(s.groesse == plan.dateien.reduce(0) { $0 + $1.groesse })
        #expect(s.sicherungBelegt == plan.sicherungBelegt && s.sicherungBelegt > 0)
        #expect(!s.netz && s.begleitdateien == 0 && !s.hatWarnungen && s.warnungen == 0)
        #expect(!s.beibehalten)
        #expect(MetadatenBestaetigungsSumme(plan: plan, aenderungsdatumBeibehalten: true).beibehalten)
        // Mit Warnung (Zeilenumbruch im Wert) zählt die Datei.
        let mit = w.planMehrere([w.bildPfad]) { $0.beschreibung = .setzen("Zeile 1\nZeile 2") }
        #expect(mit.warnungsDateien == (mit.dateien.filter { $0.wirdGeaendert && (!$0.warnungen.isEmpty || $0.aenderungen.contains { !$0.warnungen.isEmpty }) }.count))
    }

    // MARK: Einstellungen → Optionen

    @Test("Standardwerte: Datum aktualisieren, lokal gründlich, Netz schnell, Begleitdatei aus; Änderungen bleiben gespeichert")
    func einstellungenStandard() {
        let name = "ordnerwerk-test-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        defer { d.removePersistentDomain(forName: name) }
        let e = MetadatenSchreibEinstellungen(vorgaben: d)
        #expect(!e.aenderungsdatumBeibehalten && e.pruefstufeLokal == .gruendlich && e.pruefstufeNetz == .schnell && !e.immerNurBegleitdatei)
        e.aenderungsdatumBeibehalten = true; e.pruefstufeLokal = .schnell; e.pruefstufeNetz = .gruendlich; e.immerNurBegleitdatei = true
        let e2 = MetadatenSchreibEinstellungen(vorgaben: d)
        #expect(e2.aenderungsdatumBeibehalten && e2.pruefstufeLokal == .schnell && e2.pruefstufeNetz == .gruendlich && e2.immerNurBegleitdatei)
    }

    @Test("Einstellungen werden zu MetadatenLauf.Optionen: Datum, Prüfstufe je Laufwerksart (gemischt: die strengere)")
    func einstellungenOptionen() throws {
        typealias E = MetadatenSchreibEinstellungen
        #expect(E.gruendlich(lokal: .gruendlich, netz: .schnell, hatLokal: true, hatNetz: false))
        #expect(!E.gruendlich(lokal: .gruendlich, netz: .schnell, hatLokal: false, hatNetz: true))
        #expect(E.gruendlich(lokal: .gruendlich, netz: .schnell, hatLokal: true, hatNetz: true), "gemischt: die strengere")
        #expect(!E.gruendlich(lokal: .schnell, netz: .schnell, hatLokal: true, hatNetz: true))
        #expect(E.gruendlich(lokal: .schnell, netz: .gruendlich, hatLokal: false, hatNetz: true))
        let w = try PWelt(.swapKlon)
        let plan = w.planMehrere([w.bildPfad])
        let e = einstellungen()
        var o = e.optionen(fuer: plan)
        #expect(o.gruendlich && !o.aenderungsdatumBeibehalten)
        e.aenderungsdatumBeibehalten = true; e.pruefstufeLokal = .schnell
        o = e.optionen(fuer: plan)
        #expect(!o.gruendlich && o.aenderungsdatumBeibehalten)
        // Die Optionen tragen Ordner und Umgebung der Basis weiter.
        var basis = MetadatenLauf.Optionen(); basis.journalMindestPlatz = 7
        #expect(e.optionen(fuer: plan, basis: basis).journalMindestPlatz == 7)
    }

    @Test("„Immer nur Begleitdatei“ belegt die Option im Blatt vor")
    func immerNurBegleitdatei() {
        let e = einstellungen()
        #expect(!MetadatenBlattSteuerung(urls: [], einstellungen: e).eingabe.optionen.nurBegleitdatei)
        e.immerNurBegleitdatei = true
        #expect(MetadatenBlattSteuerung(urls: [], einstellungen: e).eingabe.optionen.nurBegleitdatei)
    }

    @Test("Die Einstellungen schalten das Schreiben nicht frei")
    func einstellungenGebenNichtFrei() throws {
        let w = try PWelt(.swapKlon)
        let plan = w.planMehrere([w.bildPfad])
        let e = einstellungen()
        e.aenderungsdatumBeibehalten = true; e.immerNurBegleitdatei = true
        #expect(!MetadatenLauf.istFreigegeben(plan: plan, optionen: e.optionen(fuer: plan)))
    }

    // MARK: Sicherungen

    @Test("Sicherungssumme aus den Journalen, mit lstat geprüft; verändertes oder fehlendes zählt nicht; Papierkorb statt löschen")
    func sicherungsSumme() async throws {
        let w = try PWelt(.swapKlon)
        let (s, _) = try steuerung(w, bilder: 3)
        s.schreiben(); await s.warten()
        let jo = URL(fileURLWithPath: w.b.p("lauf-journal"))
        var stand = MetadatenSicherungen.suchen(journalOrdner: jo, fs: w.ds, volumes: w.vol)
        #expect(stand.eintraege.count == 3)
        let echt = try stand.eintraege.reduce(Int64(0)) { $0 + (try #require(try? FileManager.default.attributesOfItem(atPath: $1.pfad.text)[.size] as? Int64)) }
        #expect(stand.summe == echt && stand.summe > 0)
        #expect(!stand.grosseSumme && stand.loeschbar.count == 3 && stand.ohnePapierkorb == 0)
        // Eine Sicherung fehlt, eine ist verändert: beide zählen nicht mehr.
        try FileManager.default.removeItem(atPath: stand.eintraege[0].pfad.text)
        let h = try FileHandle(forWritingTo: URL(fileURLWithPath: stand.eintraege[1].pfad.text)); h.seekToEndOfFile(); h.write(Data("mehr".utf8)); try h.close()
        stand = MetadatenSicherungen.suchen(journalOrdner: jo, fs: w.ds, volumes: w.vol)
        #expect(stand.eintraege.count == 1)
        // Löschen = Papierkorb, nie unlink.
        let ziel = try #require(stand.eintraege.first)
        let sperre = URL(fileURLWithPath: w.b.p("sperre"))
        let e = try MetadatenSicherungen.inPapierkorb(stand.eintraege, fs: w.ds, volumes: w.vol, sperreOrdner: sperre)
        #expect(e.inPapierkorb == 1 && e.uebersprungen == 0 && e.fehlgeschlagen == 0 && e.freigegeben == ziel.groesse)
        #expect(!FileManager.default.fileExists(atPath: ziel.pfad.text))
        let imKorb = (try? FileManager.default.contentsOfDirectory(atPath: w.b.p("trash"))) ?? []
        #expect(imKorb.count == 1, "die Sicherung liegt im Papierkorb, nicht weg: \(imKorb)")
        #expect(MetadatenSicherungen.suchen(journalOrdner: jo, fs: w.ds, volumes: w.vol).eintraege.isEmpty)
    }

    @Test("Ab 20 GB gibt es einen Hinweis; Volume ohne Papierkorb: nichts wird gelöscht, der Knopf hätte nichts Löschbares")
    func sicherungOhnePapierkorb() async throws {
        #expect(MetadatenSicherungen.Stand(eintraege: []).grosseSumme == false)
        let gross = MetadatenSicherungen.Eintrag(journal: URL(fileURLWithPath: "/x"), nr: 1, pfad: Commander.Pfad("/x/a"),
                                                  erwartet: Commander.Kennung(art: 1, groesse: 20_000_000_000, mtimeNs: 0, inode: 1, geraet: 1),
                                                  groesse: 20_000_000_000, papierkorbMoeglich: false)
        let st = MetadatenSicherungen.Stand(eintraege: [gross])
        #expect(st.grosseSumme && st.loeschbar.isEmpty && st.ohnePapierkorb == 1)
        let w = try PWelt(.swapKlon, papierkorb: false)
        let (s, _) = try steuerung(w)
        s.schreiben(); await s.warten()
        let jo = URL(fileURLWithPath: w.b.p("lauf-journal"))
        let stand = MetadatenSicherungen.suchen(journalOrdner: jo, fs: w.ds, volumes: w.vol)
        #expect(stand.eintraege.count == 1 && stand.loeschbar.isEmpty && stand.ohnePapierkorb == 1)
        let e = try MetadatenSicherungen.inPapierkorb(stand.eintraege, fs: w.ds, volumes: w.vol, sperreOrdner: URL(fileURLWithPath: w.b.p("sperre")))
        #expect(e.inPapierkorb == 0 && e.uebersprungen == 1)
        #expect(FileManager.default.fileExists(atPath: stand.eintraege[0].pfad.text), "ohne Papierkorb bleibt die Sicherung, wo sie ist")
    }

    @Test("Unterbrochene Läufe (ohne ende) und Läufe mit zurückgenommenem Swap zählen nicht als Sicherung")
    func sicherungNurBeendete() async throws {
        let w = try PWelt(.swapKlon)
        let (s, _) = try steuerung(w)
        s.schreiben(); await s.warten()
        let jo = URL(fileURLWithPath: w.b.p("lauf-journal"))
        #expect(MetadatenSicherungen.suchen(journalOrdner: jo, fs: w.ds, volumes: w.vol).eintraege.count == 1)
        s.rueckgaengigVorschau(); await s.warten()
        s.rueckgaengigAusfuehren(); await s.warten()
        #expect(MetadatenSicherungen.suchen(journalOrdner: jo, fs: w.ds, volumes: w.vol).eintraege.isEmpty,
                "nach dem Rückgängig liegt unter dem Sicherungsnamen nicht mehr das Original")
        // Ein Journal ohne `ende` zählt nie.
        let offen = jo.appendingPathComponent("offen.jsonl")
        let urls = try FileManager.default.contentsOfDirectory(at: jo, includingPropertiesForKeys: nil).filter { $0.pathExtension == "jsonl" }
        let zeilen = try String(contentsOf: urls[0], encoding: .utf8).split(separator: "\n").filter { z in
            let o = try? JSONSerialization.jsonObject(with: Data(z.utf8)) as? [String: Any]
            let t = o?["t"] as? String
            return t != "ende" && t != "zurueckAbsicht" && t != "zurueckFertig"
        }
        try (zeilen.joined(separator: "\n") + "\n").write(to: offen, atomically: true, encoding: .utf8)
        try FileManager.default.removeItem(at: urls[0])
        #expect(MetadatenSicherungen.suchen(journalOrdner: jo, fs: w.ds, volumes: w.vol).eintraege.isEmpty)
    }

    // MARK: Gesamtprüfung Block 5

    @Test("Befund 1: Wird die Steuerung während des Rückgängig freigegeben (Blatt geschlossen), wird das Register trotzdem frei")
    func registerNachGeschlossenemBlatt() async throws {
        let w = try PWelt(.swapKlon)
        let register = CommanderLaufRegister()
        var s: MetadatenSchreibSteuerung? = try steuerung(w, register: register).0
        s?.schreiben(); await s?.warten()
        s?.rueckgaengigVorschau(); await s?.warten()
        s?.rueckgaengigAusfuehren()
        s = nil   // Blatt geschlossen, bevor das Rückgängig fertig ist
        for _ in 0..<100 where register.stand != nil { try await Task.sleep(nanoseconds: 50_000_000) }
        #expect(register.stand == nil, "das Register bleibt nicht hängen")
        register.beginne(abbruch: Abbruchzeichen(), gesamt: 1)   // eine andere Aktion kann starten
        #expect(register.stand != nil)
        register.ende()
    }

    @Test("Nach einem abgebrochenen oder teilweisen Rückgängig bleibt „Rückgängig“ verfügbar")
    func rueckgaengigNachTeilerfolg() async throws {
        let w = try PWelt(.swapKlon)
        let plan = w.planMehrere([w.bildPfad])
        var basis = MetadatenLauf.Optionen(); basis.umgebung = w.umgebung
        let e = einstellungen(); e.pruefstufeLokal = .schnell
        var a = try anbindung(w)
        let echt = a.rueckAusfuehren
        a.rueckAusfuehren = { url, auftraege, _ in try echt(url, auftraege, { true }) }   // sofort abgebrochen
        let s = MetadatenSchreibSteuerung(plan: plan, anbindung: a, einstellungen: e, basisOptionen: basis, register: CommanderLaufRegister())
        s.schreiben(); await s.warten()
        s.rueckgaengigVorschau(); await s.warten()
        s.rueckgaengigAusfuehren(); await s.warten()
        s.rueckgaengigVerwerfen()
        #expect(s.rueckgaengigMoeglich)
    }

    @Test("Befund 5: Die Lauf-Optionen sind beim Aufbau des Blatts eingefroren; spätere Änderungen der Einstellungen wirken nicht")
    func optionenEingefroren() async throws {
        let w = try PWelt(.swapKlon)
        let plan = w.planMehrere([w.bildPfad])
        var basis = MetadatenLauf.Optionen(); basis.umgebung = w.umgebung
        let e = einstellungen()
        e.aenderungsdatumBeibehalten = false
        e.pruefstufeLokal = .schnell
        var a = try anbindung(w)
        let gesehen = Box<[Bool]>([])
        let orig = a.freigegeben
        a.freigegeben = { p, o in gesehen.wert = [o.aenderungsdatumBeibehalten, o.gruendlich]; return orig(p, o) }
        let s = MetadatenSchreibSteuerung(plan: plan, anbindung: a, einstellungen: e, basisOptionen: basis, register: CommanderLaufRegister())
        e.aenderungsdatumBeibehalten = true     // nach dem Bestätigungsblatt geändert
        e.pruefstufeLokal = .gruendlich
        s.schreiben(); await s.warten()
        #expect(gesehen.wert == [false, false], "Optionen wie beim Blattaufbau: \(gesehen.wert)")
    }
}

/// Ein Wert, der aus mehreren Threads gesetzt wird (nur Tests).
final class Box<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var _wert: T
    init(_ w: T) { _wert = w }
    var wert: T { get { lock.lock(); defer { lock.unlock() }; return _wert } set { lock.lock(); _wert = newValue; lock.unlock() } }
}

private extension Result where Success == MetadatenBericht, Failure == MetadatenLauf.StartFehler {
    func isFailure(_ f: MetadatenLauf.StartFehler) -> Bool { if case .failure(let x) = self { x == f } else { false } }
}
private extension Result where Success == MetadatenRueckgaengig.Bericht, Failure == MetadatenRueckgaengig.StartFehler {
    func isFailure(_ f: MetadatenRueckgaengig.StartFehler) -> Bool { if case .failure(let x) = self { x == f } else { false } }
}
