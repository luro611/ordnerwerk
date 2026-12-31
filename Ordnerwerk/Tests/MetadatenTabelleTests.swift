import Testing
import Foundation
import AppKit
@testable import Ordnerwerk

/// Block 6: Tabelle für Einzelwerte, Titelmuster, „Als neuen Satz sichern“ und Übergabe aus dem Commander.
@MainActor @Suite struct MetadatenTabelleTests {
    private func quelle(_ pfad: String) -> MetadatenPlaner.Quelle {
        .init(ansicht: MAnsicht(["File:System:FileName": (pfad as NSString).lastPathComponent, "File:File:FileType": "JPEG"]),
              merkmale: MetadatenDateiMerkmale(pfad: pfad))
    }
    private func plan(_ e: MetadatenEingabe, _ pfade: [String]) -> MetadatenPlan {
        MetadatenPlaner.planen(e, quellen: pfade.map(quelle), aktuellesJahr: 2026)
    }
    private func neu(_ p: MetadatenPlanDatei, _ tag: String) -> String? { p.aenderungen.first { $0.tag == tag }?.neu }

    @Test func zahlenMitKommaOderPunktUndOhneTausenderzeichen() {
        #expect(MetadatenEinzelwerte.zahl(" 2,8 ") == 2.8 && MetadatenEinzelwerte.zahl("2.8") == 2.8 && MetadatenEinzelwerte.zahl("105") == 105)
        for s in ["", "1.000", "1.234,5", "f/2", "50 mm", "-3", "1e3", "nan", "2,", ",5"] { #expect(MetadatenEinzelwerte.zahl(s) == nil, "\(s)") }
    }

    @Test func zelleGiltNurFuerIhreDateiUndLeereZelleNimmtDasFeld() {
        var e = MetadatenEingabe()
        e.blende = .setzen(8)
        e.einzelwerte["/t/b.jpg"] = .init(blende: "2,8", brennweite: "105", titel: "Nur B", beschreibung: "Text B")
        #expect(e.pruefen(aktuellesJahr: 2026).isEmpty)
        let p = plan(e, ["/t/a.jpg", "/t/b.jpg"])
        let (a, b) = (p.dateien[0], p.dateien[1])
        #expect(neu(a, "ExifIFD:FNumber") == "8" && neu(a, "ExifIFD:FocalLength") == nil && neu(a, "XMP-dc:Title") == nil)
        #expect(neu(b, "ExifIFD:FNumber") == "2.8" && neu(b, "ExifIFD:FocalLength") == "105")
        #expect(neu(b, "XMP-dc:Title") == "Nur B" && neu(b, "XMP-dc:Description") == "Text B" && neu(b, "IPTC:ObjectName") == "Nur B")
        #expect(b.argumentZeilen.contains("-ExifIFD:FNumber=2.8") && !a.argumentZeilen.contains { $0.contains("Title") })
    }

    @Test func nurTabellenwerteReichenFuerDieVorschau() {
        var e = MetadatenEingabe()
        #expect(e.istLeer)
        e.einzelwerte["/t/a.jpg"] = .init(blende: "4")
        #expect(e.feldAnzahl == 1)
        e.titelmuster.muster = "Bild {Nr}"
        #expect(e.feldAnzahl == 2)
        let p = plan(e, ["/t/a.jpg", "/t/b.jpg"])
        #expect(p.zuAendern == 2 && neu(p.dateien[1], "ExifIFD:FNumber") == nil)
        // Eine andere Zelle ergibt ein anderes Bestätigungsobjekt.
        var e2 = e; e2.einzelwerte["/t/a.jpg"]?.blende = "5,6"
        let p2 = plan(e2, ["/t/a.jpg", "/t/b.jpg"])
        #expect(p.planHash != p2.planHash)
        #expect(!p2.passt(p.bestaetigen(angezeigteAnzahl: 2)!))
    }

    @Test func grenzenUndUngueltigeZellenSperrenDieVorschau() {
        var e = MetadatenEingabe()
        e.einzelwerte["/t/a.jpg"] = .init(blende: "0,5", brennweite: "abc")
        e.einzelwerte["/t/b.jpg"] = .init(blende: "128", brennweite: "5001")
        let f = e.pruefen(aktuellesJahr: 2026)
        #expect(f.map(\.datei) == ["/t/a.jpg", "/t/a.jpg", "/t/b.jpg"])
        #expect(f[0].grund == .ausserhalb(von: 0.7, bis: 128) && f[1].grund == .keineZahl && f[2].feld == "brennweite")
        #expect(plan(e, ["/t/a.jpg"]).fehler == .eingabeFehlerhaft)
        var m = MetadatenEingabe(); m.titelmuster = .init(muster: "{Nr}", start: -1, stellen: 1)
        #expect(m.pruefen(aktuellesJahr: 2026) == [.init(feld: "titelmuster", grund: .muster)])
        m.titelmuster = .init(muster: "{Nr}", start: 1, stellen: 7)
        #expect(!m.pruefen(aktuellesJahr: 2026).isEmpty)
        m.titelmuster.muster = "  "          // ohne Muster zählen Startwert und Stellen nicht
        #expect(m.pruefen(aktuellesJahr: 2026).isEmpty)
    }

    @Test func titelmusterZaehltNachDateinameUndZelleGehtVor() {
        var e = MetadatenEingabe()
        e.titel = .setzen("Feld")
        e.titelmuster = .init(muster: "Italien – {Nr} ({Dateiname}) {x} {", start: 9, stellen: 2)
        e.einzelwerte["/t/bild2.jpg"] = .init(titel: "Eigen")
        let p = plan(e, ["/t/bild10.jpg", "/t/bild2.jpg", "/t/bild1.jpg"])
        #expect(neu(p.dateien[2], "XMP-dc:Title") == "Italien – 09 (bild1) {x} {")
        #expect(neu(p.dateien[1], "XMP-dc:Title") == "Eigen")
        #expect(neu(p.dateien[0], "XMP-dc:Title") == "Italien – 11 (bild10) {x} {")   // bild2 behält seine Nummer 10
        // Ein Dateiname mit „{Nr}“ wird nicht noch einmal ersetzt.
        let m = MetadatenTitelmuster(muster: "{Dateiname} {Nr}", start: 1, stellen: 1)
        #expect(m.titel(pfad: "/t/a{Nr}.b.jpg", nummer: 3) == "a{Nr}.b 3")
    }

    @Test func satzAusDenFeldernNenntDieLuecken() {
        var v = MetadatenVoreinstellungen()
        v.kameras = [.init(id: "k", name: "F2", hersteller: "N", modell: "F2")]
        v.objektive = [.init(id: "o", name: "50", brennweiteVon: 50, brennweiteBis: 50)]
        var e = MetadatenEingabe()
        #expect(!e.hatSatzInhalt)
        e.kamera = .setzen(v.kameras[0]); e.objektiv = .setzen(v.objektive[0]); e.brennweite = .setzen(50)
        e.titel = .setzen(" T "); e.datum = .setzen(.init(jahr: 1978)); e.stichworte = .setzen(["a"]); e.stichwortModus = .ersetzen
        e.stadt = .setzen("Rom"); e.urheber = .setzen("Testperson")
        let (s, luecken) = e.alsSatz(name: "S")
        #expect(luecken.isEmpty && e.hatSatzInhalt)
        #expect(s.kamera == "k" && s.objektiv == "o" && s.felder.titel == "T" && s.felder.jahr == 1978 && s.felder.ort?.stadt == "Rom")
        #expect(s.felder.stichwortModus == .ersetzen && s.felder.urheber == "Testperson")
        // Zurück in die Felder: dasselbe.
        let zurueck = MetadatenEingabe.aus(satz: s, vorrat: v).eingabe
        #expect(zurueck.brennweite == .setzen(50) && zurueck.titel == .setzen("T") && zurueck.stichwortModus == .ersetzen)

        e.brennweite = .setzen(35); e.blende = .setzen(8); e.beschreibung = .leeren; e.datum = .setzen(.init(jahr: 1978, monat: 5))
        e.stichwortModus = .entfernen; e.einzelwerte["/t/a.jpg"] = .init(titel: "x"); e.titelmuster.muster = "{Nr}"
        let (s2, l2) = e.alsSatz(name: "S")
        #expect(Set(l2) == Set(MetadatenSatzLuecke.allCases))
        #expect(s2.felder.stichworte == nil && s2.felder.beschreibung == nil)
    }

    @Test func satzSichernUeberschreibtNichtsUndUebernehmenBehaeltDieTabelle() throws {
        let t = try MetadatenTestBilder.ordner(); defer { try? FileManager.default.removeItem(at: t) }
        let vorrat = MetadatenVoreinstellungenSteuerung(ordner: t)
        let s = MetadatenBlattSteuerung(urls: [URL(fileURLWithPath: "/t/b.jpg"), URL(fileURLWithPath: "/t/a.jpg")],
                                        einstellungen: MetadatenSchreibEinstellungen(vorgaben: TestVorgaben.neu("ow-satz")))
        #expect(s.tabellenPfade == ["/t/a.jpg", "/t/b.jpg"])
        s.eingabe.titel = .setzen("T")
        s.satzSichern(name: " Rom ", in: vorrat)
        s.satzSichern(name: "Rom", in: vorrat)
        s.satzSichern(name: "  ", in: vorrat)
        #expect(vorrat.daten.saetze.map(\.name) == ["Rom", "Rom 2"])
        #expect(s.satzGesichert == .ja(name: "Rom 2", luecken: []))
        #expect(MetadatenVoreinstellungenSpeicher.laden(ordner: t).daten.saetze.count == 2)
        s.eingabe.einzelwerte["/t/a.jpg"] = .init(blende: "4")
        s.eingabe.titelmuster.muster = "{Nr}"
        s.satzUebernehmen(vorrat.daten.saetze[0], vorrat: vorrat.daten)
        #expect(s.eingabe.einzelwerte["/t/a.jpg"]?.blende == "4" && s.eingabe.titelmuster.muster == "{Nr}" && s.satzGesichert == nil)
    }

    @Test func tabFolgeGehtZeileFuerZeile() {
        let n = MetadatenSpalte.allCases.count
        #expect(MetadatenSpalte.naechste(zeile: 0, spalte: 0, rueckwaerts: false, zeilen: 2)! == (0, 1))
        #expect(MetadatenSpalte.naechste(zeile: 0, spalte: n - 1, rueckwaerts: false, zeilen: 2)! == (1, 0))
        #expect(MetadatenSpalte.naechste(zeile: 1, spalte: 0, rueckwaerts: true, zeilen: 2)! == (0, n - 1))
        #expect(MetadatenSpalte.naechste(zeile: 1, spalte: n - 1, rueckwaerts: false, zeilen: 2) == nil)
        #expect(MetadatenSpalte.naechste(zeile: 0, spalte: 0, rueckwaerts: true, zeilen: 2) == nil)
    }

    /// Die echte `NSTableView` in einem unsichtbaren Fenster: Tippen kommt an, Tab springt auch über den Ausschnitt hinaus.
    @Test func tabelleNimmtEingabenAnUndTabSpringtWeiter() throws {
        final class Ablage { var werte: [String] = [] }
        let ablage = Ablage()
        let zeilen = (0..<60).map { MetadatenTabelle.Zeile(pfad: "/t/\($0).jpg", vorgaben: [.blende: "8"]) }
        let k = MetadatenTabelle.Koordinator(MetadatenTabelle(zeilen: zeilen, werte: [:], fehlerZellen: []) { p, s, t in
            ablage.werte.append("\(p) \(s.rawValue) \(t)")
        })
        let rollen = k.ansicht()
        rollen.frame = NSRect(x: 0, y: 0, width: 800, height: 200)
        let fenster = NSWindow(contentRect: rollen.frame, styleMask: [.titled], backing: .buffered, defer: true)
        fenster.isReleasedWhenClosed = false
        fenster.contentView = rollen
        k.tabelle.reloadData()
        fenster.layoutIfNeeded()

        func aktiveZelle() -> (Int, String)? {
            guard let e = fenster.firstResponder as? NSTextView, let f = e.delegate as? NSTextField else { return nil }
            return (k.tabelle.row(for: f), k.tabelle.tableColumns[k.tabelle.column(for: f)].identifier.rawValue)
        }
        func taste(_ s: Selector) throws -> Bool {
            let e = try #require(fenster.firstResponder as? NSTextView)
            return k.control(try #require(e.delegate as? NSTextField), textView: e, doCommandBy: s)
        }

        k.bearbeite(zeile: 0, spalte: .blende)
        #expect(aktiveZelle()! == (0, "blende"))
        let editor = try #require(fenster.firstResponder as? NSTextView)
        editor.insertText("2,8", replacementRange: editor.selectedRange())
        #expect(ablage.werte.last == "/t/0.jpg blende 2,8")
        #expect(try taste(#selector(NSResponder.insertTab(_:))))
        #expect(aktiveZelle()! == (0, "brennweite"))
        #expect(try taste(#selector(NSResponder.insertBacktab(_:))))
        #expect(aktiveZelle()! == (0, "blende"))
        let weiter = try taste(#selector(NSResponder.insertBacktab(_:)))
        #expect(!weiter)                                                           // vor der ersten Zelle: Tab-Folge des Fensters
        k.bearbeite(zeile: 40, spalte: .beschreibung)
        #expect(try taste(#selector(NSResponder.insertTab(_:))))
        #expect(aktiveZelle()! == (41, "blende"))
        #expect(try taste(#selector(NSResponder.insertNewline(_:))))
        #expect(aktiveZelle()! == (42, "blende"))
        fenster.close()
    }

    @Test func platzhalterZeigenWasEineLeereZelleUebernimmt() {
        var e = MetadatenEingabe()
        e.blende = .setzen(8); e.beschreibung = .leeren
        e.titelmuster.muster = "Bild {Nr}"
        e.einzelwerte["/t/a.jpg"] = .init(blende: "2")
        let z = MetadatenTabellenAnsicht.zeilen(["/t/a.jpg", "/t/b.jpg"], e)
        #expect(z[0].vorgaben[.blende] == "8" && z[1].vorgaben[.titel] == "Bild 2" && z[0].vorgaben[.brennweite] == "")
        #expect(z[0].vorgaben[.beschreibung]?.isEmpty == false)
    }

    /// Ganzer Weg mit echtem ExifTool auf der Arbeitskopie: Was die Vorschau je Datei zeigt, steht danach in der Datei.
    @Test func einzelwerteWerdenGeschriebenWieInDerVorschau() throws {
        let m = try MBaum()
        let a = try m.bild("Bild 2.jpg"), b = try m.bild("Bild 10.jpg")
        var e = MetadatenEingabe()
        e.blende = .setzen(8)
        e.titelmuster = .init(muster: "Müller {Nr} {Dateiname}", start: 7, stellen: 3)
        e.einzelwerte[b.path] = .init(blende: "2,8", brennweite: "105", beschreibung: "-@ = Text")
        let beide = try m.plan(e, [b, a])
        #expect(neu(beide.dateien[0], "XMP-dc:Title") == "Müller 008 Bild 10" && neu(beide.dateien[1], "XMP-dc:Title") == "Müller 007 Bild 2")
        var e1 = e; e1.titelmuster.start = 8             // der Testweg schreibt eine Datei allein: gleiche Nummer wie oben
        let l = try m.lauf(b, e1)
        #expect(l.befunde.isEmpty, "\(l.befunde)")
        #expect(l.datei.argumentZeilen == beide.dateien[0].argumentZeilen)
        let n = try #require(l.nachher?.ansicht)
        #expect(m.werte(n, "XMP:XMP-dc:Title") == ["Müller 008 Bild 10"])
        #expect(m.werte(n, "XMP:XMP-dc:Description") == ["-@ = Text"])
        #expect(m.werte(n, "EXIF:ExifIFD:FNumber") == ["2.8"])
    }

    @Test func commanderGibtNurDateienAnDasBlatt() async throws {
        let w = try SWelt(); try w.datei("src/notiz.txt", "x"); try w.datei("src/unter/y.txt", "y")
        let s = CommanderSteuerung(defaults: TestVorgaben.neu("ow-cmd-meta"), volumes: w.vol, umgebung: { w.umgebung }, dateisystem: w.ds,
                                   journalOrdner: w.journal, oeffner: TestOeffner())
        s.links.gehe(zu: w.src); s.rechts.gehe(zu: w.dst)
        for _ in 0..<500 where s.links.zustand != .fertig || s.links.pfad != w.src { try await Task.sleep(for: .milliseconds(10)) }
        s.aktiviere(.links)
        s.links.cursor = try #require(s.links.zeile(fuerName: Commander.rohbytes("unter")))
        s.fuehreAus(.metadaten, in: .links)
        #expect(s.metadatenAuftrag == nil && s.hinweisText != nil)        // nur ein Ordner
        s.links.markiereAlle()
        s.metadatenOeffnen()
        #expect(s.metadatenAuftrag?.urls.map(\.path) == [w.src + "/notiz.txt"])
        #expect(s.blattOffen && s.hinweisText != nil)
        // Solange das Blatt offen ist, beginnt im Commander nichts Neues.
        s.papierkorbVorbereiten(); s.kopierenVorbereiten(); s.komprimierenOeffnen()
        #expect(s.anfrage == nil)
        let erster = s.metadatenAuftrag?.id
        s.metadatenOeffnen()
        #expect(s.metadatenAuftrag?.id == erster)
    }

    @Test func gleichesZielMitVerschiedenenWertenSchreibtKeine() {
        var e = MetadatenEingabe()
        e.optionen.nurBegleitdatei = true
        e.titel = .setzen("T")
        let pfade = ["/t/a.jpg", "/t/a.jpeg", "/t/b.jpg"]
        // Gleiche Werte: wie bisher wird die zweite übersprungen.
        #expect(plan(e, pfade).dateien.map(\.uebersprungen) == [nil, .begleitdateiDoppelt, nil])
        e.einzelwerte["/t/a.jpeg"] = .init(blende: "4")
        #expect(plan(e, pfade).dateien.map(\.uebersprungen) == [.zielWerteVerschieden, .zielWerteVerschieden, nil])
        #expect(plan(e, ["/t/a.jpeg", "/t/a.jpg"]).zuAendern == 0)          // unabhängig von der Reihenfolge
        // Verschiedene Schreibweise derselben Zahl ist derselbe Wert.
        e.einzelwerte["/t/a.jpg"] = .init(blende: "4,0")
        #expect(plan(e, pfade).dateien.map(\.uebersprungen) == [nil, .begleitdateiDoppelt, nil])
        // Titelmuster: dieselbe Aufnahme hat dieselbe {Nr} und denselben {Dateiname}, also dieselben Werte.
        e.einzelwerte = [:]; e.titelmuster.muster = "Bild {Nr} {Dateiname}"
        #expect(plan(e, pfade).dateien.map(\.uebersprungen) == [nil, .begleitdateiDoppelt, nil])
        // Steht nur für eine Datei etwas da, geht nichts verloren: sie wird geschrieben.
        var n = MetadatenEingabe(); n.optionen.nurBegleitdatei = true
        n.einzelwerte["/t/a.jpeg"] = .init(blende: "4")
        #expect(plan(n, pfade).dateien.map(\.uebersprungen) == [nil, nil, nil])
        #expect(plan(n, pfade).zuAendern == 1)
    }

    @Test func zellenOhneSichtbarenInhaltLeerenNichts() {
        var e = MetadatenEingabe()
        e.titel = .setzen("Feld")
        e.einzelwerte["/t/a.jpg"] = .init(blende: "\u{200E}", titel: "\n", beschreibung: " \u{07} ")
        #expect(e.einzelwerte["/t/a.jpg"]!.istLeer && e.pruefen(aktuellesJahr: 2026).isEmpty)
        let p = plan(e, ["/t/a.jpg"]).dateien[0]
        #expect(neu(p, "XMP-dc:Title") == "Feld" && !p.aenderungen.contains { $0.feld == "beschreibung" || $0.feld == "blende" })
        e.titelmuster.muster = "\n\u{200F}"
        #expect(!e.titelmuster.aktiv && neu(plan(e, ["/t/a.jpg"]).dateien[0], "XMP-dc:Title") == "Feld")
    }

    @Test func festbrennweiteImSatzWirdGemeldet() {
        var e = MetadatenEingabe()
        e.objektiv = .setzen(.init(id: "o", name: "50", brennweiteVon: 50, brennweiteBis: 50))
        #expect(e.alsSatz(name: "S").luecken == [.objektivBrennweite])
        e.brennweite = .setzen(35)
        #expect(e.alsSatz(name: "S").luecken == [.brennweite, .objektivBrennweite])
        e.brennweite = .setzen(50)
        #expect(e.alsSatz(name: "S").luecken.isEmpty)
        e.brennweite = .nichtAendern
        e.objektiv = .setzen(.init(id: "z", name: "Zoom", brennweiteVon: 24, brennweiteBis: 70))
        #expect(e.alsSatz(name: "S").luecken.isEmpty)
    }

    @Test func nichtGespeicherterSatzBleibtNichtInDerListe() throws {
        let t = try MetadatenTestBilder.ordner(); defer { try? FileManager.default.removeItem(at: t) }
        let datei = t.appendingPathComponent("keinOrdner"); try Data("x".utf8).write(to: datei)
        let vorrat = MetadatenVoreinstellungenSteuerung(ordner: datei)
        let s = MetadatenBlattSteuerung(urls: [], einstellungen: MetadatenSchreibEinstellungen(vorgaben: TestVorgaben.neu("ow-satz-fehler")))
        s.eingabe.titel = .setzen("T")
        s.satzSichern(name: "Rom", in: vorrat)
        #expect(s.satzGesichert == .nein && vorrat.daten.saetze.isEmpty && vorrat.meldung == .speichernFehlt)
    }

    @Test func fehlerFolgenJederAenderung() {
        let s = MetadatenBlattSteuerung(urls: [URL(fileURLWithPath: "/t/a.jpg")],
                                        einstellungen: MetadatenSchreibEinstellungen(vorgaben: TestVorgaben.neu("ow-fehler")))
        #expect(s.fehler.isEmpty)
        s.eingabe.einzelwerte["/t/a.jpg"] = .init(blende: "abc")
        #expect(s.fehler.map(\.grund) == [.keineZahl] && !s.vorschauMoeglich)
        s.eingabe.einzelwerte["/t/a.jpg"]?.blende = "4"
        #expect(s.fehler.isEmpty && s.vorschauMoeglich)
    }

    @Test func commanderOeffnetNichtsNebenAnderenBlaettern() async throws {
        let w = try SWelt(); try w.datei("src/notiz.txt", "x")
        let s = CommanderSteuerung(defaults: TestVorgaben.neu("ow-cmd-sperre"), volumes: w.vol, umgebung: { w.umgebung }, dateisystem: w.ds,
                                   journalOrdner: w.journal, oeffner: TestOeffner())
        s.metadatenOeffnen()                                             // noch nichts geladen
        #expect(s.metadatenAuftrag == nil)
        s.links.gehe(zu: w.src); s.rechts.gehe(zu: w.dst)
        for _ in 0..<500 where s.links.zustand != .fertig || s.links.pfad != w.src { try await Task.sleep(for: .milliseconds(10)) }
        s.aktiviere(.links)
        s.links.markiereAlle()
        s.detailsOffen = true
        s.metadatenOeffnen()
        #expect(s.metadatenAuftrag == nil)
        s.detailsOffen = false
        s.metadatenOeffnen()
        #expect(s.metadatenAuftrag != nil)
        s.verlaufOeffnen()
        s.nimmZurueck(w.journal.appendingPathComponent("x.jsonl")) { _ in }
        #expect(!s.verlaufOffen && !s.rueckgaengigLaeuft)
    }

    @Test func rawUndJpegDerselbenAufnahmeTeilenDieNummer() {
        let m = MetadatenTitelmuster(muster: "{Nr}", start: 5, stellen: 1)
        let pfade = ["/t/x/img_2.jpg", "/t/x/IMG_1.NEF", "/t/y/IMG_1.jpg", "/t/x/img_1.jpg", "/t/x/IMG_2.NEF", "/t/x/img_3.jpg"]
        let n = m.nummern(pfade)
        #expect(n["/t/x/IMG_1.NEF"] == n["/t/x/img_1.jpg"] && n["/t/x/IMG_2.NEF"] == n["/t/x/img_2.jpg"])
        #expect(n["/t/y/IMG_1.jpg"] != n["/t/x/img_1.jpg"])             // anderer Ordner: andere Aufnahme
        #expect(Set(n.values) == [5, 6, 7, 8])                           // vier Aufnahmen, ohne Lücke
        #expect(n["/t/x/img_3.jpg"] == 8)

        var e = MetadatenEingabe()
        e.optionen.nurBegleitdatei = true
        e.titelmuster = .init(muster: "Rom {Nr} {Dateiname}", start: 1, stellen: 2)
        let paare = ["/t/a.jpg", "/t/a.tif", "/t/b.jpg", "/t/b.tif"]
        let p = plan(e, paare)
        #expect(p.zuAendern == 2 && !p.dateien.contains { $0.uebersprungen == .zielWerteVerschieden })
        #expect(p.dateien.filter(\.wirdGeaendert).map { neu($0, "XMP-dc:Title") } == ["Rom 01 a", "Rom 02 b"])
        let z = MetadatenTabellenAnsicht.zeilen(MetadatenTitelmuster.sortiert(paare), e)
        #expect(z.map { $0.vorgaben[.titel] } == ["Rom 01 a", "Rom 01 a", "Rom 02 b", "Rom 02 b"])
    }
}

@Suite struct MetadatenTitelmusterGrenzenTests {
    @Test func unsinnigeZahlenStuerzenNichtAb() {
        var m = MetadatenTitelmuster()
        m.muster = "Bild {Nr}"; m.start = Int.max; m.stellen = Int.max
        let pfade = ["/t/a.jpg", "/t/b.jpg"]
        let n = m.nummern(pfade)
        #expect(!m.gueltig && n.count == 2)
        #expect(m.titel(pfad: pfade[0], nummer: n[pfade[0]] ?? 0).count < 20)
    }
}
