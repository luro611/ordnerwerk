import Testing
import Foundation
import Darwin
import AppKit
@testable import Ordnerwerk

/// Muss-Tests Schritt 4: Verschieben (F6, ⌘-Drag), gleiches Volume und anderes Volume nach 10.3 (ENTWURF 10.13, 10.15).
/// Alles auf temporären Ordnern mit simuliertem Papierkorb; der Papierkorb des Nutzers bleibt unberührt.
@Suite struct CommanderVerschiebenTests {
    func welt() throws -> SWelt {
        let w = try SWelt(zweiVolumes: true)
        try w.datei("src/a.txt", "A"); try w.datei("src/o/x.txt", "X"); try w.datei("src/o/s/y.txt", "Y")
        return w
    }

    func zurueck(_ w: SWelt) throws -> CommanderRueckgaengig.Ergebnis {
        try CommanderRueckgaengig(fs: w.ds, volumes: w.vol).ausfuehren(journal: try #require(w.journalDateien().last))
    }

    // MARK: Gleiches Volume

    @Test func belegtesZielGewinntDasDateisystemEEXISTUeberschreibtNie() throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "A")
        let ziel = w.b.p("dst/a.txt")
        // Der Name entsteht nach der Prüfung des Ausführers, unmittelbar vor dem `rename`: `RENAME_EXCL` entscheidet.
        w.ds.hookVor["umbenennen"] = { try? "fremd".write(toFile: ziel, atomically: false, encoding: .utf8) }
        let b = try w.lauf(try w.plan(.verschieben, quellen: [w.b.p("src/a.txt")], ziel: w.dst))
        #expect(w.lies(ziel) == "fremd")
        #expect(w.lies(w.b.p("src/a.txt")) == "A")
        #expect(b.ergebnisse.values.contains { if case .uebersprungen = $0 { true } else { false } })
    }

    @Test func ersetzenBeimVerschiebenAufGleichemVolumeBleibtGesperrtAuchMitSchalter() throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "neu"); try w.datei("dst/a.txt", "alt")
        let p = try w.plan(.verschieben, quellen: [w.b.p("src/a.txt")], ziel: w.dst, entscheidung: .ersetzen, ersetzen: true)
        #expect(p.konflikte.first?.entscheidung == .ueberspringen && p.konflikte.first?.ersetzenErlaubt == false)
        _ = try? w.lauf(p, ersetzen: true)
        #expect(w.lies(w.b.p("dst/a.txt")) == "alt" && w.lies(w.b.p("src/a.txt")) == "neu")
        #expect(!w.ds.namen.contains("papierkorb"))
    }

    @Test func dateiGleichesVolumeWirdPerRenameVerschobenOhneKopieOderPapierkorb() throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "A"); try w.datei("src/o/x.txt", "X")
        let b = try w.lauf(try w.plan(.verschieben, quellen: [w.b.p("src/a.txt"), w.b.p("src/o")], ziel: w.dst))
        #expect(w.lies(w.b.p("dst/a.txt")) == "A" && w.lies(w.b.p("dst/o/x.txt")) == "X")
        #expect(!w.gibtEs(w.b.p("src/a.txt")) && !w.gibtEs(w.b.p("src/o")))
        #expect(!w.ds.namen.contains("zwischendateiKopieren") && !w.ds.namen.contains("papierkorb"))
        #expect(b.ende == .fertig)
    }

    // MARK: EXDEV

    @Test func exdevBeiEinerDateiGehtDenWegAnderesVolumeNieMoveItem() throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "A")
        // Der Plan hält beides für dasselbe Volume; das erste `rename` meldet eine Volume-Grenze.
        w.ds.fehlerAn[1] = Commander.DateiFehler.sys(EXDEV)
        let b = try w.lauf(try w.plan(.verschieben, quellen: [w.b.p("src/a.txt")], ziel: w.dst))
        #expect(w.lies(w.b.p("dst/a.txt")) == "A")
        #expect(!w.gibtEs(w.b.p("src/a.txt")))
        #expect(b.quelleImPapierkorb.count == 1)
        let n = w.ds.namen
        #expect(n.contains("zwischendateiKopieren") && n.contains("papierkorb"))
        let i = try #require(n.firstIndex(of: "papierkorb"))
        #expect(i > 0 && n[i - 1] == "syncVoll")                      // O1 gilt auch auf diesem Weg
        #expect(w.inhaltErhalten().isEmpty)
    }

    @Test func exdevBeiEinemOrdnerLaesstAllesStehenUndTutNichts() throws {
        let w = try SWelt()
        try w.datei("src/o/x.txt", "X"); try w.datei("src/o/s/y.txt", "Y")
        w.ds.fehlerAn[1] = Commander.DateiFehler.sys(EXDEV)
        let b = try w.lauf(try w.plan(.verschieben, quellen: [w.b.p("src/o")], ziel: w.dst))
        #expect(w.lies(w.b.p("src/o/x.txt")) == "X" && w.lies(w.b.p("src/o/s/y.txt")) == "Y")
        #expect(!w.gibtEs(w.b.p("dst/o")))
        #expect(b.quelleImPapierkorb.isEmpty)
        #expect(w.ds.anzahlSchritte == 1)                              // nur das gescheiterte `rename`, sonst nichts
        let e = b.ergebnisse.values.compactMap { r -> String? in if case .fehler(let t) = r { t } else { nil } }
        #expect(e.count == 1 && e[0].contains("EXDEV"))
    }

    // MARK: Anderes Volume

    @Test func fehlerInJedemTeilschrittLaesstDieQuelleStehenOderNichtsGehtVerloren() throws {
        // Erst zählen, wie viele verändernde Aufrufe ein sauberer Lauf hat.
        let probe = try welt()
        probe.ds.zuruecksetzen()
        _ = try probe.lauf(try probe.plan(.verschieben, quellen: [probe.b.p("src/a.txt"), probe.b.p("src/o")], ziel: probe.dst))
        let n = probe.ds.anzahlSchritte
        #expect(n > 15)
        for code in [EACCES, ENOSPC] {
            for k in 1...n {
                let w = try welt()
                w.ds.zuruecksetzen()
                w.ds.fehlerAn[k] = Commander.DateiFehler.sys(code)
                _ = try? w.lauf(try w.plan(.verschieben, quellen: [w.b.p("src/a.txt"), w.b.p("src/o")], ziel: w.dst))
                let ctx = "Fehler \(code) anstelle von Aufruf \(k) (\(k <= w.ds.namen.count ? w.ds.namen[k - 1] : "?"))"
                #expect(w.inhaltErhalten().isEmpty, "\(ctx): Inhalt verloren \(w.inhaltErhalten())")
                // Ist die Quelle weg, muss sie vollständig am Ziel liegen (und im Papierkorb); sonst steht sie vollständig da.
                if !w.gibtEs(w.b.p("src/a.txt")) {
                    #expect(w.lies(w.b.p("dst/a.txt")) == "A", "\(ctx): a.txt weg, Kopie fehlt")
                }
                if !w.gibtEs(w.b.p("src/o")) {
                    #expect(w.lies(w.b.p("dst/o/x.txt")) == "X" && w.lies(w.b.p("dst/o/s/y.txt")) == "Y", "\(ctx): o weg, Kopie unvollständig")
                } else {
                    #expect(w.lies(w.b.p("src/o/x.txt")) == "X" && w.lies(w.b.p("src/o/s/y.txt")) == "Y", "\(ctx): o teilweise weg")
                }
            }
        }
    }

    @Test func pruefsummeIstBeimVerschiebenUeberVolumesImmerAnUndErkenntEineKaputteKopie() throws {
        let w = try SWelt(zweiVolumes: true)
        try w.datei("src/a.txt", "ABCDEF")
        let p = try w.plan(.verschieben, quellen: [w.b.p("src/a.txt")], ziel: w.dst)
        #expect(p.zuege.filter { $0.art == .kopieren }.allSatisfy { $0.pruefsumme })
        #expect(!p.zuege.filter { $0.art == .kopieren }.isEmpty)
        let ordner = w.dst
        // Gleiche Größe, anderer Inhalt: nur die Prüfsumme findet es.
        w.ds.hookNach["zwischendateiKopieren"] = {
            for n in (try? FileManager.default.contentsOfDirectory(atPath: ordner)) ?? [] where n.hasPrefix(Commander.zwischenPraefix) {
                try? "ABCDEG".write(toFile: ordner + "/" + n, atomically: false, encoding: .utf8)
            }
        }
        let b = try w.lauf(p)
        #expect(w.lies(w.b.p("src/a.txt")) == "ABCDEF")
        #expect(!w.gibtEs(w.b.p("dst/a.txt")))
        #expect(((try? FileManager.default.contentsOfDirectory(atPath: ordner)) ?? []).isEmpty, "Zwischendatei blieb liegen")
        #expect(b.quelleImPapierkorb.isEmpty)
    }

    @Test func attributNichtUnterstuetztENOTSUPLaesstPhaseCLaufenAndererFehlerBehaeltDieQuelle() throws {
        let w = try SWelt(zweiVolumes: true)
        w.vol.aendere(1) { $0.dateisystem = "exfat" }
        try w.datei("src/o/x.txt", "X")
        let p = try w.plan(.verschieben, quellen: [w.b.p("src/o")], ziel: w.dst)
        #expect(p.hinweise.contains(.attributeGehenVerloren))          // steht vorher in der Bestätigung
        w.ds.attributeErgebnis = ENOTSUP
        let b = try w.lauf(p)
        #expect(b.quelleImPapierkorb.count == 1 && !w.gibtEs(w.b.p("src/o")))
        #expect(w.lies(w.b.p("dst/o/x.txt")) == "X")
        #expect(b.attributeNichtGesetzt > 0)

        let w2 = try SWelt(zweiVolumes: true)
        try w2.datei("src/o/x.txt", "X")
        w2.ds.attributeErgebnis = EPERM
        let b2 = try w2.lauf(try w2.plan(.verschieben, quellen: [w2.b.p("src/o")], ziel: w2.dst))
        #expect(b2.quelleImPapierkorb.isEmpty)
        #expect(w2.lies(w2.b.p("src/o/x.txt")) == "X" && w2.lies(w2.b.p("dst/o/x.txt")) == "X")
        #expect(!b2.quelleBleibt.isEmpty)
    }

    @Test func quellvolumeOhnePapierkorbLoeschtQuelleEndgueltigNachGeprueftemKopieren() throws {
        let w = try SWelt(zweiVolumes: true)
        w.vol.aendere(0) { $0.papierkorb = .nein }
        try w.datei("src/a.txt", "A")
        try w.datei("src/o/x.txt", "X")
        let p = try w.plan(.verschieben, quellen: [w.b.p("src/a.txt"), w.b.p("src/o")], ziel: w.dst)
        #expect(!p.zuege.isEmpty && p.uebersprungen.isEmpty)
        #expect(p.hinweise.contains(.quelleEndgueltig))
        #expect(!CommanderSteuerung.startetDirekt(p, veraltet: 0), "das Blatt muss den Hinweis zeigen")
        let b = try w.lauf(p)
        #expect(w.lies(w.b.p("dst/a.txt")) == "A" && w.lies(w.b.p("dst/o/x.txt")) == "X")
        #expect(!FileManager.default.fileExists(atPath: w.b.p("src/a.txt")))
        #expect(!FileManager.default.fileExists(atPath: w.b.p("src/o")))
        #expect(b.quelleEndgueltig == 2 && b.quelleImPapierkorb.isEmpty)
    }

    @Test func endgueltigesLoeschenFolgtKeinemLinkUndLoeschtNurDenPlanBaum() throws {
        let w = try SWelt(zweiVolumes: true)
        w.vol.aendere(0) { $0.papierkorb = .nein }
        try w.datei("fremd/wichtig.txt", "W")
        try w.datei("src/o/x.txt", "X")
        try FileManager.default.createSymbolicLink(atPath: w.b.p("src/o/link"), withDestinationPath: w.b.p("fremd"))
        let p = try w.plan(.verschieben, quellen: [w.b.p("src/o")], ziel: w.dst)
        let b = try w.lauf(p)
        #expect(!w.gibtEs(w.b.p("src/o")) && b.quelleEndgueltig == 1)
        #expect(w.lies(w.b.p("fremd/wichtig.txt")) == "W", "der Link wird als Link entfernt, nie verfolgt")
        // Direkt am Dateisystem: ein Eintrag, den der Plan nicht kennt, wird nie gelöscht.
        try w.datei("src2/o/x.txt", "X"); try w.datei("src2/o/neu.txt", "N")
        let k = try #require(try w.ds.kennung(Commander.Pfad(w.b.p("src2/o"))))
        let x = try #require(try w.ds.kennung(Commander.Pfad(w.b.p("src2/o/x.txt"))))
        #expect(throws: (any Error).self) {
            try w.ds.endgueltigEntfernen(Commander.Pfad(w.b.p("src2/o")), erwartet: k, baum: [Commander.Pfad(w.b.p("src2/o/x.txt")): x])
        }
        #expect(w.lies(w.b.p("src2/o/neu.txt")) == "N", "neue Datei bleibt")
    }

    @Test func endgueltigGeloeschteQuelleLaesstSichNichtZurueckholenUndDieKopieBleibt() throws {
        let w = try SWelt(zweiVolumes: true)
        w.vol.aendere(0) { $0.papierkorb = .nein }
        try w.datei("src/a.txt", "A")
        _ = try w.lauf(try w.plan(.verschieben, quellen: [w.b.p("src/a.txt")], ziel: w.dst))
        let r = try zurueck(w)
        #expect(w.lies(w.b.p("dst/a.txt")) == "A", "Rückgängig darf die einzige Kopie nicht wegräumen")
        #expect(!r.nichtZurueck.isEmpty)
    }

    @Test func f8UndKopierenLoeschenNieEndgueltig() throws {
        let w = try SWelt(zweiVolumes: true)
        w.vol.aendere(0) { $0.papierkorb = .nein }
        try w.datei("src/a.txt", "A")
        let k = try w.plan(.kopieren, quellen: [w.b.p("src/a.txt")], ziel: w.dst)
        _ = try w.lauf(k)
        #expect(w.lies(w.b.p("src/a.txt")) == "A")
        let f8 = try w.plan(.papierkorb, quellen: [w.b.p("src/a.txt")])
        #expect(!f8.hinweise.contains(.quelleEndgueltig))
        _ = try? w.lauf(f8)
        #expect(w.lies(w.b.p("src/a.txt")) == "A")
    }

    @Test func kopierenOhnePapierkorbBleibtOhneHinweis() throws {
        let w = try SWelt(zweiVolumes: true)
        w.vol.aendere(0) { $0.papierkorb = .nein }
        try w.datei("src/a.txt", "A")
        let k = try w.plan(.kopieren, quellen: [w.b.p("src/a.txt")], ziel: w.dst)
        #expect(!k.zuege.isEmpty && !k.hinweise.contains(.quelleEndgueltig))
    }

    @Test func fortschrittZaehltAuchUmbenennendeZuege() throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "A"); try w.datei("src/b.txt", "B")
        let p = try w.plan(.verschieben, quellen: [w.b.p("src/a.txt"), w.b.p("src/b.txt")], ziel: w.dst)
        #expect(CommanderAusfuehrer.Fortschritt.anfang(p).eintraegeGesamt == 2)
        final class Letzter: @unchecked Sendable { var f = CommanderAusfuehrer.Fortschritt() }
        let l = Letzter()
        var o = CommanderAusfuehrer.Optionen()
        o.detail = { l.f = $0 }
        let t = try #require(p.bestaetigen(angezeigteAnzahl: p.anzahl))
        _ = try CommanderAusfuehrer(fs: w.ds, volumes: w.vol, journalOrdner: w.journal, optionen: o).ausfuehren(p, bestaetigung: t)
        #expect(l.f.eintraegeErledigt == 2 && l.f.eintraegeGesamt == 2)
    }

    // MARK: Rückgängig

    @Test func rueckgaengigHoltDieQuelleZuerstZurueckDannGehtDieKopieWeg() throws {
        let w = try welt()
        _ = try w.lauf(try w.plan(.verschieben, quellen: [w.b.p("src/a.txt"), w.b.p("src/o")], ziel: w.dst))
        w.ds.zuruecksetzen()
        let r = try zurueck(w)
        #expect(r.nichtZurueck.isEmpty, "\(r.nichtZurueck)")
        #expect(w.lies(w.b.p("src/a.txt")) == "A" && w.lies(w.b.p("src/o/s/y.txt")) == "Y")
        #expect(!w.gibtEs(w.b.p("dst/a.txt")) && !w.gibtEs(w.b.p("dst/o")))
        // Reihenfolge: die Rückholung der letzten Quelle (Papierkorb → alter Ort) steht vor dem Wegräumen der ersten Kopie.
        let j = try #require(w.letztesJournal())
        let abs = j.zeilen.filter { $0.t == "zurueckAbsicht" }
        let iQuelle = try #require(abs.firstIndex { $0.s == "trashQuelle" })
        let iKopie = try #require(abs.firstIndex { $0.s == "einsetzen" })
        #expect(iQuelle < iKopie)
        #expect(w.inhaltErhalten().isEmpty)
    }

    @Test func rueckgaengigMitBelegtemAltortLaesstDieKopieAmZielUnberuehrt() throws {
        let w = try welt()
        _ = try w.lauf(try w.plan(.verschieben, quellen: [w.b.p("src/a.txt"), w.b.p("src/o")], ziel: w.dst))
        // Schritt (1) scheitert: der alte Platz ist wieder belegt.
        try w.datei("src/a.txt", "neu da")
        try w.datei("src/o/neu.txt", "auch neu")
        let r = try zurueck(w)
        #expect(w.lies(w.b.p("src/a.txt")) == "neu da")                // nie überschrieben
        #expect(w.lies(w.b.p("dst/a.txt")) == "A")                     // die Kopie bleibt
        #expect(w.lies(w.b.p("dst/o/x.txt")) == "X" && w.lies(w.b.p("dst/o/s/y.txt")) == "Y")
        #expect(!r.nichtZurueck.isEmpty)
        #expect(w.inhaltErhalten().isEmpty)
    }

    @Test func rueckgaengigMitGeleertemPapierkorbLaesstDieKopieStehen() throws {
        let w = try welt()
        _ = try w.lauf(try w.plan(.verschieben, quellen: [w.b.p("src/o")], ziel: w.dst))
        // Der Nutzer leert den Papierkorb: die Quelle ist nicht zurückholbar, also darf auch die Kopie nicht weg.
        for n in try FileManager.default.contentsOfDirectory(atPath: w.b.p("trash")) { try FileManager.default.removeItem(atPath: w.b.p("trash/" + n)) }
        let r = try zurueck(w)
        #expect(w.lies(w.b.p("dst/o/x.txt")) == "X" && w.lies(w.b.p("dst/o/s/y.txt")) == "Y")
        #expect(w.gibtEs(w.b.p("dst/o")))
        #expect(!r.nichtZurueck.isEmpty && r.zurueck.isEmpty, "\(r.zurueck)")
    }

    @Test func journalNenntDieWurzelJedesSchritts() throws {
        let w = try welt()
        _ = try w.lauf(try w.plan(.verschieben, quellen: [w.b.p("src/a.txt"), w.b.p("src/o")], ziel: w.dst))
        let j = try #require(w.letztesJournal())
        let abs = j.zeilen.filter { $0.t == "absicht" }
        #expect(!abs.isEmpty && abs.allSatisfy { $0.w != nil })
        #expect(Set(abs.compactMap(\.w)) == [0, 1])
    }

    // MARK: Drag (⌘)

    @Test func dragVerschiebenNurAusDemPanelMitBefehlstasteSonstNurKopieren() {
        #expect(CommanderDrag.quellOperation(imProgramm: false) == .copy)         // nach außen nie Verschieben
        #expect(CommanderDrag.quellOperation(imProgramm: true) == [.copy, .move])
        #expect(CommanderDrag.dropAktion(angeboten: [.copy, .move], ausPanel: true, befehlGedrueckt: true) == .verschieben)
        #expect(CommanderDrag.dropAktion(angeboten: [.copy, .move], ausPanel: true, befehlGedrueckt: false) == .kopieren)
        #expect(CommanderDrag.dropAktion(angeboten: [.copy, .move], ausPanel: false, befehlGedrueckt: true) == .kopieren)   // von außen
        #expect(CommanderDrag.dropAktion(angeboten: .move, ausPanel: false, befehlGedrueckt: true) == nil)
        #expect(CommanderDrag.dropAktion(angeboten: .copy, ausPanel: true, befehlGedrueckt: true) == .kopieren)
        #expect(CommanderDrag.dropOperation(angeboten: [.copy, .move], ausPanel: true, befehlGedrueckt: true) == .move)
        #expect(CommanderDrag.dropOperation(angeboten: .move) == [])
    }

    // MARK: Optionaler Test mit echtem Disk-Image

    /// Echte Volume-Grenze: ein temporäres Disk-Image, eingebunden in den Testbaum. Das Plan-Volume ist simuliert (ein Volume),
    /// so liefert das echte `rename` ein echtes `EXDEV`. Läuft `hdiutil` nicht, endet der Test ohne Befund.
    @Test func echtesDiskImageLiefertEXDEVUndDerWegAnderesVolumeFunktioniert() throws {
        let w = try SWelt()
        let img = w.b.p("test.dmg"), mnt = try w.ordner("mnt")
        func hdi(_ args: [String]) -> Int32 {
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil"); p.arguments = args
            p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
            do { try p.run(); p.waitUntilExit(); return p.terminationStatus } catch { return -1 }
        }
        guard hdi(["create", "-size", "20m", "-fs", "HFS+", "-volname", "OWTEST", img]) == 0,
              hdi(["attach", img + ".dmg", "-nobrowse", "-mountpoint", mnt]) == 0 else { return }
        defer { _ = hdi(["detach", mnt, "-force"]) }
        try w.datei("src/a.txt", "A-auf-dem-Image")
        var s1 = stat(), s2 = stat()
        #expect(stat(w.src, &s1) == 0 && stat(mnt, &s2) == 0 && s1.st_dev != s2.st_dev, "Image nicht als eigenes Volume eingebunden")
        let b = try w.lauf(try w.plan(.verschieben, quellen: [w.b.p("src/a.txt")], ziel: mnt))
        #expect(w.lies(mnt + "/a.txt") == "A-auf-dem-Image")
        #expect(!w.gibtEs(w.b.p("src/a.txt")))
        #expect(b.quelleImPapierkorb.count == 1)
        #expect(w.ds.namen.contains("zwischendateiKopieren"), "kein Kopierweg: \(w.ds.namen)")
        let r = try zurueck(w)
        #expect(r.nichtZurueck.isEmpty, "\(r.nichtZurueck)")
        #expect(w.lies(w.b.p("src/a.txt")) == "A-auf-dem-Image")
        #expect(!w.gibtEs(mnt + "/a.txt"))
    }
}

/// F6 über die Steuerung: Bestätigungsblatt, Lauf, Bericht, Rückgängig.
@MainActor @Suite struct CommanderVerschiebenSteuerungTests {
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

    @Test func f6ZeigtErstDieBestaetigungVerschiebtNurNachBestaetigungUndNimmtZurueck() async throws {
        let w = try SWelt(zweiVolumes: true)
        try w.datei("src/a.txt", "A"); try w.datei("src/t/b.txt", "B")
        let s = steuerung(w)
        try await bereit(s, w)
        s.aktiviere(.links)
        s.links.markiereAlle()
        s.verschiebenVorbereiten()
        let a = try #require(s.anfrage)
        #expect(a.aktion == .verschieben)
        try await warte { !a.plant }
        #expect(a.plan?.aktion == .verschieben)
        #expect(w.gibtEs(w.b.p("src/a.txt")) && !w.gibtEs(w.b.p("dst/a.txt")), "es wurde vor der Bestätigung verschoben")
        s.bestaetigen()                                                    // 400 ms Sperre: zu früh
        #expect(s.anfrage != nil && !s.lauf.aktiv)
        try await warte { a.freigegeben }
        s.bestaetigen()
        try await warte { s.bericht != nil }
        let b = try #require(s.bericht)
        #expect(b.aktion == .verschieben && b.verschoben == 2 && b.kopiert == 0 && b.quelleBleibt == 0 && b.fehler == 0, "\(b)")
        #expect(w.lies(w.b.p("dst/a.txt")) == "A" && w.lies(w.b.p("dst/t/b.txt")) == "B")
        #expect(!w.gibtEs(w.b.p("src/a.txt")) && !w.gibtEs(w.b.p("src/t")))
        #expect(s.links.markAnzahl == 0)
        #expect(b.rueckgaengigMoeglich)
        s.rueckgaengig()
        try await warte { s.bericht?.zurueck != nil }
        #expect(s.bericht?.zurueck?.nein == 0)
        #expect(w.lies(w.b.p("src/a.txt")) == "A" && w.lies(w.b.p("src/t/b.txt")) == "B")
        #expect(!w.gibtEs(w.b.p("dst/a.txt")) && !w.gibtEs(w.b.p("dst/t")))
        #expect(w.inhaltErhalten().isEmpty)
    }

    @Test func verschiebenBleibtDieQuelleStehenSagtDerBerichtEs() async throws {
        let w = try SWelt(zweiVolumes: true)
        try w.datei("src/o/a.txt", "quelle"); try w.datei("dst/o/a.txt", "ziel anders")
        let s = steuerung(w)
        try await bereit(s, w)
        s.links.markiereAlle()
        s.verschiebenVorbereiten()
        let a = try #require(s.anfrage)
        try await warte { !a.plant && a.freigegeben }
        s.bestaetigen()
        try await warte { s.bericht != nil }
        let b = try #require(s.bericht)
        #expect(b.verschoben == 0 && b.quelleBleibt == 1 && b.kopiert == 0, "\(b)")
        #expect(w.lies(w.b.p("src/o/a.txt")) == "quelle")
        #expect(!b.zeilen.isEmpty)
    }

    @Test func kopierenBleibtUnveraendertUndZaehltAlsKopiert() async throws {
        let w = try SWelt(zweiVolumes: true)
        try w.datei("src/a.txt", "A")
        let s = steuerung(w)
        try await bereit(s, w)
        s.links.markiereAlle()
        s.kopierenVorbereiten()
        let a = try #require(s.anfrage)
        try await warte { !a.plant && a.freigegeben }
        s.bestaetigen()
        try await warte { s.bericht != nil }
        #expect(s.bericht?.kopiert == 1 && s.bericht?.verschoben == 0 && w.gibtEs(w.b.p("src/a.txt")))
    }
}
