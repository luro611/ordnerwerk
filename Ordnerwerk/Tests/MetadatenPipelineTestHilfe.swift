import Foundation
import Darwin
@testable import Ordnerwerk

/// Test-Werkzeug (Block 5b): liefert „Vorher“ und „Nachher“ ohne Perl-Prozess. „Schreiben“ hängt eine Markierung an die Arbeitskopie an
/// (so lässt sich später sagen, ob eine Datei die geschriebene Fassung ist) und kann an jeder Stelle Fehler oder einen Absturz liefern.
final class FakeWerkzeug: MetadatenWerkzeug, @unchecked Sendable {
    static let marke = "|geschrieben"
    private let lock = NSLock()
    var typ = "JPEG"
    var hash: String? = "H"
    var bereitWert = true
    var schreibenErgebnis: Result<MetadatenSchreibAufruf.Ergebnis, MetadatenSchreibAufruf.Fehler> = .success(.ok)
    /// Läuft in `schreiben` vor dem Anhängen (Original verändern, Absturz auslösen …).
    var imSchreiben: (@Sendable (MetadatenSchreibAufruf.Auftrag) throws -> Void)?
    var nachherAendern: (@Sendable (inout [String: Any]) -> Void)?
    var vorherLesenScheitert = false
    private var geschrieben: [String: MetadatenPlanDatei] = [:]
    private(set) var auftraege: [MetadatenSchreibAufruf.Auftrag] = []
    private(set) var lesungen = 0

    func bereit() -> Bool { bereitWert }

    func lesen(ordner: String, name: String, mitHash: Bool, abbruch: (@Sendable () -> Bool)?) throws -> Result<MetadatenPruefung.Lesung, ExifToolFehler> {
        lock.lock(); lesungen += 1; let d = geschrieben[name]; lock.unlock()
        if d == nil && vorherLesenScheitert { return .failure(.unerwarteteAusgabe("x")) }
        var obj: [String: Any] = ["File:File:FileType": typ]
        if typ != "XMP" { obj["Composite:Composite:ImageSize"] = "48x32" }
        if let d {
            for a in d.aenderungen where !a.ausgelassen {
                let key = MetadatenPruefung.planSchluessel(a)
                if let e = a.eintraege { obj[key] = e } else if let n = a.neu { obj[key] = n }
            }
            nachherAendern?(&obj)
        }
        return .success(MetadatenPruefung.Lesung(ansicht: MAnsicht(obj), bildHash: mitHash ? hash : nil))
    }

    func schreiben(_ auftrag: MetadatenSchreibAufruf.Auftrag, abbruch: (@Sendable () -> Bool)?) throws -> Result<MetadatenSchreibAufruf.Ergebnis, MetadatenSchreibAufruf.Fehler> {
        lock.lock(); auftraege.append(auftrag); lock.unlock()
        try imSchreiben?(auftrag)
        let pfad = auftrag.arbeitsordner + "/" + auftrag.arbeitsname
        if let h = FileHandle(forWritingAtPath: pfad) {
            h.seekToEndOfFile(); h.write(Data(Self.marke.utf8)); try? h.close()
        }
        lock.lock(); geschrieben[auftrag.arbeitsname] = auftrag.datei; lock.unlock()
        return schreibenErgebnis
    }
}

/// Eine Testwelt für die Pipeline: ein Bildordner im Wegwerf-Baum, Test-Dateisystem (Kill-Punkte), Volume-Doppel, Journal in einer Datei.
final class PWelt: @unchecked Sendable {
    enum Modus: CaseIterable, CustomStringConvertible {
        case swapKlon, swapKopie, ersetzenKlon, ersetzenKopie, neu
        /// Block 5d: Betriebsart `aendern` auf einer **vorhandenen** `.xmp` neben einer RAW-Datei (die Begleitdatei ist das Original,
        /// das Bild bleibt unberührt). Nicht in `allCases`: die älteren Tests laufen über die fünf Betriebsarten des Bildes.
        case xmpSwap, xmpErsetzen
        static var allCases: [Modus] { [.swapKlon, .swapKopie, .ersetzenKlon, .ersetzenKopie, .neu] }
        static var xmpModi: [Modus] { [.xmpSwap, .xmpErsetzen] }
        var istXMP: Bool { self == .xmpSwap || self == .xmpErsetzen }
        var swap: Bool { self == .swapKlon || self == .swapKopie || self == .xmpSwap }
        var klon: Bool { self == .swapKlon || self == .ersetzenKlon || self == .xmpSwap }
        var description: String { switch self { case .swapKlon: "swapKlon"; case .swapKopie: "swapKopie"; case .ersetzenKlon: "ersetzenKlon"; case .ersetzenKopie: "ersetzenKopie"; case .neu: "neu"; case .xmpSwap: "xmpSwap"; case .xmpErsetzen: "xmpErsetzen" } }
    }

    let modus: Modus
    let b: TestBaum
    let ordner: String
    let ds: TestDS
    var vol: SimVolumes
    let werkzeug = FakeWerkzeug()
    let journalURL: URL
    let journal: Commander.JournalSchreiber
    let umgebung: CommanderSchutz.Umgebung
    let original: String
    let bildPfad: String
    let name: String
    /// Inhalt des Bildes (bei den XMP-Betriebsarten ungleich `original`, das dort der Inhalt der Begleitdatei ist).
    let bildInhalt: String

    /// Anderes Werkzeug (das echte ExifTool für die Mess-Tests).
    var echt: MetadatenWerkzeug?

    init(_ modus: Modus, name: String? = nil, inhalt: String? = nil, daten: Data? = nil, journalSenke: Commander.JournalSenke? = nil,
         dateisystem: String = "apfs", papierkorb: Bool = true, xmp: Data? = nil) throws {
        self.modus = modus
        b = try TestBaum()
        ordner = try b.ordner("bilder")
        _ = try b.ordner("home")
        ds = TestDS(papierkorb: b.p("trash"), klonen: modus.klon)
        var v = SimVolumes.standard(mount: b.pfad)
        v.renameSwap = modus.swap
        v.klonen = modus.klon
        v.dateisystem = dateisystem
        if !papierkorb { v.papierkorb = .nein }
        vol = SimVolumes(volumes: [v])
        umgebung = CommanderSchutz.Umgebung(home: b.p("home"), datenordner: b.p("home/Library/Application Support/Ordnerwerk"), mountpunkte: [])
        original = inhalt ?? "ORIGINAL-\(UUID().uuidString)"
        self.name = name ?? (modus == .neu || modus.istXMP ? "IMG_0001.nef" : "bild.jpg")
        if let daten {
            bildPfad = b.p("bilder/" + self.name)
            try daten.write(to: URL(fileURLWithPath: bildPfad))
            bildInhalt = ""
        } else if modus.istXMP {
            bildInhalt = "RAW-\(UUID().uuidString)"
            bildPfad = try b.datei("bilder/" + self.name, bildInhalt)
        } else {
            bildInhalt = original
            bildPfad = try b.datei("bilder/" + self.name, original)
        }
        if modus.istXMP {
            // Die vorhandene Begleitdatei neben dem Bild (Inhalt = `original`, bei den Mess-Tests ein echtes XMP-Paket).
            let stamm = (self.name as NSString).deletingPathExtension
            try (xmp ?? Data(original.utf8)).write(to: URL(fileURLWithPath: b.p("bilder/" + stamm + ".xmp")))
        }
        journalURL = URL(fileURLWithPath: b.p("journal/lauf.jsonl"))
        journal = Commander.JournalSchreiber(senke: try journalSenke ?? Commander.DateiJournalSenke(url: journalURL))
        werkzeug.typ = modus == .neu || modus.istXMP ? "XMP" : "JPEG"
    }

    deinit { aufraeumen() }

    func aufraeumen() {
        if let e = FileManager.default.enumerator(atPath: b.pfad) {
            for case let r as String in e { let p = b.p(r); _ = chflags(p, 0); acl_entfernen(p); chmod(p, 0o755) }
        }
    }

    func acl_entfernen(_ p: String) { if let leer = acl_init(0) { acl_set_link_np(p, ACL_TYPE_EXTENDED, leer); acl_free(UnsafeMutableRawPointer(leer)) } }

    var zielPfad: String { modus == .neu || modus.istXMP ? ordner + "/" + (name as NSString).deletingPathExtension + ".xmp" : bildPfad }
    var neueFassung: String { original + FakeWerkzeug.marke }

    /// Der Plan für das Bild (Titel und Stichworte, gleich für alle Betriebsarten).
    func planDatei(_ e: ((inout MetadatenEingabe) -> Void)? = nil) throws -> MetadatenPlanDatei {
        var eingabe = MetadatenEingabe()
        eingabe.titel = .setzen("Haus"); eingabe.stichworte = .setzen(["a", "b"])
        e?(&eingabe)
        let m = MetadatenDateiMerkmale.lesen(URL(fileURLWithPath: bildPfad), umgebung: umgebung)
        let typ = modus == .neu || modus.istXMP ? "NEF" : "JPEG"
        var q = MetadatenPlaner.Quelle(ansicht: MetadatenLesen.ansicht(pfad: bildPfad, objekt: ["File:File:FileType": typ]), merkmale: m)
        if modus.istXMP {
            let sm = MetadatenDateiMerkmale.lesen(URL(fileURLWithPath: zielPfad), umgebung: umgebung)
            q.begleit = [.init(ansicht: MetadatenLesen.ansicht(pfad: zielPfad, objekt: ["File:File:FileType": "XMP"]), merkmale: sm)]
        }
        let d = MetadatenPlaner.planen(eingabe, quellen: [q], aktuellesJahr: 2026).dateien[0]
        guard d.wirdGeaendert else { throw TestFehler("Plan ändert nichts: \(String(describing: d.uebersprungen))") }
        return d
    }

    /// Weiteres Bild im Bildordner (für Läufe über mehrere Dateien).
    @discardableResult
    func zusaetzlich(_ name: String, _ inhalt: String? = nil) throws -> String { try b.datei("bilder/" + name, inhalt ?? "ORIGINAL-\(UUID().uuidString)") }

    /// Plan über mehrere Bilder (Titel und Stichworte), mit erfundenen Ansichten.
    func planMehrere(_ pfade: [String], _ e: ((inout MetadatenEingabe) -> Void)? = nil) -> MetadatenPlan {
        var eingabe = MetadatenEingabe()
        eingabe.titel = .setzen("Haus"); eingabe.stichworte = .setzen(["a", "b"])
        e?(&eingabe)
        let q = pfade.map { p in
            MetadatenPlaner.Quelle(ansicht: MetadatenLesen.ansicht(pfad: p, objekt: ["File:File:FileType": "JPEG"]),
                                   merkmale: MetadatenDateiMerkmale.lesen(URL(fileURLWithPath: p), umgebung: umgebung))
        }
        return MetadatenPlaner.planen(eingabe, quellen: q, aktuellesJahr: 2026)
    }

    /// Plan aus dem **echten** Lesen (für die Mess-Tests mit ExifTool).
    func planDateiEcht(_ e: (inout MetadatenEingabe) -> Void) throws -> MetadatenPlanDatei {
        var eingabe = MetadatenEingabe(); e(&eingabe)
        let url = URL(fileURLWithPath: bildPfad)
        let ansicht = try MetadatenLeser.lesenSynchron([url]).get()[0]
        let m = MetadatenDateiMerkmale.lesen(url, umgebung: umgebung)
        let d = MetadatenPlaner.planen(eingabe, quellen: [.init(ansicht: ansicht, merkmale: m)], aktuellesJahr: 2026).dateien[0]
        guard d.wirdGeaendert else { throw TestFehler("Plan ändert nichts: \(String(describing: d.uebersprungen))") }
        return d
    }

    /// Plan für „nur Begleitdatei“ aus dem **echten** Lesen von Bild und vorhandener `.xmp` (Mess-Tests mit ExifTool, 5d).
    func planDateiBegleitEcht(_ e: (inout MetadatenEingabe) -> Void) throws -> MetadatenPlanDatei {
        var eingabe = MetadatenEingabe(); eingabe.optionen.nurBegleitdatei = true; e(&eingabe)
        let url = URL(fileURLWithPath: bildPfad)
        let ansicht = try MetadatenLeser.lesenSynchron([url]).get()[0]
        let m = MetadatenDateiMerkmale.lesen(url, umgebung: umgebung)
        let q = MetadatenBegleitQuellen.ergaenzen([.init(ansicht: ansicht, merkmale: m)], nurBegleitdatei: true, umgebung: umgebung)
        let d = MetadatenPlaner.planen(eingabe, quellen: q, aktuellesJahr: 2026).dateien[0]
        guard d.wirdGeaendert else { throw TestFehler("Plan ändert nichts: \(String(describing: d.uebersprungen))") }
        return d
    }

    func kontext(gruendlich: Bool = false, beibehalten: Bool = false, swapErlaubt: Bool = true,
                 abbruch: @escaping @Sendable () -> Bool = { false }) -> MetadatenDateiKontext {
        var k = MetadatenDateiKontext(fs: ds, volumes: vol, werkzeug: echt ?? werkzeug, journal: journal, lauf: "LAUF", umgebung: umgebung)
        k.gruendlich = gruendlich
        k.aenderungsdatumBeibehalten = beibehalten
        k.swapErlaubt = swapErlaubt
        k.abbruch = abbruch
        return k
    }

    func pipeline(_ d: MetadatenPlanDatei, nr: Int = 1, gruendlich: Bool = false, beibehalten: Bool = false, swapErlaubt: Bool = true,
                  abbruch: @escaping @Sendable () -> Bool = { false }) -> MetadatenDatei {
        MetadatenDatei(datei: d, nr: nr, kontext: kontext(gruendlich: gruendlich, beibehalten: beibehalten, swapErlaubt: swapErlaubt, abbruch: abbruch))
    }

    @discardableResult
    func lauf(_ e: ((inout MetadatenEingabe) -> Void)? = nil, gruendlich: Bool = false, beibehalten: Bool = false) throws -> MetadatenDateiAusgang {
        let d = try planDatei(e)
        return try pipeline(d, gruendlich: gruendlich, beibehalten: beibehalten).ausfuehren()
    }

    // MARK: Lesen des Zustands

    func inhalt(_ pfad: String) -> String? { try? String(contentsOfFile: pfad, encoding: .utf8) }
    func stat(_ pfad: String) -> Darwin.stat? { var s = Darwin.stat(); return lstat(pfad, &s) == 0 ? s : nil }
    func gibtEs(_ pfad: String) -> Bool { stat(pfad) != nil }

    /// Alle regulären Dateien im Baum (außer Journal) mit Inhalt und Pfad.
    func alleDateien() -> [(pfad: String, inhalt: String)] {
        var r: [(String, String)] = []
        guard let e = FileManager.default.enumerator(atPath: b.pfad) else { return r }
        for case let rel as String in e where !rel.hasPrefix("journal") {
            let p = b.p(rel)
            var s = Darwin.stat()
            guard lstat(p, &s) == 0, s.st_mode & S_IFMT == S_IFREG else { continue }
            if let d = FileManager.default.contents(atPath: p), let t = String(data: d, encoding: .isoLatin1) { r.append((p, t)) }
        }
        return r
    }

    /// Invariante (Entwurf 12.3): Der Inhalt des Originals existiert mindestens einmal (Ziel, Arbeits-/Sicherungsdatei, Papierkorb) und
    /// das Original wird nirgends durch eine unvollständige Datei ersetzt (das Ziel hat nur eine der beiden vollständigen Fassungen).
    func invariante() -> [String] {
        var fehler: [String] = []
        if modus == .neu {
            if let z = inhalt(zielPfad), !z.hasSuffix(FakeWerkzeug.marke) { fehler.append("Begleitdatei unvollständig: \(z.count) Zeichen") }
            if !(inhalt(bildPfad) == original) { fehler.append("Bild verändert") }
            return fehler
        }
        // 5d: Das Bild bleibt in jedem Zustand unberührt; das Original (die `.xmp`) bleibt wie bei den Bild-Betriebsarten erhalten.
        if modus.istXMP, !bildInhalt.isEmpty, inhalt(bildPfad) != bildInhalt { fehler.append("Bild verändert") }
        // Das Original muss **außerhalb des Papierkorbs** liegen (Ziel, Arbeitsordner oder Sicherung): im Papierkorb gilt es als verloren (Opus 5b/5c).
        let trash = b.p("trash") + "/"
        if !alleDateien().contains(where: { $0.inhalt == original && !$0.pfad.hasPrefix(trash) }) { fehler.append("Original fehlt (außerhalb des Papierkorbs)") }
        guard let z = inhalt(zielPfad) else { return fehler + ["Ziel fehlt"] }
        if z != original && z != neueFassung { fehler.append("Ziel unvollständig: \(z)") }
        return fehler
    }

    /// Inhalte und Inodes aller Dateien (ohne Journal), sortiert: zum Vergleichen vorher/nachher („nichts verändert“).
    func schnappschuss() -> [String] {
        alleDateien().map { "\($0.pfad)|\($0.inhalt)|\(stat($0.pfad).map { UInt64($0.st_ino) } ?? 0)" }.sorted()
    }

    var journalInhalt: Commander.JournalInhalt { (try? Commander.Journal.lesen(url: journalURL)) ?? Commander.JournalInhalt() }

    // MARK: Entscheidungstabelle 9.3 als Fixture (der Code folgt in 5c)

    enum Einordnung: Equatable {
        case keineAbsicht, nichtBegonnen, nichtGetauscht, getauscht, zurueckgetauscht, fertig, verworfen, unklar
    }

    /// Die Einordnung über die **Inode am Zielnamen** (nicht über Zeitstempel), wie in Entwurf 9.3.
    func einordnung(nr: Int = 1) -> Einordnung {
        let z = journalInhalt.zeilen.filter { $0.nr == nr }
        if z.contains(where: { $0.t == "fertig" && $0.s == "tausch" }) { return .fertig }
        if z.contains(where: { $0.t == "fehler" }) { return .verworfen }
        guard let letzte = z.last(where: { $0.t == "absicht" }) else { return .keineAbsicht }
        let o = z.first(where: { $0.t == "absicht" && $0.s == "arbeit" })?.stats?["ziel"]?.inode
        let wI = z.last(where: { $0.t == "absicht" && $0.s == "tausch" })?.stats?["arbeit"]?.inode
        let zi = stat(zielPfad).map { UInt64($0.st_ino) }
        let istO = modus == .neu ? zi == nil : zi == o
        switch letzte.s {
        case "arbeit", "sicherung": return istO ? .nichtBegonnen : .unklar
        case "tausch":
            if let zi, zi == wI { return .getauscht }
            return istO ? .nichtGetauscht : .unklar
        case "tausch.rueck":
            if istO { return .zurueckgetauscht }
            if let zi, zi == wI { return .getauscht }
            return .unklar
        default: return .unklar
        }
    }
}

extension MetadatenDateiAusgang {
    var geaendertInfo: MetadatenAusgangInfo? { if case .geaendert(let i) = self { return i }; return nil }
    var istGeaendert: Bool { geaendertInfo != nil }
}
