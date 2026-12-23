import Foundation
import Darwin

/// Rückgängig für Bild-Metadaten (Block 5e, Entwurf 10, Entscheidung F4: nur **Stufe 1** und **Stufe 3**; Stufe 2 kommt nach 2.2.0).
///
/// Stufe 1 (Original zurück): Ist das Ziel noch **genau die von uns geschriebene Datei** (Inode, Größe, mtime, ctime nach dem Swap wo
/// verlässlich, SHA-256 bzw. Teil-Hash aus dem Journal, Volume-UUID), kommt das Original aus der Sicherung zurück:
///  - *Swap-Weg* (APFS, Original selbst in der Sicherung): `RENAME_SWAP` Sicherung ↔ Ziel, unsere Datei geht in den Papierkorb
///    (Volume ohne Papierkorb: bleibt in der Sicherung liegen, der Bericht sagt es);
///  - *Kopie-Weg* (alle anderen Volumes): Arbeitskopie W′ neben dem Ziel, Ziel in den Papierkorb, W′ mit `RENAME_EXCL` auf den Zielnamen;
///    **nie überschreibend**, zwischen den Schritten bleibt jede Fassung erhalten;
///  - *neue Begleitdatei*: die Datei geht in den Papierkorb, wenn sie unverändert ist.
/// Stufe 3: Hat sich das Ziel seitdem geändert, wird **übersprungen** („Datei wurde seitdem geändert“), nichts angefasst.
///
/// Journal: `zurueckAbsicht`/`zurueckFertig` im **selben** Journal. Schritte (`s`): `rueck.holen` (Sicherung aus dem Papierkorb),
/// `tausch.zurueck` (Swap-Weg), `rueck.neben`, `rueck.weglegen`, `rueck.einsetzen` (Kopie-Weg; `rueck.weglegen` auch bei der neuen
/// Begleitdatei). `zurueckFertig` trägt `ergebnis`: `ok` = der Eintrag ist zurückgenommen (wird **nie zweimal** zurückgenommen),
/// `teil` = Zwischenschritt erledigt, `nichtBegonnen` = nichts Bleibendes geschehen (Rückgängig kann wiederholt werden).
/// Eine offene `zurueckAbsicht` hält das Journal offen; der Wiederanlauf ordnet nach Tabelle 10.4 ein (`einordnen`).
/// Nichts geschieht ohne ausdrücklichen Aufruf; nie `unlink` auf Nutzerdateien, nur Papierkorb.
enum MetadatenRueckgaengig {

    // MARK: Typen

    /// Warum eine Datei nicht zurückgenommen wird (die Oberfläche macht daraus Text, fünf Sprachen).
    enum Grund: String, Sendable, Equatable, CaseIterable {
        /// Stufe 3.
        case geaendertSeitdem
        case sicherungFehlt
        case sicherungNichtEindeutig
        /// Die Sicherung liegt im Papierkorb: „zurückholen“ muss ausdrücklich bestätigt werden (`Auftrag.sicherungAusPapierkorbHolen`).
        case sicherungImPapierkorb
        case nichtGetauscht
        case schonZurueck
        /// Ein früheres Rückgängig ist unterbrochen: erst im Wiederanlauf auflösen.
        case unterbrochen
        case zielFehlt
        case laufwerkNichtAngeschlossen
        case laufwerkUnklar
        case keinPapierkorb
        /// Das Protokoll hat keine Prüfdaten (Hash) für diese Datei.
        case nichtPruefbar
        case sicherungsordnerFehlt
    }

    enum Weg: String, Sendable, Equatable { case swap, kopie, begleitNeu }

    struct Info: Sendable, Equatable {
        var weg: Weg
        /// Kopie-Weg: die Sicherungskopie bleibt liegen (nie automatisch gelöscht).
        var sicherungBleibt = false
        /// Unsere geschriebene Fassung liegt jetzt hier im Papierkorb.
        var dateiImPapierkorb: Commander.Pfad?
        /// Volume ohne Papierkorb: Unsere geschriebene Fassung liegt jetzt hier in der Ablage (Entwurf 10.6).
        var dateiAbgelegt: Commander.Pfad?
        /// Swap-Weg auf einem Volume ohne Papierkorb: unsere Fassung liegt in der Sicherung (Pfad).
        var dateiBleibtInSicherung: Commander.Pfad?
        var sicherungAusPapierkorbGeholt = false
        /// Ohne verlässliche ctime (Netzlaufwerk): „schwächere Prüfung“ (Entwurf 10.2).
        var schwaechererPruefung = false
        var attributeNichtGesetzt = 0
    }

    enum Ausgang: Sendable, Equatable {
        case zurueckgenommen(Info)
        case uebersprungen(Grund)
        case fehlgeschlagen(code: String, errno: Int32?)
        /// Ohne Ausweg (Fenster der Kopie-Weg-Kette): der Lauf stoppt, das Journal bleibt offen, der Wiederanlauf bietet die erlaubten Wege.
        case gestoppt(code: String, hinweis: String)
        /// Nicht bearbeitet (Abbruch, Stopp).
        case offen

        var istErfolg: Bool { if case .zurueckgenommen = self { return true } else { return false } }
    }

    struct Auftrag: Sendable, Equatable {
        var nr: Int
        /// Die Sicherung liegt im Papierkorb und darf zurückgeholt werden (ausdrücklich bestätigt).
        var sicherungAusPapierkorbHolen = false
        init(nr: Int, sicherungAusPapierkorbHolen: Bool = false) { self.nr = nr; self.sicherungAusPapierkorbHolen = sicherungAusPapierkorbHolen }
    }

    /// Eine Zeile der Vorschau.
    struct Eintrag: Sendable, Equatable {
        enum Status: Sendable, Equatable {
            case moeglich
            /// Möglich, wenn die Sicherung aus dem Papierkorb zurückgeholt wird.
            case sicherungImPapierkorb(Commander.Pfad)
            case nein(Grund)
        }
        var nr: Int
        var ziel: Commander.Pfad
        var weg: Weg?
        var status: Status
        var schwaechererPruefung = false
    }

    struct Bericht: Sendable, Equatable {
        struct Zeile: Sendable, Equatable { var nr: Int; var ziel: Commander.Pfad; var ausgang: Ausgang }
        var zeilen: [Zeile] = []
        var zurueckgenommen = 0
        var uebersprungen = 0
        var fehlgeschlagen = 0
        var offen = 0
        var gestoppt: (code: String, hinweis: String)?
        var schwaechererPruefung = 0

        static func == (a: Self, b: Self) -> Bool {
            a.zeilen == b.zeilen && a.zurueckgenommen == b.zurueckgenommen && a.uebersprungen == b.uebersprungen
                && a.fehlgeschlagen == b.fehlgeschlagen && a.offen == b.offen && a.gestoppt?.code == b.gestoppt?.code
        }
    }

    enum StartFehler: Error, Equatable, Sendable {
        /// `schreibenFreigegeben` ist aus (und keine Test-Ausnahme).
        case gesperrt
        case laeuftSchon
        case journalUnlesbar
        case journalNichtSchreibbar(Int32)
    }

    struct Optionen: Sendable {
        var sperreOrdner = Commander.Journal.standardOrdner
        /// Nur Tests: andere Senke (Fehler und Sync beobachten).
        var senke: (@Sendable (URL) throws -> Commander.JournalSenke)?
        #if DEBUG
        /// Nur Tests: erlaubt das Schreiben bei `schreibenFreigegeben == false`, wenn jedes Ziel unter diesem Ordner liegt.
        var testFreigabeOrdner: String?
        #endif
        init() {}
    }

    // MARK: Aus dem Journal gelesen

    /// Alles, was Rückgängig je Datei aus dem Journal braucht (Zeilen ab der letzten `absicht arbeit`).
    struct Referenz: Sendable {
        var nr: Int
        var zeilen: [Commander.JournalZeile]
        var ziel: Commander.Pfad
        /// `swap`, `ersetzen`, `neu`.
        var modus: String
        /// Das Original (Inode O) laut `absicht arbeit`.
        var o: Commander.Kennung?
        /// Die Arbeitskopie W laut `absicht tausch`.
        var wRef: Commander.Kennung?
        /// Unsere Datei am Zielnamen **nach** dem Swap (`fertig tausch`).
        var ergebnis: Commander.Kennung?
        var ctimeNachSwap: Int64?
        var hash: String?
        var hashTeil: Bool
        var sicherung: Commander.Pfad?
        /// Kennung der Sicherungskopie (Kopie-Betriebsart, `fertig sicherung`).
        var sicherungKennung: Commander.Kennung?
        var volumeUUID: String?
        var tauschFertig: Bool
        var fehler: Bool

        init?(nr: Int, zeilen z: [Commander.JournalZeile]) {
            guard let arb = z.last(where: { $0.t == "absicht" && $0.s == "arbeit" }), let zielJ = arb.pfade?["ziel"] else { return nil }
            self.nr = nr; zeilen = z; ziel = zielJ
            let tau = z.last(where: { $0.t == "absicht" && $0.s == "tausch" })
            let fertig = z.last(where: { $0.t == "fertig" && $0.s == "tausch" })
            modus = fertig?.extra?["modus"] ?? tau?.extra?["modus"] ?? arb.extra?["modus"] ?? "ersetzen"
            o = arb.stats?["ziel"]
            wRef = tau?.stats?["arbeit"] ?? z.last(where: { $0.t == "fertig" && $0.s == "arbeit" })?.stat
            ergebnis = fertig?.stat
            ctimeNachSwap = fertig?.extra?["ctime"].flatMap { Int64($0) }
            hash = tau?.extra?["hash"].flatMap { $0.isEmpty ? nil : $0 }
            hashTeil = tau?.extra?["identitaet"] == "teil"
            let ausweich = z.last(where: { $0.t == "absicht" && $0.s == "sicherung.ausweich" })?.pfade?["sicherung"]
            sicherung = fertig?.pfade?["sicherung"] ?? ausweich ?? tau?.pfade?["sicherung"] ?? arb.pfade?["sicherung"]
            sicherungKennung = z.last(where: { $0.t == "fertig" && $0.s == "sicherung" })?.stat
            volumeUUID = o?.volumeUUID ?? arb.extra?["volume"] ?? fertig?.stat?.volumeUUID
            tauschFertig = fertig != nil
            fehler = z.contains { $0.t == "fehler" }
        }

        var neu: Bool { modus == "neu" }

        /// Schritte (`s`) mit `zurueckAbsicht` ohne anschließendes `zurueckFertig`, in der Reihenfolge der Absichten.
        var offeneSchritte: [String] {
            var offen: [String] = []
            for x in zeilen {
                guard let s = x.s else { continue }
                if x.t == "zurueckAbsicht" { offen.removeAll { $0 == s }; offen.append(s) }
                else if x.t == "zurueckFertig" { offen.removeAll { $0 == s } }
            }
            return offen
        }

        /// Der Eintrag ist schon zurückgenommen (`zurueckFertig` mit `ergebnis == ok`): nie zweimal.
        var schonZurueck: Bool { zeilen.contains { $0.t == "zurueckFertig" && $0.ergebnis == "ok" } }
    }

    /// Je Nr die Zeilen ab der letzten `absicht arbeit` (wie der Wiederanlauf).
    static func referenzen(_ j: Commander.JournalInhalt) -> [Int: Referenz] {
        var r: [Int: Referenz] = [:]
        for (nr, z) in MetadatenWiederanlauf.jeNr(j) { if let x = Referenz(nr: nr, zeilen: z) { r[nr] = x } }
        return r
    }

    // MARK: Hilfen (Dateisystem lesen)

    /// ctime ist nur auf lokalen Volumes mit gemessenem Verhalten verlässlich (Entwurf 10.2: APFS und HFS+ ja, SMB nein).
    static func ctimeVerlaesslich(_ v: VolumeFaehigkeiten) -> Bool { v.lokal && ["apfs", "hfs"].contains(v.dateisystem) }

    private static func lstatRoh(_ p: Commander.Pfad) -> stat? {
        var st = stat()
        return p.mitC({ lstat($0, &st) }) == 0 ? st : nil
    }

    private static func hex(_ d: Data) -> String { d.map { String(format: "%02x", $0) }.joined() }

    /// Dasselbe Objekt? Mit dauerhaften IDs entscheidet die Inode, sonst Art, Größe und mtime.
    static func gleichesObjekt(_ k: Commander.Kennung?, _ ref: Commander.Kennung?, dauerhaft: Bool) -> Bool {
        MetadatenWiederanlauf.gleichesObjekt(k, ref, dauerhaft: dauerhaft)
    }

    /// Ort eines Journalpfads heute (Volume-UUID zuerst).
    enum Ort { case ort(Commander.Pfad, dauerhaft: Bool), nichtAngeschlossen, unklar }
    static func ort(_ p: Commander.Pfad, bezug: Commander.Kennung?, volumes: VolumeAuskunft) -> Ort {
        guard let bezug else { return .ort(p, dauerhaft: volumes.faehigkeiten(fuer: p.eltern.text).dauerhafteIDs) }
        switch CommanderIdentitaet.aufloesen(p, kennung: bezug, volumes: volumes) {
        case .ort(let o): return .ort(o.pfad, dauerhaft: o.dauerhafteIDs)
        case .nichtAngeschlossen: return .nichtAngeschlossen
        case .unklar: return .unklar
        }
    }

    /// Bezug für die Volume-Auflösung: Kennung mit UUID (sonst `st_dev`-Vergleich).
    private static func bezug(_ r: Referenz) -> Commander.Kennung? {
        var k = r.o ?? r.ergebnis ?? r.wRef
        if k?.volumeUUID == nil, let u = r.volumeUUID { k?.volumeUUID = u }
        return k
    }

    // MARK: Analyse (verändert nichts)

    /// Ergebnis der Analyse einer Datei: alles, was die Ausführung braucht (frisch gelesen).
    struct Analyse: Sendable {
        var ref: Referenz
        var zielOrt: Commander.Pfad
        var v: VolumeFaehigkeiten
        var dauerhaft: Bool
        var zk: Commander.Kennung
        var weg: Weg
        /// Heutiger Ort der Sicherung (`nil` bei der neuen Begleitdatei oder wenn sie im Papierkorb liegt).
        var sOrt: Commander.Pfad?
        var sK: Commander.Kennung?
        /// Die Sicherung liegt im Papierkorb (Ort dort).
        var sImPapierkorb: Commander.Pfad?
        var sImPapierkorbK: Commander.Kennung?
        /// Wohin die Sicherung bei „zurückholen“ kommt (Journalort).
        var sSoll: Commander.Pfad?
        var schwaecher: Bool
    }

    enum Ergebnis { case ok(Analyse), nein(Grund) }

    /// Ist `zk` noch genau unsere geschriebene Datei? (Inode, Größe, mtime, ctime nach dem Swap wo verlässlich, Hash, Volume-UUID.)
    static func istUnsere(_ zk: Commander.Kennung, ref r: Referenz, zielOrt: Commander.Pfad, v: VolumeFaehigkeiten, dauerhaft: Bool,
                          fs: CommanderDateisystem, abbruch: @Sendable () -> Bool = { false }) -> Grund? {
        guard zk.artWert == .datei, let e = r.ergebnis ?? r.wRef else { return .nichtPruefbar }
        if dauerhaft && zk.inode != e.inode { return .geaendertSeitdem }
        if zk.groesse != e.groesse || zk.mtimeNs != e.mtimeNs { return .geaendertSeitdem }
        if let u = r.volumeUUID, let jetzt = v.volumeUUID, u != jetzt { return .geaendertSeitdem }
        if ctimeVerlaesslich(v), let c = r.ctimeNachSwap {
            guard let st = lstatRoh(zielOrt) else { return .zielFehlt }
            if MetadatenIdentitaet.ns(st.st_ctimespec) != c { return .geaendertSeitdem }
        }
        guard let soll = r.hash else { return .nichtPruefbar }
        let ist: String?
        if r.hashTeil { ist = MetadatenDatei.teilHash(zielOrt) }
        else { ist = (try? fs.pruefsumme(zielOrt, abbruch: abbruch)).map(hex) }
        guard let ist else { return .zielFehlt }
        return ist == soll ? nil : .geaendertSeitdem
    }

    /// Sucht die Sicherung: Journalpfad, dann **Inode und Volume** in der Nachbarschaft des Ziels (Sicherungsordner, Arbeitsordner, Bildordner),
    /// zuletzt im Papierkorb (Entwurf 10.1, M-9).
    static func sicherungSuchen(_ r: Referenz, zielOrt: Commander.Pfad, dauerhaft: Bool, volumes: VolumeAuskunft, fs: CommanderDateisystem)
        -> (ort: Commander.Pfad?, k: Commander.Kennung?, papierkorb: Commander.Pfad?, pkK: Commander.Kennung?, soll: Commander.Pfad?, grund: Grund?) {
        // Referenz der Sicherung: Swap = das Original selbst (Inode O); Kopie = die Sicherungskopie laut `fertig sicherung`.
        let swap = r.modus == "swap"
        guard let ref = swap ? r.o : (r.sicherungKennung ?? r.o) else { return (nil, nil, nil, nil, nil, .nichtPruefbar) }
        let inodeZaehlt = dauerhaft && (swap || r.sicherungKennung != nil)
        func passt(_ k: Commander.Kennung?) -> Bool {
            guard let k, k.artWert == .datei else { return false }
            return k.gleich(wie: ref, inodeZaehlt: inodeZaehlt)
        }
        var soll: Commander.Pfad?
        if let sj = r.sicherung, case .ort(let p, _) = ort(sj, bezug: bezug(r), volumes: volumes) { soll = p }
        if let soll, let k = try? fs.kennung(soll), passt(k) { return (soll, k, nil, nil, soll, nil) }
        // Nachbarschaft des Ziels
        let name = zielOrt.name
        var kandidaten: [Commander.Pfad] = []
        let p = zielOrt.eltern
        let wurzel = p.anhaengen(".ordnerwerk-sicherung")
        if let laeufe = try? fs.eintraege(in: wurzel) {
            for l in laeufe where l.kennung.istOrdner && !MetadatenAblage.istAblageordner(l.name) {
                let dir = wurzel.anhaengen(l.name)
                guard let inhalt = try? fs.eintraege(in: dir) else { continue }
                for e in inhalt where e.kennung.artWert == .datei && (inodeZaehlt ? true : e.name == name) { kandidaten.append(dir.anhaengen(e.name)) }
            }
        }
        // Gesamtprüfung Block 5, Befund 3: Ohne dauerhafte IDs (SMB) zählt nur der Sicherungsordner mit **gleichem Namen**; eine fremde Datei
        // mit gleicher Art, Größe und Zeit im Arbeits- oder Bildordner ist keine Sicherung.
        for dir in (inodeZaehlt ? [p.anhaengen(".ordnerwerk-tmp"), p] : []) {
            guard let inhalt = try? fs.eintraege(in: dir) else { continue }
            for e in inhalt where e.kennung.artWert == .datei && (dir == p ? e.name != zielOrt.name : true) { kandidaten.append(dir.anhaengen(e.name)) }
        }
        let treffer = kandidaten.filter { passt(try? fs.kennung($0)) && $0 != soll }
        if treffer.count == 1, let t = treffer.first, let k = try? fs.kennung(t) { return (t, k, nil, nil, soll, nil) }
        if treffer.count > 1 { return (nil, nil, nil, nil, soll, .sicherungNichtEindeutig) }
        // Papierkorb
        switch CommanderPapierkorb.suchen(kennung: ref, name: name, gemerkt: nil, aufVolume: zielOrt, dauerhafteIDs: inodeZaehlt, fs: fs) {
        case .gefunden(let pk): return (nil, nil, pk, try? fs.kennung(pk), soll, .sicherungImPapierkorb)
        case .nichtEindeutig: return (nil, nil, nil, nil, soll, .sicherungNichtEindeutig)
        case .nichtGefunden: return (nil, nil, nil, nil, soll, .sicherungFehlt)
        }
    }

    /// Prüft eine Datei (nur Lesen). Der Hash wird gerechnet (auch in der Vorschau: nur so ist „unverändert“ festzustellen).
    static func analysieren(_ r: Referenz, fs: CommanderDateisystem, volumes: VolumeAuskunft, abbruch: @Sendable () -> Bool = { false }) -> Ergebnis {
        if r.schonZurueck { return .nein(.schonZurueck) }
        if !r.offeneSchritte.isEmpty { return .nein(.unterbrochen) }
        guard r.tauschFertig, !r.fehler else { return .nein(.nichtGetauscht) }
        let zielOrt: Commander.Pfad, dauerhaft: Bool
        switch ort(r.ziel, bezug: bezug(r), volumes: volumes) {
        case .nichtAngeschlossen: return .nein(.laufwerkNichtAngeschlossen)
        case .unklar: return .nein(.laufwerkUnklar)
        case .ort(let p, let d): zielOrt = p; dauerhaft = d
        }
        let v = volumes.faehigkeiten(fuer: zielOrt.eltern.text)
        guard let zk = try? fs.kennung(zielOrt) else { return .nein(.zielFehlt) }
        if let g = istUnsere(zk, ref: r, zielOrt: zielOrt, v: v, dauerhaft: dauerhaft, fs: fs, abbruch: abbruch) { return .nein(g) }
        let schwaecher = !ctimeVerlaesslich(v) || r.ctimeNachSwap == nil
        var a = Analyse(ref: r, zielOrt: zielOrt, v: v, dauerhaft: dauerhaft, zk: zk, weg: .kopie, schwaecher: schwaecher)
        if r.neu {
            guard !v.nurLesen else { return .nein(.keinPapierkorb) }
            a.weg = .begleitNeu
            return .ok(a)
        }
        let s = sicherungSuchen(r, zielOrt: zielOrt, dauerhaft: dauerhaft, volumes: volumes, fs: fs)
        a.sSoll = s.soll
        if let g = s.grund, g != .sicherungImPapierkorb { return .nein(g) }
        a.sOrt = s.ort; a.sK = s.k; a.sImPapierkorb = s.papierkorb; a.sImPapierkorbK = s.pkK
        // Weg: Swap nur, wenn das Original selbst in der Sicherung liegt (Swap-Lauf), das Volume den Swap kann und beides auf demselben Volume liegt.
        let sGeraet = (s.k ?? s.pkK)?.geraet
        let gleichesVolume = sGeraet == nil || sGeraet == zk.geraet
        if r.modus == "swap" && v.renameSwap && gleichesVolume { a.weg = .swap }
        else {
            a.weg = .kopie
            guard !v.nurLesen else { return .nein(.keinPapierkorb) }
        }
        if s.papierkorb != nil, s.ort == nil {
            // Sicherungsordner für „zurückholen“ muss sich anlegen lassen (Nachbarschaft des Ziels), sonst nicht möglich.
            guard a.sSoll != nil else { return .nein(.sicherungsordnerFehlt) }
        }
        return .ok(a)
    }

    // MARK: Vorschau (nur Lesen, nimmt keine Sperre)

    /// Was Rückgängig mit diesem Journal täte, je Datei. Verändert nichts.
    static func vorschau(journal url: URL, fs: CommanderDateisystem, volumes: VolumeAuskunft) -> Result<[Eintrag], StartFehler> {
        guard let j = try? Commander.Journal.lesen(url: url) else { return .failure(.journalUnlesbar) }
        var r: [Eintrag] = []
        for (nr, ref) in referenzen(j).sorted(by: { $0.key > $1.key }) {
            switch analysieren(ref, fs: fs, volumes: volumes) {
            case .ok(let a):
                var e = Eintrag(nr: nr, ziel: a.zielOrt, weg: a.weg, status: a.sImPapierkorb.map { .sicherungImPapierkorb($0) } ?? .moeglich)
                e.schwaechererPruefung = a.schwaecher
                r.append(e)
            case .nein(let g):
                r.append(Eintrag(nr: nr, ziel: ref.ziel, weg: nil, status: .nein(g)))
            }
        }
        return .success(r)
    }

    // MARK: Ausführen

    private static func freigegeben(_ o: Optionen, ziele: [Commander.Pfad]) -> Bool {
        if MetadatenSchalter.schreibenFreigegeben { return true }
        #if DEBUG
        return MetadatenSchalter.testFreigabeGilt(praefix: o.testFreigabeOrdner, ziele: ziele)
        #else
        return false
        #endif
    }

    /// Nimmt die gewählten Dateien zurück: **streng rückwärts** (höchste Nr zuerst), je Datei Stufe 1 oder übersprungen (Stufe 3).
    /// Schreibt nur bei ausdrücklichem Aufruf, unter der app-weiten Aktionssperre; läuft nie, solange `schreibenFreigegeben` aus ist.
    static func ausfuehren(journal url: URL, auftraege: [Auftrag], fs: CommanderDateisystem, volumes: VolumeAuskunft,
                           optionen: Optionen = Optionen(), abbruch: @escaping @Sendable () -> Bool = { false }) throws -> Result<Bericht, StartFehler> {
        guard let j0 = try? Commander.Journal.lesen(url: url) else { return .failure(.journalUnlesbar) }
        let refs0 = referenzen(j0)
        guard freigegeben(optionen, ziele: auftraege.compactMap { refs0[$0.nr]?.ziel }) else { return .failure(.gesperrt) }
        let sperre: CommanderSperre
        do { sperre = try CommanderSperre.nehmen(in: optionen.sperreOrdner) } catch { return .failure(.laeuftSchon) }
        defer { sperre.freigeben() }
        let aktivitaet = CommanderAktivitaet("Ordnerwerk Metadaten rückgängig")
        defer { _ = aktivitaet }

        let journal: Commander.JournalSchreiber
        do { journal = Commander.JournalSchreiber(senke: try optionen.senke?(url) ?? Commander.DateiJournalSenke(vorhandene: url)) }
        catch { return .failure(.journalNichtSchreibbar(MetadatenDatei.errnoVon(error) ?? EIO)) }

        var bericht = Bericht()
        var stopp = false
        for auftrag in auftraege.sorted(by: { $0.nr > $1.nr }) {
            // Frisch lesen: Das Journal und das Dateisystem können sich seit der Vorschau geändert haben (und jede Datei verändert das Journal).
            guard let j = try? Commander.Journal.lesen(url: url), let ref = referenzen(j)[auftrag.nr] else { continue }
            if stopp || abbruch() {
                bericht.zeilen.append(.init(nr: auftrag.nr, ziel: ref.ziel, ausgang: .offen)); bericht.offen += 1
                continue
            }
            let ausgang = try eine(ref, auftrag: auftrag, fs: fs, volumes: volumes, journal: journal, abbruch: abbruch)
            bericht.zeilen.append(.init(nr: auftrag.nr, ziel: ref.ziel, ausgang: ausgang))
            switch ausgang {
            case .zurueckgenommen(let i): bericht.zurueckgenommen += 1; if i.schwaechererPruefung { bericht.schwaechererPruefung += 1 }
            case .uebersprungen: bericht.uebersprungen += 1
            case .fehlgeschlagen: bericht.fehlgeschlagen += 1
            case .gestoppt(let c, let h): bericht.gestoppt = (c, h); stopp = true
            case .offen: bericht.offen += 1
            }
        }
        try MetadatenRueckgaengig.weich { try journal.abschliessen() }
        return .success(bericht)
    }

    // MARK: Eine Datei

    private struct Fehler: Error { var code: String; var errno: Int32?; var stoppt = false; var hinweis = "" }

    private static func zeile(_ t: String, nr: Int, _ s: String) -> Commander.JournalZeile {
        var z = Commander.JournalZeile(t: t); z.nr = nr; z.s = s; return z
    }

    private static func mitVolume(_ k: Commander.Kennung, _ v: VolumeFaehigkeiten) -> Commander.Kennung {
        var k = k; k.volumeUUID = v.volumeUUID; k.mountpunkt = v.mountpunkt; k.freigabe = v.freigabe; return k
    }

    /// Weiches Aufräumen/Sync: Fehler werden verschluckt, ein **simulierter Absturz** (Tests) nie.
    static func weich(_ f: () throws -> Void) throws {
        do { try f() } catch let x as Commander.SimulierterAbsturz { throw x } catch {}
    }

    private static func errnoVon(_ e: Error) -> Int32? { MetadatenDatei.errnoVon(e) }

    private static func eine(_ ref: Referenz, auftrag: Auftrag, fs: CommanderDateisystem, volumes: VolumeAuskunft,
                             journal: Commander.JournalSchreiber, abbruch: @escaping @Sendable () -> Bool) throws -> Ausgang {
        let a: Analyse
        switch analysieren(ref, fs: fs, volumes: volumes, abbruch: abbruch) {
        case .nein(let g): return .uebersprungen(g)
        case .ok(let x): a = x
        }
        if a.sImPapierkorb != nil, !auftrag.sicherungAusPapierkorbHolen { return .uebersprungen(.sicherungImPapierkorb) }
        let l = Lauf(a: a, journal: journal, fs: fs, volumes: volumes, abbruch: abbruch)
        do {
            switch a.weg {
            case .begleitNeu: return try l.begleitNeu()
            case .swap: return try l.swap()
            case .kopie: return try l.kopie()
            }
        } catch let x as Commander.SimulierterAbsturz {
            throw x
        } catch let f as Fehler {
            if f.stoppt { return .gestoppt(code: f.code, hinweis: f.hinweis) }
            return .fehlgeschlagen(code: f.code, errno: f.errno)
        } catch {
            return .fehlgeschlagen(code: "unerwartet", errno: errnoVon(error))
        }
    }

    /// Die Schritte einer Datei.
    private struct Lauf {
        let a: Analyse
        let journal: Commander.JournalSchreiber
        let fs: CommanderDateisystem
        let volumes: VolumeAuskunft
        let abbruch: @Sendable () -> Bool
        var nr: Int { a.ref.nr }
        var ziel: Commander.Pfad { a.zielOrt }
        var p: Commander.Pfad { a.zielOrt.eltern }

        func fest(_ z: Commander.JournalZeile) throws {
            do { try journal.fest(z) } catch { throw Fehler(code: "journal.schreiben", errno: MetadatenRueckgaengig.errnoVon(error)) }
        }
        func lose(_ z: Commander.JournalZeile) throws {
            do { try journal.lose(z) } catch { throw Fehler(code: "journal.schreiben", errno: MetadatenRueckgaengig.errnoVon(error)) }
        }
        func absicht(_ s: String, pfade: [String: Commander.Pfad] = [:], stats: [String: Commander.Kennung] = [:], extra: [String: String]? = nil) throws {
            var z = MetadatenRueckgaengig.zeile("zurueckAbsicht", nr: nr, s)
            if !pfade.isEmpty { z.pfade = pfade }
            if !stats.isEmpty { z.stats = stats.mapValues { MetadatenRueckgaengig.mitVolume($0, a.v) } }
            z.extra = extra
            try fest(z)
        }
        func fertig(_ s: String, ergebnis: String, stat: Commander.Kennung? = nil, papierkorb: Commander.Pfad? = nil, grund: String? = nil,
                    extra: [String: String]? = nil) throws {
            var z = MetadatenRueckgaengig.zeile("zurueckFertig", nr: nr, s)
            z.ergebnis = ergebnis; z.grund = grund; z.papierkorb = papierkorb; z.extra = extra
            z.stat = stat.map { MetadatenRueckgaengig.mitVolume($0, a.v) }
            try lose(z)
        }
        func ds<T>(_ code: String, _ f: () throws -> T) throws -> T {
            do { return try f() }
            catch let x as Commander.SimulierterAbsturz { throw x }
            catch let x as Fehler { throw x }
            catch { throw Fehler(code: code, errno: MetadatenRueckgaengig.errnoVon(error)) }
        }
        /// Sicherheitsnetz: unsere Datei muss unmittelbar vor dem verändernden Schritt noch am Zielnamen liegen (H3).
        func zielNochUnsere() throws -> Commander.Kennung {
            guard let k = try ds("ziel.lesen", { try fs.kennung(ziel) }),
                  MetadatenRueckgaengig.istUnsere(k, ref: a.ref, zielOrt: ziel, v: a.v, dauerhaft: a.dauerhaft, fs: fs, abbruch: abbruch) == nil
            else { throw Fehler(code: "ziel.geaendert") }
            return k
        }
        func zielKennung() -> Commander.Kennung? { (try? fs.kennung(ziel)) ?? nil }

        // Sicherung aus dem Papierkorb zurückholen (nur auf ausdrückliche Bestätigung; überschreibt nie)
        func sicherungHolen() throws -> (Commander.Pfad, Commander.Kennung) {
            guard let von = a.sImPapierkorb, let k = a.sImPapierkorbK, let soll = a.sSoll else { throw Fehler(code: "sicherung.fehlt") }
            try sicherungsordnerAnlegen(soll.eltern)
            try absicht("rueck.holen", pfade: ["von": von, "nach": soll], stats: ["objekt": k])
            do {
                try CommanderPapierkorb.zurueckholen(von: von, nach: soll, erwartet: k, fs: fs, volumes: volumes)
            } catch let x as Commander.SimulierterAbsturz { throw x }
            catch {
                try MetadatenRueckgaengig.weich { try fertig("rueck.holen", ergebnis: "nichtBegonnen", grund: "holen.fehlgeschlagen") }
                throw Fehler(code: "sicherung.holen", errno: MetadatenRueckgaengig.errnoVon(error))
            }
            let neu = try ds("sicherung.lesen") { try fs.kennung(soll) } ?? k
            try fertig("rueck.holen", ergebnis: "teil", stat: neu)
            return (soll, neu)
        }

        func sicherungsordnerAnlegen(_ dir: Commander.Pfad) throws {
            if (try ds("sicherungsordner.lesen") { try fs.kennung(dir) }) != nil { return }
            let wurzel = dir.eltern
            let pK = try ds("ordner.lesen") { try fs.kennung(p) }
            if (try ds("sicherungsordner.lesen") { try fs.kennung(wurzel) }) == nil {
                guard pK?.istOrdner == true else { throw Fehler(code: "ordner.fehlt") }
                do { try fs.ordnerAnlegen(wurzel, modus: 0o700, eltern: pK) }
                catch let x as Commander.SimulierterAbsturz { throw x }
                catch Commander.DateiFehler.sys(let c) where c == EEXIST {}
                catch { throw Fehler(code: "sicherungsordner.anlegen", errno: MetadatenRueckgaengig.errnoVon(error)) }
            }
            do { try fs.ordnerAnlegen(dir, modus: 0o700, eltern: try fs.kennung(wurzel)) }
            catch let x as Commander.SimulierterAbsturz { throw x }
            catch Commander.DateiFehler.sys(let c) where c == EEXIST {}
            catch { throw Fehler(code: "sicherungsordner.anlegen", errno: MetadatenRueckgaengig.errnoVon(error)) }
        }

        func leereOrdnerAufraeumen(_ dirs: [Commander.Pfad]) throws {
            for d in dirs {
                guard let k = try? fs.kennung(d), k.istOrdner, let e = try? fs.eintraege(in: d), e.isEmpty else { continue }
                try MetadatenRueckgaengig.weich { try fs.leerenOrdnerEntfernen(d, erwartet: k) }
            }
        }

        // MARK: Beiseitelegen (Papierkorb, sonst Ablage)

        /// `nil` = das Volume hat einen Papierkorb.
        func ablageZiel(_ pf: Commander.Pfad) throws -> Commander.Pfad? {
            guard MetadatenAblage.noetig(a.v) else { return nil }
            return try ds("ablage.ziel") { try MetadatenAblage.ziel(fuer: pf, lauf: MetadatenAblage.lauf(sicherung: a.sSoll ?? a.sOrt), fs: fs) }
        }

        func beiseite(_ pf: Commander.Pfad, erwartet k: Commander.Kennung, ablage: Commander.Pfad?) throws -> Commander.Pfad {
            guard let ablage else { return try CommanderPapierkorb.weglegen(pf, erwartet: k, fs: fs, volumes: volumes).ort }
            try MetadatenAblage.verschieben(pf, nach: ablage, erwartet: k, fs: fs, volumes: volumes)
            return ablage
        }

        /// Nach einem Fehler: Ist sicher nichts geschehen? Mit Ablage nur, wenn am Ziel unsere Datei liegt und die Ablage leer ist
        /// (oder der Ablagename schon vorher fremd belegt war). Außerdem leere Ablageordner entfernen.
        func nichtsGeschehen(_ k: Commander.Kennung, ablage: Commander.Pfad?, fehler: Error) throws -> Bool {
            guard let ablage else { return zielKennung() != nil }
            guard gleichesObjekt(zielKennung(), k, dauerhaft: a.dauerhaft) else { return false }
            let belegt = MetadatenRueckgaengig.errnoVon(fehler) == EEXIST
            guard belegt || ((try? fs.kennung(ablage)) ?? nil) == nil else { return false }
            try MetadatenAblage.aufraeumen(ablage.eltern, fs: fs)
            return true
        }

        func merken(_ info: inout Info, _ ort: Commander.Pfad, ablage: Commander.Pfad?) {
            if ablage != nil { info.dateiAbgelegt = ort } else { info.dateiImPapierkorb = ort }
        }

        // MARK: Neue Begleitdatei: Datei in den Papierkorb

        func begleitNeu() throws -> Ausgang {
            let k = try zielNochUnsere()
            let ablage = try ablageZiel(ziel)
            var pfade = ["ziel": ziel]
            pfade["ablage"] = ablage
            try absicht("rueck.weglegen", pfade: pfade, stats: ["ziel": k], extra: ["weg": "begleitNeu"])
            var info = Info(weg: .begleitNeu)
            info.schwaechererPruefung = a.schwaecher
            do {
                let ort = try beiseite(ziel, erwartet: k, ablage: ablage)
                merken(&info, ort, ablage: ablage)
                try MetadatenRueckgaengig.weich { try fs.sync(p, voll: true) }
                try fertig("rueck.weglegen", ergebnis: "ok", papierkorb: ort)
            } catch let x as Commander.SimulierterAbsturz { throw x }
            catch let f as Fehler { throw f }
            catch {
                // Nichts geschehen (oder Ergebnis unklar): Zustand lesen, nie raten.
                if try nichtsGeschehen(k, ablage: ablage, fehler: error) { try MetadatenRueckgaengig.weich { try fertig("rueck.weglegen", ergebnis: "nichtBegonnen", grund: "papierkorb") }; throw Fehler(code: "papierkorb", errno: MetadatenRueckgaengig.errnoVon(error)) }
                throw Fehler(code: "papierkorb.unklar", errno: nil, stoppt: true, hinweis: "Datei \(ziel.text)" + (ablage.map { ", Ablage \($0.text)" } ?? ""))
            }
            return .zurueckgenommen(info)
        }

        // MARK: Swap-Weg

        func swap() throws -> Ausgang {
            var info = Info(weg: .swap)
            info.schwaechererPruefung = a.schwaecher
            var sOrt = a.sOrt, sK = a.sK
            if a.sImPapierkorb != nil { let (p2, k2) = try sicherungHolen(); sOrt = p2; sK = k2; info.sicherungAusPapierkorbGeholt = true }
            guard let s = sOrt, let sk = sK, let o = a.ref.o else { throw Fehler(code: "sicherung.fehlt") }
            let unsere = try zielNochUnsere()
            guard let sdirK = try ds("sicherungsordner.lesen", { try fs.kennung(s.eltern) }), sdirK.istOrdner,
                  let pK = try ds("ordner.lesen", { try fs.kennung(p) }) else { throw Fehler(code: "ordner.fehlt") }
            // Die Sicherung ist noch das Original (Inode O), unmittelbar vor dem Tausch.
            guard let sJetzt = try ds("sicherung.lesen", { try fs.kennung(s) }), gleichesObjekt(sJetzt, sk, dauerhaft: a.dauerhaft) else {
                throw Fehler(code: "sicherung.geaendert")
            }
            try absicht("tausch.zurueck", pfade: ["ziel": ziel, "sicherung": s], stats: ["ziel": unsere, "objekt": o], extra: ["weg": "swap"])
            do { try fs.tauschen(a: s, b: ziel, elternA: sdirK, elternB: pK) }
            catch let x as Commander.SimulierterAbsturz { throw x }
            catch {
                // Was ist geschehen? Der Zielname entscheidet (Inode), nie die Fehlermeldung.
                let k = zielKennung()
                if gleichesObjekt(k, sJetzt, dauerhaft: a.dauerhaft) && !gleichesObjekt(k, unsere, dauerhaft: a.dauerhaft) {
                    // trotz des Fehlers geschehen: weiter wie nach Erfolg
                } else if gleichesObjekt(k, unsere, dauerhaft: a.dauerhaft) {
                    try MetadatenRueckgaengig.weich { try fertig("tausch.zurueck", ergebnis: "nichtBegonnen", grund: "tausch.fehlgeschlagen") }
                    throw Fehler(code: "tausch.zurueck", errno: MetadatenRueckgaengig.errnoVon(error))
                } else {
                    throw Fehler(code: "tausch.unklar", errno: nil, stoppt: true, hinweis: "Datei \(ziel.text)")
                }
            }
            // Prüfen: Das Original am Zielnamen, unsere Datei unter dem Namen der Sicherung.
            let unklar = Fehler(code: "tausch.unerwartet", errno: nil, stoppt: true, hinweis: "Datei \(ziel.text), Sicherung \(s.text)")
            guard gleichesObjekt(zielKennung(), sJetzt, dauerhaft: a.dauerhaft), let kS = (try? fs.kennung(s)) ?? nil, kS.artWert == .datei
            else { throw unklar }
            // Unter S muss unsere **unveränderte** Datei liegen. Hat ein anderes Programm sie während der Prüfung ersetzt oder in ihr geschrieben,
            // zurücktauschen (wie beim Schreiben): seine Änderung bleibt am Namen.
            if !gleichesObjekt(kS, unsere, dauerhaft: a.dauerhaft) || kS.groesse != unsere.groesse || kS.mtimeNs != unsere.mtimeNs {
                do { try fs.tauschen(a: s, b: ziel, elternA: sdirK, elternB: pK) }
                catch let x as Commander.SimulierterAbsturz { throw x }
                catch {}
                guard gleichesObjekt(zielKennung(), kS, dauerhaft: a.dauerhaft), gleichesObjekt(try? fs.kennung(s), sJetzt, dauerhaft: a.dauerhaft)
                else { throw unklar }
                try MetadatenRueckgaengig.weich { try fertig("tausch.zurueck", ergebnis: "nichtBegonnen", grund: "geaendert") }
                return .uebersprungen(.geaendertSeitdem)
            }
            try MetadatenRueckgaengig.weich { try fs.sync(p, voll: true) }
            try MetadatenRueckgaengig.weich { try fs.sync(s.eltern, voll: true) }
            // Unsere geschriebene Fassung in den Papierkorb (nie löschen). Ohne Papierkorb bleibt sie in der Sicherung liegen.
            if let k = try? fs.kennung(s) {
                do {
                    let g = try CommanderPapierkorb.weglegen(s, erwartet: k, fs: fs, volumes: volumes)
                    info.dateiImPapierkorb = g.ort
                } catch let x as Commander.SimulierterAbsturz { throw x }
                catch { info.dateiBleibtInSicherung = s }
            }
            try fertig("tausch.zurueck", ergebnis: "ok", stat: zielKennung(), papierkorb: info.dateiImPapierkorb,
                       extra: info.dateiBleibtInSicherung != nil ? ["bleibtInSicherung": "ja"] : nil)
            let lauf = s.eltern, wurzel = lauf.eltern
            if wurzel.name == Commander.rohbytes(".ordnerwerk-sicherung") { try leereOrdnerAufraeumen([lauf, wurzel]) }
            return .zurueckgenommen(info)
        }

        // MARK: Kopie-Weg

        func kopie() throws -> Ausgang {
            var info = Info(weg: .kopie)
            info.schwaechererPruefung = a.schwaecher
            info.sicherungBleibt = true
            var sOrt = a.sOrt, sK = a.sK
            if a.sImPapierkorb != nil { let (p2, k2) = try sicherungHolen(); sOrt = p2; sK = k2; info.sicherungAusPapierkorbGeholt = true }
            guard let s = sOrt, let sk = sK else { throw Fehler(code: "sicherung.fehlt") }
            let unsere = try zielNochUnsere()
            guard let pK = try ds("ordner.lesen", { try fs.kennung(p) }), pK.istOrdner else { throw Fehler(code: "ordner.fehlt") }
            let neben = p.anhaengen(Commander.neuerZwischenname())

            // (1) W′ neben dem Ziel, aus der Sicherung. Die Absicht steht vor der Kopie (der Name steht fest).
            try absicht("rueck.neben", pfade: ["neben": neben, "sicherung": s, "ziel": ziel], stats: ["ziel": unsere, "sicherung": sk], extra: ["weg": "kopie"])
            func wegraeumen() throws { try weglegenWeich(neben) }
            let nebenK: Commander.Kennung
            do {
                _ = try ds("rueck.kopieren") {
                    try fs.zwischendateiKopieren(von: s, erwartet: sk, nach: neben, elternZiel: pK, abbruch: abbruch, bytes: { _ in })
                }
                // Rechte, Besitz, ACL und Erstelldatum aus dem Ziel (das gleich in den Papierkorb geht); Zeiten (Änderungsdatum) von der Sicherung,
                // die dem Original gleicht (Entwurf 4 Schritt 7): so trägt die zurückgekehrte Datei das Änderungsdatum des Originals.
                _ = try ds("rechte.fchmod") { try fs.rechteUebernehmen(von: ziel, auf: neben) }
                if let st = MetadatenRueckgaengig.lstatRoh(s) {
                    try zaehle(&info) { try fs.zeitenSetzen(neben, zugriffNs: MetadatenIdentitaet.ns(st.st_atimespec), aenderungNs: MetadatenIdentitaet.ns(st.st_mtimespec)) }
                }
                if let st = MetadatenRueckgaengig.lstatRoh(ziel) {
                    try zaehle(&info) { try fs.erstelldatumSetzen(neben, ns: MetadatenIdentitaet.ns(st.st_birthtimespec)) }
                }
                if !a.v.dateisystemOhneACL {
                    let e = try ds("acl.setzen") { try fs.attributeUebertragen(von: ziel, auf: neben, zeiten: false) }
                    if e != 0 { info.attributeNichtGesetzt += 1 }
                }
                try ds("sync.neben") { try fs.sync(neben, voll: true) }
                guard let nk = try ds("neben.lesen", { try fs.kennung(neben) }) else { throw Fehler(code: "neben.fehlt") }
                nebenK = nk
                try fertig("rueck.neben", ergebnis: "teil", stat: nk)
            } catch let x as Commander.SimulierterAbsturz { throw x }
            catch let f as Fehler {
                try wegraeumen()
                try MetadatenRueckgaengig.weich { try fertig("rueck.neben", ergebnis: "nichtBegonnen", grund: f.code) }
                throw f
            }

            // H3: das Ziel noch einmal gegen das Journal prüfen (jemand hat währenddessen etwas geändert ⇒ nichts anfassen)
            let zielK: Commander.Kennung
            do { zielK = try zielNochUnsere() } catch let f as Fehler {
                try wegraeumen()
                try MetadatenRueckgaengig.weich { try fertig("rueck.neben", ergebnis: "nichtBegonnen", grund: f.code) }
                return .uebersprungen(.geaendertSeitdem)
            }

            // (2) Ziel in den Papierkorb (nie überschreiben, nie löschen)
            let ablage: Commander.Pfad?
            do { ablage = try ablageZiel(ziel) } catch let f as Fehler {
                try wegraeumen()
                try MetadatenRueckgaengig.weich { try fertig("rueck.neben", ergebnis: "nichtBegonnen", grund: f.code) }
                throw f
            }
            var pfade = ["ziel": ziel, "neben": neben]
            pfade["ablage"] = ablage
            try absicht("rueck.weglegen", pfade: pfade, stats: ["ziel": zielK])
            let weg: Commander.Pfad
            do { weg = try beiseite(ziel, erwartet: zielK, ablage: ablage) }
            catch let x as Commander.SimulierterAbsturz { throw x }
            catch {
                if try nichtsGeschehen(zielK, ablage: ablage, fehler: error) {
                    // nichts geschehen: W′ aufräumen, Rückgängig kann wiederholt werden
                    try wegraeumen()
                    try MetadatenRueckgaengig.weich { try fertig("rueck.weglegen", ergebnis: "nichtBegonnen", grund: "papierkorb") }
                    try MetadatenRueckgaengig.weich { try fertig("rueck.neben", ergebnis: "nichtBegonnen", grund: "papierkorb") }
                    throw Fehler(code: "papierkorb", errno: MetadatenRueckgaengig.errnoVon(error))
                }
                throw Fehler(code: "papierkorb.unklar", errno: nil, stoppt: true, hinweis: "Datei \(ziel.text), Kopie \(neben.text)" + (ablage.map { ", Ablage \($0.text)" } ?? ""))
            }
            merken(&info, weg, ablage: ablage)
            let wo = ablage == nil ? "im Papierkorb" : "in \(weg.text)"

            // (3) W′ auf den Zielnamen, nie überschreibend. Die Absicht steht **vor** dem Abschluss von (2): solange der Zielname leer ist, ist
            // im Protokoll immer ein Schritt offen, sonst sähe der Wiederanlauf den Lauf nicht.
            do {
                try absicht("rueck.einsetzen", pfade: ["neben": neben, "ziel": ziel])
                try fertig("rueck.weglegen", ergebnis: "teil", papierkorb: weg)
            } catch let f as Fehler {
                throw Fehler(code: f.code, errno: f.errno, stoppt: true,
                             hinweis: "Ihre geschriebene Fassung liegt \(wo), die Originalfassung als \(neben.text)")
            }
            do {
                try fs.umbenennen(von: neben, nach: ziel, modus: CommanderPapierkorb.modus(a.v), elternVon: pK, elternNach: pK)
            } catch let x as Commander.SimulierterAbsturz { throw x }
            catch {
                // Trotz Fehler geschehen? Der Zielname trägt W′.
                if !gleichesObjekt(zielKennung(), nebenK, dauerhaft: a.dauerhaft) || (try? fs.kennung(neben)) != nil {
                    throw Fehler(code: "rueck.einsetzen", errno: MetadatenRueckgaengig.errnoVon(error), stoppt: true,
                                 hinweis: "Ihre geschriebene Fassung liegt \(wo), die Originalfassung als \(neben.text)")
                }
            }
            try MetadatenRueckgaengig.weich { try fs.sync(p, voll: true) }
            try fertig("rueck.einsetzen", ergebnis: "ok", stat: zielKennung())
            return .zurueckgenommen(info)
        }

        private func zaehle(_ info: inout Info, _ f: () throws -> Void) throws {
            do { try f() }
            catch let x as Commander.SimulierterAbsturz { throw x }
            catch { info.attributeNichtGesetzt += 1 }
        }

        /// Eine unfertige Kopie W′ (unsere eigene Zwischendatei) in den Papierkorb; nie `unlink`.
        private func weglegenWeich(_ pf: Commander.Pfad) throws {
            guard let k = try? fs.kennung(pf), k.artWert == .datei else { return }
            try MetadatenRueckgaengig.weich { _ = try beiseite(pf, erwartet: k, ablage: try ablageZiel(pf)) }
        }
    }

    // MARK: Einordnung nach Tabelle 10.4 (Wiederanlauf mitten im Rückgängig)

    /// `nil`, wenn für diese Nr kein Rückgängig-Schritt offen ist. Verändert nichts. Liefert die Einordnung samt Angeboten; **nie** beides
    /// automatisch („W′ einsetzen“ oder „aus dem Papierkorb zurückholen“ sind zwei getrennte Angebote), nichts bei einer dritten Kennung.
    static func einordnen(nr: Int, zeilen z: [Commander.JournalZeile], fs: CommanderDateisystem, volumes: VolumeAuskunft) -> MetadatenWiederanlauf.Datei? {
        guard let r = Referenz(nr: nr, zeilen: z), !r.fehler, r.tauschFertig, let letzte = r.offeneSchritte.last else { return nil }
        typealias WA = MetadatenWiederanlauf
        var d = WA.Datei(nr: nr, ziel: r.ziel, modus: r.modus, status: .fertig)
        d.rueck = .unklar
        let zielOrt: Commander.Pfad, dauerhaft: Bool
        switch ort(r.ziel, bezug: bezug(r), volumes: volumes) {
        case .nichtAngeschlossen: d.status = .nichtAngeschlossen; return d
        case .unklar: d.status = .unklar; d.hinweis = .laufwerkUnklar; return d
        case .ort(let p, let dh): zielOrt = p; dauerhaft = dh
        }
        let zk = (try? fs.kennung(zielOrt)) ?? nil
        func ortVon(_ p: Commander.Pfad?) -> Commander.Pfad? {
            guard let p else { return nil }
            if case .ort(let o, _) = ort(p, bezug: bezug(r), volumes: volumes) { return o }
            return nil
        }
        let unsere = r.ergebnis ?? r.wRef
        let istUnsere = zk != nil && gleichesObjekt(zk, unsere, dauerhaft: dauerhaft)
        // Swap-Weg: Das Original (Inode O) am Zielnamen.
        let istOriginal = r.modus == "swap" && zk != nil && gleichesObjekt(zk, r.o, dauerhaft: dauerhaft)
        // Kopie-Weg: W′ neben dem Ziel (Name aus der Absicht, Kennung aus `rueck.neben` fertig).
        let nebenJ = z.last(where: { $0.t == "zurueckAbsicht" && $0.s == "rueck.neben" })?.pfade?["neben"]
        let nebenOrt = ortVon(nebenJ)
        let nebenK = nebenOrt.flatMap { (try? fs.kennung($0)) ?? nil }
        let nebenFertig = z.last(where: { $0.t == "zurueckFertig" && $0.s == "rueck.neben" && $0.ergebnis == "teil" })?.stat
        // Unsere Datei: unter dem Namen der Sicherung (Swap-Weg) oder im Papierkorb.
        let sJ = z.last(where: { $0.t == "zurueckAbsicht" && $0.s == "tausch.zurueck" })?.pfade?["sicherung"]
        let sOrt = ortVon(sJ)
        var unsereUnterS = false
        if let sOrt, let k = (try? fs.kennung(sOrt)) ?? nil, k.artWert == .datei, !gleichesObjekt(k, r.o, dauerhaft: dauerhaft) {
            if gleichesObjekt(k, unsere, dauerhaft: dauerhaft) && k.groesse == unsere?.groesse && k.mtimeNs == unsere?.mtimeNs {
                unsereUnterS = true; d.rueckDatei = WA.Rest(pfad: sOrt, kennung: k)
            } else {
                d.fremde = [sOrt]      // eine neuere oder bearbeitete Datei: nennen, nie als „unsere“ in den Papierkorb
            }
        }
        var imPapierkorb = false
        // Volume ohne Papierkorb: der Ablageort steht in der Absicht.
        let ablageJ = z.last(where: { $0.t == "zurueckAbsicht" && $0.s == "rueck.weglegen" })?.pfade?["ablage"]
        if let unsere, let o = ortVon(ablageJ), let k = (try? fs.kennung(o)) ?? nil, gleichesObjekt(k, unsere, dauerhaft: dauerhaft) {
            imPapierkorb = true; d.rueckPapierkorb = WA.Rest(pfad: o, kennung: k)
        } else if let unsere {
            let gemerkt = z.last(where: { $0.t == "zurueckFertig" && $0.papierkorb != nil })?.papierkorb
            if case .gefunden(let pk) = CommanderPapierkorb.suchen(kennung: unsere, name: r.ziel.name, gemerkt: gemerkt, aufVolume: zielOrt,
                                                                  dauerhafteIDs: dauerhaft, fs: fs), let k = (try? fs.kennung(pk)) ?? nil {
                imPapierkorb = true; d.rueckPapierkorb = WA.Rest(pfad: pk, kennung: k)
            }
        }
        // Ohne dauerhafte IDs können W′ und unsere Datei gleich aussehen: „am Ziel“ nur, wenn W′ nicht mehr am Nebennamen liegt und,
        // falls beides passt, unsere Fassung wirklich beiseitegelegt wurde (sonst gälte „nicht zurückgenommen“ als erledigt).
        let istNeben = zk != nil && nebenK == nil && nebenFertig != nil && gleichesObjekt(zk, nebenFertig, dauerhaft: dauerhaft)
            && (dauerhaft || !istUnsere || imPapierkorb)
        d.rueckZiel = zielOrt
        func rest() -> WA.Rest? {
            guard let nebenOrt, let k = nebenK, k.artWert == .datei, k.nlink == 1, Commander.istZwischenname(nebenOrt.name), nebenOrt.eltern == zielOrt.eltern
            else { return nil }
            return WA.Rest(pfad: nebenOrt, kennung: k)
        }

        switch letzte {
        case "tausch.zurueck":
            if istOriginal {
                // Zeile 1: zurückgetauscht, unsere Datei liegt noch unter S oder schon im Papierkorb
                d.rueck = .zurueckgenommen
                // Ohne Papierkorb bleibt unsere Datei in der Sicherung liegen (wie beim Rückgängig selbst).
                let weglegbar = unsereUnterS && !MetadatenAblage.noetig(volumes.faehigkeiten(fuer: zielOrt.eltern.text))
                d.angebote = [.rueckNachtragen(nr: nr)] + (weglegbar ? [.rueckDateiInPapierkorb(nr: nr)] : [])
            } else if istUnsere {
                // Zeile 2: nicht begonnen
                d.rueck = .nichtBegonnen
                d.angebote = [.rueckSchliessen(nr: nr)]
            } else { d.hinweis = zk == nil ? .zielFehlt : .dritteKennung }       // Zeile 5: unklar, nichts anbieten
        case "rueck.weglegen", "rueck.einsetzen", "rueck.neben", "rueck.holen":
            if zk == nil {
                if let _ = nebenK, nebenFertig != nil {
                    // Zeile 3: Fenster zwischen (2) und (3). Zwei getrennte Angebote, nie beides automatisch.
                    d.rueck = .fenster
                    d.angebote = [.rueckEinsetzen(nr: nr)] + (imPapierkorb ? [.rueckAusPapierkorbHolen(nr: nr)] : [])
                    if let x = rest() { d.reste = [x] }
                } else if nebenJ == nil && imPapierkorb {
                    // neue Begleitdatei: das Ziel liegt im Papierkorb
                    d.rueck = .zurueckgenommen
                    d.angebote = [.rueckNachtragen(nr: nr), .rueckAusPapierkorbHolen(nr: nr)]
                } else { d.hinweis = .zielFehlt }
            } else if istNeben {
                // `rueck.einsetzen` ist geschehen, das Journal weiß es noch nicht
                d.rueck = .zurueckgenommen
                d.angebote = [.rueckNachtragen(nr: nr)]
            } else if istUnsere {
                // Zeile 4: nicht begonnen, W′ liegt noch neben dem Ziel
                d.rueck = .nichtBegonnen
                if let x = rest() { d.reste = [x]; d.angebote = [.rueckResteInPapierkorb(nr: nr)] }
                else { d.angebote = [.rueckSchliessen(nr: nr)] }
            } else { d.hinweis = .dritteKennung }       // Zeile 5
        default: break
        }
        return d
    }
}

extension VolumeFaehigkeiten {
    /// Volumes ohne ACL (FAT, exFAT, SMB): `attributeUebertragen` für die ACL entfällt.
    var dateisystemOhneACL: Bool { MetadatenDateiMerkmale.ohnePosixRechte.contains(dateisystem) }
}
