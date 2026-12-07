import Testing
import Foundation
import Darwin
@testable import Ordnerwerk

/// Plan (Vorschau): Konfliktarten, Ausschlüsse, Platz, Token (ENTWURF 10.13, Schritt S).
@Suite struct CommanderSPlanTests {
    private func nfd(_ s: String) -> String { s.decomposedStringWithCanonicalMapping }
    private func nfc(_ s: String) -> String { s.precomposedStringWithCanonicalMapping }

    // MARK: Konfliktarten

    @Test func unicodeNFDQuelleAufNFCZielIstKonflikt() throws {
        let w = try SWelt()
        try w.datei("src/" + nfd("é.txt"))
        try w.datei("dst/" + nfc("é.txt"))
        let p = try w.plan(.kopieren, quellen: [w.b.p("src/" + nfd("é.txt"))], ziel: w.dst)
        #expect(p.konflikte.count == 1)
        #expect(p.konflikte.first?.art == .namensgleich)
        #expect(p.zuege.isEmpty)
        // Standard ist Überspringen: nichts wird überschrieben.
        #expect(p.uebersprungen.first?.grund == .konflikt)
    }

    @Test func beideBehaltenNutztBytesDerQuelleUndNummeriert() throws {
        let w = try SWelt()
        let name = nfd("é.txt")
        try w.datei("src/" + name)
        try w.datei("dst/" + nfc("é.txt"))
        let p = try w.plan(.kopieren, quellen: [w.b.p("src/" + name)], ziel: w.dst, entscheidung: .beideBehalten)
        #expect(p.zuege.count == 1)
        let z = try #require(p.zuege.first)
        // Neuer Name entsteht aus den Rohbytes der Quelle (NFD bleibt NFD), plus „ 2“.
        let erwartet = Commander.rohbytes(nfd("é") + " 2.txt")
        #expect(z.ziel?.name == erwartet)
    }

    @Test func groessKleinNachVolumeEigenschaft() throws {
        let w = try SWelt()
        try w.datei("src/A.txt")
        try w.datei("dst/a.txt")
        // Case-insensitiv (Standard): Konflikt.
        var p = try w.plan(.kopieren, quellen: [w.b.p("src/A.txt")], ziel: w.dst)
        #expect(p.konflikte.count == 1)
        // Case-sensitives Zielvolume: kein Konflikt, „A.txt“ und „a.txt“ sind verschiedene Namen.
        w.vol.aendere(0) { $0.grossKleinUnterscheidend = true }
        p = try w.plan(.kopieren, quellen: [w.b.p("src/A.txt")], ziel: w.dst)
        // Auf dem echten (case-insensitiven) Testvolume kennt der Plan „a.txt“ unter dem Schlüssel „A.txt“ nicht mehr als Treffer.
        #expect(p.konflikte.isEmpty)
        #expect(p.zuege.count == 1)
    }

    @Test func unbekanntesDateisystemIstKonservativ() throws {
        let w = try SWelt()
        try w.datei("src/A.txt")
        try w.datei("dst/a.txt")
        w.vol.aendere(0) { $0.grossKleinUnterscheidend = true; $0.normalisierung = .unbekannt; $0.dateisystem = "fatxyz" }
        let p = try w.plan(.kopieren, quellen: [w.b.p("src/A.txt")], ziel: w.dst)
        #expect(p.konflikte.count == 1)     // unbekannt = normalisiert und kleingeschrieben (10.15 O5)
    }

    @Test func dateiGegenOrdnerIstArtPasstNichtUndNieErsetzbar() throws {
        let w = try SWelt()
        try w.datei("src/x")
        try w.ordner("dst/x")
        let p = try w.plan(.kopieren, quellen: [w.b.p("src/x")], ziel: w.dst, entscheidung: .ersetzen, ersetzen: true)
        #expect(p.konflikte.first?.art == .artPasstNicht)
        #expect(p.konflikte.first?.ersetzenErlaubt == false)
        #expect(p.konflikte.first?.entscheidung == .ueberspringen)
        #expect(p.zuege.isEmpty)
    }

    @Test func dieselbeDateiNurUeberspringenOderBeideBehalten() throws {
        let w = try SWelt()
        try w.datei("src/a.txt")
        // Panels im selben Ordner: Quelle und Ziel sind dieselbe Datei.
        var p = try w.plan(.kopieren, quellen: [w.b.p("src/a.txt")], ziel: w.src, entscheidung: .ersetzen, ersetzen: true)
        #expect(p.konflikte.first?.art == .dieselbeDatei)
        #expect(p.konflikte.first?.entscheidung == .ueberspringen)
        #expect(p.zuege.isEmpty)
        #expect(p.uebersprungen.first?.grund == .dieselbeDatei)
        // Kopieren auf sich selbst nur über „Beide behalten“.
        p = try w.plan(.kopieren, quellen: [w.b.p("src/a.txt")], ziel: w.src, entscheidung: .beideBehalten)
        #expect(p.zuege.first?.ziel == Commander.Pfad(w.b.p("src/a 2.txt")))
        // Verschieben auf dieselbe Stelle: nie.
        p = try w.plan(.verschieben, quellen: [w.b.p("src/a.txt")], ziel: w.src, entscheidung: .beideBehalten)
        #expect(p.zuege.isEmpty)
    }

    @Test func zielInQuelleDirektUndUeberSymlink() throws {
        let w = try SWelt()
        try w.datei("src/ordner/f.txt")
        try w.ordner("src/ordner/innen")
        var p = try w.plan(.kopieren, quellen: [w.b.p("src/ordner")], ziel: w.b.p("src/ordner/innen"))
        #expect(p.fehler.contains(.zielInQuelle(Commander.Pfad(w.b.p("src/ordner")))))
        #expect(p.bestaetigen(angezeigteAnzahl: p.anzahl) == nil)
        // Über einen Symlink (andere Pfadform, gleiche Identität).
        try w.b.link("abkuerzung", auf: w.b.p("src/ordner/innen"))
        p = try w.plan(.verschieben, quellen: [w.b.p("src/ordner")], ziel: w.b.p("abkuerzung"))
        #expect(p.fehler.contains(.zielInQuelle(Commander.Pfad(w.b.p("src/ordner")))))
        // Der Ordner selbst als Ziel: ebenfalls gesperrt.
        p = try w.plan(.kopieren, quellen: [w.b.p("src/ordner")], ziel: w.b.p("src/ordner"))
        #expect(p.fehler.contains(.zielInQuelle(Commander.Pfad(w.b.p("src/ordner")))))
    }

    @Test func mehrereQuellenGleichesZielWerdenImPlanErkannt() throws {
        let w = try SWelt()
        try w.datei("src/a/x.txt")
        try w.datei("src/b/x.txt")
        var p = try w.plan(.kopieren, quellen: [w.b.p("src/a/x.txt"), w.b.p("src/b/x.txt")], ziel: w.dst)
        #expect(p.konflikte.contains { $0.art == .doppeltImPlan })
        #expect(p.zuege.count == 1)
        p = try w.plan(.kopieren, quellen: [w.b.p("src/a/x.txt"), w.b.p("src/b/x.txt")], ziel: w.dst, entscheidung: .beideBehalten)
        #expect(Set(p.zuege.compactMap { $0.ziel?.text.split(separator: "/").last.map(String.init) }) == ["x.txt", "x 2.txt"])
    }

    /// Fable-Prüfung vor 0.5.0, Befund 3: Ein Paket wird nie in ein vorhandenes Paket gleichen Namens hineingemischt
    /// (10.5: Paketinneres ist kein Zielordner). Überspringen ist der Standard, „Beide behalten“ legt daneben an.
    @Test func paketAufPaketWirdNieZusammengefuehrt() throws {
        for aktion in [Commander.Aktion.kopieren, .verschieben] {
            let w = try SWelt()
            try w.datei("src/Werkzeug.app/Contents/neu.txt")
            try w.datei("dst/Werkzeug.app/Contents/alt.txt")
            let innen = Commander.Pfad(w.b.p("dst/Werkzeug.app"))
            let p = try w.plan(aktion, quellen: [w.b.p("src/Werkzeug.app")], ziel: w.dst)
            #expect(p.zuege.isEmpty && p.konflikte.count == 1 && p.konflikte.first?.ersetzenErlaubt == false, "\(aktion)")
            #expect(p.uebersprungen.first?.grund == .paket, "\(aktion)")
            let beide = try w.plan(aktion, quellen: [w.b.p("src/Werkzeug.app")], ziel: w.dst, entscheidung: .beideBehalten, ersetzen: true)
            #expect(!beide.zuege.isEmpty, "\(aktion)")
            #expect(beide.zuege.allSatisfy { z in z.ziel.map { $0 != innen && !$0.liegtUnter(innen) } ?? true }, "\(aktion)")
            #expect(beide.zuege.contains { $0.ziel?.name == Commander.rohbytes("Werkzeug 2.app") }, "\(aktion)")
            let ersetzen = try w.plan(aktion, quellen: [w.b.p("src/Werkzeug.app")], ziel: w.dst, entscheidung: .ersetzen, ersetzen: true)
            #expect(ersetzen.zuege.isEmpty && ersetzen.ersetzenAnzahl == 0, "\(aktion)")
        }
    }

    /// Auch ein Paket innerhalb eines zusammengeführten Ordners bleibt ein Konflikt; der Ordner darum wird weiter zusammengeführt.
    @Test func paketInnerhalbEinesZusammengefuehrtenOrdnersBleibtKonflikt() throws {
        let w = try SWelt()
        try w.datei("src/Ordner/frei.txt")
        try w.datei("src/Ordner/Bild.photoslibrary/neu.db")
        try w.datei("dst/Ordner/Bild.photoslibrary/alt.db")
        let innen = Commander.Pfad(w.b.p("dst/Ordner/Bild.photoslibrary"))
        let p = try w.plan(.kopieren, quellen: [w.b.p("src/Ordner")], ziel: w.dst)
        #expect(p.zuege.contains { $0.art == .kopieren && $0.ziel == Commander.Pfad(w.b.p("dst/Ordner/frei.txt")) })
        #expect(p.zuege.allSatisfy { z in z.ziel.map { !$0.liegtUnter(innen) } ?? true })
        #expect(p.uebersprungen.contains { $0.grund == .paket })
    }

    /// Fable-Prüfung vor 0.5.0, Befund 4: Ein nicht lesbarer Unterordner gilt nicht als leerer Ordner. Er steht mit Grund in
    /// der Liste der übersprungenen Einträge, wird am Ziel nicht angelegt, und beim Verschieben bleibt die Quelle stehen.
    @Test func nichtLesbarerUnterordnerWirdUebersprungenUndNichtAlsLeerKopiert() throws {
        for zwei in [false, true] {
            let w = try SWelt(zweiVolumes: zwei)
            try w.datei("src/Ordner/offen.txt")
            try w.datei("src/Ordner/zu/geheim.txt")
            let zu = w.b.p("src/Ordner/zu")
            chmod(zu, 0)
            defer { chmod(zu, 0o755) }
            let kopie = try w.plan(.kopieren, quellen: [w.b.p("src/Ordner")], ziel: w.dst)
            #expect(kopie.uebersprungen.contains { $0.pfad == Commander.Pfad(zu) && $0.grund == .keinZugriff })
            #expect(!kopie.zuege.contains { $0.quelle == Commander.Pfad(zu) })
            #expect(kopie.zuege.contains { $0.art == .kopieren && $0.quelle == Commander.Pfad(w.b.p("src/Ordner/offen.txt")) })
            guard zwei else { continue }
            let zug = try w.plan(.verschieben, quellen: [w.b.p("src/Ordner")], ziel: w.dst)
            #expect(!zug.zuege.contains { $0.art == .quelleEntfernen })
            #expect(zug.hinweise.contains(.quelleBleibt(wurzel: 0, grund: .keinZugriff)))
        }
    }

    @Test func ordnerAufOrdnerFuehrtZusammenNurDateikonflikteWerdenAbgefragt() throws {
        let w = try SWelt()
        try w.datei("src/o/neu.txt")
        try w.datei("src/o/gleich.txt")
        try w.datei("dst/o/gleich.txt")
        let p = try w.plan(.kopieren, quellen: [w.b.p("src/o")], ziel: w.dst)
        #expect(p.konflikte.count == 1)
        #expect(!p.zuege.contains { $0.art == .ordnerAnlegen })          // Ordner existiert: nichts anlegen
        #expect(p.zuege.contains { $0.art == .kopieren && $0.ziel?.name == Commander.rohbytes("neu.txt") })
    }

    @Test func mountpunktInQuellbaumWirdNichtBetreten() throws {
        let w = try SWelt()
        try w.datei("src/o/a.txt")
        try w.datei("src/o/mnt/versteckt.txt")
        let u = CommanderSchutz.Umgebung(home: w.b.p("home"), datenordner: w.b.p("home/Library/Application Support/Ordnerwerk"),
                                         mountpunkte: [w.b.p("src/o/mnt")])
        var e = Commander.PlanEingabe(aktion: .kopieren, quellen: [Commander.Pfad(w.b.p("src/o"))], zielordner: Commander.Pfad(w.dst))
        e.journalOrdner = w.journal
        let p = try CommanderPlaner.erstellen(e, fs: w.ds, volumes: w.vol, umgebung: u)
        #expect(p.uebersprungen.contains { $0.grund == .mountpunkt })
        #expect(!p.zuege.contains { $0.quelle?.text.hasSuffix("versteckt.txt") == true })
        // Beim Verschieben liegt ein Mountpunkt unter dem Quellordner: die Schutzliste sperrt schon den Ordner selbst
        // (Vorfahren von Mountpunkten sind unantastbar), es geht nichts in den Papierkorb oder weg.
        let w2 = try SWelt(zweiVolumes: true)
        try w2.datei("src/o/a.txt")
        try w2.datei("src/o/mnt/x.txt")
        let u2 = CommanderSchutz.Umgebung(home: w2.b.p("home"), datenordner: "/nirgendwo", mountpunkte: [w2.b.p("src/o/mnt")])
        e = Commander.PlanEingabe(aktion: .verschieben, quellen: [Commander.Pfad(w2.b.p("src/o"))], zielordner: Commander.Pfad(w2.dst))
        e.journalOrdner = w2.journal
        let p2 = try CommanderPlaner.erstellen(e, fs: w2.ds, volumes: w2.vol, umgebung: u2)
        #expect(p2.zuege.isEmpty)
        #expect(p2.uebersprungen.first?.grund == .geschuetzt)
    }

    @Test func sonderdateiWirdUebersprungenUndQuelleBleibt() throws {
        let w = try SWelt(zweiVolumes: true)
        try w.datei("src/o/a.txt")
        #expect(mkfifo(w.b.p("src/o/fifo"), 0o600) == 0)
        let p = try w.plan(.verschieben, quellen: [w.b.p("src/o")], ziel: w.dst)
        #expect(p.uebersprungen.contains { $0.grund == .sonderdatei })
        #expect(!p.zuege.contains { $0.art == .quelleEntfernen })
    }

    // MARK: Platz

    @Test func platzpruefungNimmtReserveUndZielvolume() throws {
        let w = try SWelt()
        try w.datei("src/gross.bin", String(repeating: "x", count: 1000))
        w.ds.platzJe = { _ in 1_000_000_000 }
        var p = try w.plan(.kopieren, quellen: [w.b.p("src/gross.bin")], ziel: w.dst)
        #expect(p.fehler.isEmpty)
        w.ds.platzJe = { _ in 50_000_000 }     // weniger als die Reserve von 100 MB
        p = try w.plan(.kopieren, quellen: [w.b.p("src/gross.bin")], ziel: w.dst)
        #expect(p.fehler.contains { if case .zuWenigPlatz = $0 { true } else { false } })
        #expect(p.bestaetigen(angezeigteAnzahl: p.anzahl) == nil)
    }

    @Test func journalVolumeBrauchtMindestens50MB() throws {
        let w = try SWelt()
        try w.datei("src/a.txt")
        let jo = w.journal.path
        w.ds.platzJe = { $0.text.hasPrefix(jo) || $0.text == (jo as NSString).deletingLastPathComponent || $0.text.hasPrefix((jo as NSString).deletingLastPathComponent) && !$0.text.contains("/dst") ? 10_000_000 : 10_000_000_000 }
        let p = try w.plan(.papierkorb, quellen: [w.b.p("src/a.txt")])
        #expect(p.fehler.contains { if case .journalVolumeVoll = $0 { true } else { false } })
        #expect(p.bestaetigen(angezeigteAnzahl: p.anzahl) == nil)
    }

    // MARK: Token

    @Test func tokenBindetAnPlanHashUndAnzahl() throws {
        let w = try SWelt()
        try w.datei("src/a.txt")
        try w.datei("src/b.txt")
        let p = try w.plan(.kopieren, quellen: [w.b.p("src/a.txt"), w.b.p("src/b.txt")], ziel: w.dst)
        #expect(p.anzahl == 2)
        #expect(p.bestaetigen(angezeigteAnzahl: 1) == nil)
        #expect(p.bestaetigen(angezeigteAnzahl: 3) == nil)
        let t = try #require(p.bestaetigen(angezeigteAnzahl: 2))
        #expect(t.planHash == p.hash)
        // Eine geänderte Konfliktentscheidung ergibt einen anderen Hash; das alte Token passt dann nicht mehr.
        try w.datei("dst/a.txt")
        let p1 = try w.plan(.kopieren, quellen: [w.b.p("src/a.txt")], ziel: w.dst, entscheidung: .ueberspringen)
        let p2 = try w.plan(.kopieren, quellen: [w.b.p("src/a.txt")], ziel: w.dst, entscheidung: .beideBehalten)
        #expect(p1.hash != p2.hash)
        let t1 = try #require(p2.bestaetigen(angezeigteAnzahl: p2.anzahl))
        #expect(t1.verbrauchen(fuer: p1.hash) == false)
        #expect(t1.verbrauchen(fuer: p2.hash) == true)
        #expect(t1.verbrauchen(fuer: p2.hash) == false)    // einmalig
    }

    @Test func tokenIstEinmaligUndVeraenderterPlanWirdAbgelehnt() throws {
        let w = try SWelt()
        try w.datei("src/a.txt")
        let p = try w.plan(.kopieren, quellen: [w.b.p("src/a.txt")], ziel: w.dst)
        let t = try #require(p.bestaetigen(angezeigteAnzahl: p.anzahl))
        let lauf = w.ausfuehrer()
        // Nachträglich veränderter Plan (anderer Zug) passt nicht zum Hash.
        var kaputt = p
        kaputt.zuege[0].ziel = Commander.Pfad(w.b.p("dst/anders.txt"))
        #expect(throws: CommanderAusfuehrer.Fehler.tokenUngueltig) { try lauf.ausfuehren(kaputt, bestaetigung: t) }
        #expect(!w.gibtEs(w.b.p("dst/anders.txt")))
        // Echter Lauf klappt, zweiter Lauf mit demselben Token nicht.
        _ = try lauf.ausfuehren(p, bestaetigung: t)
        #expect(throws: CommanderAusfuehrer.Fehler.tokenUngueltig) { try lauf.ausfuehren(p, bestaetigung: t) }
    }

    // MARK: Ersetzen gesperrt

    @Test func ersetzenBleibtGesperrtOhneSchalterOhnePapierkorbOhneExclOhneDauerhafteIDs() throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "neu")
        try w.datei("dst/a.txt", "alt")
        let q = [w.b.p("src/a.txt")]
        // Schalter aus (Standard): nur Überspringen.
        var p = try w.plan(.kopieren, quellen: q, ziel: w.dst, entscheidung: .ersetzen)
        #expect(p.konflikte.first?.ersetzenErlaubt == false && p.konflikte.first?.entscheidung == .ueberspringen)
        // Schalter an, Volume kann alles: erlaubt.
        p = try w.plan(.kopieren, quellen: q, ziel: w.dst, entscheidung: .ersetzen, ersetzen: true)
        #expect(p.konflikte.first?.ersetzenErlaubt == true && p.konflikte.first?.entscheidung == .ersetzen)
        // Ohne Papierkorb / ohne RENAME_EXCL / ohne dauerhafte IDs (E6): gesperrt.
        for f: (inout VolumeFaehigkeiten) -> Void in [{ $0.papierkorb = .nein }, { $0.renameExcl = false }, { $0.dauerhafteIDs = false }] {
            var v = w.vol
            v.aendere(0, f)
            let alt = w.vol; w.vol = v
            p = try w.plan(.kopieren, quellen: q, ziel: w.dst, entscheidung: .ersetzen, ersetzen: true)
            #expect(p.konflikte.first?.ersetzenErlaubt == false && p.konflikte.first?.entscheidung == .ueberspringen)
            w.vol = alt
        }
    }

    @Test func ausfuehrerWeigertErsetzenOhneFreischaltung() throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "neu")
        try w.datei("dst/a.txt", "alt")
        let p = try w.plan(.kopieren, quellen: [w.b.p("src/a.txt")], ziel: w.dst, entscheidung: .ersetzen, ersetzen: true)
        let t = try #require(p.bestaetigen(angezeigteAnzahl: p.anzahl))
        #expect(throws: CommanderAusfuehrer.Fehler.ersetzenGesperrt) { try w.ausfuehrer(ersetzen: false).ausfuehren(p, bestaetigung: t) }
        #expect(w.lies(w.b.p("dst/a.txt")) == "alt")
    }

    // MARK: Schutz im Plan

    @Test func geschuetzteQuellenUndZieleWerdenAbgelehnt() throws {
        let w = try SWelt()
        try w.datei("src/a.txt")
        var p = try w.plan(.kopieren, quellen: [w.b.p("src/a.txt")], ziel: "/System")
        #expect(p.fehler.contains { if case .zielGesperrt = $0 { true } else { false } })
        p = try w.plan(.papierkorb, quellen: ["/System/Library"])
        #expect(p.uebersprungen.first?.grund == .systembereich || p.uebersprungen.first?.grund == .geschuetzt)
        #expect(p.zuege.isEmpty)
    }

    @Test func papierkorbPlanZaehltInhalteUndVerweigertOrdnerMitMountpunkt() throws {
        let w = try SWelt()
        try w.datei("src/o/a.txt", "12345")
        try w.datei("src/o/u/b.txt", "123")
        var p = try w.plan(.papierkorb, quellen: [w.b.p("src/o")])
        #expect(p.zuege.count == 1)            // ein Zug, der Ordner geht als Ganzes
        #expect(p.anzahl == 4)                 // Ordner, Unterordner, zwei Dateien
        #expect(p.summen.bytes >= 8)
        let u = CommanderSchutz.Umgebung(home: w.b.p("home"), datenordner: "/nirgendwo", mountpunkte: [w.b.p("src/o/u")])
        var e = Commander.PlanEingabe(aktion: .papierkorb, quellen: [Commander.Pfad(w.b.p("src/o"))])
        e.journalOrdner = w.journal
        p = try CommanderPlaner.erstellen(e, fs: w.ds, volumes: w.vol, umgebung: u)
        #expect(p.zuege.isEmpty)
        #expect(p.uebersprungen.first?.grund == .geschuetzt || p.uebersprungen.first?.grund == .mountpunktImOrdner)
    }

    @Test func papierkorbPlanOhnePapierkorbMeldetEndgueltigesLoeschen() throws {
        let w = try SWelt()
        try w.datei("src/a.txt")
        w.vol.aendere(0) { $0.papierkorb = .nein }
        let p = try w.plan(.papierkorb, quellen: [w.b.p("src/a.txt")])
        #expect(!p.zuege.isEmpty && p.hinweise.contains(.quelleEndgueltig))
        #expect(!CommanderSteuerung.startetDirekt(p, veraltet: 0))
    }

    @Test func papierkorbPlanSchreibgeschuetztesLaufwerkWirdVerweigert() throws {
        let w = try SWelt()
        try w.datei("src/a.txt")
        w.vol.aendere(0) { $0.papierkorb = .nein; $0.nurLesen = true }
        let p = try w.plan(.papierkorb, quellen: [w.b.p("src/a.txt")])
        #expect(p.zuege.isEmpty && p.uebersprungen.first?.grund == .keinPapierkorb)
    }

    @Test func f8OhnePapierkorbLoeschtDateiUndOrdnerEndgueltig() throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "A")
        try w.datei("src/o/x.txt", "X")
        w.vol.aendere(0) { $0.papierkorb = .nein }
        let p = try w.plan(.papierkorb, quellen: [w.b.p("src/a.txt"), w.b.p("src/o")])
        let b = try w.lauf(p)
        #expect(!FileManager.default.fileExists(atPath: w.b.p("src/a.txt")))
        #expect(!FileManager.default.fileExists(atPath: w.b.p("src/o")))
        #expect(b.quelleEndgueltig == 2)
    }

    // Prüfung 07.12.2026: F8 ohne Papierkorb löscht nur, was die Übersicht gezählt hat.

    @Test func f8OhnePapierkorbLaesstNachDemBlattHinzugekommenesStehen() throws {
        let w = try SWelt()
        try w.datei("src/o/x.txt", "X")
        try w.datei("src/o/u/y.txt", "Y")
        w.vol.aendere(0) { $0.papierkorb = .nein }
        let p = try w.plan(.papierkorb, quellen: [w.b.p("src/o")])
        #expect(p.endgueltigBaeume?[0]?.count == 3)
        // Nach dem Blatt kommt tief unten eine Datei dazu (die Kennung des obersten Ordners ändert sich dabei nicht).
        try w.datei("src/o/u/neu.txt", "NEU")
        let b = try w.lauf(p)
        #expect(b.quelleEndgueltig == 0)
        #expect(w.lies(w.b.p("src/o/u/neu.txt")) == "NEU")
        #expect(w.lies(w.b.p("src/o/x.txt")) == "X", "vorher geprüft: nichts angefangen zu löschen")
        #expect(w.lies(w.b.p("src/o/u/y.txt")) == "Y")
    }

    @Test func f8OhnePapierkorbLaesstGeaenderteDateiStehen() throws {
        let w = try SWelt()
        try w.datei("src/o/x.txt", "X")
        w.vol.aendere(0) { $0.papierkorb = .nein }
        let p = try w.plan(.papierkorb, quellen: [w.b.p("src/o")])
        try w.datei("src/o/x.txt", "anders und länger")
        let b = try w.lauf(p)
        #expect(b.quelleEndgueltig == 0 && w.lies(w.b.p("src/o/x.txt")) == "anders und länger")
    }

    @Test func f8OhneFestgehaltenenBaumLoeschtNichtsEndgueltig() throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "A")
        w.vol.aendere(0) { $0.papierkorb = .nein }
        var p = try w.plan(.papierkorb, quellen: [w.b.p("src/a.txt")])
        // Ein Plan ohne festgehaltenen Baum (z. B. aus einer älteren Fassung) darf nie endgültig löschen.
        p.endgueltigBaeume = nil
        p.hash = Commander.Plan.berechneHash(p)
        let b = try w.lauf(p)
        #expect(b.quelleEndgueltig == 0 && w.lies(w.b.p("src/a.txt")) == "A")
    }

    @Test func f8OhnePapierkorbUeberspringtOrdnerMitUnlesbaremUnterordner() throws {
        let w = try SWelt()
        try w.datei("src/o/x.txt", "X")
        let gesperrt = try w.ordner("src/o/zu")
        try w.datei("src/o/zu/geheim.txt", "G")
        chmod(gesperrt, 0o000)
        defer { chmod(gesperrt, 0o755) }
        w.vol.aendere(0) { $0.papierkorb = .nein }
        let p = try w.plan(.papierkorb, quellen: [w.b.p("src/o")])
        #expect(p.zuege.isEmpty && p.uebersprungen.first?.grund == .keinZugriff)
        #expect(!p.hinweise.contains(.quelleEndgueltig))
    }
}
