import Testing
import Foundation
import Darwin
@testable import Ordnerwerk

/// Rückgängig-Motor, Ausführer-Sonderfälle, Identität, Sync-Reihenfolge (ENTWURF 10.10, 10.13, 10.15 O2/O8).
@Suite struct CommanderSRueckgaengigTests {
    func rueck(_ w: SWelt, senke: (@Sendable (URL) throws -> Commander.JournalSenke)? = nil) -> CommanderRueckgaengig {
        var r = CommanderRueckgaengig(fs: w.ds, volumes: w.vol)
        r.senke = senke
        return r
    }

    func zurueck(_ w: SWelt) throws -> CommanderRueckgaengig.Ergebnis {
        try rueck(w).ausfuehren(journal: try #require(w.journalDateien().last))
    }

    // MARK: Rückgängig je Eintragsart

    @Test func kopierenRueckgaengigLegtNurDieKopieWegUndLaesstDieQuelle() throws {
        let w = try SWelt()
        try w.datei("src/t/a.txt", "A"); try w.datei("src/t/sub/b.txt", "B")
        try w.b.link("src/t/l", auf: "a.txt")
        _ = try w.lauf(try w.plan(.kopieren, quellen: [w.b.p("src/t")], ziel: w.dst))
        #expect(w.lies(w.b.p("dst/t/sub/b.txt")) == "B")
        let r = try zurueck(w)
        #expect(r.nichtZurueck.isEmpty)
        #expect(!w.gibtEs(w.b.p("dst/t")))
        #expect(w.lies(w.b.p("src/t/a.txt")) == "A" && w.lies(w.b.p("src/t/sub/b.txt")) == "B")
        #expect(w.gibtEs(w.b.p("src/t/l")))
        #expect(w.inhaltErhalten().isEmpty)
        // Zweites Rückgängig nimmt nichts ein zweites Mal zurück.
        w.ds.zuruecksetzen()
        let r2 = try zurueck(w)
        #expect(r2.zurueck.isEmpty && w.ds.anzahlSchritte == 0)
    }

    @Test func veraenderteKopieBleibtStehenMitGrund() throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "orig")
        _ = try w.lauf(try w.plan(.kopieren, quellen: [w.b.p("src/a.txt")], ziel: w.dst))
        try "vom Nutzer bearbeitet und länger".write(toFile: w.b.p("dst/a.txt"), atomically: false, encoding: .utf8)
        let r = try zurueck(w)
        #expect(!r.nichtZurueck.isEmpty)
        #expect(w.lies(w.b.p("dst/a.txt")) == "vom Nutzer bearbeitet und länger")
    }

    @Test func ordnerMitFremdemInhaltWirdNieWeggelegt() throws {
        let w = try SWelt()
        try w.datei("src/t/a.txt", "A")
        _ = try w.lauf(try w.plan(.kopieren, quellen: [w.b.p("src/t")], ziel: w.dst))
        try w.datei("dst/t/fremd.txt", "fremd")
        let r = try zurueck(w)
        #expect(w.lies(w.b.p("dst/t/fremd.txt")) == "fremd")
        #expect(w.gibtEs(w.b.p("dst/t")))
        #expect(r.nichtZurueck.contains { $0.s == "mkdir" })
    }

    @Test func verschiebenGleichRueckgaengigUndBelegterAltortUeberschreibtNie() throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "A"); try w.datei("src/b.txt", "B")
        _ = try w.lauf(try w.plan(.verschieben, quellen: [w.b.p("src/a.txt"), w.b.p("src/b.txt")], ziel: w.dst))
        try "neu am alten Ort".write(toFile: w.b.p("src/a.txt"), atomically: false, encoding: .utf8)
        let r = try zurueck(w)
        #expect(w.lies(w.b.p("src/a.txt")) == "neu am alten Ort")     // nie überschrieben
        #expect(w.lies(w.b.p("dst/a.txt")) == "A")                    // bleibt, wo sie ist
        #expect(w.lies(w.b.p("src/b.txt")) == "B")                    // der Rest geht zurück
        #expect(r.nichtZurueck.count == 1 && r.zurueck.count >= 1)
        #expect(w.inhaltErhalten().isEmpty)
    }

    @Test func zusammenfuehrenGleichesVolumeRueckgaengigStelltDenQuellordnerWiederHer() throws {
        let w = try SWelt()
        try w.datei("src/o/x.txt", "X"); try w.datei("src/o/s/y.txt", "Y"); try w.datei("dst/o/z.txt", "Z")
        _ = try w.lauf(try w.plan(.verschieben, quellen: [w.b.p("src/o")], ziel: w.dst))
        #expect(w.lies(w.b.p("dst/o/x.txt")) == "X")
        let r = try zurueck(w)
        #expect(r.nichtZurueck.isEmpty, "\(r.nichtZurueck)")
        #expect(w.lies(w.b.p("src/o/x.txt")) == "X" && w.lies(w.b.p("src/o/s/y.txt")) == "Y")
        #expect(w.lies(w.b.p("dst/o/z.txt")) == "Z")                 // fremder Zielinhalt bleibt
        #expect(!w.gibtEs(w.b.p("dst/o/x.txt")))
    }

    @Test func verschiebenUeberVolumeRueckgaengigHoltDieQuelleZurueckUndLegtDieKopieWeg() throws {
        let w = try SWelt(zweiVolumes: true)
        try w.datei("src/o/x.txt", "X"); try w.datei("src/o/s/y.txt", "Y")
        let b = try w.lauf(try w.plan(.verschieben, quellen: [w.b.p("src/o")], ziel: w.dst))
        #expect(b.quelleImPapierkorb.count == 1)
        #expect(!w.gibtEs(w.b.p("src/o")))
        let r = try zurueck(w)
        #expect(r.nichtZurueck.isEmpty, "\(r.nichtZurueck)")
        #expect(w.lies(w.b.p("src/o/x.txt")) == "X" && w.lies(w.b.p("src/o/s/y.txt")) == "Y")
        #expect(!w.gibtEs(w.b.p("dst/o")))
        #expect(w.inhaltErhalten().isEmpty)
    }

    @Test func papierkorbRueckgaengigHoltZurueck() throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "A"); try w.datei("src/o/x.txt", "X")
        _ = try w.lauf(try w.plan(.papierkorb, quellen: [w.b.p("src/a.txt"), w.b.p("src/o")]))
        #expect(!w.gibtEs(w.b.p("src/a.txt")) && !w.gibtEs(w.b.p("src/o")))
        let r = try zurueck(w)
        #expect(r.nichtZurueck.isEmpty)
        #expect(w.lies(w.b.p("src/a.txt")) == "A" && w.lies(w.b.p("src/o/x.txt")) == "X")
    }

    @Test func umbenennenNurGrossKleinGehtPerEinfachemRenameZurueck() throws {
        let w = try SWelt()
        try w.datei("src/abc.txt", "A")
        _ = try w.lauf(try w.plan(.umbenennen, quellen: [w.b.p("src/abc.txt")], name: "ABC.txt"))
        let namen = (try? FileManager.default.contentsOfDirectory(atPath: w.src)) ?? []
        #expect(namen == ["ABC.txt"])
        let r = try zurueck(w)
        #expect(r.nichtZurueck.isEmpty, "\(r.nichtZurueck)")
        #expect(((try? FileManager.default.contentsOfDirectory(atPath: w.src)) ?? []) == ["abc.txt"])
        #expect(w.lies(w.b.p("src/abc.txt")) == "A")
    }

    @Test func ersetzenRueckgaengigStelltDieAlteFassungInDreiSchrittenWiederHer() throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "neu"); try w.datei("dst/a.txt", "alt")
        let p = try w.plan(.kopieren, quellen: [w.b.p("src/a.txt")], ziel: w.dst, entscheidung: .ersetzen, ersetzen: true)
        _ = try w.lauf(p, ersetzen: true)
        #expect(w.lies(w.b.p("dst/a.txt")) == "neu")
        let r = try zurueck(w)
        #expect(r.nichtZurueck.isEmpty, "\(r.nichtZurueck)")
        #expect(w.lies(w.b.p("dst/a.txt")) == "alt")
        #expect(w.lies(w.b.p("src/a.txt")) == "neu")
        #expect(w.inhaltErhalten().isEmpty)
        let j = try #require(w.letztesJournal())
        let subs = j.zeilen.filter { $0.t == "zurueckAbsicht" }.compactMap(\.s)
        #expect(subs == ["ersetzt.1", "ersetzt.2", "ersetzt.3"], "\(subs)")
        let fertig = Set(j.zeilen.filter { $0.t == "zurueckFertig" }.compactMap(\.s))
        #expect(fertig.isSuperset(of: ["einsetzen", "trashAlt"]))      // beide Originalschritte gelten als zurückgenommen
    }

    @Test func gescheiterterEintragSperrtAbhaengigeUndDerRestLaeuftWeiter() throws {
        let w = try SWelt()
        try w.datei("src/t/a.txt", "A"); try w.datei("src/u.txt", "U")
        _ = try w.lauf(try w.plan(.kopieren, quellen: [w.b.p("src/t"), w.b.p("src/u.txt")], ziel: w.dst))
        try "bearbeitet, länger als zuvor".write(toFile: w.b.p("dst/t/a.txt"), atomically: false, encoding: .utf8)
        let r = try zurueck(w)
        // Die bearbeitete Datei bleibt; ihr Ordner darf deshalb nicht weg; die unabhängige Datei u.txt geht zurück.
        #expect(w.gibtEs(w.b.p("dst/t/a.txt")) && w.gibtEs(w.b.p("dst/t")))
        #expect(!w.gibtEs(w.b.p("dst/u.txt")))
        #expect(r.nichtZurueck.count >= 2)
    }

    @Test func journalSchreibfehlerBeimRueckgaengigVeraendertNichts() throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "A")
        _ = try w.lauf(try w.plan(.kopieren, quellen: [w.b.p("src/a.txt")], ziel: w.dst))
        let senke = SpeicherSenke(); senke.fehlerAbAnhaengen = 1
        w.ds.zuruecksetzen()
        let r = try rueck(w, senke: { _ in senke }).ausfuehren(journal: try #require(w.journalDateien().last))
        #expect(r.journalGestoert)
        #expect(w.ds.anzahlSchritte == 0)
        #expect(w.lies(w.b.p("dst/a.txt")) == "A")
    }

    // MARK: E1 / O8 und Phase C

    @Test func identischeDateiAmZielLaesstDieQuelleStehen() throws {
        let w = try SWelt(zweiVolumes: true)
        try w.datei("src/a.txt", "gleich"); try w.datei("dst/a.txt", "gleich")
        let b = try w.lauf(try w.plan(.verschieben, quellen: [w.b.p("src/a.txt")], ziel: w.dst))
        #expect(w.lies(w.b.p("src/a.txt")) == "gleich")             // E1: Quelle bleibt
        #expect(w.lies(w.b.p("dst/a.txt")) == "gleich")
        #expect(b.quelleImPapierkorb.isEmpty)
        #expect(!w.ds.namen.contains("papierkorb"))
    }

    @Test func ordnerMitIdentischerDateiGehtAlsGanzesInDenPapierkorb() throws {
        let w = try SWelt(zweiVolumes: true)
        try w.datei("src/o/a.txt", "gleich"); try w.datei("src/o/b.txt", "neu")
        try w.datei("dst/o/a.txt", "gleich")
        let b = try w.lauf(try w.plan(.verschieben, quellen: [w.b.p("src/o")], ziel: w.dst))
        #expect(b.quelleImPapierkorb.count == 1)
        #expect(!w.gibtEs(w.b.p("src/o")))
        #expect(w.lies(w.b.p("dst/o/b.txt")) == "neu")
        #expect(w.inhaltErhalten().isEmpty)
    }

    @Test func ordnerMitAbweichenderDateiBleibtVollstaendigStehen() throws {
        let w = try SWelt(zweiVolumes: true)
        try w.datei("src/o/a.txt", "quelle"); try w.datei("src/o/b.txt", "B")
        try w.datei("dst/o/a.txt", "ziel anders")
        let b = try w.lauf(try w.plan(.verschieben, quellen: [w.b.p("src/o")], ziel: w.dst))
        #expect(b.quelleImPapierkorb.isEmpty)
        #expect(w.lies(w.b.p("src/o/a.txt")) == "quelle" && w.lies(w.b.p("src/o/b.txt")) == "B")
        #expect(w.lies(w.b.p("dst/o/a.txt")) == "ziel anders")
        #expect(!b.quelleBleibt.isEmpty)
    }

    @Test func quelleAendertSichZwischenKopieUndPapierkorbBleibtStehen() throws {
        let w = try SWelt(zweiVolumes: true)
        try w.datei("src/a.txt", "vorher")
        let q = w.b.p("src/a.txt")
        // Nach dem Voll-Sync, vor der Identitätsprüfung des Papierkorbschritts.
        w.ds.hookNach["syncVoll"] = { try? "nachher geändert und länger".write(toFile: q, atomically: false, encoding: .utf8) }
        let b = try w.lauf(try w.plan(.verschieben, quellen: [q], ziel: w.dst))
        #expect(w.lies(q) == "nachher geändert und länger")         // die neue Fassung wurde nie weggelegt
        #expect(b.quelleImPapierkorb.isEmpty)
        #expect(w.lies(w.b.p("dst/a.txt")) == "vorher")
    }

    /// Das winzige Fenster zwischen Prüfung und `trashItem`: Die geänderte Datei landet im Papierkorb (nichts geht verloren),
    /// der Lauf meldet „unklar“ und die Quelle gilt nicht als erledigt.
    @Test func aenderungImLetztenAugenblickVerliertNichtsUndWirdGemeldet() throws {
        let w = try SWelt(zweiVolumes: true)
        try w.datei("src/a.txt", "vorher")
        let q = w.b.p("src/a.txt")
        w.ds.hookVor["papierkorb"] = { try? "nachher geändert und länger".write(toFile: q, atomically: false, encoding: .utf8) }
        let b = try w.lauf(try w.plan(.verschieben, quellen: [q], ziel: w.dst))
        #expect(!b.quelleBleibt.isEmpty)
        #expect(b.quelleImPapierkorb.isEmpty)
        #expect(w.alleInhalte().contains("nachher geändert und länger"))
        #expect(w.lies(w.b.p("dst/a.txt")) == "vorher")
    }

    @Test func quelleAendertSichWaehrendDerKopieWirdUebersprungen() throws {
        let w = try SWelt(zweiVolumes: true)
        try w.datei("src/a.txt", "vorher")
        let q = w.b.p("src/a.txt")
        w.ds.hookNach["zwischendateiKopieren"] = { try? "mitten drin geändert und länger".write(toFile: q, atomically: false, encoding: .utf8) }
        let b = try w.lauf(try w.plan(.verschieben, quellen: [q], ziel: w.dst))
        #expect(!w.gibtEs(w.b.p("dst/a.txt")))
        #expect(w.lies(q) == "mitten drin geändert und länger")
        #expect(b.quelleImPapierkorb.isEmpty)
    }

    @Test func syncVollStehtDirektVorDemPapierkorbAufrufDerQuelle() throws {
        let w = try SWelt(zweiVolumes: true)
        try w.datei("src/a.txt")
        w.ds.zuruecksetzen()
        _ = try w.lauf(try w.plan(.verschieben, quellen: [w.b.p("src/a.txt")], ziel: w.dst))
        let n = w.ds.namen
        let i = try #require(n.firstIndex(of: "papierkorb"))
        #expect(i > 0 && n[i - 1] == "syncVoll")
    }

    @Test func sonderdateiWirdUebersprungenUndNieAngefasst() throws {
        let w = try SWelt()
        try w.datei("src/ok.txt", "ok")
        #expect(mkfifo(w.b.p("src/pipe"), 0o644) == 0)
        let b = try w.lauf(try w.plan(.verschieben, quellen: [w.b.p("src/ok.txt"), w.b.p("src/pipe")], ziel: w.dst))
        #expect(w.lies(w.b.p("dst/ok.txt")) == "ok")
        var s = stat()
        #expect(lstat(w.b.p("src/pipe"), &s) == 0 && s.st_mode & S_IFMT == S_IFIFO)
        #expect(b.ende == .fertig)
    }

    @Test func quellvolumeOhnePapierkorbKopierenGehtVerschiebenMeldetEndgueltigesLoeschen() throws {
        let w = try SWelt(zweiVolumes: true)
        w.vol.aendere(0) { $0.papierkorb = .nein }
        try w.datei("src/a.txt", "A")
        let kop = try w.lauf(try w.plan(.kopieren, quellen: [w.b.p("src/a.txt")], ziel: w.dst))
        #expect(kop.ende == .fertig && w.lies(w.b.p("dst/a.txt")) == "A")
        let p = try w.plan(.verschieben, quellen: [w.b.p("src/a.txt")], ziel: w.b.p("dst"))
        #expect(p.hinweise.contains(.quelleEndgueltig), "Entscheidung 06.12.2026: endgültig, aber nur mit Hinweis im Blatt")
        #expect(w.lies(w.b.p("src/a.txt")) == "A", "der Plan allein löscht nichts")
    }

    @Test func geschuetzteQuelleMitUchgWirdKopiertDasFlagKommtErstNachDemRename() throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "A")
        #expect(chflags(w.b.p("src/a.txt"), UInt32(UF_IMMUTABLE)) == 0)
        let b = try w.lauf(try w.plan(.kopieren, quellen: [w.b.p("src/a.txt")], ziel: w.dst))
        #expect(b.ende == .fertig)
        #expect(w.lies(w.b.p("dst/a.txt")) == "A")
        var s = stat()
        #expect(lstat(w.b.p("dst/a.txt"), &s) == 0 && s.st_flags & UInt32(UF_IMMUTABLE) != 0)
        let n = w.ds.namen
        #expect(n.firstIndex(of: "umbenennen")! < n.firstIndex(of: "attribute")!)
    }

    // MARK: Identität (O2)

    @Test func andereGeraetenummerBeiGleicherUUIDWirdRichtigEingeordnet() throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "A")
        _ = try w.lauf(try w.plan(.kopieren, quellen: [w.b.p("src/a.txt")], ziel: w.dst))
        // Neustart: das Volume hat jetzt eine andere st_dev, die UUID ist gleich. Rückgängig muss es trotzdem finden.
        w.vol.aendere(0) { $0.geraet = 555 }
        let r = try zurueck(w)
        #expect(r.nichtZurueck.isEmpty, "\(r.nichtZurueck)")
        #expect(!w.gibtEs(w.b.p("dst/a.txt")))
    }

    @Test func volumeNichtEingebundenIstNichtAngeschlossenUndNichtsGeschieht() throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "A")
        _ = try w.lauf(try w.plan(.kopieren, quellen: [w.b.p("src/a.txt")], ziel: w.dst))
        w.vol.aendere(0) { $0.volumeUUID = "ANDERE-UUID" }          // das erwartete Laufwerk ist weg
        w.ds.zuruecksetzen()
        let r = try zurueck(w)
        #expect(w.ds.anzahlSchritte == 0)
        #expect(w.lies(w.b.p("dst/a.txt")) == "A")
        #expect(!r.nichtZurueck.isEmpty)
    }
}
