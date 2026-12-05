import Testing
import Foundation
import Darwin
@testable import Ordnerwerk

/// Journal, Sperre, Papierkorb-Primitive, Zwischendateien (ENTWURF 10.13, Schritt S).
@Suite struct CommanderSJournalTests {
    // MARK: Journal-Format

    @Test func rundlaufUndAnhaengen() throws {
        let senke = SpeicherSenke()
        let w = Commander.JournalSchreiber(senke: senke)
        var kopf = Commander.JournalZeile(t: "kopf"); kopf.version = 1; kopf.aktion = "kopieren"
        try w.fest(kopf)
        var a = Commander.JournalZeile(t: "absicht")
        a.nr = 1; a.s = "tmp"; a.pfade = ["tmp": Commander.Pfad("/x/ä")]
        a.stats = ["q": Commander.Kennung(art: 1, groesse: 3, mtimeNs: 5, inode: 7, geraet: 9)]
        try w.fest(a)
        try w.lose({ var f = Commander.JournalZeile(t: "fertig"); f.nr = 1; f.s = "tmp"; return f }())
        let j = Commander.Journal.lesen(senke.daten)
        #expect(j.kopf?.aktion == "kopieren")
        #expect(j.zeilen.count == 2)
        #expect(j.zeilen[0].pfade?["tmp"] == Commander.Pfad("/x/ä"))
        #expect(j.zeilen[0].stats?["q"]?.inode == 7)
        #expect(!j.abgeschnitten && !j.beschaedigt && !j.hatEnde)
        // Weiter anhängen auf einer echten Datei: zweiter Schreiber auf derselben Datei ergänzt, schreibt nichts neu.
        let w2 = try SWelt()
        let url = w2.journal.appendingPathComponent("t.jsonl")
        let s1 = try Commander.DateiJournalSenke(url: url)
        try Commander.JournalSchreiber(senke: s1).fest(kopf)
        let s2 = try Commander.DateiJournalSenke(vorhandene: url)
        try Commander.JournalSchreiber(senke: s2).fest(a)
        let j2 = try Commander.Journal.lesen(url: url)
        #expect(j2.kopf != nil && j2.zeilen.count == 1)
    }

    @Test func absichtWirdVorDemSchrittMitFullSyncGeschrieben() throws {
        let w = try SWelt()
        try w.datei("src/a.txt")
        let senke = SpeicherSenke()
        let p = try w.plan(.kopieren, quellen: [w.b.p("src/a.txt")], ziel: w.dst)
        let t = try #require(p.bestaetigen(angezeigteAnzahl: p.anzahl))
        // Beim Anlegen der Zwischendatei muss die Absicht schon gesynct sein: kopf + absicht = mindestens 2 Syncs.
        nonisolated(unsafe) var syncsBeiKopie = -1
        w.ds.hookVor["zwischendateiKopieren"] = { syncsBeiKopie = senke.syncs }
        _ = try w.ausfuehrer(senke: { _ in senke }).ausfuehren(p, bestaetigung: t)
        #expect(syncsBeiKopie >= 2)
        // Und die letzte Schreibaktion vor dem Kopieren war ein Sync.
        let ev = senke.ereignisse
        #expect(ev.last == "sync")
    }

    @Test func journalSchreibfehlerBeiKopfVerhindertJedenSchritt() throws {
        let w = try SWelt()
        try w.datei("src/a.txt")
        let senke = SpeicherSenke(); senke.fehlerAbAnhaengen = 1
        let p = try w.plan(.kopieren, quellen: [w.b.p("src/a.txt")], ziel: w.dst)
        let t = try #require(p.bestaetigen(angezeigteAnzahl: p.anzahl))
        #expect(throws: Commander.JournalFehler.self) { try w.ausfuehrer(senke: { _ in senke }).ausfuehren(p, bestaetigung: t) }
        #expect(w.ds.anzahlSchritte == 0)
        #expect((try? FileManager.default.contentsOfDirectory(atPath: w.dst))?.isEmpty == true)
    }

    @Test func journalSchreibfehlerBeiAbsichtVerhindertVeraendernde() throws {
        let w = try SWelt()
        try w.datei("src/a.txt")
        try w.datei("src/b.txt")
        let senke = SpeicherSenke(); senke.fehlerAbAnhaengen = 2        // Kopf geht, die erste Absicht nicht
        let p = try w.plan(.kopieren, quellen: [w.b.p("src/a.txt"), w.b.p("src/b.txt")], ziel: w.dst)
        let t = try #require(p.bestaetigen(angezeigteAnzahl: p.anzahl))
        let b = try w.ausfuehrer(senke: { _ in senke }).ausfuehren(p, bestaetigung: t)
        #expect(b.ende == .fehler)
        #expect(w.ds.anzahlSchritte == 0)          // kein einziger verändernder Aufruf
        #expect((try? FileManager.default.contentsOfDirectory(atPath: w.dst))?.isEmpty == true)
    }

    @Test func syncFehlerDesJournalsStopptAuch() throws {
        let w = try SWelt()
        try w.datei("src/a.txt")
        let senke = SpeicherSenke(); senke.fehlerBeiSync = true
        let p = try w.plan(.kopieren, quellen: [w.b.p("src/a.txt")], ziel: w.dst)
        let t = try #require(p.bestaetigen(angezeigteAnzahl: p.anzahl))
        #expect(throws: Commander.JournalFehler.self) { try w.ausfuehrer(senke: { _ in senke }).ausfuehren(p, bestaetigung: t) }
        #expect(w.ds.anzahlSchritte == 0)
    }

    @Test func abgeschnittenesEndeUndBeschaedigungInDerMitte() throws {
        let senke = SpeicherSenke()
        let w = Commander.JournalSchreiber(senke: senke)
        try w.fest(Commander.JournalZeile(t: "kopf"))
        for i in 1...3 { var z = Commander.JournalZeile(t: "absicht"); z.nr = i; z.s = "tmp"; try w.fest(z) }
        let voll = senke.daten
        // Halb geschriebene letzte Zeile (Absturz mitten im write): ignoriert, davor alles lesbar.
        let halb = voll.prefix(voll.count - 9)
        var j = Commander.Journal.lesen(Data(halb))
        #expect(j.abgeschnitten && !j.beschaedigt)
        #expect(j.zeilen.count == 2)
        // Vollständige, aber unlesbare letzte Zeile am Dateiende: ebenfalls nur „abgeschnitten“.
        j = Commander.Journal.lesen(voll + Data("{kaputt\n".utf8))
        #expect(j.abgeschnitten && !j.beschaedigt && j.zeilen.count == 3)
        // Unlesbare Zeile mitten in der Datei: beschädigt, der Rest wird nicht gelesen.
        var zeilen = String(decoding: voll, as: UTF8.self).split(separator: "\n").map(String.init)
        zeilen.insert("{kaputt", at: 2)
        j = Commander.Journal.lesen(Data((zeilen.joined(separator: "\n") + "\n").utf8))
        #expect(j.beschaedigt)
        #expect(j.zeilen.count == 1)
    }

    @Test func pfadeWerdenAlsRohbytesVerzeichnet() throws {
        // APFS lehnt ungültiges UTF-8 in Namen ab (EILSEQ); die Rohbytes-Treue des Journals prüfen wir daher am Format selbst.
        let roh: [UInt8] = [0x66, 0xE9, 0x2e, 0x74, 0x78, 0x74]
        var z = Commander.JournalZeile(t: "absicht")
        z.pfade = ["ziel": Commander.Pfad("/x").anhaengen(roh)]
        let senke = SpeicherSenke()
        try Commander.JournalSchreiber(senke: senke).fest(z)
        let j = Commander.Journal.lesen(senke.daten)
        #expect(j.zeilen.first?.pfade?["ziel"]?.name == roh)
        // Ein NFD-Name bleibt auf der Platte und im Journal NFD, nichts wird zu NFC umgebaut.
        let w = try SWelt()
        let nfdName = "e\u{301}.txt"
        try w.datei("src/" + nfdName, "nfd")
        let p = try w.plan(.kopieren, quellen: [w.b.p("src/" + nfdName)], ziel: w.dst)
        #expect(p.zuege.count == 1)
        let b = try w.lauf(p)
        #expect(b.ende == .fertig)
        let jl = try #require(w.letztesJournal())
        let ziele = jl.zeilen.filter { $0.t == "absicht" && $0.s == "einsetzen" }.compactMap { $0.pfade?["ziel"] }
        #expect(ziele.contains { $0.name == Array(nfdName.utf8) })
        let namen = (try? FileManager.default.contentsOfDirectory(atPath: w.dst)) ?? []
        #expect(namen.contains { Array($0.utf8) == Array(nfdName.utf8) })
    }

    @Test func volumeUUIDStehtImJournal() throws {
        let w = try SWelt()
        try w.datei("src/a.txt")
        _ = try w.lauf(try w.plan(.kopieren, quellen: [w.b.p("src/a.txt")], ziel: w.dst))
        let j = try #require(w.letztesJournal())
        let fertig = try #require(j.zeilen.first { $0.t == "fertig" && $0.s == "einsetzen" })
        #expect(fertig.stat?.volumeUUID == "UUID-A")
        #expect(fertig.stat?.mountpunkt == w.b.pfad)
    }

    // MARK: Sperre

    @Test func zweiterVeraendernderLaufWirdAbgewiesenWennDieSperreGehaltenWird() throws {
        let w = try SWelt()
        try w.datei("src/a.txt")
        let sperre = try CommanderSperre.nehmen(in: w.journal)
        let p = try w.plan(.kopieren, quellen: [w.b.p("src/a.txt")], ziel: w.dst)
        let t = try #require(p.bestaetigen(angezeigteAnzahl: p.anzahl))
        #expect(throws: CommanderSperre.Fehler.laeuftSchon) { try w.ausfuehrer().ausfuehren(p, bestaetigung: t) }
        #expect(w.ds.anzahlSchritte == 0)
        sperre.freigeben()
        // Nach der Freigabe läuft derselbe Plan mit einem frischen Token.
        let t2 = try #require(p.bestaetigen(angezeigteAnzahl: p.anzahl))
        _ = try w.ausfuehrer().ausfuehren(p, bestaetigung: t2)
        #expect(w.lies(w.b.p("dst/a.txt")) != nil)
    }

    @Test func sperreIstNachProzessendeFrei() throws {
        let w = try SWelt()
        try w.ordner("journal")
        let lock = w.journal.appendingPathComponent(CommanderSperre.dateiname).path
        // Ein Kindprozess hält die Sperre (perl: flock) und wird beendet; danach ist sie frei.
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        p.arguments = ["-e", "use Fcntl qw(:flock); open(F, '>>', $ARGV[0]) or die; flock(F, LOCK_EX) or die; print \"ok\\n\"; $|=1; sleep 30;", lock]
        let aus = Pipe(); p.standardOutput = aus
        try p.run()
        defer { if p.isRunning { p.terminate() } }
        let erste = aus.fileHandleForReading.availableData
        #expect(String(decoding: erste, as: UTF8.self).hasPrefix("ok"))
        #expect(throws: CommanderSperre.Fehler.laeuftSchon) { try CommanderSperre.nehmen(in: w.journal) }
        p.terminate(); p.waitUntilExit()
        let s = try CommanderSperre.nehmen(in: w.journal)
        s.freigeben()
    }

    // MARK: Papierkorb-Primitive

    @Test func weglegenMeldetOrtUndLegtNichtsWegBeiFehler() throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "inhalt")
        let q = Commander.Pfad(w.b.p("src/a.txt"))
        let k = try #require(try w.ds.kennung(q))
        // Fehler im Papierkorb: nichts wird gelöscht, Datei bleibt.
        w.ds.fehlerBei["papierkorb"] = Commander.DateiFehler.sys(EPERM)
        #expect(throws: CommanderPapierkorb.Fehler.verweigert(EPERM)) { try CommanderPapierkorb.weglegen(q, erwartet: k, fs: w.ds, volumes: w.vol) }
        #expect(w.lies(q.text) == "inhalt")
        w.ds.fehlerBei = [:]
        // Erfolg: Ort gesetzt, Datei dort, Quelle weg, Inode gleich.
        let gw = try CommanderPapierkorb.weglegen(q, erwartet: k, fs: w.ds, volumes: w.vol)
        #expect(w.lies(gw.ort.text) == "inhalt")
        #expect(!w.gibtEs(q.text))
        #expect(gw.kennung.inode == k.inode)
    }

    @Test func weglegenOhneErgebnisIstUnklarUndDieDateiBleibtIrgendwoErhalten() throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "inhalt")
        let q = Commander.Pfad(w.b.p("src/a.txt"))
        let k = try #require(try w.ds.kennung(q))
        w.ds.papierkorbOhneErgebnis = true
        #expect(throws: CommanderPapierkorb.Fehler.ergebnisUnklar) { try CommanderPapierkorb.weglegen(q, erwartet: k, fs: w.ds, volumes: w.vol) }
        #expect(w.inhaltErhalten().isEmpty)
    }

    @Test func weglegenPruftIdentitaetVorherUndVerweigertVolumeOhnePapierkorb() throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "inhalt")
        let q = Commander.Pfad(w.b.p("src/a.txt"))
        var k = try #require(try w.ds.kennung(q))
        k.inode += 1                                   // „ein anderes Objekt“
        #expect(throws: CommanderPapierkorb.Fehler.quelleGeaendert) { try CommanderPapierkorb.weglegen(q, erwartet: k, fs: w.ds, volumes: w.vol) }
        k.inode -= 1
        w.vol.aendere(0) { $0.papierkorb = .nein }
        #expect(throws: CommanderPapierkorb.Fehler.keinPapierkorb) { try CommanderPapierkorb.weglegen(q, erwartet: k, fs: w.ds, volumes: w.vol) }
        #expect(w.ds.anzahlSchritte == 0)              // es wurde gar nichts versucht, nie Löschen als Ausweg
        #expect(w.lies(q.text) == "inhalt")
        w.vol.aendere(0) { $0.papierkorb = .ja; $0.nurLesen = true }
        #expect(throws: CommanderPapierkorb.Fehler.keinPapierkorb) { try CommanderPapierkorb.weglegen(q, erwartet: k, fs: w.ds, volumes: w.vol) }
    }

    @Test func symlinkWirdSelbstWeggelegtNieSeinZiel() throws {
        let w = try SWelt()
        try w.datei("src/ziel/wichtig.txt", "wichtig")
        try w.b.link("src/link", auf: w.b.p("src/ziel"))
        let q = Commander.Pfad(w.b.p("src/link"))
        let k = try #require(try w.ds.kennung(q))
        #expect(k.artWert == .symlink)
        let gw = try CommanderPapierkorb.weglegen(q, erwartet: k, fs: w.ds, volumes: w.vol)
        #expect(gw.kennung.artWert == .symlink)
        #expect(w.lies(w.b.p("src/ziel/wichtig.txt")) == "wichtig")
        #expect(!w.gibtEs(q.text))
    }

    @Test func echtesTrashItemLegtEinenLinkNichtsWeniger() throws {
        // Der echte `trashItem`-Aufruf des Systems: Ein Link auf einen Ordner geht als Link weg, der Ordner bleibt.
        // Dafür landet ein Testlink im Papierkorb des Nutzers; er wird danach genau wieder entfernt (nur dieser Link).
        let w = try SWelt()
        try w.datei("src/ziel/wichtig.txt", "wichtig")
        let name = "ordnerwerk-test-\(UUID().uuidString)"
        try w.b.link("src/" + name, auf: w.b.p("src/ziel"))
        let ort: Commander.Pfad
        do { ort = try SystemDateisystem().papierkorb(Commander.Pfad(w.b.p("src/" + name))) }
        catch { return }                           // kein Papierkorb in dieser Umgebung: nichts zu prüfen
        defer { if ort.name.starts(with: Commander.rohbytes("ordnerwerk-test-")) { try? FileManager.default.removeItem(atPath: ort.text) } }
        #expect(!w.gibtEs(w.b.p("src/" + name)))
        #expect(w.lies(w.b.p("src/ziel/wichtig.txt")) == "wichtig")
        var s = stat()
        #expect(lstat(ort.text, &s) == 0 && s.st_mode & S_IFMT == S_IFLNK)
    }

    @Test func inodeSucheFindetEintragUnterAnderemNamenImPapierkorb() throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "inhalt")
        let q = Commander.Pfad(w.b.p("src/a.txt"))
        let k = try #require(try w.ds.kennung(q))
        let gw = try CommanderPapierkorb.weglegen(q, erwartet: k, fs: w.ds, volumes: w.vol)
        // Der Nutzer benennt die Datei im Papierkorb um: der gemerkte Ort stimmt nicht mehr, die Inode schon.
        let neu = w.ds.papierkorbPfad.anhaengen("umbenannt.txt")
        try w.ds.echt.umbenennen(von: gw.ort, nach: neu, modus: .exklusiv, elternVon: nil, elternNach: nil)
        let r = CommanderPapierkorb.suchen(kennung: k, name: q.name, gemerkt: gw.ort, aufVolume: q.eltern, dauerhafteIDs: true, fs: w.ds)
        #expect(r == .gefunden(neu))
        // Leerer Papierkorb: nicht gefunden, kein Raten.
        try FileManager.default.removeItem(atPath: neu.text)
        #expect(CommanderPapierkorb.suchen(kennung: k, name: q.name, gemerkt: gw.ort, aufVolume: q.eltern, dauerhafteIDs: true, fs: w.ds) == .nichtGefunden)
    }

    @Test func ohneDauerhafteIDsNurEindeutigeTreffer() throws {
        let w = try SWelt()
        let k = Commander.Kennung(art: Commander.Art.datei.rawValue, groesse: 6, mtimeNs: 0, inode: 1, geraet: 1)
        // Zwei gleiche Kandidaten (Name, Größe, Zeit) im Papierkorb: „nicht eindeutig“, nichts tun.
        for n in ["x.txt", "x 2.txt"] {
            let p = w.b.p("trash/" + n)
            try Data("123456".utf8).write(to: URL(fileURLWithPath: p))
            var t = timeval(tv_sec: 0, tv_usec: 0)
            var tv = [t, t]; _ = utimes(p, &tv); t = tv[0]
        }
        #expect(CommanderPapierkorb.suchen(kennung: k, name: Commander.rohbytes("x.txt"), gemerkt: nil, aufVolume: Commander.Pfad(w.src),
                                           dauerhafteIDs: false, fs: w.ds) == .nichtEindeutig)
        try FileManager.default.removeItem(atPath: w.b.p("trash/x 2.txt"))
        #expect(CommanderPapierkorb.suchen(kennung: k, name: Commander.rohbytes("x.txt"), gemerkt: nil, aufVolume: Commander.Pfad(w.src),
                                           dauerhafteIDs: false, fs: w.ds) == .gefunden(Commander.Pfad(w.b.p("trash/x.txt"))))
    }

    @Test func rueckholenUeberschreibtNie() throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "alt")
        let q = Commander.Pfad(w.b.p("src/a.txt"))
        let k = try #require(try w.ds.kennung(q))
        let gw = try CommanderPapierkorb.weglegen(q, erwartet: k, fs: w.ds, volumes: w.vol)
        try w.datei("src/a.txt", "neu belegt")
        #expect(throws: CommanderPapierkorb.Fehler.zielBelegt) { try CommanderPapierkorb.zurueckholen(von: gw.ort, nach: q, erwartet: k, fs: w.ds, volumes: w.vol) }
        #expect(w.lies(q.text) == "neu belegt")
        #expect(w.lies(gw.ort.text) == "alt")
        try FileManager.default.removeItem(atPath: q.text)
        try CommanderPapierkorb.zurueckholen(von: gw.ort, nach: q, erwartet: k, fs: w.ds, volumes: w.vol)
        #expect(w.lies(q.text) == "alt")
        // Fehlender Zielordner: Fehler statt stillem Anlegen.
        let gw2 = try CommanderPapierkorb.weglegen(q, erwartet: k, fs: w.ds, volumes: w.vol)
        #expect(throws: CommanderPapierkorb.Fehler.zielOrdnerFehlt) {
            try CommanderPapierkorb.zurueckholen(von: gw2.ort, nach: Commander.Pfad(w.b.p("nirgends/a.txt")), erwartet: k, fs: w.ds, volumes: w.vol)
        }
    }

    // MARK: Zwischendatei und unlink

    @Test func zwischennameBrauchtPraefixUndVolleUUID() {
        #expect(Commander.istZwischenname(Commander.neuerZwischenname()))
        #expect(!Commander.istZwischenname(Commander.rohbytes(".ordnerwerk-tmp-abc")))
        #expect(!Commander.istZwischenname(Commander.rohbytes(".ordnerwerk-tmp-" + UUID().uuidString + "x")))
        #expect(!Commander.istZwischenname(Commander.rohbytes("ordnerwerk-tmp-" + UUID().uuidString)))
        #expect(!Commander.istZwischenname(Commander.rohbytes("Urlaub.txt")))
    }

    @Test func fremdeDateiMitAehnlichemNamenBleibtBeiAbbruchDerKopie() throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "inhalt")
        let fremd = ".ordnerwerk-tmp-" + UUID().uuidString          // gültiger Name, aber nicht aus diesem Lauf
        try w.datei("dst/" + fremd, "fremd")
        let aehnlich = ".ordnerwerk-tmp-nicht-meins"
        try w.datei("dst/" + aehnlich, "aehnlich")
        // Quelle ändert sich während der Kopie: Zwischendatei wird verworfen, fremde Dateien bleiben.
        let quelle = w.b.p("src/a.txt")
        w.ds.hookNach["zwischendateiKopieren"] = { try? "geändert und länger".write(toFile: quelle, atomically: false, encoding: .utf8) }
        let b = try w.lauf(try w.plan(.kopieren, quellen: [quelle], ziel: w.dst))
        #expect(b.ergebnisse.values.contains { if case .uebersprungen = $0 { true } else { false } })
        #expect(!w.gibtEs(w.b.p("dst/a.txt")))
        #expect(w.lies(w.b.p("dst/" + fremd)) == "fremd")
        #expect(w.lies(w.b.p("dst/" + aehnlich)) == "aehnlich")
        let namen = (try? FileManager.default.contentsOfDirectory(atPath: w.dst)) ?? []
        #expect(Set(namen) == [fremd, aehnlich])                    // die eigene Zwischendatei ist weg
        #expect(w.ds.namen.contains("zwischendateiEntfernen"))
    }

    @Test func inodeWechselVerhindertUnlink() throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "inhalt")
        let quelle = w.b.p("src/a.txt")
        // Nach dem Kopieren wird die Zwischendatei durch eine andere Datei gleichen Namens ersetzt (neuer Inode),
        // und die Quelle ändert sich, damit der Lauf verwerfen will. Es darf nichts entfernt werden.
        nonisolated(unsafe) var tmpPfad: String?
        let dst = w.dst
        w.ds.hookNach["zwischendateiKopieren"] = {
            let namen = (try? FileManager.default.contentsOfDirectory(atPath: dst)) ?? []
            guard let n = namen.first(where: { $0.hasPrefix(Commander.zwischenPraefix) }) else { return }
            let p = dst + "/" + n
            tmpPfad = p
            try? FileManager.default.removeItem(atPath: p)
            try? "fremder inhalt".write(toFile: p, atomically: false, encoding: .utf8)
            try? "geändert und länger".write(toFile: quelle, atomically: false, encoding: .utf8)
        }
        let b = try w.lauf(try w.plan(.kopieren, quellen: [quelle], ziel: w.dst))
        let p = try #require(tmpPfad)
        #expect(w.lies(p) == "fremder inhalt")          // nicht angefasst
        #expect(b.reste.map(\.text) == [p])
        #expect(!w.ds.namen.contains("zwischendateiEntfernen"))
    }

    @Test func zwischendateiEntfernenPruftArtUndInodeAmDateisystem() throws {
        let w = try SWelt()
        try w.datei("dst/x.txt", "x")
        let p = Commander.Pfad(w.b.p("dst/x.txt"))
        var k = try #require(try w.ds.kennung(p))
        k.inode += 1
        #expect(throws: Commander.DateiFehler.self) { try SystemDateisystem().zwischendateiEntfernen(p, erwartet: k) }
        #expect(w.lies(p.text) == "x")
        // Ein Ordner wird nie entfernt.
        try w.ordner("dst/o")
        let o = Commander.Pfad(w.b.p("dst/o"))
        let ok = try #require(try w.ds.kennung(o))
        #expect(throws: Commander.DateiFehler.self) { try SystemDateisystem().zwischendateiEntfernen(o, erwartet: ok) }
        #expect(w.gibtEs(o.text))
    }
}
