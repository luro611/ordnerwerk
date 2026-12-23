import Foundation
import Darwin
import CryptoKit

/// Die Pipeline **einer** Datei (Block 5, Entwurf 4): ein Zustandsautomat `Z0` bis `Z6`. Jede verändernde Operation geht über
/// `CommanderDateisystem` (Kill-Punkte der Tests). Das Original wird nie von ExifTool angefasst; ExifTool bekommt nur den Namen einer
/// Arbeitskopie im Arbeitsordner. **Nach dem Austausch gibt es kein Verwerfen mehr** (Befund H-C): nur verschieben, zurücktauschen oder stoppen.

enum MetadatenBetriebsart: String, Sendable, Equatable {
    /// APFS: Arbeitskopie und Original tauschen atomar die Namen; das Original wird die Sicherung.
    case swap
    /// Alle anderen Volumes: Sicherungskopie neben der Datei, dann überschreibendes `rename`.
    case ersetzen
    /// Neue Begleitdatei: `RENAME_EXCL`, keine Sicherung.
    case neu
}

enum MetadatenZustand: Int, Sendable, Comparable {
    case z0 = 0, z1, z2, z3, z4, z5, z6
    static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
}

struct MetadatenAusgangInfo: Sendable, Equatable {
    var betriebsart: MetadatenBetriebsart
    /// Ort der Sicherung (`nil` bei neuer Begleitdatei).
    var sicherung: Commander.Pfad?
    var attributeNichtGesetzt = 0
    /// Kopie-Betriebsart mit Quarantäne: das System schreibt den Zeitstempel um (M4-b).
    var quarantaeneErneuert = false
    /// Das Journal ließ sich nach dem Austausch nicht mehr schreiben: der Lauf stoppt nach dieser Datei.
    var journalDefekt = false
    /// Reste (Pfade), die nicht aufgeräumt werden konnten.
    var reste: [String] = []
}

enum MetadatenDateiAusgang: Sendable, Equatable {
    case geaendert(MetadatenAusgangInfo)
    case unveraendert
    case uebersprungen(MetadatenUebersprungen)
    /// Übersprungen aus einem Grund ohne eigenen Plan-Text (z. B. `arbeitsordner.unbrauchbar`); die Oberfläche (5f) zeigt den Code.
    case uebersprungenIntern(String)
    case fehlgeschlagen(code: String, meldung: String, errno: Int32?, journal: Bool, reste: [String])
    /// Abbruch bis 9.1: Arbeitskopie verworfen, Original unberührt.
    case abgebrochen
    /// Z4 ohne Ausweg: der Lauf stoppt, das Journal bleibt offen, A bleibt unangetastet.
    case gestoppt(code: String, hinweis: String)
    /// `RENAME_SWAP` gemeldet, aber `ENOTSUP`/`EINVAL`: der Lauf schaltet für dieses Volume auf die Kopie um und wiederholt die Datei einmal.
    case swapUnbrauchbar

    var istFehler: Bool { if case .fehlgeschlagen = self { return true } else { return false } }
}

/// Alles, was die Pipeline von außen braucht.
struct MetadatenDateiKontext: Sendable {
    var fs: CommanderDateisystem
    var volumes: VolumeAuskunft
    var werkzeug: MetadatenWerkzeug
    var journal: Commander.JournalSchreiber
    /// Name des Laufs (Ordner `.ordnerwerk-sicherung/<Lauf>`).
    var lauf: String
    /// Prüfstufe „Gründlich“ (Bild-Hash vorher/nachher).
    var gruendlich = true
    var aenderungsdatumBeibehalten = false
    var umgebung: CommanderSchutz.Umgebung
    var abbruch: @Sendable () -> Bool = { false }
    /// `false`, wenn der Swap auf diesem Volume schon einmal mit `ENOTSUP`/`EINVAL` scheiterte.
    var swapErlaubt = true
    /// Frisch gelesene Merkmale der Bilddatei (Tests können ersetzen).
    var merkmale: @Sendable (Commander.Pfad, CommanderSchutz.Umgebung) -> MetadatenDateiMerkmale = { p, u in
        MetadatenDateiMerkmale.lesen(URL(fileURLWithPath: p.text), umgebung: u)
    }
}

final class MetadatenDatei {
    struct Fehler: Error {
        var code: String
        var meldung = ""
        var errno: Int32?
        var uebersprungen: MetadatenUebersprungen?
        var intern: String?
        var abbruch = false
        var swapNichtUnterstuetzt = false
        var stoppt: String?
        var journal = false
        init(_ code: String) { self.code = code }
    }

    // Eingabe
    private let ctx: MetadatenDateiKontext
    private let datei: MetadatenPlanDatei
    private let nr: Int
    // Pfade
    private let bild: Commander.Pfad
    private let z: Commander.Pfad
    private let p: Commander.Pfad
    private let a: Commander.Pfad
    private let wName: String
    private let w: Commander.Pfad
    private let sdirRoot: Commander.Pfad
    private var sdir: Commander.Pfad
    private var s: Commander.Pfad
    // Zustand
    private(set) var zustand = MetadatenZustand.z0
    private var betriebsart = MetadatenBetriebsart.ersetzen
    private var v = VolumeFaehigkeiten.unbekannt()
    private var pK: Commander.Kennung?
    private var aK: Commander.Kennung?
    private var sdirK: Commander.Kennung?
    private var wK: Commander.Kennung?
    private var wHash = ""
    private var aclGesetzt = false
    private var sTmp: Commander.Pfad?
    private var sTmpVorhanden = false
    private var sVorhanden = false
    private var sKennung: Commander.Kennung?
    private var info = MetadatenAusgangInfo(betriebsart: .ersetzen)
    private var reste: [String] = []
    private var vorher: MetadatenPruefung.Lesung?

    init(datei: MetadatenPlanDatei, nr: Int, kontext: MetadatenDateiKontext) {
        self.datei = datei; self.nr = nr; ctx = kontext
        bild = datei.pfadRoh ?? Commander.Pfad(datei.pfad)
        z = datei.zielRoh ?? bild
        p = z.eltern
        a = p.anhaengen(".ordnerwerk-tmp")
        wName = String(decoding: Commander.neuerZwischenname(), as: UTF8.self)
        w = a.anhaengen(wName)
        sdirRoot = p.anhaengen(".ordnerwerk-sicherung")
        sdir = sdirRoot.anhaengen(kontext.lauf)
        s = sdir.anhaengen(z.name)
    }

    /// Betriebsart `neu`: die Begleitdatei gibt es noch nicht.
    private var neu: Bool { datei.neueBegleitdatei }
    /// Block 5d: Betriebsart `aendern` auf einer **vorhandenen** `.xmp` (Arbeitskopie = Kopie der `.xmp`; Original ist die Begleitdatei,
    /// das Bild bleibt unberührt). Ziel, Identität und Sicherung gehören der Begleitdatei.
    private var begleitUpdate: Bool { datei.begleitVorhanden }
    /// Ziel ist eine XMP-Datei (neu oder vorhanden): kein Bild-Hash, keine Bildmaße, jede Warnung ist ein Fehler (Entwurf N2-5).
    private var xmp: Bool { datei.erwarteterTyp == "XMP" }
    /// Die Datei, deren Merkmale vor dem Austausch frisch gelesen werden: bei einer vorhandenen Begleitdatei sie selbst, sonst das Bild.
    private var pruefDatei: Commander.Pfad { begleitUpdate ? z : bild }
    private var ident: MetadatenIdentitaet? { datei.identitaet }
    private var ohnePosix: Bool { MetadatenDateiMerkmale.ohnePosixRechte.contains(v.dateisystem) }
    private var fs: CommanderDateisystem { ctx.fs }

    // MARK: Hilfen

    /// Fehler der Dateisystem-Schnittstelle in `Fehler` umsetzen; `SimulierterAbsturz` geht **unverändert** durch.
    private func ds<T>(_ code: String, _ f: () throws -> T) throws -> T {
        do { return try f() }
        catch let a as Commander.SimulierterAbsturz { throw a }
        catch let e as Fehler { throw e }
        catch let e {
            var x = Fehler(code)
            x.errno = Self.errnoVon(e)
            if let d = e as? Commander.DateiFehler {
                switch d {
                case .abgebrochen: x.abbruch = true
                case .quelleGeaendert: x.uebersprungen = .hatSichGeaendert
                default: break
                }
            }
            throw x
        }
    }

    /// Nicht fatal: Fehler zählen (`Attribute nicht gesetzt`); nur der simulierte Absturz geht weiter.
    @discardableResult
    private func zaehle(_ f: () throws -> Int32?) throws -> Bool {
        do {
            if let r = try f(), r != 0 { info.attributeNichtGesetzt += 1; return false }
            return true
        } catch let a as Commander.SimulierterAbsturz { throw a }
        catch { info.attributeNichtGesetzt += 1; return false }
    }

    /// Wie `zaehle`, ohne Zählung (Aufräumen).
    @discardableResult
    private func weich(_ f: () throws -> Void) throws -> Bool {
        do { try f(); return true }
        catch let a as Commander.SimulierterAbsturz { throw a }
        catch { return false }
    }

    static func errnoVon(_ e: Error) -> Int32? {
        if let d = e as? Commander.DateiFehler, case .sys(let c) = d { return c }
        if let j = e as? Commander.JournalFehler, case .schreiben(let c) = j { return c }
        if let k = e as? CommanderPapierkorb.Fehler, case .verweigert(let c) = k { return c }
        return nil
    }

    private func zeile(_ t: String, _ schritt: String? = nil) -> Commander.JournalZeile {
        var j = Commander.JournalZeile(t: t); j.nr = nr; j.s = schritt; return j
    }

    private func fest(_ j: Commander.JournalZeile) throws {
        do { try ctx.journal.fest(j) } catch {
            var x = Fehler("journal.schreiben"); x.errno = Self.errnoVon(error); x.journal = true; throw x
        }
    }
    private func lose(_ j: Commander.JournalZeile) throws {
        do { try ctx.journal.lose(j) } catch {
            var x = Fehler("journal.schreiben"); x.errno = Self.errnoVon(error); x.journal = true; throw x
        }
    }

    private func kennungMitVolume(_ k: Commander.Kennung) -> Commander.Kennung {
        var k = k; k.volumeUUID = v.volumeUUID; k.mountpunkt = v.mountpunkt; k.freigabe = v.freigabe; return k
    }

    private func hex(_ d: Data) -> String { d.map { String(format: "%02x", $0) }.joined() }

    private func lstatRoh(_ pf: Commander.Pfad) -> stat? {
        var st = stat()
        return pf.mitC({ lstat($0, &st) }) == 0 ? st : nil
    }

    /// Ist `k` das Original (Inode O)? Ohne dauerhafte IDs nach Art, Größe und mtime.
    private func istOriginal(_ k: Commander.Kennung?) -> Bool {
        guard let k, let o = ident?.kennung else { return false }
        // Objekt-Identität (Inode), nicht Inhalt: Ein im Swap-Fenster verändertes Original bleibt das Original und muss zurückgetauscht werden.
        if v.dauerhafteIDs { return k.inode == o.inode && k.artWert == o.artWert }
        return k.gleich(wie: o, inodeZaehlt: false)
    }
    /// Ist `k` unsere geschriebene Datei W?
    private func istW(_ k: Commander.Kennung?) -> Bool {
        guard let k, let wk = wK else { return false }
        return v.dauerhafteIDs ? k.inode == wk.inode && k.artWert == .datei : k.gleich(wie: wk, inodeZaehlt: false)
    }

    private func pruefeAbbruch() throws {
        if ctx.abbruch() { var x = Fehler("abbruch"); x.abbruch = true; throw x }
    }

    private func ordnerBrauchbar(_ pf: Commander.Pfad) -> Bool {
        guard let st = lstatRoh(pf), st.st_mode & S_IFMT == S_IFDIR else { return false }
        if ohnePosix { return true }
        return st.st_uid == geteuid() && st.st_mode & 0o777 == 0o700
    }

    // MARK: Ablauf

    func ausfuehren() throws -> MetadatenDateiAusgang {
        do {
            if let g = try vorab() { return g }
            try arbeitskopieAnlegen()            // 2
            try pruefeAbbruch()
            try vorherLesen()                    // 3
            try pruefeAbbruch()
            try schreibenUndPruefen()            // 4, 5
            try pruefeAbbruch()
            try vollenden()                      // 6
            try sicherungVorbereiten()           // 7
            try pruefeAbbruch()
            try originalPruefen()                // 8, 8b
            zustand = .z2
            try pruefeAbbruch()                  // letzte Möglichkeit abzubrechen: ab 9.1 nicht mehr
            try austausch()                      // 9
            try aufraeumen()                     // 10
            return .geaendert(info)
        } catch let a as Commander.SimulierterAbsturz {
            throw a
        } catch let f as Fehler {
            return try fehlerBehandeln(f)
        } catch {
            var f = Fehler("unerwartet"); f.errno = Self.errnoVon(error)
            return try fehlerBehandeln(f)
        }
    }

    // MARK: Schritt 1: Vorabprüfung (frisch)

    private func vorab() throws -> MetadatenDateiAusgang? {
        for pf in [bild, z] where Array(pf.text.utf8) != pf.bytes { return .uebersprungen(.nichtLesbar("pfad")) }
        if !neu && ident == nil { return .uebersprungen(.hatSichGeaendert) }
        let m = ctx.merkmale(pruefDatei, ctx.umgebung)
        if let g = MetadatenVorabpruefung.pruefen(frisch: m, gegen: datei) { return .uebersprungen(g) }
        if let g = begleitMehrdeutig() { return .uebersprungen(g) }
        v = ctx.volumes.faehigkeiten(fuer: p.text)
        if v.nurLesen || !MetadatenVorabpruefung.erlaubteDateisysteme.contains(v.dateisystem) {
            return .uebersprungen(.laufwerkNichtUnterstuetzt(v.dateisystem))
        }
        if neu { betriebsart = .neu }
        else { betriebsart = v.renameSwap && ctx.swapErlaubt ? .swap : .ersetzen }
        info.betriebsart = betriebsart
        // Nr. 9: Platz (Klon 2×, Kopie 3×, Begleitdatei 1 MiB)
        let bedarf: Int64 = neu ? 1_048_576 : datei.groesse * (v.klonen ? 2 : 3)
        if !MetadatenVorabpruefung.platzReicht(frei: fs.freierPlatz(bei: p), bedarf: bedarf) { return .uebersprungen(.zuWenigPlatz) }
        return nil
    }

    /// Bei einer vorhandenen Begleitdatei: ist inzwischen eine zweite Namensform entstanden (nicht mehr eindeutig)?
    private func begleitMehrdeutig() -> MetadatenUebersprungen? {
        guard begleitUpdate else { return nil }
        let b = ctx.merkmale(bild, ctx.umgebung)
        return b.begleitdateiAnzahl > 1 ? .begleitdateiMehrdeutig : nil
    }

    // MARK: Schritt 2: Arbeitsordner und Arbeitskopie

    private func arbeitskopieAnlegen() throws {
        guard let pk = try ds("ordner.lesen", { try fs.kennung(p) }), pk.istOrdner else { throw Fehler("ordner.fehlt") }
        if let i = ident, v.dauerhafteIDs, i.elternIno != 0, UInt64(pk.inode) != i.elternIno {
            var x = Fehler("ordner.geaendert"); x.uebersprungen = .hatSichGeaendert; throw x
        }
        pK = pk
        // 2.1: Absicht (fest), erst danach darf Bestand entstehen
        var j = zeile("absicht", "arbeit")
        j.pfade = ["ziel": z, "arbeitsordner": a, "arbeit": w, "args": a.anhaengen(wName + ".args"), "sicherung": s]
        if let i = ident { j.stats = ["ziel": kennungMitVolume(i.kennung)] }
        var extra = ["modus": betriebsart.rawValue, "betrieb": neu ? "neu" : "aendern",
                     "sicherungsart": betriebsart == .swap ? "swap" : (betriebsart == .ersetzen ? "kopie" : "keine")]
        if let i = ident { extra["ctime"] = String(i.ctimeNs) }
        if let u = v.volumeUUID { extra["volume"] = u }
        j.extra = extra
        try fest(j)
        zustand = .z1

        // 2.2: A
        try arbeitsordnerBereitstellen()

        // 2.3: W
        if neu {
            wK = try ds("arbeitskopie.anlegen") { try fs.dateiAnlegen(w, inhalt: MetadatenSchreibAufruf.minimalXMPPaket, eltern: aK) }
        } else if let i = ident {
            wK = try ds("arbeitskopie.anlegen") {
                try fs.zwischendateiKopieren(von: z, erwartet: i.kennung, nach: w, elternZiel: aK, abbruch: ctx.abbruch, bytes: { _ in })
            }
        }
        // 2.4: Laufzeitschutz zu T-A3
        guard MetadatenSchreibAufruf.arbeitskopieGeeignet(ordner: a.text, name: wName, originalInode: neu ? nil : ident?.kennung.inode) else {
            throw Fehler("arbeitskopie.ungeeignet")
        }
        var f = zeile("fertig", "arbeit")
        f.stat = wK
        try lose(f)
    }

    private func arbeitsordnerBereitstellen() throws {
        if let k = try ds("arbeitsordner.lesen", { try fs.kennung(a) }) {
            guard ordnerBrauchbar(a) else { var x = Fehler("arbeitsordner.unbrauchbar"); x.intern = "arbeitsordner.unbrauchbar"; throw x }
            aK = k
            // Reste früherer Läufe werden nur gezählt und gemeldet, nie übernommen (Entwurf 4 Schritt 2.2).
            let fremd = ((try? fs.eintraege(in: a)) ?? []).count
            if fremd > 0 { info.reste.append("arbeitsordner.fremde:\(fremd)") }
        } else {
            do { try fs.ordnerAnlegen(a, modus: 0o700, eltern: pK) }
            catch let x as Commander.SimulierterAbsturz { throw x }
            catch Commander.DateiFehler.sys(let c) where c == EEXIST {}
            catch let e { var x = Fehler("arbeitsordner.anlegen"); x.errno = Self.errnoVon(e); throw x }
            guard let k = try ds("arbeitsordner.lesen", { try fs.kennung(a) }), ordnerBrauchbar(a) else {
                var x = Fehler("arbeitsordner.unbrauchbar"); x.intern = "arbeitsordner.unbrauchbar"; throw x
            }
            aK = k
        }
    }

    // MARK: Schritt 3: Vorher lesen

    /// Typen, die die Pipeline schreibt (Entwurf 4 Schritt 3).
    static let erlaubteTypen: Set<String> = ["JPEG", "TIFF", "PNG", "XMP"]

    /// Auch bei „Schnell“ nötig: Trägt die Datei Offset-Tags (jedes TIFF, JPEG mit Vorschaubild), verschieben sie sich beim
    /// Schreiben, und nur der Bild-Hash belegt, dass das Bild dasselbe blieb (Entwurf 5.2, F5).
    private var hashWegenOffsets = false
    private var hashen: Bool { (ctx.gruendlich || hashWegenOffsets) && !xmp }

    private func vorherLesen() throws {
        func lesen() throws -> MetadatenPruefung.Lesung {
            switch try ctx.werkzeug.lesen(ordner: a.text, name: wName, mitHash: hashen, abbruch: ctx.abbruch) {
            case .failure: throw Fehler("lesen.vorher")
            case .success(let l): return l
            }
        }
        vorher = try lesen()
        if !hashen, !xmp, vorher?.ansicht.felder.contains(where: MetadatenPruefung.istOffsetTag) == true {
            hashWegenOffsets = true
            vorher = try lesen()
        }
        let typ = vorher?.ansicht.felder.first { $0.gruppe0 == "File" && $0.name == "FileType" }?.wert ?? ""
        // Opus 5b/5c: harte Positivliste; ein leerer erwarteter Typ ist ein Fehler (nie „was gelesen wurde, wird erwartet“).
        let erwartet = datei.erwarteterTyp
        if erwartet.isEmpty || !Self.erlaubteTypen.contains(erwartet) || typ != erwartet {
            var x = Fehler("typ.vorher"); x.meldung = typ; throw x
        }
    }

    // MARK: Schritte 4 und 5: ExifTool schreibt in W, Prüfung durch Lesen

    private func schreibenUndPruefen() throws {
        var auftrag = MetadatenSchreibAufruf.Auftrag(arbeitsordner: a.text, arbeitsname: wName, datei: datei,
                                                      originalInode: neu ? nil : ident?.kennung.inode)
        auftrag.umkodieren = datei.warnungen.contains(.iimUmkodieren)
        auftrag.digestNachfuehren = vorher.map { MetadatenSchreibAufruf.digestAktuell($0.ansicht) } ?? false
        auftrag.groesse = datei.groesse
        auftrag.netz = datei.netz
        let r = try ctx.werkzeug.schreiben(auftrag, abbruch: ctx.abbruch)
        switch r {
        case .failure(.verweigert(let c)): throw Fehler(c)
        case .failure(.prozess): throw Fehler("exiftool.prozess")
        case .success(.fehlgeschlagen(let code, let meldung)):
            var x = Fehler(code); x.meldung = meldung; x.abbruch = code == "exiftool.abbruch"; throw x
        case .success: break
        }
        // Schritt 5
        guard let vorher else { throw Fehler("lesen.vorher") }
        let n: MetadatenPruefung.Lesung
        switch try ctx.werkzeug.lesen(ordner: a.text, name: wName, mitHash: hashen, abbruch: ctx.abbruch) {
        case .failure: throw Fehler("lesen.nachher")
        case .success(let l): n = l
        }
        let endgroesse = lstatRoh(w).map { Int64($0.st_size) } ?? 0
        var e = MetadatenPruefung.Eingabe(vorher: vorher.ansicht, nachher: n.ansicht, aenderungen: datei.aenderungen,
                                          erwarteterTyp: datei.erwarteterTyp)
        e.neueBegleitdatei = neu
        e.groesseVorher = wK?.groesse ?? 0
        e.groesseNachher = endgroesse
        e.hashVorher = vorher.bildHash
        e.hashNachher = n.bildHash
        e.hashPflicht = hashen
        let befunde = MetadatenPruefung.pruefen(e)
        if let b = befunde.first {
            var x = Fehler("pruefung." + Self.befundCode(b))
            // Nur Namen, nie Werte (Entwurf 5.2).
            switch b {
            case .abweichung(let n), .offsetOhneHash(let n), .neueDateiFremdeFelder(let n): x.meldung = n.joined(separator: ", ")
            case .planwert(let t): x.meldung = t
            default: break
            }
            throw x
        }
    }

    static func befundCode(_ b: MetadatenPruefung.Befund) -> String {
        switch b {
        case .planwert: "planwert"
        case .abweichung: "abweichung"
        case .hashUngleich: "hashUngleich"
        case .hashFehlt: "hashFehlt"
        case .offsetOhneHash: "offsetOhneHash"
        case .groesse: "groesse"
        case .typ: "typ"
        case .bildGroesse: "bildGroesse"
        case .neueWarnung: "neueWarnung"
        case .neueDateiFremdeFelder: "neueDateiFremdeFelder"
        case .lesen: "lesen"
        }
    }

    // MARK: Schritt 6: W vollenden

    private func vollenden() throws {
        if let i = ident, !neu {
            // 6.1: Rechte, Gruppe, Besitzer (der Klon des Commanders hat `0600`); `fchmod`-Fehler und fremder Besitzer verwerfen die Datei.
            let gruppe = try ds("rechte.fchmod") { try fs.rechteUebernehmen(von: z, auf: w) }
            if gruppe != 0 { info.attributeNichtGesetzt += 1 }
            // 6.3: nie weiter offen als das Original
            if let st = lstatRoh(w), UInt16(st.st_mode & 0o777) & ~(i.kennung.modus & 0o777) != 0 { throw Fehler("rechte.weiterOffen") }
            // 6.2: Zeiten, zuletzt das Erstelldatum
            if ctx.aenderungsdatumBeibehalten {
                try zaehle { try fs.zeitenSetzen(w, zugriffNs: i.zugriffNs, aenderungNs: i.kennung.mtimeNs); return nil }
            }
            try zaehle { try fs.erstelldatumSetzen(w, ns: i.erstelldatumNs); return nil }
        } else if neu {
            // Neue Begleitdatei: Rechte des Bildes (der Besitzer des Bildes ist nicht zwingend der Benutzer, dann nur zählen).
            try zaehle { try fs.rechteUebernehmen(von: bild, auf: w) }
            // Opus 5b/5c (Entscheidung): Modus des Bildes, aber mindestens `0600` für den Besitzer; ein `0444`-Bild vererbt keinen Schreibschutz.
            if let st = lstatRoh(w), st.st_mode & 0o600 != 0o600 {
                try zaehle { try fs.modusSetzen(w, modus: UInt16(st.st_mode & 0o777) | 0o600); return nil }
            }
        }
        // 6.4: Identität des Ergebnisses, dann Daten auf Platte
        if datei.netz { wHash = Self.teilHash(w) ?? "" }
        else { wHash = hex(try ds("hash.arbeitskopie") { try fs.pruefsumme(w, abbruch: ctx.abbruch) }) }
        try ds("sync.arbeitskopie") { try fs.sync(w, voll: true) }
        wK = try ds("arbeitskopie.lesen") { try fs.kennung(w) }
        if wK == nil { throw Fehler("arbeitskopie.fehlt") }
    }

    /// Erste und letzte 4 MiB plus Größe (Netzlaufwerke, Entwurf 10.2).
    static func teilHash(_ pf: Commander.Pfad) -> String? {
        let fd = pf.mitC { open($0, O_RDONLY | O_NOFOLLOW | O_CLOEXEC) }
        if fd < 0 { return nil }
        defer { close(fd) }
        var st = stat()
        if fstat(fd, &st) != 0 { return nil }
        let groesse = Int64(st.st_size), block = 4 * 1_048_576
        var h = SHA256()
        var n = groesse.bigEndian
        withUnsafeBytes(of: &n) { h.update(bufferPointer: $0) }
        func lies(_ ab: Int64, _ laenge: Int) -> Bool {
            var puffer = [UInt8](repeating: 0, count: laenge)
            let r = puffer.withUnsafeMutableBytes { pread(fd, $0.baseAddress, laenge, off_t(ab)) }
            if r < 0 { return false }
            h.update(data: Data(puffer[0..<r]))
            return true
        }
        guard lies(0, Int(min(groesse, Int64(block)))) else { return nil }
        if groesse > Int64(block) { guard lies(max(Int64(block), groesse - Int64(block)), Int(min(groesse - Int64(block), Int64(block)))) else { return nil } }
        return h.finalize().map { String(format: "%02x", $0) }.joined()
    }

    // MARK: Schritt 7: Sicherung vorbereiten

    private func exklusiv() -> Commander.Umbenennen { v.renameExcl ? .exklusiv : .pruefenDann }

    private func sicherungsOrdner() throws {
        for (pf, eltern) in [(sdirRoot, pK), (sdir, nil)] {
            if let k = try ds("sicherungsordner.lesen", { try fs.kennung(pf) }) {
                guard ordnerBrauchbar(pf), k.istOrdner else { var x = Fehler("sicherungsordner.unbrauchbar"); x.intern = "arbeitsordner.unbrauchbar"; throw x }
            } else {
                var el: Commander.Kennung? = eltern
                if el == nil { el = try ds("sicherungsordner.lesen") { try fs.kennung(sdirRoot) } }
                do { try fs.ordnerAnlegen(pf, modus: 0o700, eltern: el) }
                catch let x as Commander.SimulierterAbsturz { throw x }
                catch Commander.DateiFehler.sys(let c) where c == EEXIST {}
                catch let e { var x = Fehler("sicherungsordner.anlegen"); x.errno = Self.errnoVon(e); throw x }
            }
        }
        sdirK = try ds("sicherungsordner.lesen") { try fs.kennung(sdir) }
        try ds("sync.eltern") { try fs.sync(p, voll: true) }
    }

    private func sicherungVorbereiten() throws {
        if betriebsart == .neu { return }
        try sicherungsOrdner()
        guard betriebsart == .ersetzen, let i = ident else { return }
        // Kopie-Betriebsart: Sicherungskopie neben der Datei, vollständig und dem Original gleichend, **vor** der Absicht zum Austausch.
        let tmp = sdir.anhaengen(Commander.neuerZwischenname())
        sTmp = tmp
        // Opus 5b/5c: Die Absicht (fest) steht **vor** der Kopie, damit der Wiederanlauf auch eine halbe S-tmp kennt (ohne Kennung: der Name steht fest).
        var j = zeile("absicht", "sicherung")
        j.pfade = ["sicherungTmp": tmp, "sicherung": s]
        try fest(j)
        sTmpVorhanden = true
        _ = try ds("sicherung.kopieren") {
            try fs.zwischendateiKopieren(von: z, erwartet: i.kennung, nach: tmp, elternZiel: sdirK, abbruch: ctx.abbruch, bytes: { _ in })
        }
        try zaehle { try fs.rechteUebernehmen(von: z, auf: tmp) }
        try zaehle { try fs.zeitenSetzen(tmp, zugriffNs: i.zugriffNs, aenderungNs: i.kennung.mtimeNs); return nil }
        try zaehle { try fs.erstelldatumSetzen(tmp, ns: i.erstelldatumNs); return nil }
        try ds("sync.sicherung") { try fs.sync(tmp, voll: true) }
        try ds("sicherung.umbenennen") { try fs.umbenennen(von: tmp, nach: s, modus: exklusiv(), elternVon: sdirK, elternNach: sdirK) }
        sTmpVorhanden = false
        sVorhanden = true
        // Der endgültige Name der Sicherung muss auf der Platte stehen, **bevor** das Original überschrieben wird (exFAT).
        try ds("sync.sicherungsordner") { try fs.sync(sdir, voll: true) }
        var f = zeile("fertig", "sicherung")
        f.stat = try ds("sicherung.lesen") { try fs.kennung(s) }
        sKennung = f.stat
        try lose(f)
        // Quarantäne wird bei der Kopie vom System umgeschrieben (M4-b); der Bericht sagt es einmal.
        let hat = z.mitC { getxattr($0, "com.apple.quarantine", nil, 0, 0, XATTR_NOFOLLOW) } >= 0
        info.quarantaeneErneuert = hat
    }

    // MARK: Schritt 8 und 8b

    private func originalPruefen() throws {
        let m = ctx.merkmale(pruefDatei, ctx.umgebung)
        if let g = MetadatenVorabpruefung.pruefen(frisch: m, gegen: datei) ?? begleitMehrdeutig() {
            var x = Fehler("original.geaendert"); x.uebersprungen = g; throw x
        }
        guard let pNeu = try ds("ordner.lesen", { try fs.kennung(p) }), let pk = pK, pNeu.inode == pk.inode,
              let aNeu = try ds("ordner.lesen", { try fs.kennung(a) }), let ak = aK, aNeu.inode == ak.inode else {
            var x = Fehler("ordner.geaendert"); x.uebersprungen = .hatSichGeaendert; throw x
        }
        if betriebsart != .neu, let sd = sdirK, try ds("ordner.lesen", { try fs.kennung(sdir) })?.inode != sd.inode {
            var x = Fehler("ordner.geaendert"); x.uebersprungen = .hatSichGeaendert; throw x
        }
        if !fs.schreibbar(p) { var x = Fehler("ordner.nichtBeschreibbar"); x.uebersprungen = .ordnerNichtBeschreibbar; throw x }
        if neu, try ds("ziel.lesen", { try fs.kennung(z) }) != nil {
            var x = Fehler("begleitdatei.entstanden"); x.uebersprungen = .begleitdateiVorhanden; throw x
        }
        // Gesamtprüfung Block 5, Befund 9: auch eine inzwischen entstandene **andere Namensform** (`Name.xmp`, `Name.<Endung>.xmp`, `.XMP`)
        // zählt; sonst gäbe es zwei Begleitdateien (mehrdeutig). Dann wird übersprungen, nichts geschrieben.
        if neu, ctx.merkmale(bild, ctx.umgebung).begleitdateiVorhanden {
            var x = Fehler("begleitdatei.entstanden"); x.uebersprungen = .begleitdateiVorhanden; throw x
        }
        // 8b: ACL erst jetzt, unmittelbar vor 9.1 (eine „deny delete“-ACL macht W sonst unlöschbar)
        if !neu, !ohnePosix {
            let hatACL = MetadatenACL.hatEintraege(z)
            aclGesetzt = true
            let e = try ds("acl.setzen") { try fs.attributeUebertragen(von: z, auf: w, zeiten: false) }
            if e != 0 {
                if hatACL { var x = Fehler("acl.setzen"); x.errno = e; throw x }
                info.attributeNichtGesetzt += 1
            }
            // Opus 5b/5c: ACL und Flags sind jetzt gesetzt; die Daten gehen vor `absicht tausch` noch einmal voll auf Platte.
            try ds("sync.arbeitskopie") { try fs.sync(w, voll: true) }
        }
    }

    // MARK: Schritt 9: Austausch

    private func austausch() throws {
        guard let wk = wK else { throw Fehler("arbeitskopie.fehlt") }
        // 9.1: Absicht (fest). Ohne Journal kein Austausch.
        var j = zeile("absicht", "tausch")
        j.pfade = ["ziel": z, "arbeit": w, "sicherung": s]
        var st: [String: Commander.Kennung] = ["arbeit": kennungMitVolume(wK ?? wk)]
        if let i = ident { st["ziel"] = kennungMitVolume(i.kennung) }
        j.stats = st
        var extra = ["hash": wHash, "modus": betriebsart.rawValue, "identitaet": datei.netz ? "teil" : "voll"]
        if let i = ident { extra["ctime"] = String(i.ctimeNs) }
        j.extra = extra
        try fest(j)
        zustand = .z3

        // 9.2
        switch betriebsart {
        case .swap: try swapAustausch()
        case .ersetzen: try ersetzenAustausch()
        case .neu: try neuAustausch()
        }
        zustand = .z5

        // 9.3: Dauerhaftigkeit der Verzeichniseinträge (Fehler hier lassen die Datei nicht scheitern)
        try weich { try fs.sync(p, voll: true) }
        if betriebsart != .neu { try weich { try fs.sync(sdir, voll: true) } }
        if betriebsart == .swap { try weich { try fs.sync(a, voll: true) } }

        // 9.4: fertig
        var f = zeile("fertig", "tausch")
        f.stat = (try? fs.kennung(z)).map { kennungMitVolume($0) }
        if betriebsart != .neu { f.pfade = ["sicherung": s] }
        f.extra = ["modus": betriebsart.rawValue]
        // Block 5e: ctime **nach** dem Swap (der Swap ändert sie bewusst): Rückgängig prüft damit „unsere Datei, seitdem unberührt“ (Entwurf 10.2, M-9).
        if let st = lstatRoh(z) { f.extra?["ctime"] = String(MetadatenIdentitaet.ns(st.st_ctimespec)) }
        do { try lose(f) } catch { info.journalDefekt = true }
        zustand = .z6
        if betriebsart != .neu { info.sicherung = s }

        // 9.5: ACL der Sicherungskopie erst jetzt (Zustand Z5, Fehler nur zählen)
        if betriebsart == .ersetzen, !ohnePosix {
            try zaehle { try fs.attributeUebertragen(von: z, auf: s, zeiten: false) }
        }
    }

    private func swapAustausch() throws {
        guard let wk = wK, let o = ident?.kennung else { throw Fehler("arbeitskopie.fehlt") }
        do { try fs.tauschen(a: w, b: z, elternA: aK, elternB: pK) }
        catch let x as Commander.SimulierterAbsturz { throw x }
        catch let e {
            // Was ist geschehen? Der Zielname entscheidet (Inode), nie die Fehlermeldung.
            let k = try? fs.kennung(z)
            if istOriginal(k) {
                var x = Fehler("tausch.fehlgeschlagen"); x.errno = Self.errnoVon(e)
                if let c = x.errno, c == ENOTSUP || c == EINVAL { x.swapNichtUnterstuetzt = true }
                throw x
            }
            guard istW(k) else { throw stopp("tausch.unklar") }
            // Der Austausch ist trotz des Fehlers geschehen: weiter wie nach Erfolg.
        }
        zustand = .z4
        // Prüfen: Zielname hat W, der Name W hat das Original, unverändert seit Schritt 8
        let kz = try? fs.kennung(z), kw = try? fs.kennung(w)
        guard istW(kz), let kw, kw.artWert == .datei else { throw stopp("tausch.unerwartet") }
        if kw.inode != o.inode {
            // Opus 5b/5c: Ein Dritter hat das Ziel zwischen Schritt 8 und dem Swap ersetzt: unter W liegt jetzt dessen (neuere) Datei.
            // Zurücktauschen, sobald der Zielname W trägt und der Name W eine reguläre Datei ungleich W ist; nichts geht verloren.
            try zurueckkehren("tausch.geaendert", uebersprungen: .hatSichGeaendert)
        }
        if kw.groesse != o.groesse || kw.mtimeNs != o.mtimeNs {
            // Geändert im Mikrosekundenfenster: zurücktauschen (nur wenn der Zielname noch auf W zeigt)
            try zurueckkehren("tausch.geaendert", uebersprungen: .hatSichGeaendert)
        }
        _ = wk
        try originalInSicherung()
    }

    /// Z4: das Original liegt unter dem Arbeitsnamen W in A und geht nach S.
    private func originalInSicherung() throws {
        guard let o = ident?.kennung else { return }
        func verschieben(_ nach: Commander.Pfad, _ elternK: Commander.Kennung?) throws {
            do { try fs.umbenennen(von: w, nach: nach, modus: exklusiv(), elternVon: aK, elternNach: elternK) }
            catch let x as Commander.SimulierterAbsturz { throw x }
            catch let e {
                // Trotz Fehler schon dort?
                if let k = try? fs.kennung(nach), k.inode == o.inode { return }
                throw e
            }
        }
        do { try verschieben(s, sdirK); return }
        catch let x as Commander.SimulierterAbsturz { throw x }
        catch let e1 {
            // (1) ein erneuter Versuch; bei EEXIST mit neuem Laufunterordner
            var ziel = s, ordnerK = sdirK
            if Self.errnoVon(e1) == EEXIST {
                let neuerOrdner = sdirRoot.anhaengen(ctx.lauf + "-2")
                do {
                    // Opus 5b/5c: Der Ausweichort steht im Journal, **bevor** das Original dorthin geht (der Wiederanlauf findet es so in jedem Modus).
                    var aw = zeile("absicht", "sicherung.ausweich")
                    aw.pfade = ["sicherung": neuerOrdner.anhaengen(z.name), "ordner": neuerOrdner]
                    try fest(aw)
                    if (try? fs.kennung(neuerOrdner)) == nil { try fs.ordnerAnlegen(neuerOrdner, modus: 0o700, eltern: nil) }
                    ordnerK = try? fs.kennung(neuerOrdner)
                    ziel = neuerOrdner.anhaengen(z.name)
                    sdir = neuerOrdner
                } catch let x as Commander.SimulierterAbsturz { throw x }
                catch {}
            }
            do { try verschieben(ziel, ordnerK); s = ziel; sdirK = ordnerK; return }
            catch let x as Commander.SimulierterAbsturz { throw x }
            catch {
                // (2) zurücktauschen, (3) sonst stoppen
                var x = Fehler("sicherung.nichtMoeglich"); x.errno = Self.errnoVon(e1)
                try zurueckkehren("sicherung.nichtMoeglich", errno: x.errno)
            }
        }
    }

    /// Hat der Rück-Swap gewirkt? Unsere Datei liegt wieder unter dem Namen W und der Zielname trägt etwas anderes (Original oder Fremddatei).
    private func rueckSwapGeschehen() -> Bool {
        let kz = try? fs.kennung(z), kw = try? fs.kennung(w)
        guard let kz, kz.artWert == .datei else { return false }
        return !istW(kz) && istW(kw)
    }

    /// Z4: Rück-Swap. Nur wenn der Zielname noch auf W zeigt **und** der Name W eine reguläre Datei ungleich W ist (das Original oder, wenn ein
    /// Dritter das Ziel vor dem Swap ersetzt hat, dessen Datei; Opus 5b/5c); sonst stoppt der Lauf.
    /// Gelingt es, steht unsere Datei wieder unter dem Namen W (Zustand `Z1`) und das Verwerfen ist erlaubt; es wird als `Fehler` gemeldet.
    private func zurueckkehren(_ code: String, errno: Int32? = nil, uebersprungen: MetadatenUebersprungen? = nil) throws {
        let kz = try? fs.kennung(z), kw = try? fs.kennung(w)
        guard istW(kz), let kw, kw.artWert == .datei, !istW(kw) else { throw stopp("tausch.rueckNichtMoeglich") }
        var j = zeile("absicht", "tausch.rueck")
        j.pfade = ["ziel": z, "arbeit": w]
        j.grund = code
        do { try fest(j) } catch { throw stopp("journal.schreiben") }
        do { try fs.tauschen(a: w, b: z, elternA: aK, elternB: pK) }
        catch let x as Commander.SimulierterAbsturz { throw x }
        catch {
            // Vielleicht trotzdem geschehen?
            if !rueckSwapGeschehen() { throw stopp("tausch.rueckScheitert") }
        }
        guard rueckSwapGeschehen() else { throw stopp("tausch.rueckUnerwartet") }
        var f = zeile("fertig", "tausch.rueck")
        f.stat = try? fs.kennung(z)
        try weich { try ctx.journal.lose(f) }
        zustand = .z1        // unsere Datei liegt unter W, das Original wieder am Zielnamen
        var x = Fehler(code); x.errno = errno; x.uebersprungen = uebersprungen
        throw x
    }

    private func stopp(_ code: String) -> Fehler {
        var x = Fehler(code); x.stoppt = code; return x
    }

    private func ersetzenAustausch() throws {
        // Nie ohne Sicherung weiter (Schritt 7): unmittelbar vor dem überschreibenden `rename` muss die Sicherungskopie noch da sein, dieselbe
        // und so groß wie das Original; und das Ziel muss noch das Original sein.
        guard let sk = sKennung, let o = ident?.kennung, let sJetzt = try? fs.kennung(s), sJetzt.artWert == .datei,
              sJetzt.gleich(wie: sk, inodeZaehlt: v.dauerhafteIDs), sJetzt.groesse == o.groesse else { throw Fehler("sicherung.nichtMoeglich") }
        guard istOriginal(try? fs.kennung(z)) else { var x = Fehler("original.geaendert"); x.uebersprungen = .hatSichGeaendert; throw x }
        do { try fs.umbenennen(von: w, nach: z, modus: .einfach, elternVon: aK, elternNach: pK) }
        catch let x as Commander.SimulierterAbsturz { throw x }
        catch let e {
            // Opus 5b/5c: Erfolg des `rename` zeigt das **Verschwinden des Namens W**, nicht Größe und mtime (ohne dauerhafte IDs gleich möglich).
            switch wNameBelegt() {
            case false?: return                  // W ist weg: der Austausch ist trotz des Fehlers geschehen
            case true?:
                // SMB ist nicht unteilbar: das Ziel kann schon entfernt sein, während W noch da ist. Dann **nichts** verwerfen, Lauf stoppen;
                // W und die Sicherung bleiben, der Wiederanlauf nennt sie.
                guard istOriginal(try? fs.kennung(z)) else { throw stopp("tausch.unklar") }
                var x = Fehler("tausch.fehlgeschlagen"); x.errno = Self.errnoVon(e); throw x
            case nil: throw stopp("tausch.unklar")
            }
        }
    }

    /// Gibt es den Namen W noch? `nil`, wenn das nicht zu lesen ist.
    private func wNameBelegt() -> Bool? {
        do { return try fs.kennung(w) != nil } catch { return nil }
    }

    private func neuAustausch() throws {
        do { try fs.umbenennen(von: w, nach: z, modus: exklusiv(), elternVon: aK, elternNach: pK) }
        catch let x as Commander.SimulierterAbsturz { throw x }
        catch let e {
            if wNameBelegt() == false, (try? fs.kennung(z)) != nil { return }   // W ist weg, das Ziel da: geschehen
            var x = Fehler("tausch.fehlgeschlagen"); x.errno = Self.errnoVon(e)
            if x.errno == EEXIST { x.code = "begleitdatei.entstanden"; x.uebersprungen = .begleitdateiVorhanden }
            throw x
        }
    }

    // MARK: Schritt 10: Aufräumen

    /// Entfernt eine **eigene** Zwischendatei (Entwurf 4 Schritt 10 und Commander 10.4): reguläre Datei, `nlink 1`, Name = Präfix + UUID
    /// (+ bekanntes Suffix), liegt in A, gehört diesem Lauf (Name enthält die UUID von W).
    private func entferneEigene(_ pf: Commander.Pfad) throws {
        guard pf.eltern == a, let k = try? fs.kennung(pf), k.artWert == .datei, k.nlink == 1 else { return }
        let name = String(decoding: pf.name, as: UTF8.self)
        guard name.hasPrefix(wName), ["", ".args", ".quelle", "_exiftool_tmp"].contains(String(name.dropFirst(wName.count))) else { return }
        if !(try weich { try fs.zwischendateiEntfernen(pf, erwartet: k) }) { reste.append(pf.text) }
    }

    private func leereOrdnerEntfernen(_ pf: Commander.Pfad) throws {
        guard let k = try? fs.kennung(pf), k.istOrdner, let e = try? fs.eintraege(in: pf), e.isEmpty else { return }
        try weich { try fs.leerenOrdnerEntfernen(pf, erwartet: k) }
    }

    private func aufraeumen() throws {
        for n in ["_exiftool_tmp", ".args", ".quelle"] { try entferneEigene(a.anhaengen(wName + n)) }
        try leereOrdnerEntfernen(a)
        info.reste += reste
    }

    // MARK: Schritt X: Verwerfen

    /// Nur in `Z0` bis `Z2` (und `Z3`, solange der Zielname noch das Original ist bzw. bei einer neuen Datei noch nicht W). **Nie** nach dem Swap.
    private func verwerfenErlaubt() -> Bool {
        switch zustand {
        case .z0, .z1, .z2: return true
        case .z3:
            if betriebsart != .swap { return wNameBelegt() == true }     // ersetzen/neu: W ist noch da, das `rename` ist nicht geschehen
            let k = try? fs.kennung(z)
            return istOriginal(k) && !istW(k)
        case .z4, .z5, .z6: return false
        }
    }

    private func verwerfen(code: String) throws {
        guard verwerfenErlaubt() else { throw stopp("verwerfen.verboten") }
        // W (nur, wenn es unsere Inode ist; sonst unberührt)
        if let k = try? fs.kennung(w), k.artWert == .datei, let wk = wK, k.inode == wk.inode {
            // `chmod -N` vor jedem Entfernen (Entwurf 4 Schritt 8b)
            if aclGesetzt { try weich { try fs.aclEntfernen(w) } }
            if !(try weich { try fs.zwischendateiEntfernen(w, erwartet: k) }) { reste.append(w.text) }
        } else if wK == nil, let k = try? fs.kennung(w), k.artWert == .datei, k.nlink == 1 {
            // W wurde angelegt, der Rückgabewert ging aber verloren (Fehler in der Kopie): nur unser Präfix im Arbeitsordner.
            if !(try weich { try fs.zwischendateiEntfernen(w, erwartet: k) }) { reste.append(w.text) }
        }
        for n in ["_exiftool_tmp", ".args", ".quelle"] { try entferneEigene(a.anhaengen(wName + n)) }
        // Sicherungskopie: eine vollständige Nutzerdatei, **in den Papierkorb**, nie `unlink`
        var kandidaten: [Commander.Pfad] = []
        if sTmpVorhanden, let t = sTmp { kandidaten.append(t) }
        if sVorhanden { kandidaten.append(s) }
        for pf in kandidaten {
            guard let k = try? fs.kennung(pf), k.artWert == .datei else { continue }
            do { _ = try CommanderPapierkorb.weglegen(pf, erwartet: k, fs: fs, volumes: ctx.volumes) }
            catch let x as Commander.SimulierterAbsturz { throw x }
            catch { reste.append(pf.text) }       // Volume ohne Papierkorb: bleibt liegen, wird gemeldet
        }
        try leereOrdnerEntfernen(a)
        if betriebsart != .neu {
            try leereOrdnerEntfernen(sdir)
            try leereOrdnerEntfernen(sdirRoot)
        }
        // Original unberührt? (Der Bericht prüft das.)
        var f = zeile("fehler")
        f.grund = code
        try weich { try ctx.journal.lose(f) }
    }

    #if DEBUG
    /// Nur Tests: Verwerfen in einem vorgegebenen Zustand (`verwerfenNachSwapVerboten`).
    func testVerwerfen(als z: MetadatenZustand) throws { zustand = z; try verwerfen(code: "test") }
    #endif

    // MARK: Fehlerbehandlung nach Zustand

    private func fehlerBehandeln(_ f: Fehler) throws -> MetadatenDateiAusgang {
        if let st = f.stoppt {
            return .gestoppt(code: st, hinweis: hinweis())
        }
        switch zustand {
        case .z0, .z1, .z2, .z3:
            do { try verwerfen(code: f.abbruch ? "abbruch" : f.code) }
            catch let x as Fehler where x.stoppt != nil { return .gestoppt(code: x.code, hinweis: hinweis()) }
        case .z4:
            // Nach dem Swap darf hier nichts mehr verworfen werden: die Antworten stehen in `swapAustausch`.
            return .gestoppt(code: f.code, hinweis: hinweis())
        case .z5, .z6:
            info.reste += reste
            return .geaendert(info)
        }
        if f.abbruch { return .abgebrochen }
        if f.swapNichtUnterstuetzt { return .swapUnbrauchbar }
        if let u = f.uebersprungen { return .uebersprungen(u) }
        if let i = f.intern { return .uebersprungenIntern(i) }
        return .fehlgeschlagen(code: f.code, meldung: f.meldung, errno: f.errno, journal: f.journal, reste: reste)
    }

    private func hinweis() -> String {
        betriebsart == .swap ? "Original liegt unter \(w.text)" : "Datei \(z.text)"
    }
}

extension MetadatenACL {
    /// Hat die Datei (oder der Link selbst) überhaupt ACL-Einträge?
    static func hatEintraege(_ pfad: Commander.Pfad) -> Bool {
        guard let acl = pfad.mitC({ acl_get_link_np($0, ACL_TYPE_EXTENDED) }) else { return false }
        defer { acl_free(UnsafeMutableRawPointer(acl)) }
        var eintrag: acl_entry_t?
        return acl_get_entry(acl, Int32(ACL_FIRST_ENTRY.rawValue), &eintrag) == 0
    }
}
