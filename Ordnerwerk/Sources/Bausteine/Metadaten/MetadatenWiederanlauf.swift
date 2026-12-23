import Foundation
import Darwin

/// Wiederanlauf nach einem unterbrochenen Metadaten-Lauf (Block 5c, Entwurf 9.2 und 9.3). Liest die Journale ohne `ende` und ordnet jede
/// `absicht` ohne `fertig`/`fehler` über die **Inode am Zielnamen** ein (nie über Zeitstempel). **Nichts geschieht automatisch:** Der
/// Befund wird nur gelesen; verändert wird erst auf einen ausdrücklichen Schritt hin, mit frischer Einordnung davor.
///
/// Grundsätze: Eine Datei mit der Inode O (Original) ist nie ein Rest. Im Zustand „getauscht“ wird nie „W entfernt“. Reste gehen nur in den
/// Papierkorb (nie `unlink`). Hat das Ziel eine dritte Kennung, wird nichts außer den sicheren Resten angeboten. Ein Journal ohne `ende`
/// wird nie gelöscht; „Abschließen“ schreibt ein `ende`, nachdem der Nutzer den Befund gesehen hat.
enum MetadatenWiederanlauf {
    enum Status: String, Sendable, Equatable {
        /// `arbeit` (und evtl. `sicherung`), Ziel unverändert: nur Arbeitsreste.
        case nichtBegonnen
        /// `tausch` angekündigt, Ziel noch das Original.
        case nichtGetauscht
        /// Zielname trägt die Datei W (Z4/Z5): das Original liegt unter dem Arbeitsnamen oder schon in der Sicherung.
        case getauscht
        /// `tausch.rueck` ist geschehen: Ziel ist wieder das Original, unsere Datei liegt unter W.
        case zurueckgetauscht
        /// Das Journal kennt `fertig tausch`; höchstens Hilfsdateien liegen noch da.
        case fertig
        /// Kein Raten (dritte Kennung, Ziel fehlt, Merkmale nicht unterscheidbar, Original nicht auffindbar).
        case unklar
        /// Laufwerk nicht eingebunden: nichts tun.
        case nichtAngeschlossen
    }

    /// Warum etwas „unklar“ ist bzw. was zu beachten ist (die Oberfläche macht daraus Text).
    enum Hinweis: String, Sendable, Equatable {
        case keiner, dritteKennung, zielFehlt, mehrdeutig, originalNichtGefunden, laufwerkUnklar
    }

    enum Aktion: Hashable, Sendable {
        /// Arbeitsreste und überflüssige Sicherungskopien **in den Papierkorb**.
        case resteInPapierkorb(nr: Int)
        /// Journal vervollständigen: `fertig tausch` bzw. (nicht getauscht/zurückgetauscht) den Eintrag als verworfen schließen.
        case eintragNachtragen(nr: Int)
        /// Z4: Das Original liegt noch unter dem Arbeitsnamen in A und geht nach S.
        case originalInSicherung(nr: Int)
        /// Z4: Rück-Swap (nur wenn der Zielname W ist und der Name W das Original).
        case zurueckTauschen(nr: Int)
        // Block 5e, Tabelle 10.4 (Wiederanlauf mitten im Rückgängig)
        /// Journal vervollständigen: das Rückgängig ist geschehen (`zurueckFertig ok`), nur das Protokoll fehlt.
        case rueckNachtragen(nr: Int)
        /// Nichts Bleibendes geschehen: den offenen Schritt als „nicht begonnen“ schließen (Rückgängig kann wiederholt werden).
        case rueckSchliessen(nr: Int)
        /// Swap-Weg: unsere geschriebene Fassung (noch unter dem Namen der Sicherung) in den Papierkorb.
        case rueckDateiInPapierkorb(nr: Int)
        /// Kopie-Weg: die Kopie W′ neben dem Ziel in den Papierkorb (Rückgängig nicht begonnen).
        case rueckResteInPapierkorb(nr: Int)
        /// Fenster zwischen (2) und (3): W′ auf den Zielnamen setzen (`RENAME_EXCL`).
        case rueckEinsetzen(nr: Int)
        /// Fenster: unsere Fassung aus dem Papierkorb an den Zielnamen zurückholen (überschreibt nie).
        case rueckAusPapierkorbHolen(nr: Int)

        var nr: Int {
            switch self {
            case .resteInPapierkorb(let n), .eintragNachtragen(let n), .originalInSicherung(let n), .zurueckTauschen(let n),
                 .rueckNachtragen(let n), .rueckSchliessen(let n), .rueckDateiInPapierkorb(let n), .rueckResteInPapierkorb(let n),
                 .rueckEinsetzen(let n), .rueckAusPapierkorbHolen(let n): n
            }
        }
    }

    /// Einordnung eines unterbrochenen Rückgängig (Entwurf 10.4).
    enum RueckStatus: String, Sendable, Equatable {
        /// Das Original ist zurück (oder unsere Datei im Papierkorb); es fehlt nur das Protokoll bzw. das Wegräumen.
        case zurueckgenommen
        /// Nichts Bleibendes geschehen: Rückgängig kann wiederholt werden.
        case nichtBegonnen
        /// Zwischen „Ziel in den Papierkorb“ und „W′ einsetzen“: zwei getrennte Angebote, nie beides automatisch.
        case fenster
        /// Dritte Kennung am Zielnamen oder Ziel fehlt: nichts anbieten.
        case unklar
    }

    struct Rest: Sendable, Equatable {
        var pfad: Commander.Pfad
        var kennung: Commander.Kennung
    }

    struct Datei: Sendable, Equatable {
        var nr: Int
        var ziel: Commander.Pfad
        /// `swap`, `ersetzen` oder `neu`.
        var modus: String
        var status: Status
        var hinweis: Hinweis = .keiner
        var reste: [Rest] = []
        /// Z4: Hier liegt das Original (unter dem Arbeitsnamen in A), solange es noch nicht in der Sicherung ist.
        /// Opus 5d (niedrig): auch die Datei eines Dritten, der das Ziel vor dem Swap ersetzt hat (`unterWIstFremd`); sie hält „Abschließen“ ebenso auf.
        var originalLiegtUnter: Commander.Pfad?
        /// Unter dem Arbeitsnamen liegt **nicht** das Original, sondern eine andere reguläre Datei (die eines Dritten): nur „Zurücktauschen“ wird angeboten.
        var unterWIstFremd = false
        /// Ziel ersetzt oder weg, das Original liegt aber an seinem richtigen Platz in der Sicherung: keine harte Sperre,
        /// „Abschließen“ nur nach ausdrücklicher Bestätigung (die Karte nennt den Ort).
        var gesichert: Commander.Pfad?
        /// Ziel ersetzt oder weg und das Original weder im Arbeitsordner noch in der Sicherung: die Karte sagt das,
        /// „Abschließen“ nur nach ausdrücklicher Bestätigung.
        var originalFehlt = false
        /// Zu `originalFehlt`: Unter dem Arbeitsnamen liegt noch unsere Fassung, der Austausch fand also nicht (mehr) statt; ein anderes
        /// Programm hat die Datei ersetzt. Trägt den Ort der bearbeiteten Fassung.
        var bearbeiteteFassung: Commander.Pfad?
        /// Ein möglicher Ort des Originals ließ sich nicht lesen (Rechte, Laufwerk): „nicht gefunden“ ist dann nicht sicher.
        var nichtLesbar: Commander.Pfad?
        /// Der Arbeitsordner ließ sich nicht lesen: Dort kann das Original noch liegen, „Abschließen“ ist gesperrt.
        var arbeitNichtLesbar = false
        /// Am Dateinamen liegt nichts und das Original ist weg: Diese bearbeitete Fassung ist womöglich die einzige.
        var einzigeFassung: Commander.Pfad?
        /// Block 5e: Einordnung eines **offenen Rückgängig** (Tabelle 10.4); `nil`, wenn kein Rückgängig-Schritt offen ist.
        var rueck: RueckStatus?
        /// Rückgängig: heutiger Ort des Ziels, unsere geschriebene Fassung (unter dem Namen der Sicherung bzw. im Papierkorb).
        var rueckZiel: Commander.Pfad?
        var rueckDatei: Rest?
        var rueckPapierkorb: Rest?
        /// Hier liegt das Original bzw. die Sicherungskopie (Sicherung S).
        var sicherungOrt: Commander.Pfad?
        /// Wohin das Original aus A kommt (Sicherungspfad laut Journal, heutiger Ort).
        var sicherungSoll: Commander.Pfad?
        var angebote: [Aktion] = []
        /// Opus 5b/5c: Dateien im Arbeitsordner, die weder Rest noch Original sind (z. B. eine Datei, die ein Dritter an den Namen W gelegt hat).
        /// Nur gefüllt bei „unklar“. Sie sperren „Abschließen“, bis der Nutzer es ausdrücklich bestätigt.
        var fremde: [Commander.Pfad] = []
        /// Arbeitsordner laut Journal (heutiger Ort); dient dem Aufräumen leerer Ordner und dem Hinweis, wo zu suchen ist.
        var arbeitsordner: Commander.Pfad?
        /// Noch nicht aufgelöst (blockiert einen neuen Lauf auf dieselbe Datei, bis der Befund angesehen wurde).
        var offen: Bool { status != .fertig || rueck != nil }
    }

    struct Befund: Sendable {
        var url: URL
        var start: Date?
        var dateien: [Datei] = []
        var beschaedigt = false
        var abgeschnitten = false
        var hoechsteNr = 0
        /// Das Journal ließ sich nicht lesen (Opus 5b/5c): nichts ist eingeordnet, der Nutzer kann es nur ansehen und abschließen.
        var unlesbar = false
        /// Alle Angebote über alle Dateien.
        var angebote: [Aktion] { dateien.flatMap(\.angebote) }
        /// Gründe, die „Abschließen“ **ganz** sperren: ein Original unter dem Arbeitsnamen, ein fehlendes Laufwerk oder der Zustand
        /// „getauscht“ (erst „Eintrag nachtragen“, sonst kennt Rückgängig den Austausch nicht).
        private var harteSperre: Bool {
            dateien.contains { $0.status == .getauscht || $0.originalLiegtUnter != nil || $0.arbeitNichtLesbar || $0.status == .nichtAngeschlossen || $0.rueck == .fenster }
        }
        /// Fremde Dateien im Arbeitsordner (weder Rest noch Original): „Abschließen“ nur nach ausdrücklicher Bestätigung.
        var fremdeDateien: [Commander.Pfad] { dateien.flatMap(\.fremde) }
        /// „Abschließen“ (= `ende`) ohne weitere Bestätigung.
        var kannAbschliessen: Bool { !harteSperre && !brauchtBestaetigung }
        private var brauchtBestaetigung: Bool { !fremdeDateien.isEmpty || dateien.contains { $0.gesichert != nil || $0.originalFehlt } }
        /// „Abschließen“ ist nur wegen fremder Dateien oder eines gesicherten Originals gesperrt und geht nach ausdrücklicher Bestätigung (mit Hinweis, wo sie liegen).
        var kannMitBestaetigungAbschliessen: Bool { !harteSperre && brauchtBestaetigung }
        var offene: [Datei] { dateien.filter(\.offen) }
    }

    enum Fehler: Error, Equatable, Sendable {
        case nichtMoeglich(String)
    }

    // MARK: Hilfen

    /// Dasselbe Objekt? Mit dauerhaften IDs entscheidet nur die Inode (nicht Zeit, nicht Größe); sonst Art, Größe und mtime.
    static func gleichesObjekt(_ k: Commander.Kennung?, _ ref: Commander.Kennung?, dauerhaft: Bool) -> Bool {
        guard let k, let ref, k.art == ref.art else { return false }
        if dauerhaft { return k.inode == ref.inode }
        return k.groesse == ref.groesse && k.mtimeNs == ref.mtimeNs
    }

    private static let hilfsSuffixe = [".args", "_exiftool_tmp", ".quelle"]

    private static func nameText(_ p: Commander.Pfad) -> String { String(decoding: p.name, as: UTF8.self) }

    // MARK: Journal lesen (ohne Dateisystem)

    /// Je Nr die Zeilen (in Reihenfolge), und zwar **ab der letzten `absicht arbeit`** der Nr (Opus 5b/5c): Der Lauf wiederholt eine Datei nach
    /// `swapUnbrauchbar` mit derselben Nr; der erste Versuch (`fehler`) darf einen Absturz im zweiten nicht verdecken. Einfacher als eine neue
    /// Nr (die Nr ist der Index im Plan und kommt auch im Bericht und später im Rückgängig vor).
    static func jeNr(_ j: Commander.JournalInhalt) -> [Int: [Commander.JournalZeile]] {
        var m: [Int: [Commander.JournalZeile]] = [:]
        for z in j.zeilen {
            guard let n = z.nr else { continue }
            if z.t == "absicht" && z.s == "arbeit" { m[n] = [] }
            m[n, default: []].append(z)
        }
        return m
    }

    /// Alle Journale ohne `ende`; `nil` als Inhalt heißt: nicht lesbar (Opus 5b/5c: wird nicht mehr übergangen).
    private static func offeneJournale(in ordner: URL) -> [(url: URL, inhalt: Commander.JournalInhalt?)] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: ordner, includingPropertiesForKeys: nil)) ?? []
        return urls.filter { $0.pathExtension == "jsonl" }.sorted { $0.lastPathComponent < $1.lastPathComponent }.compactMap { u in
            guard let j = try? Commander.Journal.lesen(url: u) else { return (u, nil) }
            return j.hatEnde ? nil : (u, j)
        }
    }

    /// Ziele der noch unaufgelösten Dateien eines Journals (ohne Dateisystem; für die Start-Prüfung, Entwurf 4 Schritt 0).
    static func unaufgeloesteZiele(_ j: Commander.JournalInhalt) -> Set<Commander.Pfad> {
        var r = Set<Commander.Pfad>()
        for (_, z) in jeNr(j) {
            guard let arb = z.last(where: { $0.t == "absicht" && $0.s == "arbeit" }), let ziel = arb.pfade?["ziel"] else { continue }
            if z.contains(where: { $0.t == "fehler" }) { continue }
            if z.contains(where: { $0.t == "fertig" && $0.s == "tausch" }) {
                // Block 5e: ein unterbrochenes Rückgängig hält die Datei ebenfalls offen (kein neuer Lauf, bis der Befund gesehen wurde).
                if MetadatenRueckgaengig.Referenz(nr: 0, zeilen: z)?.offeneSchritte.isEmpty == false { r.insert(ziel) }
                continue
            }
            r.insert(ziel)
        }
        return r
    }

    /// Offene Journale (ohne `ende`), die eines der Ziele betreffen. Nur Lesen. Wird mit gehaltener Aktionssperre aufgerufen, damit ein
    /// laufendes Journal nie als unterbrochen erscheint.
    static func konflikte(mit ziele: [Commander.Pfad], journalOrdner: URL, volumes: VolumeAuskunft? = nil) -> [URL] {
        let wanted = Set(ziele)
        return offeneJournale(in: journalOrdner).filter { e in
            guard let j = e.inhalt else { return true }   // nicht lesbar: lieber verweigern (die Oberfläche zeigt es als „beschädigt“)
            var offen = unaufgeloesteZiele(j)
            // Dasselbe Laufwerk kann unter anderem Namen eingehängt sein (`/Volumes/FOTOS 1`): auch den heutigen Ort vergleichen.
            if let volumes {
                for z in j.zeilen where z.t == "absicht" && z.s == "arbeit" {
                    guard let p = z.pfade?["ziel"], offen.contains(p), let k = z.stats?["ziel"],
                          case .ort(let o) = CommanderIdentitaet.aufloesen(p, kennung: k, volumes: volumes) else { continue }
                    offen.insert(o.pfad)
                }
            }
            return !offen.isDisjoint(with: wanted)
        }.map(\.url)
    }

    // MARK: Einordnung

    /// Ordnet ein unterbrochenes Journal ein. Verändert nichts.
    static func analysiere(_ url: URL, fs: CommanderDateisystem, volumes: VolumeAuskunft) throws -> Befund {
        let j = try Commander.Journal.lesen(url: url)
        var b = Befund(url: url)
        b.beschaedigt = j.beschaedigt
        b.abgeschnitten = j.abgeschnitten
        b.hoechsteNr = j.hoechsteNr
        b.start = j.kopf?.start.flatMap { ISO8601DateFormatter().date(from: $0) }
        for (nr, z) in jeNr(j).sorted(by: { $0.key < $1.key }) {
            if let d = einordnen(nr: nr, zeilen: z, fs: fs, volumes: volumes) { b.dateien.append(d) }
        }
        return b
    }

    /// Alle Journale ohne `ende` im Ordner, eingeordnet.
    static func offeneLaeufe(in ordner: URL, fs: CommanderDateisystem, volumes: VolumeAuskunft) -> [Befund] {
        offeneJournale(in: ordner).map { e in
            if e.inhalt != nil, let b = try? analysiere(e.url, fs: fs, volumes: volumes) { return b }
            var b = Befund(url: e.url)
            b.unlesbar = true; b.beschaedigt = true
            return b
        }
    }

    /// Die Tabelle 9.3 als Code. `nil`, wenn die Datei im Journal nicht (mehr) offen ist (`fehler`) oder keine `absicht arbeit` hat.
    static func einordnen(nr: Int, zeilen z: [Commander.JournalZeile], fs: CommanderDateisystem, volumes: VolumeAuskunft) -> Datei? {
        guard let arb = z.last(where: { $0.t == "absicht" && $0.s == "arbeit" }), let zielJ = arb.pfade?["ziel"] else { return nil }
        if z.contains(where: { $0.t == "fehler" }) { return nil }
        // Block 5e: ein offener Rückgängig-Schritt geht vor (Tabelle 10.4).
        if let r = MetadatenRueckgaengig.einordnen(nr: nr, zeilen: z, fs: fs, volumes: volumes) { return r }
        let tau = z.last(where: { $0.t == "absicht" && $0.s == "tausch" })
        let tauFertig = z.contains { $0.t == "fertig" && $0.s == "tausch" }
        let sich = z.last(where: { $0.t == "absicht" && $0.s == "sicherung" })
        let ausweich = z.last(where: { $0.t == "absicht" && $0.s == "sicherung.ausweich" })?.pfade?["sicherung"]
        let wFertig = z.last(where: { $0.t == "fertig" && $0.s == "arbeit" })
        let modus = tau?.extra?["modus"] ?? arb.extra?["modus"] ?? "ersetzen"
        let neu = modus == "neu"
        let reihenfolge: Set<String> = ["arbeit", "sicherung", "tausch", "tausch.rueck"]
        let letzte = z.last(where: { $0.t == "absicht" && reihenfolge.contains($0.s ?? "") })?.s ?? "arbeit"
        let o = arb.stats?["ziel"]
        let wRef = tau?.stats?["arbeit"] ?? wFertig?.stat
        let wJ = arb.pfade?["arbeit"] ?? tau?.pfade?["arbeit"]
        let aJ = arb.pfade?["arbeitsordner"]
        let sJ = tau?.pfade?["sicherung"] ?? arb.pfade?["sicherung"]

        var d = Datei(nr: nr, ziel: zielJ, modus: modus, status: .unklar)

        // Volume zuerst (Volume-UUID, dann heutiges `st_dev`): `CommanderIdentitaet`.
        var ref = o ?? wRef
        var synthetisch = false
        if ref == nil { ref = Commander.Kennung(art: Commander.Art.datei.rawValue, groesse: 0, mtimeNs: 0, inode: 0, geraet: 0); synthetisch = true }
        if ref?.volumeUUID == nil, let u = arb.extra?["volume"] { ref?.volumeUUID = u }
        guard let refK = ref else { return d }
        let ohneVolumeKennung = synthetisch && refK.volumeUUID == nil

        let zielBefund: CommanderIdentitaet.Befund
        let zielOrt: Commander.Pfad
        if ohneVolumeKennung {
            zielOrt = zielJ
            if let k = try? fs.kennung(zielJ) { zielBefund = .anders(k) } else { zielBefund = .fehlt }
        } else if let r = try? CommanderIdentitaet.pruefe(zielJ, journal: refK, fs: fs, volumes: volumes) {
            (zielBefund, zielOrt) = r
        } else { zielBefund = .unklar; zielOrt = zielJ }
        switch zielBefund {
        case .nichtAngeschlossen: d.status = .nichtAngeschlossen; return d
        case .unklar: d.status = .unklar; d.hinweis = .laufwerkUnklar; d.sicherungSoll = sJ; d.arbeitsordner = aJ; return d
        default: break
        }
        d.ziel = zielOrt      // heutiger Ort (Laufwerk unter anderem Namen eingehängt)
        var dauerhaft = volumes.faehigkeiten(fuer: zielOrt.eltern.text).dauerhafteIDs
        if !ohneVolumeKennung, case .ort(let ort) = CommanderIdentitaet.aufloesen(zielJ, kennung: refK, volumes: volumes) { dauerhaft = ort.dauerhafteIDs }
        func ort(_ p: Commander.Pfad?) -> Commander.Pfad? {
            guard let p else { return nil }
            if ohneVolumeKennung { return p }
            if case .ort(let o) = CommanderIdentitaet.aufloesen(p, kennung: refK, volumes: volumes) { return o.pfad }
            return nil
        }
        let zk: Commander.Kennung?
        switch zielBefund { case .gleich(let k), .anders(let k): zk = k; default: zk = nil }

        let wOrt = ort(wJ), aOrt = ort(aJ), sOrt = ort(sJ)
        d.arbeitsordner = aOrt
        let zielIstO = !neu && gleichesObjekt(zk, o, dauerhaft: dauerhaft)
        let passtW = gleichesObjekt(zk, wRef, dauerhaft: dauerhaft)
        let zielIstW = passtW && !zielIstO
        // Nach dem Absturz **in der Datei selbst** bearbeitet (gleiche Inode, andere Größe oder Zeit): nie zurücktauschen, sonst gälte die
        // Bearbeitung als „Rest“.
        let zielVeraendert = dauerhaft && zielIstW && (zk?.groesse != wRef?.groesse || zk?.mtimeNs != wRef?.mtimeNs)
        // Volume ohne dauerhafte IDs, Ziel und W unter denselben Merkmalen: kein Raten.
        let mehrdeutig = zielIstO && passtW
        d.sicherungSoll = sOrt

        // Wo liegt das Original (Swap) bzw. die Sicherung?
        var originalInA: Commander.Pfad?
        var fremdUnterW = false
        var unterW: Commander.Kennung?
        if modus == "swap", let wOrt {
            do { unterW = try fs.kennung(wOrt) } catch {
                d.nichtLesbar = wOrt
                // Sperren nur, wenn das Original wirklich dort liegen kann (nicht bei fertiger oder unveränderter Datei).
                d.arbeitNichtLesbar = !tauFertig && !zielIstO
            }
        }
        if let wOrt, let k = unterW, k.artWert == .datei {
            if gleichesObjekt(k, o, dauerhaft: dauerhaft) { originalInA = wOrt }
            // Opus 5d: Ein Dritter hat das Ziel vor dem Swap ersetzt; nach dem Swap liegt dessen Datei unter W (reguläre Datei ungleich W und O).
            // Dasselbe prüft die Pipeline (9.2) vor dem Rück-Swap; nur der Zielname muss noch W sein (unten).
            else if !gleichesObjekt(k, wRef, dauerhaft: dauerhaft) { fremdUnterW = true }
        }
        // Liegt schon etwas unter dem Sicherungsnamen, braucht das Original aus dem Arbeitsordner einen freien Ausweichort
        // (`<Lauf>-2` …), sonst gäbe es keinen Weg aus der Sperre. Überschrieben wird nie (`RENAME_EXCL`).
        // Ein nicht lesbarer Name gilt nie als frei.
        func frei(_ p: Commander.Pfad) -> Bool { do { return try fs.kennung(p) == nil } catch { return false } }
        if originalInA != nil, let s = sOrt, !frei(s) {
            let lauf = nameText(s.eltern)
            d.sicherungSoll = (2...999).lazy.map { s.eltern.eltern.anhaengen(lauf + "-\($0)").anhaengen(zielJ.name) }
                .first(where: frei) ?? s
        }
        var sicherungOrt: Commander.Pfad?
        if modus != "neu" {
            var kandidaten: [Commander.Pfad] = []
            if let sOrt { kandidaten.append(sOrt) }
            // Der Ausweichort `<Lauf>-2` (Entwurf 9.2 Fall 1) steht seit Opus 5b/5c im Journal, vor dem Verschieben; in jedem Modus.
            if let a = ausweich.flatMap({ ort($0) }) { kandidaten.append(a) }
            else if modus == "swap", let sOrt {
                // Ältere Journale ohne die Zeile: Name erraten.
                let lauf = nameText(sOrt.eltern)
                kandidaten.append(sOrt.eltern.eltern.anhaengen(lauf + "-2").anhaengen(zielJ.name))
            }
            // Ziel einer früheren „Original in die Sicherung“ (Absturz vor dem `ende`).
            // Mit der Kennung **von damals** auflösen: Das Laufwerk kann inzwischen unter einem anderen Namen eingehängt sein.
            let frueher = z.last(where: { $0.t == "absicht" && $0.s == "wiederanlauf.sicherung" })
            if let n = frueher?.pfade?["nach"] {
                if let k = frueher?.stats?["objekt"], case .ort(let o) = CommanderIdentitaet.aufloesen(n, kennung: k, volumes: volumes) {
                    kandidaten.append(o.pfad)
                } else if let o = ort(n) { kandidaten.append(o) }
            }
            for p in kandidaten {
                let gelesen: Commander.Kennung?
                do { gelesen = try fs.kennung(p) } catch { if d.nichtLesbar == nil { d.nichtLesbar = p }; continue }
                guard let k = gelesen, k.artWert == .datei else { continue }
                if modus == "swap" { if gleichesObjekt(k, o, dauerhaft: dauerhaft) { sicherungOrt = p; break } }
                else {
                    // Sicherungskopie (Kopie-Betriebsart): die Kopie, die `absicht sicherung` benennt (vorhanden und nicht O).
                    if gleichesObjekt(k, o, dauerhaft: dauerhaft) && dauerhaft { continue }
                    sicherungOrt = p; break
                }
            }
        }
        d.sicherungOrt = sicherungOrt

        // Reste (Entwurf 9.3: Inode W ≠ O; ohne Kennung nur mit frisch gelesener Kennung im `.ordnerwerk-tmp`)
        func reste(mitW: Bool, mitSicherungskopie: Bool) -> [Rest] {
            var r: [Rest] = []
            func rest(_ p: Commander.Pfad, inode: UInt64?, zwischenname: Bool) -> Rest? {
                guard let k = try? fs.kennung(p), k.artWert == .datei, k.nlink == 1 else { return nil }
                // Eine Datei mit der Inode O ist nie ein Rest.
                if let o, gleichesObjekt(k, o, dauerhaft: dauerhaft) { return nil }
                // Bekannte Inode muss passen (dauerhafte IDs); sonst gilt die frisch gelesene Kennung, aber nur am bekannten Ort mit Namensmuster.
                if let inode, dauerhaft, k.inode != inode { return nil }
                if zwischenname, !Commander.istZwischenname(p.name) { return nil }
                return Rest(pfad: p, kennung: k)
            }
            if let wOrt, let aOrt, wOrt.eltern == aOrt, Commander.istZwischenname(wOrt.name), nameText(aOrt) == ".ordnerwerk-tmp" {
                if mitW, let x = rest(wOrt, inode: wRef?.inode, zwischenname: true) { r.append(x) }
                let wn = nameText(wOrt)
                for s in hilfsSuffixe {
                    if let x = rest(aOrt.anhaengen(wn + s), inode: nil, zwischenname: false) { r.append(x) }
                }
            }
            if mitSicherungskopie, modus == "ersetzen" {
                if let t = sich?.pfade?["sicherungTmp"].flatMap({ ort($0) }), Commander.istZwischenname(t.name) {
                    // Die Absicht steht vor der Kopie (Opus 5b/5c) und trägt nur den Pfad; auch eine halbe S-tmp ist ein Rest.
                    if let x = rest(t, inode: nil, zwischenname: true) { r.append(x) }
                }
                if let s = sOrt, sich != nil, sOrt.map({ nameText($0.eltern.eltern) == ".ordnerwerk-sicherung" }) == true,
                   let k = try? fs.kennung(s), k.artWert == .datei, k.nlink == 1, !Commander.istZwischenname(s.name) {
                    // S entstand aus S-tmp dieses Laufs (gleicher Ordner, `RENAME_EXCL`); nie die Inode O.
                    if !(o != nil && gleichesObjekt(k, o, dauerhaft: dauerhaft)) { r.append(Rest(pfad: s, kennung: k)) }
                }
            }
            return r
        }

        /// Bei „unklar“: Dateien im Arbeitsordner, die weder Rest noch Original sind (sperren „Abschließen“ bis zur Bestätigung).
        func abschluss(_ d: Datei) -> Datei {
            var d = d
            guard d.status == .unklar, let aOrt, nameText(aOrt) == ".ordnerwerk-tmp", let eintraege = try? fs.eintraege(in: aOrt) else { return d }
            let bekannt = Set(d.reste.map(\.pfad))
            d.fremde = eintraege.compactMap { e in
                let pf = aOrt.anhaengen(e.name)
                if bekannt.contains(pf) { return nil }
                if let o, gleichesObjekt(e.kennung, o, dauerhaft: dauerhaft) { return nil }   // das Original ist schon gemeldet
                return pf
            }
            return d
        }

        /// Liegt unter dem Arbeitsnamen noch unsere geschriebene Fassung?
        func unsereUnterW() -> Commander.Pfad? {
            guard modus == "swap", let wOrt, let k = try? fs.kennung(wOrt), k.artWert == .datei, gleichesObjekt(k, wRef, dauerhaft: dauerhaft),
                  !gleichesObjekt(k, o, dauerhaft: dauerhaft) else { return nil }
            return wOrt
        }

        /// Ziel ersetzt oder weg, nachdem der Austausch begonnen haben kann: sagen, wo das Original liegt (Entwurf 9.3).
        /// Unter dem Arbeitsnamen sperrt es „Abschließen“ und lässt sich in die Sicherung verschieben; in der Sicherung genügt eine Bestätigung.
        func dritte(_ d: Datei) -> Datei {
            var d = d
            if letzte != "arbeit" && letzte != "sicherung" {
                if let a = originalInA {
                    d.originalLiegtUnter = a
                    if let s = d.sicherungSoll, (try? fs.kennung(s)) == nil { d.angebote = [.originalInSicherung(nr: nr)] }
                } else {
                    d.gesichert = sicherungOrt
                    d.originalFehlt = sicherungOrt == nil && modus != "neu"
                }
            }
            let fassung = d.originalFehlt ? unsereUnterW() : nil
            // Nach `tausch.rueck` fand der Austausch statt und wurde zurückgenommen: dann nichts behaupten.
            if zk != nil, letzte != "tausch.rueck" { d.bearbeiteteFassung = fassung }
            if zk == nil { d.einzigeFassung = fassung }
            // Womöglich die einzige Fassung: nie als Rest zum Weglegen anbieten.
            d.reste = d.einzigeFassung == nil ? reste(mitW: true, mitSicherungskopie: false) : []
            if !d.reste.isEmpty { d.angebote.append(.resteInPapierkorb(nr: nr)) }
            return abschluss(d)
        }

        if tauFertig {
            d.status = .fertig
            d.reste = reste(mitW: false, mitSicherungskopie: false)
            if !d.reste.isEmpty { d.angebote = [.resteInPapierkorb(nr: nr)] }
            return abschluss(d)
        }

        if mehrdeutig {
            d.status = .unklar; d.hinweis = .mehrdeutig
            d.reste = reste(mitW: false, mitSicherungskopie: false)
            if !d.reste.isEmpty { d.angebote = [.resteInPapierkorb(nr: nr)] }
            return abschluss(d)
        }

        switch letzte {
        case "arbeit", "sicherung", "tausch":
            if zielIstW, letzte == "tausch" {
                // getauscht
                d.status = .getauscht
                d.originalLiegtUnter = originalInA
                var angebote: [Aktion] = []
                switch modus {
                case "swap":
                    if originalInA != nil { angebote = [.originalInSicherung(nr: nr)] + (zielVeraendert ? [] : [.zurueckTauschen(nr: nr)]) }
                    else if fremdUnterW, let wOrt {
                        // Das Original liegt hier nicht (ein Dritter hat vor dem Swap ersetzt): nur Zurücktauschen, nie „in die Sicherung“.
                        d.originalLiegtUnter = wOrt; d.unterWIstFremd = true
                        angebote = zielVeraendert ? [] : [.zurueckTauschen(nr: nr)]
                    }
                    else if sicherungOrt != nil { angebote = [.eintragNachtragen(nr: nr)] }
                    else { d.status = .unklar; d.hinweis = .originalNichtGefunden; d.originalFehlt = true }
                case "ersetzen":
                    if sicherungOrt != nil { angebote = [.eintragNachtragen(nr: nr)] }
                    else { d.status = .unklar; d.hinweis = .originalNichtGefunden; d.originalFehlt = true }
                default: angebote = [.eintragNachtragen(nr: nr)]
                }
                // „A aufräumen erst danach“: solange das Original (oder die Fremddatei) noch in A liegt, wird nichts weggelegt.
                if originalInA == nil && !d.unterWIstFremd {
                    d.reste = reste(mitW: false, mitSicherungskopie: false)
                    if !d.reste.isEmpty { angebote.append(.resteInPapierkorb(nr: nr)) }
                }
                d.angebote = angebote
                return abschluss(d)
            }
            if zielIstO || (neu && zk == nil) {
                d.status = letzte == "tausch" ? .nichtGetauscht : .nichtBegonnen
                d.reste = reste(mitW: true, mitSicherungskopie: true)
                d.angebote = d.reste.isEmpty ? [.eintragNachtragen(nr: nr)] : [.resteInPapierkorb(nr: nr)]
                return abschluss(d)
            }
            // Dritte Kennung oder Ziel fehlt: kein Raten, nur die sicheren Reste (W-Inode ≠ O).
            d.status = .unklar
            d.hinweis = zk == nil ? .zielFehlt : .dritteKennung
            return dritte(d)
        case "tausch.rueck":
            if zielIstO {
                d.status = .zurueckgetauscht
                d.reste = reste(mitW: true, mitSicherungskopie: false)
                d.angebote = d.reste.isEmpty ? [.eintragNachtragen(nr: nr)] : [.resteInPapierkorb(nr: nr)]
                return abschluss(d)
            }
            if zielIstW {
                // Rück-Swap nicht erfolgt: wie getauscht.
                d.status = .getauscht
                d.originalLiegtUnter = originalInA
                if originalInA != nil { d.angebote = [.originalInSicherung(nr: nr)] + (zielVeraendert ? [] : [.zurueckTauschen(nr: nr)]) }
                else if fremdUnterW, let wOrt { d.originalLiegtUnter = wOrt; d.unterWIstFremd = true; d.angebote = zielVeraendert ? [] : [.zurueckTauschen(nr: nr)] }
                else if sicherungOrt != nil { d.angebote = [.eintragNachtragen(nr: nr)] }
                else { d.status = .unklar; d.hinweis = .originalNichtGefunden; d.originalFehlt = true }
                return abschluss(d)
            }
            d.status = .unklar
            d.hinweis = zk == nil ? .zielFehlt : .dritteKennung
            return dritte(d)
        default:
            return abschluss(d)
        }
    }

    // MARK: Schritte ausführen (nur auf Wunsch)

    struct Werkzeug: Sendable {
        var fs: CommanderDateisystem
        var volumes: VolumeAuskunft
        var senke: (@Sendable (URL) throws -> Commander.JournalSenke)? = nil

        init(fs: CommanderDateisystem, volumes: VolumeAuskunft, senke: (@Sendable (URL) throws -> Commander.JournalSenke)? = nil) {
            self.fs = fs; self.volumes = volumes; self.senke = senke
        }

        func schreiber(_ url: URL) throws -> Commander.JournalSchreiber {
            Commander.JournalSchreiber(senke: try senke?(url) ?? Commander.DateiJournalSenke(vorhandene: url))
        }

        func mitVolume(_ k: Commander.Kennung, _ p: Commander.Pfad) -> Commander.Kennung {
            var k = k
            let v = volumes.faehigkeiten(fuer: p.eltern.text)
            k.volumeUUID = v.volumeUUID; k.mountpunkt = v.mountpunkt; k.freigabe = v.freigabe
            return k
        }

        func zeile(_ t: String, nr: Int, _ s: String?) -> Commander.JournalZeile {
            var z = Commander.JournalZeile(t: t); z.nr = nr; z.s = s; return z
        }

        func datei(_ b: Befund, _ nr: Int) throws -> Datei {
            guard let d = b.dateien.first(where: { $0.nr == nr }) else { throw Fehler.nichtMoeglich("keine offene Datei") }
            return d
        }

        /// Reste in den Papierkorb (nie `unlink`). Pfade und Kennungen kommen aus der **frischen** Einordnung. Gibt die Zahl der weggelegten Dateien zurück.
        func resteWeglegen(_ b: Befund, nr: Int) throws -> Int {
            let d = try datei(b, nr)
            guard b.angebote.contains(.resteInPapierkorb(nr: nr)) else { throw Fehler.nichtMoeglich("keine Reste") }
            let w = try schreiber(b.url)
            var n = 0
            var fehlend = false
            for r in d.reste {
                var a = zeile("absicht", nr: nr, "wiederanlauf.papierkorb")
                a.typ = "wiederanlauf"; a.pfade = ["objekt": r.pfad]; a.stats = ["objekt": mitVolume(r.kennung, r.pfad)]
                try w.fest(a)
                do {
                    let gw = try CommanderPapierkorb.weglegen(r.pfad, erwartet: r.kennung, fs: fs, volumes: volumes)
                    var f = zeile("fertig", nr: nr, "wiederanlauf.papierkorb")
                    f.papierkorb = gw.ort
                    try w.lose(f)
                    n += 1
                } catch let x as Commander.SimulierterAbsturz { throw x }
                catch { fehlend = true }   // z. B. Volume ohne Papierkorb: bleibt liegen, wird gemeldet
            }
            // Leere Hilfsordner (nur wenn wirklich leer; nie etwas anderes entfernen).
            if !fehlend { try leereOrdnerAufraeumen(d) }
            try w.abschliessen()
            if fehlend { throw Fehler.nichtMoeglich("papierkorb") }
            return n
        }

        /// Leere Hilfsordner entfernen (nur wenn wirklich leer; nie etwas anderes): `.ordnerwerk-tmp`, `<Lauf>` und `.ordnerwerk-sicherung`.
        /// Auch ohne Reste (Opus 5b/5c): nach „nicht begonnen“ ohne Reste oder nach „Eintrag nachtragen“ blieben sie sonst liegen.
        func leereOrdnerAufraeumen(_ d: Datei) throws {
            var kandidaten: [Commander.Pfad] = []
            if let a = d.arbeitsordner, String(decoding: a.name, as: UTF8.self) == ".ordnerwerk-tmp" { kandidaten.append(a) }
            var lauf: [Commander.Pfad] = d.reste.map(\.pfad.eltern)
            if let s = d.sicherungSoll { lauf.append(s.eltern) }
            if let s = d.sicherungOrt { lauf.append(s.eltern) }
            for l in lauf where l.eltern.name == Commander.rohbytes(".ordnerwerk-sicherung") {
                if !kandidaten.contains(l) { kandidaten.append(l) }
                if !kandidaten.contains(l.eltern) { kandidaten.append(l.eltern) }
            }
            for p in kandidaten {
                let n = String(decoding: p.name, as: UTF8.self)
                guard n == ".ordnerwerk-tmp" || n == ".ordnerwerk-sicherung" || p.eltern.name == Commander.rohbytes(".ordnerwerk-sicherung"),
                      let k = try? fs.kennung(p), k.istOrdner, let e = try? fs.eintraege(in: p), e.isEmpty else { continue }
                try MetadatenRueckgaengig.weich { try fs.leerenOrdnerEntfernen(p, erwartet: k) }
            }
        }

        /// Z4: Original aus A in die Sicherung (`RENAME_EXCL`, kein Überschreiben).
        func originalInSicherung(_ b: Befund, nr: Int) throws {
            let d = try datei(b, nr)
            guard b.angebote.contains(.originalInSicherung(nr: nr)), let von = d.originalLiegtUnter, let nach = d.sicherungSoll else {
                throw Fehler.nichtMoeglich("Original liegt nicht mehr unter dem Arbeitsnamen")
            }
            guard try fs.kennung(nach) == nil else { throw Fehler.nichtMoeglich("Sicherungsname ist belegt") }
            guard let aK = try fs.kennung(von.eltern) else { throw Fehler.nichtMoeglich("Arbeitsordner fehlt") }
            let ordner = nach.eltern
            if try fs.kennung(ordner) == nil {
                let wurzel = ordner.eltern
                if try fs.kennung(wurzel) == nil {
                    guard let pK = try fs.kennung(wurzel.eltern), pK.istOrdner else { throw Fehler.nichtMoeglich("Bildordner fehlt") }
                    do { try fs.ordnerAnlegen(wurzel, modus: 0o700, eltern: pK) } catch Commander.DateiFehler.sys(let c) where c == EEXIST {}
                }
                do { try fs.ordnerAnlegen(ordner, modus: 0o700, eltern: try fs.kennung(wurzel)) } catch Commander.DateiFehler.sys(let c) where c == EEXIST {}
            }
            guard let sK = try fs.kennung(ordner), sK.istOrdner else { throw Fehler.nichtMoeglich("Sicherungsordner fehlt") }
            let ok = try fs.kennung(von)
            let w = try schreiber(b.url)
            var a = zeile("absicht", nr: nr, "wiederanlauf.sicherung")
            a.typ = "wiederanlauf"; a.pfade = ["von": von, "nach": nach]
            if let ok { a.stats = ["objekt": mitVolume(ok, von)] }
            try w.fest(a)
            let v = volumes.faehigkeiten(fuer: nach.eltern.text)
            try fs.umbenennen(von: von, nach: nach, modus: CommanderPapierkorb.modus(v), elternVon: aK, elternNach: sK)
            try MetadatenRueckgaengig.weich { try fs.sync(nach.eltern, voll: true) }
            try MetadatenRueckgaengig.weich { try fs.sync(von.eltern, voll: true) }
            var f = zeile("fertig", nr: nr, "wiederanlauf.sicherung")
            f.pfade = ["sicherung": nach]
            try w.lose(f)
            try leereOrdnerAufraeumen(d)
            try w.abschliessen()
        }

        /// Z4: Rück-Swap. Nur wenn der Zielname noch W ist **und** der Name W noch das Original (Bedingung der frischen Einordnung).
        func zurueckTauschen(_ b: Befund, nr: Int) throws {
            let d = try datei(b, nr)
            guard b.angebote.contains(.zurueckTauschen(nr: nr)), let wOrt = d.originalLiegtUnter else {
                throw Fehler.nichtMoeglich("Zurücktauschen ist nicht mehr möglich")
            }
            guard let aK = try fs.kennung(wOrt.eltern), let pK = try fs.kennung(d.ziel.eltern) else { throw Fehler.nichtMoeglich("Ordner fehlt") }
            let w = try schreiber(b.url)
            var a = zeile("absicht", nr: nr, "tausch.rueck")   // fest, **vor** dem Rück-Swap (Entwurf 9.1)
            a.pfade = ["ziel": d.ziel, "arbeit": wOrt]
            a.grund = "wiederanlauf"
            try w.fest(a)
            try fs.tauschen(a: wOrt, b: d.ziel, elternA: aK, elternB: pK)
            try MetadatenRueckgaengig.weich { try fs.sync(d.ziel.eltern, voll: true) }
            var f = zeile("fertig", nr: nr, "tausch.rueck")
            if let k = try fs.kennung(d.ziel) { f.stat = mitVolume(k, d.ziel) }
            try w.lose(f)
            try w.abschliessen()
        }

        /// Journal vervollständigen. `getauscht`: `fertig tausch` (damit Rückgängig es kennt). Sonst: den Eintrag als verworfen schließen.
        func eintragNachtragen(_ b: Befund, nr: Int) throws {
            let d = try datei(b, nr)
            guard b.angebote.contains(.eintragNachtragen(nr: nr)) else { throw Fehler.nichtMoeglich("nichts nachzutragen") }
            let w = try schreiber(b.url)
            if d.status == .getauscht {
                var f = zeile("fertig", nr: nr, "tausch")
                if let k = try fs.kennung(d.ziel) { f.stat = mitVolume(k, d.ziel) }
                if d.modus != "neu", let s = d.sicherungOrt { f.pfade = ["sicherung": s] }
                f.extra = ["modus": d.modus, "wiederanlauf": "ja"]
                try w.lose(f)
            } else {
                if d.status == .zurueckgetauscht, b.jetztFehlt(nr: nr, art: "fertig", s: "tausch.rueck") {
                    var f = zeile("fertig", nr: nr, "tausch.rueck")
                    if let k = try fs.kennung(d.ziel) { f.stat = mitVolume(k, d.ziel) }
                    try w.lose(f)
                }
                var x = zeile("fehler", nr: nr, nil)
                x.grund = d.status == .zurueckgetauscht ? "wiederanlauf.zurueckgetauscht" : "wiederanlauf.verworfen"
                try w.lose(x)
            }
            try leereOrdnerAufraeumen(d)
            try w.abschliessen()
        }

        /// Schließt ein unterbrochenes Journal ab, nachdem der Nutzer den Befund gesehen hat. Danach gilt es nicht mehr als offen.
        /// `fremdeBestaetigt`: Der Nutzer hat gesehen, wo fremde Dateien im Arbeitsordner liegen (`Befund.fremdeDateien`), und schließt trotzdem ab.
        func abschliessen(_ b: Befund, fremdeBestaetigt: Bool = false) throws {
            if b.unlesbar { try unlesbarAbschliessen(b); return }
            guard b.kannAbschliessen || (fremdeBestaetigt && b.kannMitBestaetigungAbschliessen) else {
                throw Fehler.nichtMoeglich(!b.kannMitBestaetigungAbschliessen
                    ? "ein Original liegt noch unter dem Arbeitsnamen, die Datei ist getauscht (erst „Eintrag nachtragen“) oder ein Laufwerk fehlt"
                    : b.fremdeDateien.isEmpty
                    ? "die Datei wurde ersetzt oder fehlt; erst ausdrücklich bestätigen, dass du gesehen hast, wo das Original liegt"
                    : "im Arbeitsordner liegen Dateien, die weder Rest noch Original sind; erst ausdrücklich bestätigen")
            }
            let w = try schreiber(b.url)
            var z = Commander.JournalZeile(t: "ende")
            z.ergebnis = "unterbrochen"
            if b.kannMitBestaetigungAbschliessen { z.grund = b.fremdeDateien.isEmpty ? "originalBestaetigt" : "fremdeDateien" }
            try w.fest(z)
        }

        /// Ein Journal, das sich nicht lesen lässt: `ende` anhängen (wenn schreibbar); lässt es sich danach immer noch nicht lesen, wird es
        /// **umbenannt** (`.jsonl.unlesbar`, nie gelöscht), damit es nicht bei jedem Start wieder erscheint.
        private func unlesbarAbschliessen(_ b: Befund) throws {
            if let w = try? schreiber(b.url) {
                var z = Commander.JournalZeile(t: "ende"); z.ergebnis = "unterbrochen"; z.grund = "unlesbar"
                try MetadatenRueckgaengig.weich { try w.fest(z) }
            }
            if (try? Commander.Journal.lesen(url: b.url)) == nil {
                let neu = b.url.deletingPathExtension().appendingPathExtension("jsonl.unlesbar")
                do { try FileManager.default.moveItem(at: b.url, to: neu) }
                catch { throw Fehler.nichtMoeglich("das Protokoll lässt sich weder lesen noch umbenennen") }
            }
        }
    }

    // MARK: Ein Schritt auf ausdrücklichen Wunsch

    enum Schritt: Equatable, Sendable, Hashable {
        case aktion(Aktion)
        case abschliessen
        /// Abschließen trotz fremder Dateien im Arbeitsordner (nur nach ausdrücklicher Bestätigung).
        case abschliessenMitFremden
    }

    /// Führt **einen** Schritt aus. Ordnet vorher **neu** ein (der Zustand kann sich seit der Anzeige geändert haben) und nimmt die
    /// app-weite Aktionssperre (die des Commanders). Gibt die neue Einordnung zurück, nach „abschließen“ `nil`. Löscht nie, überschreibt nie.
    static func fuehreAus(_ schritt: Schritt, journal url: URL, fs: CommanderDateisystem, volumes: VolumeAuskunft,
                          sperreOrdner: URL = Commander.Journal.standardOrdner,
                          senke: (@Sendable (URL) throws -> Commander.JournalSenke)? = nil) throws -> Befund? {
        let sperre: CommanderSperre
        do { sperre = try CommanderSperre.nehmen(in: sperreOrdner) } catch { throw Fehler.nichtMoeglich("läuft schon eine Aktion") }
        defer { sperre.freigeben() }
        let befund: Befund
        do { befund = try analysiere(url, fs: fs, volumes: volumes) }
        catch {
            // Ein unlesbares Journal lässt sich nur abschließen (Opus 5b/5c).
            guard schritt == .abschliessen else { throw error }
            var b = Befund(url: url); b.unlesbar = true; b.beschaedigt = true
            befund = b
        }
        let w = Werkzeug(fs: fs, volumes: volumes, senke: senke)
        switch schritt {
        case .abschliessen:
            try w.abschliessen(befund)
            return nil
        case .abschliessenMitFremden:
            try w.abschliessen(befund, fremdeBestaetigt: true)
            return nil
        case .aktion(let a):
            switch a {
            case .resteInPapierkorb(let nr): _ = try w.resteWeglegen(befund, nr: nr)
            case .eintragNachtragen(let nr): try w.eintragNachtragen(befund, nr: nr)
            case .originalInSicherung(let nr): try w.originalInSicherung(befund, nr: nr)
            case .zurueckTauschen(let nr): try w.zurueckTauschen(befund, nr: nr)
            case .rueckNachtragen(let nr): try w.rueckNachtragen(befund, nr: nr)
            case .rueckSchliessen(let nr): try w.rueckSchliessen(befund, nr: nr)
            case .rueckDateiInPapierkorb(let nr): try w.rueckDateiInPapierkorb(befund, nr: nr)
            case .rueckResteInPapierkorb(let nr): try w.rueckResteInPapierkorb(befund, nr: nr)
            case .rueckEinsetzen(let nr): try w.rueckEinsetzen(befund, nr: nr)
            case .rueckAusPapierkorbHolen(let nr): try w.rueckAusPapierkorbHolen(befund, nr: nr)
            }
            return try analysiere(url, fs: fs, volumes: volumes)
        }
    }
}

extension MetadatenWiederanlauf.Befund {
    /// Hat das Journal diese Zeile schon? (Aus dem Befund selbst nicht ableitbar, deshalb frisch gelesen.)
    func jetztFehlt(nr: Int, art: String, s: String) -> Bool {
        guard let j = try? Commander.Journal.lesen(url: url) else { return true }
        return !j.zeilen.contains { $0.nr == nr && $0.t == art && $0.s == s }
    }
}
