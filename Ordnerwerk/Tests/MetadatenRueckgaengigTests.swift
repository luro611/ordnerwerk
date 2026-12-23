import Testing
import Foundation
import Darwin
@testable import Ordnerwerk

/// Block 5e: Rückgängig (Entwurf 10, Stufe 1 und Stufe 3) und Wiederanlauf mitten im Rückgängig (Tabelle 10.4).
/// Alles in Wegwerf-Ordnern mit erfundenen Dateien; Dateioperationen laufen über das Test-Dateisystem (Kill-Punkte, Fehlerinjektion).
@Suite("Metadaten: Rückgängig")
struct MetadatenRueckgaengigTests {
    typealias MR = MetadatenRueckgaengig
    typealias WA = MetadatenWiederanlauf

    // MARK: Hilfen

    private func optionen(_ w: PWelt) throws -> MR.Optionen {
        let o = w.b.p("journal/sperre")
        try FileManager.default.createDirectory(atPath: o, withIntermediateDirectories: true)
        var x = MR.Optionen()
        x.sperreOrdner = URL(fileURLWithPath: o)
        x.testFreigabeOrdner = w.b.pfad
        return x
    }

    /// Schreibt eine Datei (Lauf mit `ende`, damit das Journal wie nach einem ganzen Lauf aussieht).
    private func geschrieben(_ m: PWelt.Modus, beibehalten: Bool = false, dateisystem: String = "apfs", papierkorb: Bool = true) throws -> PWelt {
        let w = try PWelt(m, dateisystem: dateisystem, papierkorb: papierkorb)
        let r = try w.lauf(beibehalten: beibehalten)
        #expect(r.istGeaendert, "\(m): \(r)")
        try w.journal.fest(Commander.JournalZeile(t: "ende"))
        w.ds.zuruecksetzen()
        return w
    }

    @discardableResult
    private func rueck(_ w: PWelt, holen: Bool = false, abbruch: @escaping @Sendable () -> Bool = { false }) throws -> MR.Bericht {
        let r = try MR.ausfuehren(journal: w.journalURL, auftraege: [.init(nr: 1, sicherungAusPapierkorbHolen: holen)], fs: w.ds, volumes: w.vol,
                                  optionen: try optionen(w), abbruch: abbruch)
        return try r.get()
    }

    private func ausgang(_ b: MR.Bericht) -> MR.Ausgang { b.zeilen.first?.ausgang ?? .offen }

    private func imPapierkorb(_ w: PWelt) -> [String] {
        let t = w.b.p("trash")
        return ((try? FileManager.default.contentsOfDirectory(atPath: t)) ?? []).compactMap { w.inhalt(t + "/" + $0) }
    }

    private func journalHat(_ w: PWelt, _ t: String, _ s: String? = nil, ergebnis: String? = nil) -> Bool {
        w.journalInhalt.zeilen.contains { $0.t == t && (s == nil || $0.s == s) && (ergebnis == nil || $0.ergebnis == ergebnis) }
    }

    private func sicherungsPfad(_ w: PWelt) -> String? {
        w.journalInhalt.zeilen.last { $0.t == "fertig" && $0.s == "tausch" }?.pfade?["sicherung"]?.text
    }

    /// Alle Modi mit Bild als Original, plus die Begleitdatei (neu) und die vorhandene `.xmp` (5d).
    private var alle: [PWelt.Modus] { PWelt.Modus.allCases + PWelt.Modus.xmpModi }

    private func geaendertSchreiben(_ pfad: String, _ text: String = "FREMD-GEAENDERT") throws {
        try Data(text.utf8).write(to: URL(fileURLWithPath: pfad))
    }

    private func kein(_ w: PWelt, _ tag: String) {
        #expect(!w.ds.namen.contains("zwischendateiEntfernen"), "\(tag): nie unlink")
        #expect(!w.ds.namen.contains("endgueltig"), "\(tag): nie endgültig")
    }

    // MARK: Stufe 1

    @Test("rueckgaengigSwap: RENAME_SWAP zurück, unsere Datei im Papierkorb, Journal zurueckFertig, nie zweimal")
    func swap() throws {
        for m in [PWelt.Modus.swapKlon, .swapKopie, .xmpSwap] {
            let w = try geschrieben(m)
            let ziel = w.zielPfad
            let s = try #require(sicherungsPfad(w), "\(m): Sicherung im Journal")
            #expect(w.gibtEs(s))
            let b = try rueck(w)
            guard case .zurueckgenommen(let i) = ausgang(b) else { Issue.record("\(m): \(ausgang(b))"); continue }
            #expect(i.weg == .swap, "\(m)")
            #expect(w.inhalt(ziel) == w.original, "\(m): Original zurück")
            #expect(imPapierkorb(w).contains(w.neueFassung), "\(m): unsere Fassung im Papierkorb")
            #expect(i.dateiImPapierkorb != nil, "\(m)")
            #expect(w.ds.namen.contains("tauschen"), "\(m): tauschen")
            kein(w, "\(m)")
            #expect(journalHat(w, "zurueckAbsicht", "tausch.zurueck") && journalHat(w, "zurueckFertig", "tausch.zurueck", ergebnis: "ok"), "\(m)")
            do { let b = try WA.analysiere(w.journalURL, fs: w.ds, volumes: w.vol)
                #expect(b.offene.isEmpty, "\(m): nichts offen: \(b.offene.map { "\($0.status) \(String(describing: $0.rueck)) \($0.angebote) \($0.hinweis)" })") }
            // nie zweimal
            let wieder = try rueck(w)
            #expect(ausgang(wieder) == .uebersprungen(.schonZurueck), "\(m): \(ausgang(wieder))")
            #expect(w.inhalt(ziel) == w.original, "\(m)")
        }
    }

    @Test("rueckgaengigKopie: Arbeitskopie neben dem Ziel, Ziel in den Papierkorb, RENAME_EXCL; Sicherung bleibt; nie überschreibend")
    func kopie() throws {
        for m in [PWelt.Modus.ersetzenKlon, .ersetzenKopie, .xmpErsetzen] {
            let w = try geschrieben(m)
            let ziel = w.zielPfad
            let vorher = w.stat(ziel)
            let b = try rueck(w)
            guard case .zurueckgenommen(let i) = ausgang(b) else { Issue.record("\(m): \(ausgang(b))"); continue }
            #expect(i.weg == .kopie && i.sicherungBleibt, "\(m)")
            #expect(w.inhalt(ziel) == w.original, "\(m): Original zurück")
            #expect(imPapierkorb(w).contains(w.neueFassung), "\(m): unsere Fassung im Papierkorb")
            #expect(w.ds.namen.filter { $0 == "tauschen" }.isEmpty, "\(m): kein Tausch auf der Kopie-Strecke")
            #expect(w.ds.namen.contains("zwischendateiKopieren") && w.ds.namen.contains("papierkorb") && w.ds.namen.contains("umbenennen"), "\(m): \(w.ds.namen)")
            #expect(w.stat(ziel)?.st_ino != vorher?.st_ino, "\(m): neue Inode (Kopie)")
            // die Sicherungskopie bleibt liegen
            let s = try #require(sicherungsPfad(w))
            #expect(w.inhalt(s) == w.original, "\(m): Sicherungskopie bleibt")
            kein(w, "\(m)")
            for k in ["rueck.neben", "rueck.weglegen", "rueck.einsetzen"] {
                #expect(journalHat(w, "zurueckAbsicht", k), "\(m): Absicht \(k)")
            }
            #expect(journalHat(w, "zurueckFertig", "rueck.einsetzen", ergebnis: "ok"), "\(m)")
            do { let b = try WA.analysiere(w.journalURL, fs: w.ds, volumes: w.vol)
                #expect(b.offene.isEmpty, "\(m): \(b.offene.map { "\($0.status) \(String(describing: $0.rueck)) \($0.angebote) \($0.hinweis)" })") }
            #expect(ausgang(try rueck(w)) == .uebersprungen(.schonZurueck), "\(m)")
        }
    }

    @Test("rueckgaengigKopie: Rechte vom Ziel, Zeiten vom Original")
    func kopieAttribute() throws {
        let w = try PWelt(.ersetzenKopie)
        #expect(chmod(w.bildPfad, 0o640) == 0)
        _ = try w.lauf()
        try w.journal.fest(Commander.JournalZeile(t: "ende")); w.ds.zuruecksetzen()
        let sp = try #require(sicherungsPfad(w))
        let sk = try #require(w.stat(sp))
        _ = try rueck(w)
        let z = try #require(w.stat(w.bildPfad))
        #expect(z.st_mode & 0o777 == 0o640, "Rechte wie das Ziel")
        #expect(z.st_mtimespec.tv_sec == sk.st_mtimespec.tv_sec, "Änderungszeit wie das Original")
    }

    @Test("rueckgaengigGeaendert: Datei seitdem geändert → Stufe 3, übersprungen, nichts angefasst")
    func geaendert() throws {
        for m in alle {
            let w = try geschrieben(m)
            try geaendertSchreiben(w.zielPfad)
            let vorher = w.schnappschuss()
            let b = try rueck(w)
            #expect(ausgang(b) == .uebersprungen(.geaendertSeitdem), "\(m): \(ausgang(b))")
            #expect(w.schnappschuss() == vorher, "\(m): nichts verändert")
            #expect(w.ds.anzahlSchritte == 0, "\(m): kein verändernder Aufruf: \(w.ds.namen)")
            #expect(b.uebersprungen == 1 && b.zurueckgenommen == 0)
        }
    }

    @Test("rueckgaengigBeibehalten: Änderungsdatum beibehalten → Rückgängig geht trotzdem (ctime aus dem Journal)")
    func beibehalten() throws {
        for m in alle {
            let w = try geschrieben(m, beibehalten: true)
            let b = try rueck(w)
            #expect(ausgang(b).istErfolg, "\(m): \(ausgang(b))")
            if m != .neu { #expect(w.inhalt(w.zielPfad) == w.original, "\(m)") }
        }
    }

    @Test("rueckgaengigAndersVolume: exFAT ohne Swap und ohne verlässliche ctime → Kopie-Weg, „schwächere Prüfung“ im Bericht")
    func andersVolume() throws {
        let w = try geschrieben(.ersetzenKopie, dateisystem: "exfat")
        let b = try rueck(w)
        guard case .zurueckgenommen(let i) = ausgang(b) else { Issue.record("\(ausgang(b))"); return }
        #expect(i.weg == .kopie && i.schwaechererPruefung)
        #expect(b.schwaechererPruefung == 1)
        #expect(w.inhalt(w.zielPfad) == w.original)
        kein(w, "exfat")
    }

    @Test("rueckgaengigAblage: ohne Papierkorb → unsere Fassung in „<Lauf>-zurueck“, Original zurück, nichts offen, nie unlink")
    func ablage() throws {
        for m in [PWelt.Modus.ersetzenKlon, .ersetzenKopie, .xmpErsetzen, .neu] {
            let w = try geschrieben(m, papierkorb: false)
            let ziel = w.zielPfad
            let b = try rueck(w)
            guard case .zurueckgenommen(let i) = ausgang(b) else { Issue.record("\(m): \(ausgang(b))"); continue }
            let ort = try #require(i.dateiAbgelegt, "\(m)")
            #expect(MetadatenAblage.istAblageordner(ort.eltern.name), "\(m): \(ort.text)")
            #expect(m == .neu ? w.gibtEs(ort.text) : w.inhalt(ort.text) == w.neueFassung, "\(m): unsere Fassung in der Ablage")
            #expect(i.dateiImPapierkorb == nil, "\(m)")
            #expect(m == .neu ? !w.gibtEs(ziel) : w.inhalt(ziel) == w.original, "\(m)")
            kein(w, "\(m)")
            #expect(try WA.analysiere(w.journalURL, fs: w.ds, volumes: w.vol).offene.isEmpty, "\(m)")
            #expect(ausgang(try rueck(w)) == .uebersprungen(.schonZurueck), "\(m)")
        }
    }

    @Test("rueckgaengigAblage: Verschieben schlägt fehl → nichts geändert, keine leeren Ordner, wiederholbar")
    func ablageFehler() throws {
        let w = try geschrieben(.ersetzenKopie, papierkorb: false)
        w.ds.fehlerBei = ["umbenennen": Commander.DateiFehler.sys(EIO)]
        let b = try rueck(w)
        guard case .fehlgeschlagen = ausgang(b) else { Issue.record("\(ausgang(b))"); return }
        #expect(w.inhalt(w.zielPfad) == w.neueFassung)
        #expect(!w.alleDateien().contains { $0.pfad.contains("-zurueck") })
        w.ds.zuruecksetzen()
        #expect(ausgang(try rueck(w)).istErfolg)
        #expect(w.inhalt(w.zielPfad) == w.original)
    }

    /// Wie das System: für einen fehlenden Pfad ist nichts bekannt.
    private struct NurVorhandenes: VolumeAuskunft {
        var geraet: Int32
        var quelle = "//server/daten"
        func mountpunkte() -> Set<String> { ["/"] }
        func faehigkeiten(fuer pfad: String) -> VolumeFaehigkeiten {
            guard FileManager.default.fileExists(atPath: pfad) else { return .unbekannt() }
            var v = VolumeFaehigkeiten.unbekannt()
            v.geraet = geraet; v.freigabe = quelle
            return v
        }
    }

    @Test("Freigabe: fehlende Zieldatei und neues Einbinden lösen auf, eine fremde Freigabe nicht")
    func freigabeAufloesen() throws {
        let w = try PWelt(.ersetzenKopie)
        let fehlt = Commander.Pfad(w.b.pfad + "/gibt/es/nicht.jpg")
        var k = Commander.Kennung(art: 0, groesse: 1, mtimeNs: 1, inode: 1, geraet: 1)
        k.freigabe = "//server/daten"
        func ort(_ v: NurVorhandenes) -> Bool { if case .ort = CommanderIdentitaet.aufloesen(fehlt, kennung: k, volumes: v) { true } else { false } }
        #expect(ort(NurVorhandenes(geraet: 1)))
        #expect(ort(NurVorhandenes(geraet: 2)), "nach neuem Einbinden")
        #expect(!ort(NurVorhandenes(geraet: 2, quelle: "//anderer/daten")))
    }

    @Test("Freigabe: ohne Volume-UUID zählt nach neuem Einbinden dieselbe Quelle, eine andere nicht")
    func freigabe() {
        #expect(SystemVolumeAuskunft.ohneBenutzer("//wer@server/daten") == "//server/daten")
        #expect(SystemVolumeAuskunft.ohneBenutzer("//server/daten") == "//server/daten")
    }

    @Test("rueckgaengigAblage: Absturz an jeder Stelle → Wiederanlauf ordnet ein, Original und unsere Fassung bleiben erhalten")
    func ablageAbsturz() throws {
        var n = 1
        while n < 60 {
            let w = try geschrieben(.ersetzenKopie, papierkorb: false)
            w.ds.absturzNach = n
            do { _ = try rueck(w); break } catch is Commander.SimulierterAbsturz {}
            let dateien = w.alleDateien().map(\.inhalt)
            #expect(dateien.contains(w.neueFassung), "nach Schritt \(n): unsere Fassung ist noch da")
            #expect(dateien.contains(w.original), "nach Schritt \(n): Original ist noch da")
            w.ds.zuruecksetzen()
            for d in try WA.analysiere(w.journalURL, fs: w.ds, volumes: w.vol).dateien where d.rueck != nil {
                #expect(d.hinweis == .keiner && d.rueck != .unklar, "nach Schritt \(n): \(String(describing: d.rueck)) \(String(describing: d.hinweis))")
            }
            n += 1
        }
        #expect(n > 3, "es gab Abstürze")
    }

    @Test("rueckgaengigAndersVolume: ohne Papierkorb lässt der Swap-Weg die Datei in der Sicherung")
    func ohnePapierkorb() throws {
        let s = try geschrieben(.swapKlon, papierkorb: false)
        let b = try rueck(s)
        guard case .zurueckgenommen(let i) = ausgang(b) else { Issue.record("\(ausgang(b))"); return }
        #expect(s.inhalt(s.zielPfad) == s.original)
        #expect(i.dateiBleibtInSicherung != nil && i.dateiImPapierkorb == nil)
        #expect(s.alleDateien().contains { $0.inhalt == s.neueFassung }, "unsere Fassung liegt noch in der Sicherung")
    }

    @Test("rueckgaengigIdentitaet: Inode, ctime und Hash werden einzeln geprüft")
    func identitaet() throws {
        // Hash: gleiche Länge, gleiche mtime, gleiche Inode, aber anderer Inhalt (ctime ändert sich dabei; ohne ctime-Prüfung bleibt der Hash)
        let h = try geschrieben(.ersetzenKopie, dateisystem: "exfat")
        let st = try #require(h.stat(h.zielPfad))
        let n = h.neueFassung.utf8.count
        try geaendertSchreiben(h.zielPfad, String(repeating: "X", count: n))
        var zeiten = [st.st_atimespec, st.st_mtimespec]
        #expect(utimensat(AT_FDCWD, h.zielPfad, &zeiten, 0) == 0)
        #expect(ausgang(try rueck(h)) == .uebersprungen(.geaendertSeitdem), "Hash")
        // ctime: nur die Rechte geändert (Inhalt, Größe, mtime und Inode gleich) → auf APFS geändert
        let c = try geschrieben(.swapKlon)
        #expect(chmod(c.zielPfad, 0o600) == 0)
        #expect(ausgang(try rueck(c)) == .uebersprungen(.geaendertSeitdem), "ctime")
        // Inode: gleiche Bytes, gleiche Zeiten, aber eine andere Datei
        let i = try geschrieben(.swapKlon)
        let ist = try #require(i.stat(i.zielPfad))
        let z = i.b.p("ersatz")
        try Data(i.neueFassung.utf8).write(to: URL(fileURLWithPath: z))
        var zeit = [ist.st_atimespec, ist.st_mtimespec]
        #expect(utimensat(AT_FDCWD, z, &zeit, 0) == 0)
        #expect(rename(z, i.zielPfad) == 0)
        #expect(ausgang(try rueck(i)) == .uebersprungen(.geaendertSeitdem), "Inode")
        // Volume-UUID: Journal behauptet ein anderes Volume → geändert/unklar, nie ausgeführt
        let v = try geschrieben(.swapKlon)
        var vv = v.vol; vv.volumes[0].volumeUUID = "ANDERE-UUID"; v.vol = vv
        let bv = try rueck(v)
        #expect(!ausgang(bv).istErfolg, "Volume-UUID: \(ausgang(bv))")
        #expect(v.ds.anzahlSchritte == 0)
    }

    @Test("rueckgaengigCtimeNachSwap: Das Journal trägt die ctime nach dem Swap; sie ist von der ctime des Originals verschieden")
    func ctimeNachSwap() throws {
        let w = try geschrieben(.swapKlon)
        let f = try #require(w.journalInhalt.zeilen.last { $0.t == "fertig" && $0.s == "tausch" })
        let c = try #require(f.extra?["ctime"].flatMap { Int64($0) })
        let st = try #require(w.stat(w.zielPfad))
        #expect(c == MetadatenIdentitaet.ns(st.st_ctimespec), "ctime im Journal = ctime der geschriebenen Datei")
        #expect(f.stat != nil)
        #expect(ausgang(try rueck(w)).istErfolg)
    }

    @Test("rueckgaengigSicherungVerschoben: Sicherung umbenannt/verschoben → per Inode und Volume gefunden")
    func sicherungVerschoben() throws {
        for m in [PWelt.Modus.swapKlon, .ersetzenKlon] {
            let w = try geschrieben(m)
            let s = try #require(sicherungsPfad(w))
            let neu = w.ordner + "/umbenannt-vom-nutzer.bak"
            #expect(rename(s, neu) == 0)
            let b = try rueck(w)
            #expect(ausgang(b).istErfolg, "\(m): \(ausgang(b))")
            #expect(w.inhalt(w.zielPfad) == w.original, "\(m)")
        }
        // Sicherung ganz weg → sicherungFehlt, nichts geschieht
        let w = try geschrieben(.swapKlon)
        let s = try #require(sicherungsPfad(w))
        #expect(rename(s, w.b.p("weit-weg")) == 0)
        let vorher = w.schnappschuss()
        #expect(ausgang(try rueck(w)) == .uebersprungen(.sicherungFehlt))
        #expect(w.schnappschuss() == vorher)
    }

    @Test("rueckgaengigSicherungImPapierkorb: Sicherung im Papierkorb → nur auf ausdrückliche Bestätigung zurückgeholt")
    func sicherungImPapierkorb() throws {
        for m in [PWelt.Modus.swapKlon, .ersetzenKlon] {
            let w = try geschrieben(m)
            let s = try #require(sicherungsPfad(w))
            #expect(rename(s, w.b.p("trash/" + (s as NSString).lastPathComponent)) == 0)
            let vs = try MR.vorschau(journal: w.journalURL, fs: w.ds, volumes: w.vol).get()
            guard case .sicherungImPapierkorb = try #require(vs.first).status else { Issue.record("\(m): \(vs)"); continue }
            let vorher = w.schnappschuss()
            #expect(ausgang(try rueck(w)) == .uebersprungen(.sicherungImPapierkorb), "\(m)")
            #expect(w.schnappschuss() == vorher, "\(m): ohne Bestätigung nichts angefasst")
            let b = try rueck(w, holen: true)
            guard case .zurueckgenommen(let i) = ausgang(b) else { Issue.record("\(m): \(ausgang(b))"); continue }
            #expect(i.sicherungAusPapierkorbGeholt, "\(m)")
            #expect(w.inhalt(w.zielPfad) == w.original, "\(m)")
            kein(w, "\(m)")
        }
    }

    // MARK: Neue Begleitdatei

    @Test("rueckgaengigBegleitdatei: neue .xmp unverändert → Papierkorb; geändert → Stufe 3; Bild unberührt")
    func begleitNeu() throws {
        let w = try geschrieben(.neu)
        let b = try rueck(w)
        guard case .zurueckgenommen(let i) = ausgang(b) else { Issue.record("\(ausgang(b))"); return }
        #expect(i.weg == .begleitNeu)
        #expect(!w.gibtEs(w.zielPfad), "Begleitdatei weg")
        #expect(imPapierkorb(w).contains { $0.hasSuffix(FakeWerkzeug.marke) })
        #expect(w.inhalt(w.bildPfad) == w.original, "Bild unberührt")
        kein(w, "neu")
        #expect(ausgang(try rueck(w)) == .uebersprungen(.schonZurueck))
        let g = try geschrieben(.neu)
        try geaendertSchreiben(g.zielPfad)
        #expect(ausgang(try rueck(g)) == .uebersprungen(.geaendertSeitdem))
        #expect(g.inhalt(g.zielPfad) == "FREMD-GEAENDERT")
    }

    @Test("rueckgaengigBegleitdatei: vorhandene .xmp aktualisiert → wie Stufe 1 (swap und ersetzen), Bild unberührt")
    func begleitUpdate() throws {
        for m in PWelt.Modus.xmpModi {
            let w = try geschrieben(m)
            #expect(ausgang(try rueck(w)).istErfolg, "\(m)")
            #expect(w.inhalt(w.zielPfad) == w.original, "\(m): alte Begleitdatei zurück")
            #expect(w.inhalt(w.bildPfad) == w.bildInhalt, "\(m): Bild unberührt")
        }
    }

    // MARK: Sperre, Reihenfolge, Gate

    @Test("Rückgängig ist gesperrt, solange schreibenFreigegeben aus ist und keine Test-Freigabe gilt")
    func gate() throws {
        let w = try geschrieben(.swapKlon)
        var o = try optionen(w)
        o.testFreigabeOrdner = nil
        #expect(!MetadatenSchalter.schreibenFreigegeben)
        let r = try MR.ausfuehren(journal: w.journalURL, auftraege: [.init(nr: 1)], fs: w.ds, volumes: w.vol, optionen: o)
        #expect(r == .failure(.gesperrt) || { if case .failure(.gesperrt) = r { return true }; return false }())
        #expect(w.inhalt(w.zielPfad) == w.neueFassung)
        #expect(w.ds.anzahlSchritte == 0)
    }

    @Test("Rückgängig läuft streng rückwärts (höchste Nr zuerst) und nur auf ausdrückliche Aufträge")
    func rueckwaerts() throws {
        let w = try PWelt(.swapKlon)
        let p2 = try w.zusaetzlich("zwei.jpg")
        let p3 = try w.zusaetzlich("drei.jpg")
        _ = try w.pipeline(try w.planDatei(), nr: 1).ausfuehren()
        for (i, p) in [p2, p3].enumerated() {
            let d = try w.planMehrere([p]).dateien[0]
            _ = try w.pipeline(d, nr: i + 2).ausfuehren()
        }
        try w.journal.fest(Commander.JournalZeile(t: "ende"))
        w.ds.zuruecksetzen()
        // nur Nr 1 und 3 ausdrücklich: Nr 2 bleibt
        let r = try MR.ausfuehren(journal: w.journalURL, auftraege: [.init(nr: 1), .init(nr: 3)], fs: w.ds, volumes: w.vol, optionen: try optionen(w)).get()
        #expect(r.zeilen.map(\.nr) == [3, 1], "streng rückwärts: \(r.zeilen.map(\.nr))")
        #expect(r.zurueckgenommen == 2)
        #expect(w.inhalt(p2)?.hasSuffix(FakeWerkzeug.marke) == true, "Nr 2 nicht angefasst")
        #expect(w.inhalt(p3)?.hasSuffix(FakeWerkzeug.marke) == false)
        #expect(w.inhalt(w.bildPfad) == w.original)
    }

    @Test("Aktionssperre: läuft schon eine Aktion, startet Rückgängig nicht (laeuftSchon)")
    func sperre() throws {
        let w = try geschrieben(.swapKlon)
        let o = try optionen(w)
        let s = try CommanderSperre.nehmen(in: o.sperreOrdner)
        defer { s.freigeben() }
        let r = try MR.ausfuehren(journal: w.journalURL, auftraege: [.init(nr: 1)], fs: w.ds, volumes: w.vol, optionen: o)
        if case .failure(.laeuftSchon) = r {} else { Issue.record("\(r)") }
        #expect(w.ds.anzahlSchritte == 0)
    }

    @Test("Abbruch: nicht bearbeitete Dateien sind „offen“, nichts geschieht")
    func abbruchVorStart() throws {
        let w = try geschrieben(.swapKlon)
        let b = try rueck(w, abbruch: { true })
        #expect(ausgang(b) == .offen && b.offen == 1)
        #expect(w.ds.anzahlSchritte == 0)
        #expect(w.inhalt(w.zielPfad) == w.neueFassung)
    }

    // MARK: Kill-Punkte und Fehlerinjektion

    /// Invariante: Die geschriebene Fassung und das Original existieren jeweils mindestens einmal (die geschriebene auch im Papierkorb);
    /// das Ziel ist nie eine unvollständige Datei; nichts wird endgültig gelöscht.
    private func invariante(_ w: PWelt, _ tag: String) -> [String] {
        var f: [String] = []
        let alle = w.alleDateien().map(\.inhalt)
        if w.modus == .neu {
            if !alle.contains(where: { $0.hasSuffix(FakeWerkzeug.marke) }) { f.append("\(tag): geschriebene Begleitdatei verloren") }
        } else {
            if !alle.contains(w.neueFassung) { f.append("\(tag): geschriebene Fassung verloren") }
            let trash = w.b.p("trash") + "/"
            if !w.alleDateien().contains(where: { $0.inhalt == w.original && !$0.pfad.hasPrefix(trash) }) { f.append("\(tag): Original fehlt außerhalb des Papierkorbs") }
            if let z = w.inhalt(w.zielPfad), z != w.original, z != w.neueFassung { f.append("\(tag): Ziel unvollständig") }
        }
        return f
    }

    /// Führt die Angebote des Wiederanlaufs der Reihe nach aus (bei „Fenster“ „einsetzen“, nie beides), bis nichts mehr offen ist.
    private func aufloesen(_ w: PWelt, bevorzugt: (WA.Aktion) -> Bool = { _ in true }) throws -> [WA.Aktion] {
        var getan: [WA.Aktion] = []
        for _ in 0..<8 {
            let b = try WA.analysiere(w.journalURL, fs: w.ds, volumes: w.vol)
            guard let d = b.offene.first(where: { $0.nr == 1 }), let a = d.angebote.first(where: bevorzugt) ?? d.angebote.first else { break }
            w.ds.zuruecksetzen()
            let o = w.b.p("journal/sperre-wa")
            try FileManager.default.createDirectory(atPath: o, withIntermediateDirectories: true)
            _ = try WA.fuehreAus(.aktion(a), journal: w.journalURL, fs: w.ds, volumes: w.vol, sperreOrdner: URL(fileURLWithPath: o))
            getan.append(a)
            kein(w, "Wiederanlauf \(a)")
        }
        return getan
    }

    private func schritte(_ m: PWelt.Modus) throws -> Int {
        let basis = try geschrieben(m)
        _ = try rueck(basis)
        return basis.ds.anzahlSchritte
    }

    @Test("Kill-Punkte vor und nach jedem verändernden Rückgängig-Aufruf: nichts geht verloren, der Wiederanlauf löst auf")
    func killPunkte() throws {
        for m in alle {
            let n = try schritte(m)
            #expect(n >= 1, "\(m)")
            for i in 1...n {
                for vor in [true, false] {
                    let tag = "\(m) \(vor ? "vor" : "nach") \(i)/\(n)"
                    let w = try geschrieben(m)
                    if vor { w.ds.absturzVor = i } else { w.ds.absturzNach = i }
                    do { _ = try rueck(w); Issue.record("\(tag): kein Absturz") } catch is Commander.SimulierterAbsturz {}
                    w.ds.zuruecksetzen()
                    let f = invariante(w, tag)
                    #expect(f.isEmpty, "\(f)")
                    // Nach dem Absturz: der Wiederanlauf bietet etwas an oder es ist nichts offen; danach darf Rückgängig wiederholt werden
                    _ = try aufloesen(w)
                    #expect(invariante(w, tag + " (aufgelöst)").isEmpty, "\(tag): aufgelöst")
                    let rest = try WA.analysiere(w.journalURL, fs: w.ds, volumes: w.vol).dateien.filter { $0.nr == 1 && $0.offen }
                    #expect(rest.isEmpty || rest.allSatisfy { $0.status == .unklar || $0.rueck == .unklar }, "\(tag): offen: \(rest.map { "\($0.status) \(String(describing: $0.rueck)) \($0.angebote)" })")
                    // Wiederholen: entweder schon zurück (nie zweimal), oder jetzt erfolgreich
                    w.ds.zuruecksetzen()
                    let b = try rueck(w)
                    let a = ausgang(b)
                    switch a {
                    case .zurueckgenommen, .uebersprungen: break
                    default: Issue.record("\(tag): Wiederholung \(a)")
                    }
                    #expect(invariante(w, tag + " (wiederholt)").isEmpty)
                    kein(w, tag)
                }
            }
        }
    }

    @Test("Fehlerinjektion an jedem verändernden Aufruf (umbenennen, tauschen, Papierkorb …): kein Verlust, Bericht nennt den Fehler")
    func fehlerInjektion() throws {
        for m in alle {
            let n = try schritte(m)
            for i in 1...n {
                let tag = "\(m) Fehler an \(i)/\(n)"
                let w = try geschrieben(m)
                w.ds.fehlerAn[i] = POSIXError(.EIO)
                let b = try rueck(w)
                let a = ausgang(b)
                switch a {
                case .fehlgeschlagen, .gestoppt, .zurueckgenommen: break
                default: Issue.record("\(tag): \(a)")
                }
                #expect(invariante(w, tag).isEmpty, "\(invariante(w, tag))")
                kein(w, tag)
                w.ds.zuruecksetzen()
                _ = try aufloesen(w)
                #expect(invariante(w, tag + " (aufgelöst)").isEmpty)
            }
        }
    }

    // MARK: Wiederanlauf, Tabelle 10.4

    private func absturz(_ m: PWelt.Modus, vor: Bool, bei name: String, nr: Int = 1) throws -> PWelt {
        let basis = try geschrieben(m)
        _ = try rueck(basis)
        var z = 0, idx: Int?
        for (i, x) in basis.ds.namen.enumerated() where x == name { z += 1; if z == nr { idx = i + 1; break } }
        let i = try #require(idx, "\(m): kein Schritt \(name) #\(nr): \(basis.ds.namen)")
        let w = try geschrieben(m)
        if vor { w.ds.absturzVor = i } else { w.ds.absturzNach = i }
        do { _ = try rueck(w); Issue.record("\(m): kein Absturz") } catch is Commander.SimulierterAbsturz {}
        w.ds.zuruecksetzen()
        return w
    }

    private func befund(_ w: PWelt) throws -> WA.Datei {
        let b = try WA.analysiere(w.journalURL, fs: w.ds, volumes: w.vol)
        return try #require(b.dateien.first { $0.nr == 1 })
    }

    private func ausfuehrenWA(_ w: PWelt, _ a: WA.Aktion) throws {
        w.ds.zuruecksetzen()
        let o = w.b.p("journal/sperre-wa")
        try FileManager.default.createDirectory(atPath: o, withIntermediateDirectories: true)
        _ = try WA.fuehreAus(.aktion(a), journal: w.journalURL, fs: w.ds, volumes: w.vol, sperreOrdner: URL(fileURLWithPath: o))
    }

    @Test("Tabelle 10.4 Swap, Zeile 1: zurückgetauscht, Journal weiß es nicht → nachtragen und unsere Datei in den Papierkorb")
    func tabelleSwapZurueckgetauscht() throws {
        let w = try absturz(.swapKlon, vor: false, bei: "tauschen")
        let d = try befund(w)
        #expect(d.rueck == .zurueckgenommen, "\(String(describing: d.rueck))")
        #expect(d.angebote.contains(.rueckNachtragen(nr: 1)) && d.angebote.contains(.rueckDateiInPapierkorb(nr: 1)), "\(d.angebote)")
        #expect(w.inhalt(w.zielPfad) == w.original)
        try ausfuehrenWA(w, .rueckDateiInPapierkorb(nr: 1))      // schließt das Protokoll gleich mit
        #expect(imPapierkorb(w).contains(w.neueFassung))
        #expect(journalHat(w, "zurueckFertig", ergebnis: "ok"))
        #expect(try WA.analysiere(w.journalURL, fs: w.ds, volumes: w.vol).offene.isEmpty)
        #expect(ausgang(try rueck(w)) == .uebersprungen(.schonZurueck), "nie zweimal")
    }

    @Test("Tabelle 10.4 Swap, Zeile 2: nicht begonnen (Ziel ist noch unsere Datei) → nur „schließen“, Rückgängig kann wiederholt werden")
    func tabelleSwapNichtBegonnen() throws {
        let w = try absturz(.swapKlon, vor: true, bei: "tauschen")
        let d = try befund(w)
        #expect(d.rueck == .nichtBegonnen, "\(String(describing: d.rueck))")
        #expect(d.angebote == [.rueckSchliessen(nr: 1)], "\(d.angebote)")
        #expect(w.inhalt(w.zielPfad) == w.neueFassung)
        try ausfuehrenWA(w, .rueckSchliessen(nr: 1))
        #expect(journalHat(w, "zurueckFertig", ergebnis: "nichtBegonnen"))
        #expect(try WA.analysiere(w.journalURL, fs: w.ds, volumes: w.vol).offene.isEmpty)
        let b = try rueck(w)
        #expect(ausgang(b).istErfolg, "nach „schließen“ geht Rückgängig erneut: \(ausgang(b))")
        #expect(w.inhalt(w.zielPfad) == w.original)
    }

    @Test("Tabelle 10.4 Zeile 5: dritte Kennung am Ziel → unklar, nichts wird angeboten, Rückgängig überspringt")
    func tabelleDritteKennung() throws {
        for m in [PWelt.Modus.swapKlon, .ersetzenKlon] {
            let w = try absturz(m, vor: true, bei: m == .swapKlon ? "tauschen" : "papierkorb")
            try Data("dritte".utf8).write(to: URL(fileURLWithPath: w.b.p("dritte")))
            #expect(rename(w.b.p("dritte"), w.zielPfad) == 0)
            let d = try befund(w)
            #expect(d.rueck == .unklar, "\(m): \(String(describing: d.rueck))")
            #expect(d.angebote.isEmpty, "\(m): \(d.angebote)")
            let vorher = w.schnappschuss()
            #expect(ausgang(try rueck(w)) == .uebersprungen(.unterbrochen), "\(m)")
            #expect(w.schnappschuss() == vorher, "\(m)")
        }
    }

    @Test("Tabelle 10.4 Kopie, Zeile 4: nicht begonnen, W′ liegt neben dem Ziel → Reste in den Papierkorb, danach schließen")
    func tabelleKopieNichtBegonnen() throws {
        let w = try absturz(.ersetzenKlon, vor: true, bei: "papierkorb")
        let d = try befund(w)
        #expect(d.rueck == .nichtBegonnen, "\(String(describing: d.rueck))")
        #expect(d.angebote == [.rueckResteInPapierkorb(nr: 1)], "\(d.angebote)")
        #expect(w.inhalt(w.zielPfad) == w.neueFassung)
        try ausfuehrenWA(w, .rueckResteInPapierkorb(nr: 1))
        kein(w, "Reste")
        #expect(imPapierkorb(w).contains(w.original), "W′ (Kopie des Originals) im Papierkorb")
        #expect(try WA.analysiere(w.journalURL, fs: w.ds, volumes: w.vol).offene.isEmpty, "Reste-Schritt schließt als nichtBegonnen")
        #expect(ausgang(try rueck(w)).istErfolg)
        #expect(w.inhalt(w.zielPfad) == w.original)
    }

    @Test("Tabelle 10.4 Kopie, Zeile 3: Fenster zwischen Weglegen und Einsetzen → „W′ einsetzen“ oder „aus dem Papierkorb holen“, nie beides")
    func tabelleKopieFenster() throws {
        for weg in 0...1 {
            let w = try absturz(.ersetzenKlon, vor: false, bei: "papierkorb")
            let d = try befund(w)
            #expect(d.rueck == .fenster, "\(String(describing: d.rueck))")
            #expect(!w.gibtEs(w.zielPfad), "Ziel fehlt im Fenster")
            #expect(d.angebote.contains(.rueckEinsetzen(nr: 1)) && d.angebote.contains(.rueckAusPapierkorbHolen(nr: 1)), "\(d.angebote)")
            #expect(!(try WA.analysiere(w.journalURL, fs: w.ds, volumes: w.vol)).kannAbschliessen, "Fenster hält den Lauf an")
            if weg == 0 {
                try ausfuehrenWA(w, .rueckEinsetzen(nr: 1))
                #expect(w.inhalt(w.zielPfad) == w.original, "W′ eingesetzt")
                #expect(imPapierkorb(w).contains(w.neueFassung), "unsere Fassung bleibt im Papierkorb")
            } else {
                try ausfuehrenWA(w, .rueckAusPapierkorbHolen(nr: 1))
                #expect(w.inhalt(w.zielPfad) == w.neueFassung, "unsere Fassung zurückgeholt, nichts überschrieben")
            }
            kein(w, "Fenster \(weg)")
            #expect(invariante(w, "Fenster \(weg)").isEmpty)
            let nach = try WA.analysiere(w.journalURL, fs: w.ds, volumes: w.vol).offene.first { $0.nr == 1 }
            // einsetzen: erledigt, nachtragen genügt; holen: Rückgängig kann wiederholt werden
            if let nach { for a in nach.angebote { try ausfuehrenWA(w, a) } }
            #expect(invariante(w, "Fenster \(weg) danach").isEmpty)
        }
    }

    @Test("Tabelle 10.4 Kopie: eingesetzt, Journal weiß es nicht → nachtragen")
    func tabelleKopieEingesetzt() throws {
        let w = try absturz(.ersetzenKlon, vor: false, bei: "umbenennen", nr: 1)
        let d = try befund(w)
        #expect(d.rueck == .zurueckgenommen, "\(String(describing: d.rueck))")
        #expect(d.angebote.contains(.rueckNachtragen(nr: 1)), "\(d.angebote)")
        #expect(w.inhalt(w.zielPfad) == w.original)
        try ausfuehrenWA(w, .rueckNachtragen(nr: 1))
        #expect(try WA.analysiere(w.journalURL, fs: w.ds, volumes: w.vol).offene.isEmpty)
        #expect(ausgang(try rueck(w)) == .uebersprungen(.schonZurueck))
    }

    @Test("Tabelle 10.4 neue Begleitdatei: im Papierkorb, Journal weiß es nicht → nachtragen oder zurückholen")
    func tabelleBegleitNeu() throws {
        let w = try absturz(.neu, vor: false, bei: "papierkorb")
        let d = try befund(w)
        #expect(d.rueck == .zurueckgenommen, "\(String(describing: d.rueck))")
        #expect(d.angebote.contains(.rueckNachtragen(nr: 1)) && d.angebote.contains(.rueckAusPapierkorbHolen(nr: 1)), "\(d.angebote)")
        try ausfuehrenWA(w, .rueckNachtragen(nr: 1))
        #expect(!w.gibtEs(w.zielPfad))
        #expect(imPapierkorb(w).contains { $0.hasSuffix(FakeWerkzeug.marke) })
    }

    @Test("Ein offenes Rückgängig blockiert einen neuen Lauf auf demselben Ziel (unaufgelöste Ziele)")
    func offenesBlockiert() throws {
        let w = try absturz(.ersetzenKlon, vor: false, bei: "papierkorb")
        let ziele = WA.unaufgeloesteZiele(w.journalInhalt)
        #expect(ziele.contains { $0.text == w.zielPfad }, "\(ziele)")
        // und Rückgängig selbst überspringt bis zur Auflösung
        #expect(ausgang(try rueck(w)) == .uebersprungen(.unterbrochen))
    }

    // MARK: Vorab (b): Wiederanlauf „Zurücktauschen“ bei fremder Datei unter W

    @Test("Vorab (b): Dritter ersetzt das Ziel vor dem Swap, Absturz nach dem Swap → Wiederanlauf bietet „Zurücktauschen“, nichts geht verloren")
    func zurueckTauschenFremdUnterW() throws {
        let w = try PWelt(.swapKlon)
        let d = try w.planDatei()
        let pfad = w.bildPfad, frisch = w.b.p("fremd-neu")
        let fremd = "FREMD-DRITTER"
        w.ds.hookVor["tauschen"] = {
            try? Data(fremd.utf8).write(to: URL(fileURLWithPath: frisch))
            _ = rename(frisch, pfad)
        }
        // Absturz **nach** dem ersten Tausch (im Fenster zwischen Tausch und Rück-Tausch)
        w.ds.absturzNach = (try? { () -> Int in
            let b = try PWelt(.swapKlon)
            _ = try b.lauf()
            return (b.ds.namen.firstIndex(of: "tauschen") ?? 0) + 1
        }()) ?? 0
        do { _ = try w.pipeline(d).ausfuehren(); Issue.record("kein Absturz") } catch is Commander.SimulierterAbsturz {}
        w.ds.zuruecksetzen(); w.ds.hookVor = [:]
        let b = try WA.analysiere(w.journalURL, fs: w.ds, volumes: w.vol)
        let datei = try #require(b.dateien.first { $0.nr == 1 })
        #expect(datei.angebote.contains(.zurueckTauschen(nr: 1)), "\(datei.status) \(datei.angebote)")
        #expect(datei.unterWIstFremd || datei.status != .fertig)
        let o = w.b.p("journal/sperre-wa")
        try FileManager.default.createDirectory(atPath: o, withIntermediateDirectories: true)
        _ = try WA.fuehreAus(.aktion(.zurueckTauschen(nr: 1)), journal: w.journalURL, fs: w.ds, volumes: w.vol, sperreOrdner: URL(fileURLWithPath: o))
        let alle = w.alleDateien().map(\.inhalt)
        #expect(alle.contains(fremd), "die fremde Fassung geht nie verloren")
        #expect(alle.contains { $0.hasSuffix(FakeWerkzeug.marke) }, "unsere Arbeitskopie bleibt erhalten: \(w.alleDateien().map { $0.pfad.replacingOccurrences(of: w.b.pfad, with: "") + "=" + $0.inhalt.prefix(30) })")
        #expect(!w.ds.namen.contains("endgueltig") && !w.ds.namen.contains("zwischendateiEntfernen"))
    }
}
