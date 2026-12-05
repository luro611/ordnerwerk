import Testing
import Foundation
import Darwin
import AppKit
@testable import Ordnerwerk

/// Muss-Tests Schritt 5b: Ersetzen freigeschaltet (ENTWURF 10.2, 10.10, 10.13 „Schritt 5b“, 10.15 O1/O3).
/// Alles auf temporären Ordnern mit simuliertem Papierkorb; der echte Papierkorb bleibt unberührt.
@Suite struct CommanderErsetzenTests {
    final class Merker: @unchecked Sendable { var an = false }

    /// Quelle `src/a.txt` = „neu“, Ziel `dst/a.txt` = „alt“.
    func welt(zweiVolumes: Bool = false, klonen: Bool = true) throws -> SWelt {
        let w = try SWelt(zweiVolumes: zweiVolumes, klonen: klonen)
        try w.datei("src/a.txt", "neu"); try w.datei("dst/a.txt", "alt")
        return w
    }

    func ersetzPlan(_ w: SWelt, _ aktion: Commander.Aktion = .kopieren, quellen: [String]? = nil) throws -> Commander.Plan {
        try w.plan(aktion, quellen: quellen ?? [w.b.p("src/a.txt")], ziel: w.dst, entscheidung: .ersetzen, ersetzen: true)
    }

    func rueck(_ w: SWelt) -> CommanderRueckgaengig { CommanderRueckgaengig(fs: w.ds, volumes: w.vol) }

    func tmps(_ w: SWelt) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: w.dst)) ?? []).filter { $0.hasPrefix(Commander.zwischenPraefix) }
    }

    // MARK: Schalter

    @Test func ersetzenIstFreigeschaltetUndWirdVomPlanerUndAusfuehrerAngenommen() throws {
        #expect(Commander.Schalter.ersetzenFreigeschaltet)
        #expect(Commander.PlanEingabe(aktion: .kopieren, quellen: [], zielordner: nil).ersetzenFreigegeben)
        #expect(CommanderAusfuehrer.Optionen().ersetzenErlaubt)
    }

    // MARK: Ablauf und Reihenfolge (10.2)

    @Test func reihenfolgeZwischendateiDannSyncVollDannPapierkorbDannEinsetzen() throws {
        let w = try welt()
        let p = try ersetzPlan(w)
        #expect(p.ersetzenAnzahl == 1 && p.ersetzenMoeglich && p.ersetzbareKonflikte == 1)
        w.ds.zuruecksetzen()
        let b = try w.lauf(p, ersetzen: true)
        #expect(b.ende == .fertig && !b.journalOffen)
        let n = w.ds.namen
        let tmp = try #require(n.firstIndex(of: "zwischendateiKopieren"))
        let sync = try #require(n.firstIndex(of: "syncVoll"))
        let korb = try #require(n.firstIndex(of: "papierkorb"))
        let rename = try #require(n.firstIndex(of: "umbenennen"))
        #expect(tmp < sync && sync + 1 == korb && korb < rename, "\(n)")      // O1: F_FULLFSYNC unmittelbar vor Schritt 3
        #expect(w.lies(w.b.p("dst/a.txt")) == "neu" && w.lies(w.b.p("src/a.txt")) == "neu")
        #expect(w.lies(w.b.p("trash/a.txt")) == "alt")                           // die alte Datei liegt im Papierkorb
        #expect(tmps(w).isEmpty)
        #expect(Commander.Journal.offene(in: w.journal).isEmpty)
        let j = try #require(w.letztesJournal())
        #expect(j.zeilen.contains { $0.t == "fertig" && $0.s == "trashAlt" && $0.papierkorb != nil })
        #expect(w.inhaltErhalten().isEmpty)
    }

    @Test func ersetzenInEinemZusammengefuehrtenOrdnerLaesstDenRestUndDieOrdnerrechteUnberuehrt() throws {
        let w = try SWelt()
        try w.datei("src/t/x.txt", "neu"); try w.datei("dst/t/x.txt", "alt"); try w.datei("dst/t/keep.txt", "behalten")
        chmod(w.b.p("dst/t"), 0o750)
        var vorher = stat(); lstat(w.b.p("dst/t"), &vorher)
        let b = try w.lauf(try ersetzPlan(w, quellen: [w.b.p("src/t")]), ersetzen: true)
        #expect(b.ende == .fertig)
        #expect(w.lies(w.b.p("dst/t/x.txt")) == "neu" && w.lies(w.b.p("dst/t/keep.txt")) == "behalten")
        var nachher = stat(); lstat(w.b.p("dst/t"), &nachher)
        #expect(nachher.st_mode == vorher.st_mode)
        #expect(w.lies(w.b.p("trash/x.txt")) == "alt")
        let r = try rueck(w).ausfuehren(journal: try #require(w.journalDateien().last))
        #expect(r.nichtZurueck.isEmpty, "\(r.nichtZurueck)")
        #expect(w.lies(w.b.p("dst/t/x.txt")) == "alt" && w.lies(w.b.p("dst/t/keep.txt")) == "behalten")
        #expect(w.inhaltErhalten().isEmpty)
    }

    // MARK: Abbruch wirkt nur vor Schritt 3

    @Test func abbruchVorDemLaufAendertNichts() throws {
        let w = try welt()
        w.ds.zuruecksetzen()
        let b = try w.lauf(try ersetzPlan(w), ersetzen: true, abbruch: { true })
        #expect(b.ende == .abgebrochen)
        #expect(w.lies(w.b.p("dst/a.txt")) == "alt" && !w.ds.namen.contains("papierkorb"))
    }

    @Test func abbruchZwischenSchritt3Und4WirdErstNachDemEintragWirksam() throws {
        let w = try welt()
        try w.datei("src/b.txt", "neu-b"); try w.datei("dst/b.txt", "alt-b")
        let p = try ersetzPlan(w, quellen: [w.b.p("src/a.txt"), w.b.p("src/b.txt")])
        let flag = Merker()
        w.ds.hookNach["papierkorb"] = { flag.an = true }      // „Abbrechen“ genau nachdem die alte Datei im Papierkorb liegt
        let b = try w.lauf(p, ersetzen: true, abbruch: { flag.an })
        #expect(b.ende == .abgebrochen && !b.journalOffen)
        #expect(w.lies(w.b.p("dst/a.txt")) == "neu", "der laufende Zug muss bis zum Einsetzen zu Ende laufen")
        #expect(w.lies(w.b.p("dst/b.txt")) == "alt-b", "der nächste Eintrag darf nicht mehr beginnen")
        #expect(tmps(w).isEmpty)
        #expect(w.inhaltErhalten().isEmpty)
    }

    @Test func abbruchMitteninDerGrossenDateiLaesstDasZielUnberuehrt() throws {
        let w = try SWelt(klonen: false)
        try w.datei("dst/gross.bin", "alt")
        let q = w.b.p("src/gross.bin")
        FileManager.default.createFile(atPath: q, contents: Data(count: 96 << 20))
        let dst = w.dst
        let abbruch: @Sendable () -> Bool = {
            let fm = FileManager.default
            return ((try? fm.contentsOfDirectory(atPath: dst)) ?? []).contains {
                $0.hasPrefix(Commander.zwischenPraefix) && (((try? fm.attributesOfItem(atPath: dst + "/" + $0))?[.size] as? Int) ?? 0) > 0
            }
        }
        let b = try w.lauf(try ersetzPlan(w, quellen: [q]), ersetzen: true, abbruch: abbruch)
        #expect(b.ende == .abgebrochen)
        #expect(w.lies(w.b.p("dst/gross.bin")) == "alt" && tmps(w).isEmpty && !w.ds.namen.contains("papierkorb"))
    }

    // MARK: Gesperrt

    @Test func ersetzenBrichtBeimAusfuehrenAbWennDasVolumeInzwischenGesperrtIst() throws {
        let aenderungen: [(String, (inout VolumeFaehigkeiten) -> Void)] = [
            ("ohne Papierkorb", { $0.papierkorb = .nein }),
            ("ohne RENAME_EXCL", { $0.renameExcl = false }),
            ("ohne dauerhafte IDs", { $0.dauerhafteIDs = false }),
        ]
        for (name, f) in aenderungen {
            let w = try welt()
            let p = try ersetzPlan(w)
            w.vol.aendere(0, f)
            w.ds.zuruecksetzen()
            let b = try w.lauf(p, ersetzen: true)
            let z = try #require(p.zuege.first { $0.art == .kopieren })
            if case .uebersprungen(let t)? = b.ergebnisse[z.nr] { #expect(t.hasPrefix("Ersetzen ist auf diesem Laufwerk gesperrt"), "\(name)") }
            else { Issue.record("\(name): \(String(describing: b.ergebnisse[z.nr]))") }
            #expect(w.lies(w.b.p("dst/a.txt")) == "alt" && tmps(w).isEmpty && !w.ds.namen.contains("papierkorb"), Comment(rawValue: name))
            #expect(w.inhaltErhalten().isEmpty, Comment(rawValue: name))
        }
    }

    @Test func ersetzenImPlanGesperrtBeiVolumeOhnePapierkorbOhneExclOhneDauerhafteIDs() throws {
        let aenderungen: [(String, (inout VolumeFaehigkeiten) -> Void)] = [
            ("ohne Papierkorb", { $0.papierkorb = .nein }),
            ("ohne RENAME_EXCL", { $0.renameExcl = false }),
            ("ohne dauerhafte IDs", { $0.dauerhafteIDs = false }),
            ("nur lesen", { $0.nurLesen = true }),
        ]
        for (name, f) in aenderungen {
            let w = try welt()
            w.vol.aendere(0, f)
            let p = try ersetzPlan(w)
            #expect(!p.ersetzenMoeglich && p.ersetzenAnzahl == 0, Comment(rawValue: name))
            #expect(p.konflikte.first?.entscheidung != .ersetzen, Comment(rawValue: name))
        }
    }

    @Test func ersetzenNieBeiDateiGegenOrdnerUndNieDieselbeDatei() throws {
        let w = try SWelt()
        try w.datei("src/x", "datei"); try w.ordner("dst/x")
        var p = try ersetzPlan(w, quellen: [w.b.p("src/x")])
        #expect(p.ersetzenAnzahl == 0 && p.konflikte.first?.ersetzenErlaubt == false)
        try w.datei("src/y.txt", "y")
        p = try w.plan(.kopieren, quellen: [w.b.p("src/y.txt")], ziel: w.src, entscheidung: .ersetzen, ersetzen: true)
        #expect(p.ersetzenAnzahl == 0)
    }

    @Test func ersetzenBeimVerschiebenAufGleichemVolumeBleibtGesperrt() throws {
        // Entscheidung 5b: Dort gibt es nur ein `rename` der Quelle selbst, keine Zwischendatei und keine Prüfsumme; Ersetzen
        // würde einen eigenen Zwischenzustand („Quelle am alten Platz, Ziel fehlt“) und einen eigenen Rückgängig-Weg brauchen.
        let w = try welt()
        let p = try ersetzPlan(w, .verschieben)
        #expect(!p.ersetzenMoeglich && p.ersetzenAnzahl == 0 && p.konflikte.first?.entscheidung == .ueberspringen)
    }

    @Test func ersetzenBeimVerschiebenUeberVolumesIstMoeglichUndNimmtDieQuelleInDenPapierkorb() throws {
        let w = try welt(zweiVolumes: true)
        let p = try ersetzPlan(w, .verschieben)
        #expect(p.ersetzenAnzahl == 1)
        let b = try w.lauf(p, ersetzen: true)
        #expect(b.ende == .fertig)
        #expect(w.lies(w.b.p("dst/a.txt")) == "neu" && !w.gibtEs(w.b.p("src/a.txt")))
        #expect(w.inhaltErhalten().isEmpty)
    }

    // MARK: Schreibfehler

    @Test func unveraenderlichesZielWirdNichtErsetztUndBleibtUnberuehrt() throws {
        let w = try welt()
        #expect(chflags(w.b.p("dst/a.txt"), UInt32(UF_IMMUTABLE)) == 0)
        let b = try w.lauf(try ersetzPlan(w), ersetzen: true)
        let z = try #require(try ersetzPlan(w).zuege.first { $0.art == .kopieren })
        if case .fehler? = b.ergebnisse[z.nr] {} else { Issue.record("kein Fehler: \(String(describing: b.ergebnisse[z.nr]))") }
        #expect(w.lies(w.b.p("dst/a.txt")) == "alt" && tmps(w).isEmpty)
        #expect(!b.journalOffen && Commander.Journal.offene(in: w.journal).isEmpty)      // nichts halb: der Papierkorb hat nichts getan
        #expect(w.inhaltErhalten().isEmpty)
    }

    @Test func scheitertDasEinsetzenBleibtDasJournalOffenUndBeideWegeFuehrenAus() throws {
        for weg in ["fertigstellen", "zurueckholen"] {
            let w = try welt()
            let p = try ersetzPlan(w)
            w.ds.fehlerBei["umbenennen"] = Commander.DateiFehler.sys(EIO)
            let b = try w.lauf(p, ersetzen: true)
            #expect(b.journalOffen && b.ende == .fehler, Comment(rawValue: weg))
            #expect(!w.gibtEs(w.b.p("dst/a.txt")) && tmps(w).count == 1)
            w.ds.zuruecksetzen()
            let befund = try #require(CommanderWiederanlauf.offeneAktionen(in: w.journal, fs: w.ds, volumes: w.vol).first, Comment(rawValue: weg))
            #expect(befund.halbe.count == 1 && befund.offene.contains { $0.status == .halb }, Comment(rawValue: weg))
            try Self.weg(weg, w, befund)
            #expect(w.inhaltErhalten().isEmpty, Comment(rawValue: weg))
        }
    }

    /// Fable-Prüfung vor 0.5.0, Befund 1: Die alte Datei liegt schon im Papierkorb, ihr Ort lässt sich aber nicht lesen
    /// (hier: Papierkorbordner ohne Rechte, `EACCES`). Das darf nicht als „Papierkorb hat nichts getan“ gelten: die neue
    /// Fassung (Zwischendatei) bleibt, das Journal bleibt offen, und der Wiederanlauf stellt fertig.
    @Test func lesefehlerAmPapierkorbNachDemWeglegenVerwirftDieNeueFassungNicht() throws {
        let w = try welt()
        let p = try ersetzPlan(w)
        let korb = w.b.p("trash")
        w.ds.hookNach["papierkorb"] = { chmod(korb, 0) }
        let b = try w.lauf(p, ersetzen: true)
        chmod(korb, 0o755)
        #expect(b.journalOffen && b.ende == .fehler)
        #expect(!w.gibtEs(w.b.p("dst/a.txt")) && tmps(w).count == 1)
        #expect(w.lies(w.b.p("trash/a.txt")) == "alt")
        #expect(w.inhaltErhalten().isEmpty)
        w.ds.zuruecksetzen()
        w.ds.hookNach = [:]
        let befund = try #require(CommanderWiederanlauf.offeneAktionen(in: w.journal, fs: w.ds, volumes: w.vol).first)
        #expect(befund.halbe.count == 1 && befund.halbe.first?.alt != nil)
        try Self.weg("fertigstellen", w, befund)
        #expect(w.lies(w.b.p("dst/a.txt")) == "neu" && tmps(w).isEmpty)
        #expect(w.inhaltErhalten().isEmpty)
    }

    /// Dasselbe ohne Ersetzen (F8): der Eintrag liegt im Papierkorb, das Ergebnis ist „unklar“, nie „verweigert“.
    @Test func lesefehlerAmPapierkorbHeisstErgebnisUnklar() throws {
        let w = try welt()
        let korb = w.b.p("trash")
        w.ds.hookNach["papierkorb"] = { chmod(korb, 0) }
        let q = Commander.Pfad(w.b.p("src/a.txt"))
        let k = try #require(try w.ds.kennung(q))
        #expect(throws: CommanderPapierkorb.Fehler.ergebnisUnklar) {
            _ = try CommanderPapierkorb.weglegen(q, erwartet: k, fs: w.ds, volumes: w.vol)
        }
        chmod(korb, 0o755)
        #expect(w.inhaltErhalten().isEmpty)
    }

    /// Fable-Prüfung vor 0.5.0, Befund 2: Abbruch mitten in der Prüfsumme (Verschieben über Volumes) hinterlässt keine
    /// versteckte Zwischendatei; die Quelle bleibt, nichts liegt im Papierkorb.
    @Test func abbruchInDerPruefsummeHinterlaesstKeineZwischendatei() throws {
        let w = try SWelt(zweiVolumes: true)
        try w.datei("src/b.txt", "inhalt b")
        let p = try w.plan(.verschieben, quellen: [w.b.p("src/b.txt")], ziel: w.dst)
        #expect(p.zuege.contains { $0.art == .kopieren && $0.pruefsumme })
        let flag = Merker()
        w.ds.hookNach["zwischendateiKopieren"] = { flag.an = true }
        let b = try w.lauf(p, abbruch: { flag.an })
        #expect(b.ende == .abgebrochen && !b.journalOffen && b.reste.isEmpty)
        #expect(tmps(w).isEmpty && !w.gibtEs(w.b.p("dst/b.txt")))
        #expect(w.lies(w.b.p("src/b.txt")) == "inhalt b" && !w.ds.namen.contains("papierkorb"))
        #expect(Commander.Journal.offene(in: w.journal).isEmpty)
    }

    /// Opus-Prüfung S–5b: Scheitert das Einsetzen eines Ersetzens mit einem **nicht** tödlichen Fehler und gelingt danach ein
    /// weiterer Zug, darf das Journal trotzdem kein `ende` bekommen. Sonst läge die neue Fassung unsichtbar als Zwischendatei
    /// im Zielordner, die alte im Papierkorb, und der Wiederanlauf würde die zwei Wege nie anbieten.
    @Test func halbesErsetzenBleibtOffenAuchWennEinSpaetererZugGelingt() throws {
        func aufbau() throws -> (SWelt, Commander.Plan) {
            let w = try welt()
            try w.datei("src/b.txt", "zweite")
            let p = try ersetzPlan(w, quellen: [w.b.p("src/a.txt"), w.b.p("src/b.txt")])
            return (w, p)
        }
        // Trockenlauf: welcher verändernde Aufruf ist das erste Einsetzen (`umbenennen`)?
        let (trocken, tp) = try aufbau()
        _ = try trocken.lauf(tp, ersetzen: true)
        let n = try #require(trocken.ds.namen.firstIndex(of: "umbenennen")) + 1
        #expect(trocken.ds.namen.filter { $0 == "umbenennen" }.count == 2)

        let (w, p) = try aufbau()
        w.ds.fehlerAn[n] = Commander.DateiFehler.sys(EACCES)      // nicht tödlich: der Lauf geht weiter
        let b = try w.lauf(p, ersetzen: true)
        #expect(w.lies(w.b.p("dst/b.txt")) == "zweite")             // der spätere Zug ist gelungen
        #expect(!w.gibtEs(w.b.p("dst/a.txt")) && tmps(w).count == 1)
        #expect(b.journalOffen && b.ende == .fehler)
        #expect(w.letztesJournal()?.hatEnde == false)
        #expect(w.inhaltErhalten().isEmpty)
        w.ds.zuruecksetzen()
        let befund = try #require(CommanderWiederanlauf.offeneAktionen(in: w.journal, fs: w.ds, volumes: w.vol).first)
        #expect(befund.halbe.count == 1 && befund.offene.contains { $0.status == .halb })
        try Self.weg("fertigstellen", w, befund)
        #expect(w.inhaltErhalten().isEmpty)
    }

    // MARK: Zwischenzustand: Ziel fehlt, alt im Papierkorb, neu als Zwischendatei

    /// Absturz unmittelbar nach dem Papierkorb-Aufruf des Ersetzens (Schritt 3 erledigt, Schritt 4 nicht).
    func halbeWelt(zweiVolumes: Bool = false, _ aktion: Commander.Aktion = .kopieren) throws -> SWelt {
        let w = try welt(zweiVolumes: zweiVolumes)
        let p = try ersetzPlan(w, aktion)
        let trocken = try welt(zweiVolumes: zweiVolumes)
        _ = try trocken.lauf(try ersetzPlan(trocken, aktion), ersetzen: true)
        w.ds.zuruecksetzen()
        w.ds.absturzNach = try #require(trocken.ds.namen.firstIndex(of: "papierkorb")) + 1
        do { _ = try w.lauf(p, ersetzen: true); Issue.record("kein Absturz") } catch is Commander.SimulierterAbsturz {}
        w.ds.zuruecksetzen()
        return w
    }

    static func weg(_ weg: String, _ w: SWelt, _ befund: CommanderWiederanlauf.Befund) throws {
        let h = try #require(befund.halbe.first)
        let wz = CommanderWiederanlauf.Werkzeug(fs: w.ds, volumes: w.vol)
        if weg == "fertigstellen" {
            try wz.ersetzenFertigstellen(befund, nr: h.nr)
            #expect(w.lies(w.b.p("dst/a.txt")) == "neu", Comment(rawValue: weg))
        } else {
            try wz.alteFassungZurueckholen(befund, nr: h.nr)
            #expect(w.lies(w.b.p("dst/a.txt")) == "alt", Comment(rawValue: weg))
        }
        let dstTmps = ((try? FileManager.default.contentsOfDirectory(atPath: w.dst)) ?? []).filter { $0.hasPrefix(Commander.zwischenPraefix) }
        if weg == "fertigstellen" { #expect(dstTmps.isEmpty) }
    }

    @Test func halbesErsetzenWirdErkanntBeideWegeGehenUndNichtsGeschiehtVonSelbst() throws {
        for weg in ["fertigstellen", "zurueckholen"] {
            let w = try halbeWelt()
            #expect(!w.gibtEs(w.b.p("dst/a.txt")) && tmps(w).count == 1 && w.lies(w.b.p("trash/a.txt")) == "alt")
            let befund = try #require(CommanderWiederanlauf.offeneAktionen(in: w.journal, fs: w.ds, volumes: w.vol).first)
            #expect(w.ds.anzahlSchritte == 0, "der Wiederanlauf hat von selbst etwas verändert")
            #expect(befund.halbe.count == 1 && befund.halbe[0].alt != nil && !befund.halbe[0].rueckgaengig)
            #expect(befund.angebote.contains(.ersetzenFertigstellen(nr: befund.halbe[0].nr)))
            #expect(befund.angebote.contains(.alteFassungZurueckholen(nr: befund.halbe[0].nr)))
            try Self.weg(weg, w, befund)
            #expect(w.inhaltErhalten().isEmpty)
        }
    }

    @Test func halbesErsetzenBeimVerschiebenUeberVolumesBeideWege() throws {
        for weg in ["fertigstellen", "zurueckholen"] {
            let w = try halbeWelt(zweiVolumes: true, .verschieben)
            let befund = try #require(CommanderWiederanlauf.offeneAktionen(in: w.journal, fs: w.ds, volumes: w.vol).first)
            #expect(befund.halbe.count == 1)
            try Self.weg(weg, w, befund)
            #expect(w.lies(w.b.p("src/a.txt")) == "neu")        // die Quelle ist vor dem Einsetzen nie angefasst worden
        }
    }

    @Test func wiederanlaufUeberschreibtNieEineBelegteStelleAufKeinemDerBeidenWege() throws {
        let w = try halbeWelt()
        let befund = try #require(CommanderWiederanlauf.offeneAktionen(in: w.journal, fs: w.ds, volumes: w.vol).first)
        let nr = try #require(befund.halbe.first).nr
        try "fremd".write(toFile: w.b.p("dst/a.txt"), atomically: false, encoding: .utf8)     // jemand legt den Zielnamen neu an
        let wz = CommanderWiederanlauf.Werkzeug(fs: w.ds, volumes: w.vol)
        #expect(throws: CommanderWiederanlauf.Fehler.self) { try wz.ersetzenFertigstellen(befund, nr: nr) }
        #expect(throws: CommanderWiederanlauf.Fehler.self) { try wz.alteFassungZurueckholen(befund, nr: nr) }
        #expect(w.lies(w.b.p("dst/a.txt")) == "fremd" && tmps(w).count == 1 && w.lies(w.b.p("trash/a.txt")) == "alt")
        // Eine neue Einordnung kennt den Zustand nicht mehr als „halb“ (das Ziel ist belegt).
        let neu = try #require(CommanderWiederanlauf.offeneAktionen(in: w.journal, fs: w.ds, volumes: w.vol).first)
        #expect(neu.halbe.isEmpty)
        #expect(w.inhaltErhalten().isEmpty)
    }

    @Test func belegterZielnameWirdAuchVonDerOberflaecheNichtUeberschrieben() throws {
        // Dieselben Schritte wie in der Wiederanlauf-Karte (`fuehreAus` ordnet vor jedem Schritt neu ein).
        let w = try halbeWelt()
        let befund = try #require(CommanderWiederanlauf.offeneAktionen(in: w.journal, fs: w.ds, volumes: w.vol).first)
        let nr = try #require(befund.halbe.first).nr
        try "fremd".write(toFile: w.b.p("dst/a.txt"), atomically: false, encoding: .utf8)
        for schritt in [CommanderWiederanlauf.Schritt.fertigstellen(nr: nr), .alteFassung(nr: nr)] {
            #expect(throws: CommanderWiederanlauf.Fehler.self) {
                _ = try CommanderWiederanlauf.fuehreAus(schritt, journal: befund.url, fs: w.ds, volumes: w.vol, journalOrdner: w.journal)
            }
        }
        #expect(w.lies(w.b.p("dst/a.txt")) == "fremd")
    }

    @Test func halbesErsetzenBleibtErkanntAuchWennDerPapierkorbGeleertWurde() throws {
        let w = try halbeWelt()
        try FileManager.default.removeItem(atPath: w.b.p("trash/a.txt"))         // der Nutzer hat den Papierkorb geleert
        let befund = try #require(CommanderWiederanlauf.offeneAktionen(in: w.journal, fs: w.ds, volumes: w.vol).first)
        let h = try #require(befund.halbe.first)
        #expect(h.alt == nil)
        #expect(befund.angebote.contains(.ersetzenFertigstellen(nr: h.nr)) && !befund.angebote.contains(.alteFassungZurueckholen(nr: h.nr)))
        let wz = CommanderWiederanlauf.Werkzeug(fs: w.ds, volumes: w.vol)
        #expect(throws: CommanderWiederanlauf.Fehler.self) { try wz.alteFassungZurueckholen(befund, nr: h.nr) }
        #expect(!w.gibtEs(w.b.p("dst/a.txt")))
        try wz.ersetzenFertigstellen(befund, nr: h.nr)
        #expect(w.lies(w.b.p("dst/a.txt")) == "neu")
    }

    @Test func nachFertigstellenKennenRueckgaengigUndJournalDieAlteFassung() throws {
        let w = try halbeWelt()
        let befund = try #require(CommanderWiederanlauf.offeneAktionen(in: w.journal, fs: w.ds, volumes: w.vol).first)
        try CommanderWiederanlauf.Werkzeug(fs: w.ds, volumes: w.vol).ersetzenFertigstellen(befund, nr: try #require(befund.halbe.first).nr)
        #expect(w.lies(w.b.p("dst/a.txt")) == "neu")
        let r = try rueck(w).ausfuehren(journal: befund.url)
        #expect(r.nichtZurueck.isEmpty, "\(r.nichtZurueck)")
        #expect(w.lies(w.b.p("dst/a.txt")) == "alt", "Rückgängig nach dem Fertigstellen muss die alte Fassung wiederherstellen")
        #expect(w.lies(w.b.p("src/a.txt")) == "neu" && w.inhaltErhalten().isEmpty)
    }

    // MARK: Rückgängig „ersetzt“

    @Test func rueckgaengigErsetztInDerReihenfolgeAusZehnPunktZehn() throws {
        let w = try welt()
        _ = try w.lauf(try ersetzPlan(w), ersetzen: true)
        w.ds.zuruecksetzen()
        let r = try rueck(w).ausfuehren(journal: try #require(w.journalDateien().last))
        #expect(r.nichtZurueck.isEmpty && w.lies(w.b.p("dst/a.txt")) == "alt" && w.lies(w.b.p("src/a.txt")) == "neu")
        // (1) alt aus dem Papierkorb als Zwischendatei neben das Ziel, (2) neu in den Papierkorb, (3) Zwischendatei auf den Namen.
        let n = w.ds.namen.filter { ["umbenennen", "papierkorb"].contains($0) }
        #expect(n == ["umbenennen", "papierkorb", "umbenennen"], "\(n)")
        let subs = (w.letztesJournal()?.zeilen ?? []).filter { $0.t == "zurueckAbsicht" }.compactMap(\.s)
        #expect(subs == ["ersetzt.1", "ersetzt.2", "ersetzt.3"], "\(subs)")
        #expect(w.lies(w.b.p("trash/a.txt")) == "neu")
        // Ein zweites Rückgängig nimmt nichts ein zweites Mal zurück.
        w.ds.zuruecksetzen()
        let r2 = try rueck(w).ausfuehren(journal: try #require(w.journalDateien().last))
        #expect(r2.zurueck.isEmpty && w.ds.anzahlSchritte == 0)
    }

    @Test func rueckgaengigErsetztBelegtNieDasUeberschriebeneZiel() throws {
        let w = try welt()
        _ = try w.lauf(try ersetzPlan(w), ersetzen: true)
        try "vom Nutzer bearbeitet und länger".write(toFile: w.b.p("dst/a.txt"), atomically: false, encoding: .utf8)
        let r = try rueck(w).ausfuehren(journal: try #require(w.journalDateien().last))
        #expect(!r.nichtZurueck.isEmpty)
        #expect(w.lies(w.b.p("dst/a.txt")) == "vom Nutzer bearbeitet und länger" && w.lies(w.b.p("trash/a.txt")) == "alt")
    }

    @Test func rueckgaengigErsetztBeimVerschiebenUeberVolumesLaeuftRueckwaertsInJournalFolge() throws {
        let w = try welt(zweiVolumes: true)
        try w.datei("src/o/x.txt", "neu-x"); try w.datei("dst/o/x.txt", "alt-x"); try w.datei("src/o/y.txt", "neu-y")
        _ = try w.lauf(try ersetzPlan(w, .verschieben, quellen: [w.b.p("src/a.txt"), w.b.p("src/o")]), ersetzen: true)
        #expect(w.lies(w.b.p("dst/a.txt")) == "neu" && w.lies(w.b.p("dst/o/x.txt")) == "neu-x" && !w.gibtEs(w.b.p("src/a.txt")) && !w.gibtEs(w.b.p("src/o")))
        w.ds.zuruecksetzen()
        let r = try rueck(w).ausfuehren(journal: try #require(w.journalDateien().last))
        #expect(r.nichtZurueck.isEmpty, "\(r.nichtZurueck)")
        #expect(w.lies(w.b.p("dst/a.txt")) == "alt" && w.lies(w.b.p("dst/o/x.txt")) == "alt-x")
        #expect(w.lies(w.b.p("src/a.txt")) == "neu" && w.lies(w.b.p("src/o/x.txt")) == "neu-x" && w.lies(w.b.p("src/o/y.txt")) == "neu-y")
        #expect(w.inhaltErhalten().isEmpty)
        // Rückwärts in Journal-Folge: zuerst der Ordner o (Quelle zurück, y weg, x „ersetzt“ in drei Schritten), danach a.txt.
        let z = (w.letztesJournal()?.zeilen ?? []).filter { $0.t == "zurueckAbsicht" }.compactMap(\.s)
        #expect(z == ["trashQuelle", "einsetzen", "ersetzt.1", "ersetzt.2", "ersetzt.3", "trashQuelle", "ersetzt.1", "ersetzt.2", "ersetzt.3"], "\(z)")
    }

    // MARK: Rückgängig halb (Loch zwischen Schritt 2 und 3 des Rückgängig)

    @Test func rueckgaengigHalbWirdErkanntUndFertiggestellt() throws {
        func lauf(absturzNachPapierkorb k: Int?) throws -> SWelt {
            let w = try welt()
            _ = try w.lauf(try ersetzPlan(w), ersetzen: true)
            w.ds.zuruecksetzen()
            if let k { w.ds.absturzNach = k }
            do { _ = try rueck(w).ausfuehren(journal: try #require(w.journalDateien().last)) } catch is Commander.SimulierterAbsturz {}
            w.ds.zuruecksetzen()
            return w
        }
        // Wie viele verändernde Aufrufe hat das Rückgängig? Der Absturz kommt direkt nach dem Papierkorb-Aufruf (Schritt 2).
        let trocken = try welt()
        _ = try trocken.lauf(try ersetzPlan(trocken), ersetzen: true)
        trocken.ds.zuruecksetzen()
        _ = try rueck(trocken).ausfuehren(journal: try #require(trocken.journalDateien().last))
        let pos = try #require(trocken.ds.namen.firstIndex(of: "papierkorb")) + 1

        let w = try lauf(absturzNachPapierkorb: pos)
        #expect(!w.gibtEs(w.b.p("dst/a.txt")) && tmps(w).count == 1 && w.lies(w.b.p("trash/a.txt")) == "neu")
        #expect(w.inhaltErhalten().isEmpty)
        let befund = try #require(CommanderWiederanlauf.offeneAktionen(in: w.journal, fs: w.ds, volumes: w.vol).first)
        #expect(w.ds.anzahlSchritte == 0)
        let h = try #require(befund.halbe.first)
        #expect(h.rueckgaengig && befund.offene.contains { $0.status == .halbRueckgaengig })
        #expect(befund.angebote.contains(.ersetzenFertigstellen(nr: h.nr)) && !befund.angebote.contains(.alteFassungZurueckholen(nr: h.nr)))
        // Belegter Name: nichts wird überschrieben.
        try "fremd".write(toFile: w.b.p("dst/a.txt"), atomically: false, encoding: .utf8)
        let wz = CommanderWiederanlauf.Werkzeug(fs: w.ds, volumes: w.vol)
        #expect(throws: CommanderWiederanlauf.Fehler.self) { try wz.ersetzenFertigstellen(befund, nr: h.nr) }
        try FileManager.default.removeItem(atPath: w.b.p("dst/a.txt"))
        try wz.ersetzenFertigstellen(befund, nr: h.nr)
        #expect(w.lies(w.b.p("dst/a.txt")) == "alt" && tmps(w).isEmpty)
        // Danach ist nichts mehr offen und ein weiteres Rückgängig nimmt nichts ein zweites Mal zurück.
        let danach = try CommanderWiederanlauf.analysiere(befund.url, fs: w.ds, volumes: w.vol)
        #expect(danach.halbe.isEmpty && !danach.offene.contains { $0.status == .halbRueckgaengig })
        let r2 = try rueck(w).ausfuehren(journal: befund.url)
        #expect(r2.zurueck.isEmpty)
        #expect(w.lies(w.b.p("dst/a.txt")) == "alt" && w.lies(w.b.p("src/a.txt")) == "neu")
    }

    @Test func rueckgaengigNachSchrittEinsHinterlaesstKeineStilleZwischendatei() throws {
        // Opus-Befund e: Stirbt das Rückgängig von „ersetzt“ nach Schritt 1, liegt die alte Fassung als versteckte
        // Zwischendatei neben dem Ziel. Der Wiederanlauf muss sie nennen und zum Papierkorb anbieten (nie löschen).
        let trocken = try welt()
        _ = try trocken.lauf(try ersetzPlan(trocken), ersetzen: true)
        trocken.ds.zuruecksetzen()
        _ = try rueck(trocken).ausfuehren(journal: try #require(trocken.journalDateien().last))
        let erste = try #require(trocken.ds.namen.firstIndex(of: "umbenennen")) + 1

        let w = try welt()
        _ = try w.lauf(try ersetzPlan(w), ersetzen: true)
        w.ds.zuruecksetzen()
        w.ds.absturzNach = erste
        do { _ = try rueck(w).ausfuehren(journal: try #require(w.journalDateien().last)) } catch is Commander.SimulierterAbsturz {}
        w.ds.zuruecksetzen()
        #expect(w.lies(w.b.p("dst/a.txt")) == "neu" && tmps(w).count == 1, "neue Fassung am Ziel, alte als Zwischendatei")
        let befund = try #require(CommanderWiederanlauf.offeneAktionen(in: w.journal, fs: w.ds, volumes: w.vol).first)
        #expect(befund.halbe.isEmpty && befund.zwischendateien.count == 1)
        #expect(befund.angebote.contains { if case .zwischendateienInPapierkorb = $0 { true } else { false } })
        #expect(w.ds.anzahlSchritte == 0, "die Analyse tut nichts")
        #expect(w.inhaltErhalten().isEmpty)
    }

    // MARK: Kill-Punkte: Absturz vor und nach jedem Teilschritt des Ersetzens

    struct Lage: Sendable { var name: String; var zwei: Bool; var verschieben: Bool }

    static let lagen = [
        Lage(name: "kopieren", zwei: false, verschieben: false),
        Lage(name: "verschiebenUeberVolumes", zwei: true, verschieben: true),
    ]

    func absturzWelt(_ l: Lage, k: Int, vor: Bool) throws -> (SWelt, Bool) {
        let w = try welt(zweiVolumes: l.zwei)
        try w.datei("src/b.txt", "neu-b")           // zweite Datei ohne Konflikt
        let p = try ersetzPlan(w, l.verschieben ? .verschieben : .kopieren, quellen: [w.b.p("src/a.txt"), w.b.p("src/b.txt")])
        w.ds.zuruecksetzen()
        if vor { w.ds.absturzVor = k } else { w.ds.absturzNach = k }
        var gestuerzt = false
        do { _ = try w.lauf(p, ersetzen: true) } catch is Commander.SimulierterAbsturz { gestuerzt = true }
        return (w, gestuerzt)
    }

    @Test(arguments: lagen.map(\.name))
    func absturzAnJedemSchrittDesErsetzensVerliertNichtsUndDerWiederanlaufOrdnetRichtigEin(name: String) throws {
        let l = try #require(Self.lagen.first { $0.name == name })
        let trocken = try welt(zweiVolumes: l.zwei)
        try trocken.datei("src/b.txt", "neu-b")
        trocken.ds.zuruecksetzen()
        _ = try trocken.lauf(try ersetzPlan(trocken, l.verschieben ? .verschieben : .kopieren,
                                            quellen: [trocken.b.p("src/a.txt"), trocken.b.p("src/b.txt")]), ersetzen: true)
        let n = trocken.ds.anzahlSchritte
        #expect(n > 5)
        for k in 1...n {
            for vor in [true, false] {
                let wo = "\(name) Schritt \(k) \(vor ? "vor" : "nach")"
                let (w, gestuerzt) = try absturzWelt(l, k: k, vor: vor)
                #expect(gestuerzt, "\(wo): kein Absturz")
                #expect(w.inhaltErhalten().isEmpty, "\(wo): Inhalt verloren \(w.inhaltErhalten())")
                let ziel = w.lies(w.b.p("dst/a.txt"))
                #expect(ziel == nil || ziel == "alt" || ziel == "neu", "\(wo): Ziel ist weder alt noch neu: \(String(describing: ziel))")
                // Der Wiederanlauf liest nur.
                w.ds.zuruecksetzen()
                let offene = CommanderWiederanlauf.offeneAktionen(in: w.journal, fs: w.ds, volumes: w.vol)
                #expect(w.ds.anzahlSchritte == 0, "\(wo): Wiederanlauf hat etwas verändert")
                guard let befund = offene.first else { continue }
                // Fehlt das Ziel, **muss** der Zustand als „halb“ erkannt sein (kein stilles Loch).
                if ziel == nil { #expect(befund.halbe.count == 1, "\(wo): Loch am Ziel nicht als halb erkannt") }
                // Jeder angebotene Weg lässt jeden Inhalt am Leben und überschreibt nie.
                if let h = befund.halbe.first {
                    let (w2, _) = try absturzWelt(l, k: k, vor: vor)
                    let b2 = try #require(CommanderWiederanlauf.offeneAktionen(in: w2.journal, fs: w2.ds, volumes: w2.vol).first)
                    try CommanderWiederanlauf.Werkzeug(fs: w2.ds, volumes: w2.vol).ersetzenFertigstellen(b2, nr: h.nr)
                    #expect(w2.lies(w2.b.p("dst/a.txt")) == "neu" && w2.inhaltErhalten().isEmpty, "\(wo): Fertigstellen")
                    if h.alt != nil {
                        let (w3, _) = try absturzWelt(l, k: k, vor: vor)
                        let b3 = try #require(CommanderWiederanlauf.offeneAktionen(in: w3.journal, fs: w3.ds, volumes: w3.vol).first)
                        try CommanderWiederanlauf.Werkzeug(fs: w3.ds, volumes: w3.vol).alteFassungZurueckholen(b3, nr: h.nr)
                        #expect(w3.lies(w3.b.p("dst/a.txt")) == "alt" && w3.inhaltErhalten().isEmpty, "\(wo): Alte Fassung")
                    }
                }
                if !befund.zwischendateien.isEmpty {
                    let (w4, _) = try absturzWelt(l, k: k, vor: vor)
                    let b4 = try #require(CommanderWiederanlauf.offeneAktionen(in: w4.journal, fs: w4.ds, volumes: w4.vol).first)
                    _ = try CommanderWiederanlauf.Werkzeug(fs: w4.ds, volumes: w4.vol).zwischendateienWeglegen(b4)
                    #expect(w4.inhaltErhalten().isEmpty, "\(wo): Zwischendatei weglegen")
                    #expect(!w4.ds.namen.contains("zwischendateiEntfernen"), "\(wo): unlink statt Papierkorb")
                }
                // Rückgängig nach dem Absturz verliert nichts.
                if let j = w.journalDateien().last {
                    _ = try? rueck(w).ausfuehren(journal: j)
                    #expect(w.inhaltErhalten().isEmpty, "\(wo): Rückgängig verlor Inhalt")
                }
            }
        }
    }
}

/// Die zweite Bestätigung bei „Alle ersetzen“ (Oberflächenlogik der Steuerung).
@MainActor @Suite struct CommanderErsetzenSteuerungTests {
    func steuerung(_ w: SWelt) -> CommanderSteuerung {
        let d = UserDefaults(suiteName: "cmd-test-\(UUID().uuidString)")!
        return CommanderSteuerung(defaults: d, volumes: w.vol, umgebung: { w.umgebung }, dateisystem: w.ds, journalOrdner: w.journal)
    }
    func warte(_ bedingung: () -> Bool, _ sek: Double = 8) async throws {
        let ende = Date().addingTimeInterval(sek)
        while !bedingung(), Date() < ende { try await Task.sleep(for: .milliseconds(20)) }
    }

    @Test func alleErsetzenVerlangtEineZweiteBestaetigungUndErsetztDannMitRueckgaengig() async throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "neu"); try w.datei("dst/a.txt", "alt")
        let s = steuerung(w)
        s.links.gehe(zu: w.src); s.rechts.gehe(zu: w.dst)
        try await warte { s.links.zustand == .fertig && s.rechts.zustand == .fertig && s.links.pfad == w.src && s.rechts.pfad == w.dst }
        s.aktiviere(.links); s.links.markiereAlle()
        s.kopierenVorbereiten()
        let a = try #require(s.anfrage)
        try await warte { !a.plant }
        #expect(a.plan?.konflikte.count == 1 && a.plan?.ersetzenMoeglich == true && a.plan?.ersetzenAnzahl == 0)
        // Erster Klick: nur die Rückfrage, noch keine Wirkung.
        s.alleErsetzenFragen()
        #expect(a.alleErsetzenFrage && a.standard == .ueberspringen && a.einzeln.isEmpty)
        s.alleErsetzenAbbrechen()
        #expect(!a.alleErsetzenFrage && a.standard == .ueberspringen && a.plan?.ersetzenAnzahl == 0)
        // Ohne vorherige Rückfrage ändert die Bestätigung nichts.
        s.alleErsetzenBestaetigen()
        #expect(a.standard == .ueberspringen)
        s.alleErsetzenFragen()
        s.alleErsetzenBestaetigen()
        #expect(a.standard == .ersetzen && !a.alleErsetzenFrage)
        try await warte { !a.plant && a.plan?.ersetzenAnzahl == 1 }
        #expect(a.plan?.ersetzenAnzahl == 1)
        try await warte { a.freigegeben }
        #expect(w.lies(w.b.p("dst/a.txt")) == "alt", "vor dem Start wurde schon ersetzt")
        s.bestaetigen()
        try await warte { s.bericht != nil }
        let b = try #require(s.bericht)
        #expect(b.ersetzt == 1 && b.fehler == 0)
        #expect(w.lies(w.b.p("dst/a.txt")) == "neu" && w.lies(w.b.p("trash/a.txt")) == "alt")
        #expect(b.rueckgaengigMoeglich)
        s.rueckgaengig()
        try await warte { s.bericht?.zurueck != nil }
        #expect(s.bericht?.zurueck?.nein == 0 && w.lies(w.b.p("dst/a.txt")) == "alt")
        #expect(w.inhaltErhalten().isEmpty)
    }

    @Test func fragenOhneErsetzbareKonflikteTutNichts() async throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "neu"); try w.datei("dst/a.txt", "alt")
        w.vol.aendere(0) { $0.dauerhafteIDs = false }
        let s = steuerung(w)
        s.links.gehe(zu: w.src); s.rechts.gehe(zu: w.dst)
        try await warte { s.links.zustand == .fertig && s.rechts.zustand == .fertig && s.links.pfad == w.src && s.rechts.pfad == w.dst }
        s.aktiviere(.links); s.links.markiereAlle()
        s.kopierenVorbereiten()
        let a = try #require(s.anfrage)
        try await warte { !a.plant }
        #expect(a.plan?.ersetzenMoeglich == false)
        s.alleErsetzenFragen()
        #expect(!a.alleErsetzenFrage)
        s.alleErsetzenBestaetigen()
        #expect(a.standard == .ueberspringen)
    }
}
