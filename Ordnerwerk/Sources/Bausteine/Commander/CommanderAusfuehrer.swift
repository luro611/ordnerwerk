import Foundation
import Darwin

/// Führt einen bestätigten Plan aus (ENTWURF 10.1–10.4, 10.7, 10.15). **Schritt S: nur Logik, keine Taste und keine
/// Oberfläche löst etwas aus.** Jeder verändernde Schritt steht vorher als `absicht` auf Platte (`F_FULLFSYNC`); kann das
/// Journal nicht geschrieben werden, geschieht nichts. Nichts wird endgültig gelöscht, außer den eigenen Zwischendateien
/// dieses Laufs (Präfix, UUID, Inode, `unlinkat`, 10.4).
struct CommanderAusfuehrer: Sendable {
    struct Optionen: Sendable {
        /// Ersetzen (Lutz E2): ab Schritt 5b an (Tests schalten es zum Prüfen der Sperre aus).
        var ersetzenErlaubt = Commander.Schalter.ersetzenFreigeschaltet
        var abbruch: @Sendable () -> Bool = { false }
        /// Tests setzen hier eine eigene Senke (Schreibfehler, Sync-Beobachtung).
        var senke: (@Sendable (URL) throws -> Commander.JournalSenke)? = nil
        var fortschritt: (@Sendable (_ erledigt: Int, _ gesamt: Int) -> Void)? = nil
        /// Ausführlicher Fortschritt (Einträge, Bytes, aktueller Name), höchstens zehnmal je Sekunde und am Ende.
        var detail: (@Sendable (Fortschritt) -> Void)? = nil
        /// Sperre nicht nehmen (nur wenn der Aufrufer sie schon hält).
        var sperreSchon = false
    }

    /// Fortschritt eines Kopierlaufs: Einträge (Dateien und Links) und Bytes, auch innerhalb einer großen Datei.
    struct Fortschritt: Sendable, Equatable {
        var eintraegeErledigt = 0
        var eintraegeGesamt = 0
        var bytesErledigt: Int64 = 0
        var bytesGesamt: Int64 = 0
        var aktuell = ""

        /// Ein Zug zählt als Eintrag, wenn er Daten kopiert oder (Verschieben auf demselben Volume) umbenennt.
        static func zaehltAlsEintrag(_ art: Commander.ZugArt) -> Bool { art == .kopieren || art == .linkKopieren || art == .verschiebenGleich || art == .papierkorb }

        /// Startstand eines Laufs (Gesamtzahlen aus dem Plan).
        static func anfang(_ plan: Commander.Plan) -> Fortschritt {
            var f = Fortschritt()
            for z in plan.zuege where zaehltAlsEintrag(z.art) {
                f.eintraegeGesamt += 1
                if z.art != .verschiebenGleich, z.art != .papierkorb, z.entscheidung != .ueberspringen { f.bytesGesamt += z.quellKennung?.groesse ?? 0 }
            }
            return f
        }
    }

    enum ZugErgebnis: Equatable, Sendable {
        case erledigt
        case identisch                 // am Ziel schon da und per Prüfsumme gleich
        case uebersprungen(String)
        case fehler(String)
        case nichtAusgefuehrt
    }

    enum Ende: String, Sendable { case fertig, abgebrochen, fehler }

    struct Bericht: Sendable {
        var ergebnisse: [Int: ZugErgebnis] = [:]
        var ende: Ende = .fertig
        var journal: URL
        var attributeNichtGesetzt = 0
        /// Zwischendateien, die nicht entfernt werden konnten (bleiben für den Wiederanlauf liegen).
        var reste: [Commander.Pfad] = []
        /// Je Wurzel: warum die Quelle beim Verschieben stehen blieb.
        var quelleBleibt: [Int: String] = [:]
        /// Papierkorb der Quelle: `wurzel → Ort`.
        var quelleImPapierkorb: [Int: Commander.Pfad] = [:]
        /// Quellen, die endgültig gelöscht wurden (kein Papierkorb auf dem Laufwerk): nicht rückgängig zu machen.
        var quelleEndgueltig = 0
        var erledigtVonGesamt: (Int, Int) = (0, 0)
        /// Das Journal blieb ohne `ende` (Ersetzen unvollständig): beim nächsten Start erscheint die Aktion als unterbrochen.
        var journalOffen = false
    }

    enum Fehler: Error, Equatable, Sendable {
        case planFehlerhaft
        case tokenUngueltig
        case ersetzenGesperrt
    }

    var fs: CommanderDateisystem
    var volumes: VolumeAuskunft
    var journalOrdner: URL
    var optionen = Optionen()

    init(fs: CommanderDateisystem, volumes: VolumeAuskunft, journalOrdner: URL, optionen: Optionen = Optionen()) {
        self.fs = fs; self.volumes = volumes; self.journalOrdner = journalOrdner; self.optionen = optionen
    }

    func ausfuehren(_ plan: Commander.Plan, bestaetigung: Commander.Bestaetigung) throws -> Bericht {
        guard plan.fehler.isEmpty, !plan.zuege.isEmpty else { throw Fehler.planFehlerhaft }
        guard plan.hash == Commander.Plan.berechneHash(plan), bestaetigung.verbrauchen(fuer: plan.hash) else { throw Fehler.tokenUngueltig }
        if !optionen.ersetzenErlaubt, plan.zuege.contains(where: { $0.entscheidung == .ersetzen }) { throw Fehler.ersetzenGesperrt }

        let sperre = optionen.sperreSchon ? nil : try CommanderSperre.nehmen(in: journalOrdner)
        let aktivitaet = CommanderAktivitaet("Ordnerwerk Commander")
        defer { withExtendedLifetime((sperre, aktivitaet)) {} }

        let id = UUID()
        let url = journalOrdner.appendingPathComponent(Commander.Journal.dateiname(id))
        let senke = try optionen.senke?(url) ?? Commander.DateiJournalSenke(url: url)
        let journal = Commander.JournalSchreiber(senke: senke)
        var kopf = Commander.JournalZeile(t: "kopf")
        kopf.version = Commander.Journal.version
        kopf.aktion = plan.aktion.rawValue
        kopf.start = ISO8601DateFormatter().string(from: Date())
        kopf.planHash = plan.hash
        kopf.quellwurzel = plan.quellen.first
        kopf.zielwurzel = plan.zielordner
        try journal.fest(kopf)     // scheitert das, ist noch nichts passiert

        let lauf = Lauf(plan: plan, fs: fs, volumes: volumes, optionen: optionen, journal: journal, url: url)
        return try lauf.start()
    }

    // MARK: Lauf

    private final class Lauf: @unchecked Sendable {
        let plan: Commander.Plan
        let fs: CommanderDateisystem
        let volumes: VolumeAuskunft
        let o: Optionen
        let journal: Commander.JournalSchreiber
        var bericht: Bericht
        let cache = CommanderIdentitaet.VolumeCache()
        /// Zwischendateien dieses Laufs (nicht nur der Name zählt, 10.4 Punkt 2).
        var eigeneTmp: Set<Commander.Pfad> = []
        /// Kennung (Inode, Gerät) der Zwischendatei, sobald das Journal sie kennt.
        var tmpKennung: [Commander.Pfad: Commander.Kennung] = [:]
        var erzeugteOrdner: [Commander.Pfad: Commander.Kennung] = [:]
        var unsauber: [Int: String] = [:]
        /// Ersetzen hat die alte Datei schon in den Papierkorb gelegt, die neue aber noch nicht auf den Zielnamen gesetzt
        /// (oder es steht aus, ob das gelang). Solange das gilt, bekommt das Journal **kein** `ende`: der Wiederanlauf muss
        /// den Zustand „halb“ beim nächsten Start zeigen können (10.2). Je Zug gemerkt: ein späterer, gelungener Zug darf
        /// ein offenes Ersetzen eines früheren Zuges nicht als erledigt erscheinen lassen.
        var ersetzenOffen: Set<Int> = []
        var fort = Fortschritt()
        var bytesFertig: Int64 = 0
        var letzteMeldung = Date.distantPast

        init(plan: Commander.Plan, fs: CommanderDateisystem, volumes: VolumeAuskunft, optionen: Optionen,
             journal: Commander.JournalSchreiber, url: URL) {
            self.plan = plan; self.fs = fs; self.volumes = volumes; self.o = optionen; self.journal = journal
            bericht = Bericht(journal: url)
            fort = Fortschritt.anfang(plan)
        }

        /// Bytes innerhalb der laufenden Datei (aus dem Kopier-Rückruf).
        func dateiBytes(_ b: Int64) {
            fort.bytesErledigt = bytesFertig + b
            melde(erzwingen: false)
        }

        func melde(erzwingen: Bool) {
            guard let d = o.detail else { return }
            let jetzt = Date()
            guard erzwingen || jetzt.timeIntervalSince(letzteMeldung) >= 0.1 else { return }
            letzteMeldung = jetzt
            d(fort)
        }

        // MARK: Hauptschleife

        func start() throws -> Bericht {
            let gesamt = plan.zuege.count
            var ende = Ende.fertig
            var erledigt = 0
            for z in plan.zuege {
                if o.abbruch() {
                    ende = .abgebrochen
                    for rest in plan.zuege where bericht.ergebnisse[rest.nr] == nil { bericht.ergebnisse[rest.nr] = .nichtAusgefuehrt }
                    break
                }
                if Fortschritt.zaehltAlsEintrag(z.art) {
                    fort.aktuell = String(decoding: z.quelle?.name ?? [], as: UTF8.self)
                    melde(erzwingen: false)
                }
                do {
                    let r = try ausfuehren(z)
                    bericht.ergebnisse[z.nr] = r
                    bewerte(z, r)
                    if Fortschritt.zaehltAlsEintrag(z.art) {
                        fort.eintraegeErledigt += 1
                        if (r == .erledigt || r == .identisch) && z.art != .verschiebenGleich && z.art != .papierkorb { bytesFertig += z.quellKennung?.groesse ?? 0 }
                        fort.bytesErledigt = bytesFertig
                        melde(erzwingen: false)
                    }
                } catch let a as Commander.SimulierterAbsturz {
                    throw a                                   // Prozess „stirbt“: nichts mehr aufräumen oder schreiben
                } catch is Commander.JournalFehler {
                    bericht.ergebnisse[z.nr] = .fehler("Journal nicht beschreibbar")
                    ende = .fehler
                    break
                } catch Commander.DateiFehler.abgebrochen {
                    bericht.ergebnisse[z.nr] = .uebersprungen("abgebrochen")
                    ende = .abgebrochen
                    break
                } catch let e as Commander.DateiFehler {
                    bericht.ergebnisse[z.nr] = .fehler("\(e)")
                    unsauber[z.wurzel] = unsauber[z.wurzel] ?? "Fehler"
                    try? journal.lose(zeile("fehler", z, grund: "\(e)"))
                    if istFatal(e) { ende = .fehler; break }
                } catch {
                    bericht.ergebnisse[z.nr] = .fehler("\(error)")
                    unsauber[z.wurzel] = unsauber[z.wurzel] ?? "Fehler"
                    try? journal.lose(zeile("fehler", z, grund: "\(error)"))
                }
                erledigt += 1
                o.fortschritt?(erledigt, gesamt)
            }
            // Jeder noch offene Zug gilt als nicht ausgeführt.
            for z in plan.zuege where bericht.ergebnisse[z.nr] == nil { bericht.ergebnisse[z.nr] = .nichtAusgefuehrt }
            bericht.ende = ende
            bericht.erledigtVonGesamt = (erledigt, gesamt)
            bericht.quelleBleibt = unsauber
            fort.bytesErledigt = bytesFertig
            melde(erzwingen: true)
            if !ersetzenOffen.isEmpty {
                // Kein `ende`: das Journal bleibt offen, der Wiederanlauf zeigt „Unterbrochene Aktion“ mit den zwei Wegen.
                bericht.ende = .fehler
                bericht.journalOffen = true
                return bericht
            }
            var z = Commander.JournalZeile(t: "ende")
            z.ergebnis = ende.rawValue
            do { try journal.fest(z) } catch { bericht.ende = .fehler }
            return bericht
        }

        func istFatal(_ e: Commander.DateiFehler) -> Bool {
            guard case .sys(let c) = e else { return false }
            return [ENOSPC, EDQUOT, EIO, ENXIO, ENODEV, ENOTCONN, ESTALE, ETIMEDOUT].contains(c)
        }

        /// Merkt sich, ob die Quelle einer Wurzel beim Verschieben über Volumes stehen bleiben muss (10.3 Phase C).
        func bewerte(_ z: Commander.Zug, _ r: ZugErgebnis) {
            switch (z.art, r) {
            case (.kopieren, .identisch), (.linkKopieren, .identisch):
                // E1: oberster Eintrag am Ziel schon da → Quelle bleibt. Innerhalb eines Ordners zählt es als erledigt (O8).
                if z.oberster { unsauber[z.wurzel] = unsauber[z.wurzel] ?? "Duplikat, Quelle nicht entfernt" }
            case (.kopieren, .erledigt), (.linkKopieren, .erledigt), (.ordnerAnlegen, .erledigt), (.ordnerAbschluss, .erledigt),
                 (.quelleEntfernen, _), (.quelleLeerRaeumen, _), (.verschiebenGleich, _), (.papierkorb, _), (.umbenennen, _):
                break
            case (.ordnerAbschluss, .uebersprungen):
                break
            default:
                if case .erledigt = r { break }
                unsauber[z.wurzel] = unsauber[z.wurzel] ?? "Eintrag nicht übertragen"
            }
        }

        // MARK: Journal-Hilfen

        func vol(_ k: Commander.Kennung, _ p: Commander.Pfad) -> Commander.Kennung {
            CommanderIdentitaet.mitVolume(k, bei: p, volumes: volumes, cache: cache)
        }

        func zeile(_ t: String, _ z: Commander.Zug, s: String? = nil, grund: String? = nil) -> Commander.JournalZeile {
            var l = Commander.JournalZeile(t: t)
            l.nr = z.nr; l.typ = z.art.rawValue; l.s = s; l.grund = grund; l.w = z.wurzel
            return l
        }

        /// Write-ahead: die Absicht steht auf Platte, **bevor** der Schritt geschieht.
        func absicht(_ z: Commander.Zug, _ s: String, _ pfade: [String: Commander.Pfad], _ stats: [(String, Commander.Pfad, Commander.Kennung)] = []) throws {
            var l = zeile("absicht", z, s: s)
            l.pfade = pfade
            if !stats.isEmpty { l.stats = Dictionary(uniqueKeysWithValues: stats.map { ($0.0, vol($0.2, $0.1)) }) }
            try journal.fest(l)
        }

        func fertig(_ z: Commander.Zug, _ s: String, papierkorb: Commander.Pfad? = nil, stat: (Commander.Pfad, Commander.Kennung)? = nil) throws {
            var l = zeile("fertig", z, s: s)
            l.papierkorb = papierkorb
            if let st = stat { l.stat = vol(st.1, st.0) }
            try journal.lose(l)
        }

        // MARK: Zug

        func ausfuehren(_ z: Commander.Zug) throws -> ZugErgebnis {
            switch z.art {
            case .ordnerAnlegen: return try ordnerAnlegen(z)
            case .ordnerAbschluss: return try ordnerAbschluss(z)
            case .kopieren: return try kopieren(z)
            case .linkKopieren: return try linkKopieren(z)
            case .verschiebenGleich: return try verschiebenGleich(z)
            case .quelleEntfernen: return try quelleEntfernen(z)
            case .quelleLeerRaeumen: return try quelleLeerRaeumen(z)
            case .papierkorb: return try papierkorb(z)
            case .umbenennen: return try umbenennen(z)
            }
        }

        func zielEltern(_ z: Commander.Zug) -> Commander.Kennung? {
            guard let ziel = z.ziel else { return nil }
            return erzeugteOrdner[ziel.eltern] ?? z.zielEltern
        }

        /// Ein Kind eines Ordners, den dieser Lauf hätte anlegen sollen, aber nicht angelegt hat, wird nicht ausgeführt.
        func elternFehlt(_ z: Commander.Zug) -> Bool {
            guard let ziel = z.ziel else { return false }
            return z.zielEltern == nil && erzeugteOrdner[ziel.eltern] == nil
        }

        /// Quelle noch wie im Plan? Sonst wird der Eintrag übersprungen („Liste war veraltet“).
        func quelleNochGleich(_ z: Commander.Zug) throws -> Bool {
            guard let q = z.quelle, let k = z.quellKennung else { return false }
            guard let jetzt = try fs.kennung(q) else { return false }
            return jetzt.gleich(wie: k, inodeZaehlt: true)
        }

        // MARK: Ordner

        func ordnerAnlegen(_ z: Commander.Zug) throws -> ZugErgebnis {
            guard let ziel = z.ziel else { return .fehler("Plan unvollständig") }
            if elternFehlt(z) { return .uebersprungen("Zielordner fehlt") }
            if try fs.kennung(ziel) != nil { return .uebersprungen("Ziel ist inzwischen belegt") }
            try absicht(z, "mkdir", ["ziel": ziel])
            // Kopierte Ordner entstehen zunächst privat (`0700`) und bekommen ihre Rechte im Abschlusszug. Ein Ordner, den der Nutzer
            // selbst anlegt (F7, keine Quelle), hat keinen Abschlusszug: er bekommt die üblichen Rechte (`0777` abzüglich umask).
            let modus: UInt16 = z.quelle == nil ? 0o777 : 0o700
            do { try fs.ordnerAnlegen(ziel, modus: modus, eltern: zielEltern(z)) }
            catch Commander.DateiFehler.sys(let c) where c == EEXIST { return .uebersprungen("Ziel ist inzwischen belegt") }
            guard let k = try fs.kennung(ziel) else { return .fehler("Ordner nach dem Anlegen nicht gefunden") }
            erzeugteOrdner[ziel] = k
            try fertig(z, "mkdir", stat: (ziel, k))
            return .erledigt
        }

        func ordnerAbschluss(_ z: Commander.Zug) throws -> ZugErgebnis {
            guard let q = z.quelle, let ziel = z.ziel else { return .fehler("Plan unvollständig") }
            guard erzeugteOrdner[ziel] != nil else { return .erledigt }   // zusammengeführt: Attribute des Ziels unberührt (10.4)
            let a = try fs.attributeUebertragen(von: q, auf: ziel)
            if a != 0 {
                bericht.attributeNichtGesetzt += 1
                if a != ENOTSUP && a != ENOATTR { unsauber[z.wurzel] = unsauber[z.wurzel] ?? "Attribute nicht gesetzt" }
            }
            return .erledigt
        }

        // MARK: Zwischendatei

        /// Entfernt eine **eigene** Zwischendatei, mit allen Sicherungen aus 10.4. Alles andere bleibt liegen.
        func verwerfen(_ tmp: Commander.Pfad) throws {
            guard eigeneTmp.contains(tmp), Commander.istZwischenname(tmp.name) else { return }
            guard let k = try fs.kennung(tmp), k.artWert == .datei else { eigeneTmp.remove(tmp); return }
            if let bekannt = tmpKennung[tmp], bekannt.inode != k.inode || bekannt.geraet != k.geraet {
                // Inode-Wechsel: das ist nicht mehr unsere Datei. Nichts entfernen.
                eigeneTmp.remove(tmp); bericht.reste.append(tmp); return
            }
            do { try fs.zwischendateiEntfernen(tmp, erwartet: k) }
            catch let a as Commander.SimulierterAbsturz { throw a }
            catch { bericht.reste.append(tmp); return }
            eigeneTmp.remove(tmp)
        }

        // MARK: Kopieren

        func kopieren(_ z: Commander.Zug) throws -> ZugErgebnis {
            guard let q = z.quelle, let ziel = z.ziel, let qk = z.quellKennung else { return .fehler("Plan unvollständig") }
            if elternFehlt(z) { return .uebersprungen("Zielordner fehlt") }
            if z.entscheidung == .ueberspringen { return try pruefeIdentisch(z) }
            guard try quelleNochGleich(z) else { return .uebersprungen("Liste war veraltet: Quelle hat sich geändert") }
            let vorhanden = try fs.kennung(ziel)
            let ersetzen = z.entscheidung == .ersetzen
            if ersetzen {
                guard o.ersetzenErlaubt, let v = vorhanden, let erwartet = z.zielKennung, v.gleich(wie: erwartet, inodeZaehlt: true),
                      !(v.inode == qk.inode && v.geraet == qk.geraet) else { return .uebersprungen("Ziel hat sich geändert") }
            } else if vorhanden != nil {
                return .uebersprungen("Ziel ist inzwischen belegt")      // EXCL ist die Wahrheit, der Plan nur eine Vorhersage
            }
            let eltern = zielEltern(z)
            let tmp = ziel.eltern.anhaengen(Commander.neuerZwischenname())
            eigeneTmp.insert(tmp)

            // 1. Zwischendatei anlegen und vollständig kopieren.
            try absicht(z, "tmp", ["tmp": tmp, "ziel": ziel, "quelle": q], [("quelle", q, qk)])
            let tk: Commander.Kennung
            do {
                tk = try fs.zwischendateiKopieren(von: q, erwartet: qk, nach: tmp, elternZiel: eltern, abbruch: o.abbruch,
                                                  bytes: { [weak self] b in self?.dateiBytes(b) })
            } catch let a as Commander.SimulierterAbsturz { throw a }
            catch Commander.DateiFehler.quelleGeaendert {
                try verwerfen(tmp)
                return .uebersprungen("Liste war veraltet: Quelle hat sich geändert")
            } catch {
                try verwerfen(tmp)
                throw error
            }
            tmpKennung[tmp] = tk
            do { try fertig(z, "tmp", stat: (tmp, tk)) } catch { try verwerfen(tmp); throw error }

            // 2. Prüfen: Größe, Quelle erneut, bei Verschieben (oder Option) Prüfsumme.
            // Fable-Befund 2: Scheitert oder endet die Prüfung mit einem Fehler (Abbruch mitten in der Prüfsumme, Lesefehler),
            // wird die Zwischendatei verworfen. Sonst bliebe sie versteckt liegen, und weil das Journal ein `ende` bekommt,
            // würde auch der Wiederanlauf sie nie zeigen.
            if tk.groesse != qk.groesse { try verwerfen(tmp); return .fehler("Kopie hat falsche Größe") }
            do {
                guard try quelleNochGleich(z) else {
                    try verwerfen(tmp)
                    return .uebersprungen("Quelle hat sich während des Kopierens geändert")
                }
                if z.pruefsumme {
                    let a = try fs.pruefsumme(q, abbruch: o.abbruch)
                    let b = try fs.pruefsumme(tmp, abbruch: o.abbruch)
                    if a != b { try verwerfen(tmp); return .fehler("Prüfsumme der Kopie stimmt nicht") }
                }
            } catch let a as Commander.SimulierterAbsturz { throw a }
            catch { try verwerfen(tmp); throw error }

            // 3. Ersetzen: erst Dauerhaftigkeit, dann die alte Datei in den Papierkorb (10.2 Schritt 3, O1/O3).
            if ersetzen, let alt = vorhanden {
                let v = volumes.faehigkeiten(fuer: ziel.eltern.text)
                guard v.papierkorb == .ja, v.renameExcl, v.dauerhafteIDs, !v.nurLesen else {
                    try verwerfen(tmp)
                    return .uebersprungen("Ersetzen ist auf diesem Laufwerk gesperrt")
                }
                // Bis hierher ist die alte Datei unberührt: scheitert der Sync oder das Journal, wird nur die Zwischendatei verworfen.
                do {
                    try fs.sync(ziel.eltern, voll: true)
                    try absicht(z, "trashAlt", ["ziel": ziel, "tmp": tmp], [("alt", ziel, alt)])
                } catch let a as Commander.SimulierterAbsturz { throw a }
                catch { try verwerfen(tmp); throw error }
                ersetzenOffen.insert(z.nr)     // ab hier bis zum Einsetzen: kein `ende`, kein Abbruch (10.2)
                let gw: CommanderPapierkorb.Weggelegt
                do { gw = try CommanderPapierkorb.weglegen(ziel, erwartet: alt, fs: fs, volumes: volumes) }
                catch let a as Commander.SimulierterAbsturz { throw a }
                catch CommanderPapierkorb.Fehler.ergebnisUnklar {
                    // Ob die alte Datei schon im Papierkorb liegt, ist unklar: die Zwischendatei bleibt für den Wiederanlauf.
                    eigeneTmp.remove(tmp); bericht.reste.append(tmp)
                    throw Commander.DateiFehler.keinPapierkorbErgebnis
                } catch {
                    ersetzenOffen.remove(z.nr)
                    try verwerfen(tmp)        // der Papierkorb hat nichts getan, die alte Datei ist unberührt
                    return .fehler("Papierkorb: \(error)")
                }
                try fertig(z, "trashAlt", papierkorb: gw.ort, stat: (ziel, alt))
            }

            // 4. Zwischendatei auf den Zielnamen, `RENAME_EXCL`.
            let v = volumes.faehigkeiten(fuer: ziel.eltern.text)
            do { try absicht(z, "einsetzen", ["tmp": tmp, "ziel": ziel], [("von", tmp, tk)]) }
            catch {
                // Ohne Ersetzen ist noch nichts geschehen: Zwischendatei weg. Mit Ersetzen bleibt sie (alte Fassung liegt im Papierkorb).
                if !ersetzen { try verwerfen(tmp) }
                throw error
            }
            do { try fs.umbenennen(von: tmp, nach: ziel, modus: CommanderPapierkorb.modus(v), elternVon: eltern, elternNach: eltern) }
            catch let a as Commander.SimulierterAbsturz { throw a }
            catch Commander.DateiFehler.sys(let c) where c == EEXIST && !ersetzen {
                try verwerfen(tmp)
                return .uebersprungen("Ziel ist inzwischen belegt")
            } catch {
                if ersetzen { eigeneTmp.remove(tmp); bericht.reste.append(tmp) } else { try verwerfen(tmp) }
                throw error
            }
            eigeneTmp.remove(tmp)
            ersetzenOffen.remove(z.nr)
            try fs.sync(ziel.eltern, voll: false)

            // 5. Rechte, Besitz, Flags, Zeiten, ACL erst jetzt (10.4, O4).
            let a = try fs.attributeUebertragen(von: q, auf: ziel)
            if a != 0 {
                bericht.attributeNichtGesetzt += 1
                if a != ENOTSUP && a != ENOATTR { unsauber[z.wurzel] = unsauber[z.wurzel] ?? "Attribute nicht gesetzt" }
            }
            guard let fin = try fs.kennung(ziel) else { return .fehler("Ziel nach dem Einsetzen nicht gefunden") }
            try fertig(z, "einsetzen", stat: (ziel, fin))
            return .erledigt
        }

        /// Verschieben über Volumes, Ziel schon da (E1, O8): per Prüfsumme gleich = „identisch“, sonst bleibt die Quelle.
        func pruefeIdentisch(_ z: Commander.Zug) throws -> ZugErgebnis {
            guard let q = z.quelle, let ziel = z.ziel else { return .fehler("Plan unvollständig") }
            guard try quelleNochGleich(z) else { return .uebersprungen("Liste war veraltet: Quelle hat sich geändert") }
            guard let zk = try fs.kennung(ziel), zk.artWert == .datei, let qk = z.quellKennung, zk.groesse == qk.groesse else {
                return .uebersprungen("Datei am Ziel ist anders")
            }
            let a = try fs.pruefsumme(q, abbruch: o.abbruch)
            let b = try fs.pruefsumme(ziel, abbruch: o.abbruch)
            return a == b ? .identisch : .uebersprungen("Datei am Ziel ist anders")
        }

        func linkKopieren(_ z: Commander.Zug) throws -> ZugErgebnis {
            guard let q = z.quelle, let ziel = z.ziel, let qk = z.quellKennung else { return .fehler("Plan unvollständig") }
            if elternFehlt(z) { return .uebersprungen("Zielordner fehlt") }
            guard try quelleNochGleich(z) else { return .uebersprungen("Liste war veraltet: Quelle hat sich geändert") }
            if try fs.kennung(ziel) != nil { return .uebersprungen("Ziel ist inzwischen belegt") }
            let inhalt = try fs.linkInhalt(q)           // unverändert kopiert, nie verfolgt, nie umgeschrieben (10.11)
            try absicht(z, "link", ["ziel": ziel, "quelle": q], [("quelle", q, qk)])
            do { try fs.linkAnlegen(inhalt: inhalt, an: ziel, eltern: zielEltern(z)) }
            catch Commander.DateiFehler.sys(let c) where c == EEXIST { return .uebersprungen("Ziel ist inzwischen belegt") }
            try fs.sync(ziel.eltern, voll: false)
            guard let k = try fs.kennung(ziel) else { return .fehler("Link nach dem Anlegen nicht gefunden") }
            try fertig(z, "link", stat: (ziel, k))
            return .erledigt
        }

        // MARK: Verschieben auf demselben Volume

        func verschiebenGleich(_ z: Commander.Zug) throws -> ZugErgebnis {
            guard let q = z.quelle, let ziel = z.ziel, let qk = z.quellKennung else { return .fehler("Plan unvollständig") }
            if elternFehlt(z) { return .uebersprungen("Zielordner fehlt") }
            guard try quelleNochGleich(z) else { return .uebersprungen("Liste war veraltet: Quelle hat sich geändert") }
            if try fs.kennung(ziel) != nil { return .uebersprungen("Ziel ist inzwischen belegt") }
            let v = volumes.faehigkeiten(fuer: ziel.eltern.text)
            try absicht(z, "verschieben", ["quelle": q, "ziel": ziel], [("von", q, qk)])
            do {
                try fs.umbenennen(von: q, nach: ziel, modus: CommanderPapierkorb.modus(v), elternVon: z.quellEltern, elternNach: zielEltern(z))
            } catch Commander.DateiFehler.sys(let c) where c == EEXIST {
                return .uebersprungen("Ziel ist inzwischen belegt")
            } catch Commander.DateiFehler.sys(let c) where c == EXDEV {
                // Volume-Grenze, die `st_dev` nicht zeigte: kein `moveItem`. Dateien gehen den Weg „anderes Volume“,
                // Ordner (enthalten ein anderes Laufwerk) werden abgelehnt, ohne etwas zu tun.
                // Befund b: Die Absicht „verschieben“ steht schon im Journal. Sie wird als „nicht geschehen“ abgeschlossen, sonst
                // bliebe sie ohne Abschlusszeile und der Wiederanlauf hielte den Zug für unterbrochen.
                try journal.lose(zeile("fehler", z, s: "verschieben", grund: "EXDEV"))
                guard qk.artWert == .datei else { return .fehler("Ordner enthält ein eingebundenes Laufwerk (EXDEV)") }
                return try ueberVolumeWeg(z)
            }
            try fs.sync(ziel.eltern, voll: false)
            guard let k = try fs.kennung(ziel) else { return .fehler("Ziel nach dem Verschieben nicht gefunden") }
            try fertig(z, "verschieben", stat: (ziel, k))
            return .erledigt
        }

        /// Ableitung eines Zuges „verschieben“ auf den Weg „anderes Volume“ (Datei): kopieren, prüfen, Quelle in den Papierkorb.
        func ueberVolumeWeg(_ z: Commander.Zug) throws -> ZugErgebnis {
            var k = z; k.art = .kopieren; k.pruefsumme = true; k.entscheidung = nil
            let r = try kopieren(k)
            guard r == .erledigt else { return r }
            var e = z; e.art = .quelleEntfernen
            return try quelleEntfernen(e, ohneBaum: true)
        }

        // MARK: Quelle in den Papierkorb (Phase B und C, 10.3)

        func quelleEntfernen(_ z: Commander.Zug, ohneBaum: Bool = false) throws -> ZugErgebnis {
            guard let q = z.quelle, let qk = z.quellKennung else { return .fehler("Plan unvollständig") }
            if let grund = unsauber[z.wurzel] { return .uebersprungen("Quelle bleibt: \(grund)") }
            guard CommanderPapierkorb.moeglich(fuer: q, volumes: volumes) || endgueltigErlaubt else { return .uebersprungen("Quelle bleibt: Laufwerk ohne Papierkorb") }
            // Phase B: Quellbaum erneut aufzählen und mit dem Plan vergleichen.
            if !ohneBaum, qk.istOrdner {
                guard let abw = try baumAbweichung(z, q, qk) else { return try phaseC(z, q) }
                unsauber[z.wurzel] = abw
                return .uebersprungen("Quelle bleibt: \(abw)")
            }
            guard try quelleNochGleich(z) else {
                unsauber[z.wurzel] = "Quelle hat sich geändert"
                return .uebersprungen("Quelle bleibt: hat sich geändert")
            }
            return try phaseC(z, q)
        }

        /// `nil` = Baum entspricht dem Plan; sonst die Abweichung.
        /// Die Einträge unter der Wurzel des Zuges, wie der Plan sie kennt (ohne die Wurzel selbst).
        /// F8 ohne Papierkorb: der Baum jetzt (Mountpunkte werden nicht betreten), zum Vergleich mit `plan.endgueltigBaeume`.
        func aktuellerBaum(_ wurzel: Commander.Pfad) throws -> [Commander.Pfad: Commander.Kennung] {
            var baum: [Commander.Pfad: Commander.Kennung] = [:]
            guard let wk = try fs.kennung(wurzel), wk.istOrdner else { return baum }
            var stapel = [wurzel]
            while let ordner = stapel.popLast() {
                if o.abbruch() { throw Commander.DateiFehler.abgebrochen }
                for e in try fs.eintraege(in: ordner) {
                    let p = ordner.anhaengen(e.name)
                    baum[p] = e.kennung
                    if e.kennung.istOrdner && e.kennung.geraet == wk.geraet { stapel.append(p) }
                }
            }
            return baum
        }

        func planBaum(_ z: Commander.Zug, ohne wurzel: Commander.Pfad) -> [Commander.Pfad: Commander.Kennung] {
            var erwartet: [Commander.Pfad: Commander.Kennung] = [:]
            for p in plan.zuege where p.wurzel == z.wurzel {
                guard let q = p.quelle, let k = p.quellKennung, q != wurzel else { continue }
                switch p.art {
                case .kopieren, .linkKopieren, .ordnerAnlegen, .ordnerAbschluss: erwartet[q] = k
                default: break
                }
            }
            return erwartet
        }

        func baumAbweichung(_ z: Commander.Zug, _ wurzel: Commander.Pfad, _ wk: Commander.Kennung) throws -> String? {
            let erwartet = planBaum(z, ohne: wurzel)
            guard let jetztWurzel = try fs.kennung(wurzel), jetztWurzel.gleich(wie: wk, inodeZaehlt: true) else { return "Quellordner hat sich geändert" }
            var gesehen = 0
            var stapel = [wurzel]
            while let ordner = stapel.popLast() {
                if o.abbruch() { throw Commander.DateiFehler.abgebrochen }
                for e in try fs.eintraege(in: ordner) {
                    let p = ordner.anhaengen(e.name)
                    guard let soll = erwartet[p] else { return "neuer Eintrag in der Quelle (\(p.text))" }
                    guard e.kennung.gleich(wie: soll, inodeZaehlt: true) else { return "Eintrag hat sich geändert (\(p.text))" }
                    if e.kennung.geraet != wk.geraet { return "eingebundenes Laufwerk in der Quelle" }
                    gesehen += 1
                    if e.kennung.istOrdner { stapel.append(p) }
                }
            }
            return gesehen == erwartet.count ? nil : "Einträge fehlen in der Quelle"
        }

        func phaseC(_ z: Commander.Zug, _ q: Commander.Pfad) throws -> ZugErgebnis {
            guard let ziel = plan.zielordner else { return .fehler("Plan unvollständig") }
            // O1: Das Ziel ist dauerhaft, bevor die letzte andere Fassung unerreichbar wird.
            try fs.sync(fs.kanonisch(ziel), voll: true)
            guard try quelleNochGleich(z), let k = try fs.kennung(q) else {
                unsauber[z.wurzel] = "Quelle hat sich geändert"
                return .uebersprungen("Quelle bleibt: hat sich geändert")
            }
            return try inPapierkorb(z, q, k, schritt: "trashQuelle")
        }

        /// Verschieben über Laufwerke: ohne Papierkorb auf der Quelle wird sie nach dem geprüften Kopieren endgültig gelöscht
        /// (Entscheidung von Lutz, 06.12.2026; das Blatt hat es angezeigt). Nur dieser Plan-Hinweis erlaubt es.
        var endgueltigErlaubt: Bool { (plan.aktion == .verschieben || plan.aktion == .papierkorb) && plan.hinweise.contains(.quelleEndgueltig) }

        func endgueltigLoeschen(_ z: Commander.Zug, _ q: Commander.Pfad, _ k: Commander.Kennung) throws -> ZugErgebnis {
            let baum: [Commander.Pfad: Commander.Kennung]
            if z.art == .papierkorb {
                // F8: nur, was die Übersicht gezählt hat. Der Baum muss noch genau so aussehen; sonst bleibt alles stehen
                // (ohne diese Prüfung würde eine nach dem Blatt hinzugekommene Datei mit gelöscht).
                guard let soll = plan.endgueltigBaeume?[z.wurzel] else { return .uebersprungen("Laufwerk ohne Papierkorb") }
                let jetzt: [Commander.Pfad: Commander.Kennung]
                do { jetzt = try aktuellerBaum(q) } catch Commander.DateiFehler.abgebrochen { throw Commander.DateiFehler.abgebrochen }
                catch { return .fehler("Quelle konnte nicht gelesen werden: \(error)") }
                guard jetzt.count == soll.count, jetzt.allSatisfy({ p, kj in soll[p].map { kj.gleich(wie: $0, inodeZaehlt: true) } ?? false }) else {
                    unsauber[z.wurzel] = "Quelle hat sich seit der Übersicht geändert"
                    return .uebersprungen("Quelle bleibt: hat sich seit der Übersicht geändert")
                }
                baum = soll
            } else {
                baum = planBaum(z, ohne: q)
            }
            try absicht(z, "loeschQuelle", ["quelle": q], [("quelle", q, k)])
            do {
                try fs.endgueltigEntfernen(q, erwartet: k, baum: baum)
            } catch let a as Commander.SimulierterAbsturz { throw a }
            catch {
                unsauber[z.wurzel] = "Löschen: \(error)"
                return .fehler("Quelle konnte nicht gelöscht werden: \(error)")
            }
            try fertig(z, "loeschQuelle")
            bericht.quelleEndgueltig += 1
            return .erledigt
        }

        func inPapierkorb(_ z: Commander.Zug, _ q: Commander.Pfad, _ k: Commander.Kennung, schritt: String) throws -> ZugErgebnis {
            if endgueltigErlaubt, !CommanderPapierkorb.moeglich(fuer: q, volumes: volumes) { return try endgueltigLoeschen(z, q, k) }
            try absicht(z, schritt, ["quelle": q], [("quelle", q, k)])
            do {
                let gw = try CommanderPapierkorb.weglegen(q, erwartet: k, fs: fs, volumes: volumes)
                try fertig(z, schritt, papierkorb: gw.ort, stat: (gw.ort, gw.kennung))
                bericht.quelleImPapierkorb[z.wurzel] = gw.ort
                return .erledigt
            } catch let a as Commander.SimulierterAbsturz { throw a }
            catch let e as CommanderPapierkorb.Fehler {
                unsauber[z.wurzel] = "Papierkorb: \(e)"
                if e == .ergebnisUnklar { throw Commander.DateiFehler.keinPapierkorbErgebnis }
                return .fehler("Papierkorb: \(e)")
            }
        }

        func quelleLeerRaeumen(_ z: Commander.Zug) throws -> ZugErgebnis {
            guard let q = z.quelle, let qk = z.quellKennung else { return .fehler("Plan unvollständig") }
            guard let k = try fs.kennung(q), k.gleich(wie: qk, inodeZaehlt: true) else { return .uebersprungen("Quellordner hat sich geändert") }
            guard CommanderPapierkorb.moeglich(fuer: q, volumes: volumes) else { return .uebersprungen("Laufwerk ohne Papierkorb") }
            let rest = try fs.eintraege(in: q).filter { $0.name != Commander.rohbytes(".DS_Store") }
            guard rest.isEmpty else { return .uebersprungen("Quellordner ist nicht leer") }
            return try inPapierkorb(z, q, k, schritt: "trashQuelle")
        }

        // MARK: Papierkorb (F8) und Umbenennen

        func papierkorb(_ z: Commander.Zug) throws -> ZugErgebnis {
            guard let q = z.quelle else { return .fehler("Plan unvollständig") }
            guard try quelleNochGleich(z), let k = try fs.kennung(q) else { return .uebersprungen("Liste war veraltet: Eintrag hat sich geändert") }
            guard CommanderPapierkorb.moeglich(fuer: q, volumes: volumes) || endgueltigErlaubt else { return .uebersprungen("Laufwerk ohne Papierkorb") }
            return try inPapierkorb(z, q, k, schritt: "trashQuelle")
        }

        func umbenennen(_ z: Commander.Zug) throws -> ZugErgebnis {
            guard let q = z.quelle, let ziel = z.ziel, let qk = z.quellKennung else { return .fehler("Plan unvollständig") }
            guard try quelleNochGleich(z) else { return .uebersprungen("Liste war veraltet: Eintrag hat sich geändert") }
            let vorhanden = try fs.kennung(ziel)
            let modus: Commander.Umbenennen
            if let v = vorhanden {
                // Nur dasselbe Objekt (Groß-/Kleinschreibung, Normalisierung): ein einzelnes `rename(2)` (10.11).
                guard v.inode == qk.inode, v.geraet == qk.geraet else { return .uebersprungen("Name ist belegt") }
                modus = .einfach
            } else {
                modus = CommanderPapierkorb.modus(volumes.faehigkeiten(fuer: ziel.eltern.text))
            }
            try absicht(z, "umbenennen", ["quelle": q, "ziel": ziel], [("von", q, qk)])
            do { try fs.umbenennen(von: q, nach: ziel, modus: modus, elternVon: z.quellEltern, elternNach: z.zielEltern) }
            catch Commander.DateiFehler.sys(let c) where c == EEXIST { return .uebersprungen("Name ist belegt") }
            try fs.sync(ziel.eltern, voll: false)
            guard let k = try fs.kennung(ziel) else { return .fehler("Ziel nach dem Umbenennen nicht gefunden") }
            try fertig(z, "umbenennen", stat: (ziel, k))
            return .erledigt
        }
    }
}
