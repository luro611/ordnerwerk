import Foundation
import Darwin
@testable import Ordnerwerk

/// Dateisystem für die Tests von Schritt S: echtes Dateisystem im Temp-Ordner, **simulierter Papierkorb** (ein Ordner im
/// Tempbaum, der Papierkorb des Nutzers bleibt unberührt) und Fehlerinjektion an **jedem verändernden Aufruf**.
final class TestDS: CommanderDateisystem, @unchecked Sendable {
    let echt: SystemDateisystem
    let papierkorbPfad: Commander.Pfad
    private let lock = NSLock()
    private(set) var zaehler = 0
    private(set) var log: [String] = []
    /// Kill-Punkt: `SimulierterAbsturz` vor bzw. nach dem n-ten verändernden Aufruf (1-basiert).
    var absturzVor: Int?
    var absturzNach: Int?
    /// Gewöhnlicher Fehler **anstelle** des n-ten verändernden Aufrufs.
    var fehlerAn: [Int: Error] = [:]
    /// Fehler für alle Aufrufe mit diesem Namen.
    var fehlerBei: [String: Error] = [:]
    /// Fehler **nach** dem ausgeführten Aufruf mit diesem Namen (die Wirkung ist geschehen, der Aufrufer sieht trotzdem einen Fehler).
    var fehlerNachAusfuehrung: [String: Error] = [:]
    /// Hooks: laufen vor bzw. nach dem Aufruf mit diesem Namen (z. B. Quelle während der Kopie ändern).
    var hookNach: [String: @Sendable () -> Void] = [:]
    var hookVor: [String: @Sendable () -> Void] = [:]
    /// Papierkorb legt weg, meldet aber kein Ergebnis.
    var papierkorbOhneErgebnis = false
    var papierkorbVorhanden = true
    /// Nach `trashItem` zusätzlich „ausgeleert“ (Datei im Papierkorb ist weg).
    var kopierVerzoegerung: (@Sendable () -> Void)?

    init(papierkorb: String, klonen: Bool = true) {
        echt = SystemDateisystem(klonen: klonen)
        papierkorbPfad = Commander.Pfad(papierkorb)
        try? FileManager.default.createDirectory(atPath: papierkorb, withIntermediateDirectories: true)
    }

    var anzahlSchritte: Int { lock.lock(); defer { lock.unlock() }; return zaehler }
    var namen: [String] { lock.lock(); defer { lock.unlock() }; return log }
    func zuruecksetzen() { lock.lock(); zaehler = 0; log = []; absturzVor = nil; absturzNach = nil; fehlerAn = [:]; fehlerBei = [:]; lock.unlock() }

    private func schritt<T>(_ name: String, _ f: () throws -> T) throws -> T {
        lock.lock(); zaehler += 1; let n = zaehler; log.append(name); lock.unlock()
        if absturzVor == n { throw Commander.SimulierterAbsturz(punkt: 2 * n - 1) }
        if let e = fehlerAn[n] { throw e }
        if let e = fehlerBei[name] { throw e }
        hookVor[name]?()
        let r = try f()
        hookNach[name]?()
        if let e = fehlerNachAusfuehrung[name] { throw e }
        if absturzNach == n { throw Commander.SimulierterAbsturz(punkt: 2 * n) }
        return r
    }

    // Lesen
    /// Zusätzliche Flags je Pfad (z. B. „nur in iCloud“), damit Tests Dateien simulieren können, die es nicht anzulegen gibt.
    var kennungFlags: [Commander.Pfad: UInt32] = [:]
    func kennung(_ p: Commander.Pfad) throws -> Commander.Kennung? {
        var k = try echt.kennung(p)
        if let f = kennungFlags[p] { k?.flags |= f }
        return k
    }
    func eintraege(in ordner: Commander.Pfad) throws -> [Commander.OrdnerEintrag] { try echt.eintraege(in: ordner) }
    func linkInhalt(_ p: Commander.Pfad) throws -> [UInt8] { try echt.linkInhalt(p) }
    func linkZeigtInsLeere(_ p: Commander.Pfad) -> Bool { echt.linkZeigtInsLeere(p) }
    func pruefsumme(_ p: Commander.Pfad, abbruch: @Sendable () -> Bool) throws -> Data { try echt.pruefsumme(p, abbruch: abbruch) }
    func identitaetskette(_ ordner: Commander.Pfad) throws -> [Commander.Identitaet] { try echt.identitaetskette(ordner) }
    func kanonisch(_ p: Commander.Pfad) -> Commander.Pfad { echt.kanonisch(p) }
    /// Freier Platz je Pfad (Tests für Platzprüfung und Journal-Volume).
    var platzJe: (@Sendable (Commander.Pfad) -> Int64?)? = nil
    func freierPlatz(bei p: Commander.Pfad) -> Int64? { platzJe?(p) ?? echt.freierPlatz(bei: p) }
    func schreibbar(_ ordner: Commander.Pfad) -> Bool { echt.schreibbar(ordner) }
    func papierkorbOrdner(fuer p: Commander.Pfad) -> Commander.Pfad? { papierkorbVorhanden ? papierkorbPfad : nil }

    // Schreiben
    func ordnerAnlegen(_ p: Commander.Pfad, modus: UInt16, eltern: Commander.Kennung?) throws {
        try schritt("ordnerAnlegen") { try echt.ordnerAnlegen(p, modus: modus, eltern: eltern) }
    }
    func zwischendateiKopieren(von q: Commander.Pfad, erwartet: Commander.Kennung, nach tmp: Commander.Pfad,
                               elternZiel: Commander.Kennung?, abbruch: @escaping @Sendable () -> Bool,
                               bytes: @escaping @Sendable (Int64) -> Void) throws -> Commander.Kennung {
        try schritt("zwischendateiKopieren") {
            try echt.zwischendateiKopieren(von: q, erwartet: erwartet, nach: tmp, elternZiel: elternZiel, abbruch: abbruch, bytes: bytes)
        }
    }
    func linkAnlegen(inhalt: [UInt8], an p: Commander.Pfad, eltern: Commander.Kennung?) throws {
        try schritt("linkAnlegen") { try echt.linkAnlegen(inhalt: inhalt, an: p, eltern: eltern) }
    }
    /// Modus jedes `umbenennen`-Aufrufs (Tests prüfen, dass reine Groß-/Kleinänderungen ein einfaches `rename(2)` sind).
    private(set) var umbenennenModi: [Commander.Umbenennen] = []
    func umbenennen(von: Commander.Pfad, nach: Commander.Pfad, modus: Commander.Umbenennen,
                    elternVon: Commander.Kennung?, elternNach: Commander.Kennung?) throws {
        lock.lock(); umbenennenModi.append(modus); lock.unlock()
        try schritt("umbenennen") { try echt.umbenennen(von: von, nach: nach, modus: modus, elternVon: elternVon, elternNach: elternNach) }
    }
    /// Ersetzt das Ergebnis der Attribut-Übertragung (z. B. `ENOTSUP`, wie auf exFAT), nachdem sie wirklich lief.
    var attributeErgebnis: Int32?
    func attributeUebertragen(von q: Commander.Pfad, auf z: Commander.Pfad) throws -> Int32 {
        let e = try schritt("attribute") { try echt.attributeUebertragen(von: q, auf: z) }
        return attributeErgebnis ?? e
    }
    func zwischendateiEntfernen(_ p: Commander.Pfad, erwartet: Commander.Kennung) throws {
        try schritt("zwischendateiEntfernen") { try echt.zwischendateiEntfernen(p, erwartet: erwartet) }
    }
    func endgueltigEntfernen(_ p: Commander.Pfad, erwartet: Commander.Kennung, baum: [Commander.Pfad: Commander.Kennung]) throws {
        try schritt("endgueltig") { try echt.endgueltigEntfernen(p, erwartet: erwartet, baum: baum) }
    }
    func papierkorb(_ p: Commander.Pfad) throws -> Commander.Pfad {
        try schritt("papierkorb") {
            // Wie `trashItem`: der Eintrag wird verschoben (Inode bleibt), bei Namensgleichheit bekommt er eine Nummer.
            var name = p.name
            var i = 1
            while (try? echt.kennung(papierkorbPfad.anhaengen(name))) ?? nil != nil {
                i += 1
                name = p.name + Commander.rohbytes(" \(i)")
            }
            let ziel = papierkorbPfad.anhaengen(name)
            try echt.umbenennen(von: p, nach: ziel, modus: .exklusiv, elternVon: nil, elternNach: nil)
            if papierkorbOhneErgebnis { throw Commander.DateiFehler.keinPapierkorbErgebnis }
            return ziel
        }
    }
    func sync(_ p: Commander.Pfad, voll: Bool) throws {
        try schritt(voll ? "syncVoll" : "sync") { try echt.sync(p, voll: voll) }
    }

    // Block 5 (Metadaten schreiben): jeder verändernde Aufruf ist ein Kill-Punkt.
    func tauschen(a: Commander.Pfad, b: Commander.Pfad, elternA: Commander.Kennung?, elternB: Commander.Kennung?) throws {
        try schritt("tauschen") { try echt.tauschen(a: a, b: b, elternA: elternA, elternB: elternB) }
    }
    /// Ersetzt das Ergebnis der Attribut-Übertragung mit Zeiten-Schalter (Schritt 8b), nachdem sie wirklich lief.
    var attributeOhneZeitenErgebnis: Int32?
    func attributeUebertragen(von q: Commander.Pfad, auf z: Commander.Pfad, zeiten: Bool) throws -> Int32 {
        let e = try schritt("attributeOhneZeiten") { try echt.attributeUebertragen(von: q, auf: z, zeiten: zeiten) }
        return attributeOhneZeitenErgebnis ?? e
    }
    func erstelldatumSetzen(_ p: Commander.Pfad, ns: Int64) throws {
        try schritt("erstelldatum") { try echt.erstelldatumSetzen(p, ns: ns) }
    }
    func zeitenSetzen(_ p: Commander.Pfad, zugriffNs: Int64, aenderungNs: Int64) throws {
        try schritt("zeiten") { try echt.zeitenSetzen(p, zugriffNs: zugriffNs, aenderungNs: aenderungNs) }
    }
    func rechteUebernehmen(von q: Commander.Pfad, auf z: Commander.Pfad) throws -> Int32 {
        try schritt("rechte") { try echt.rechteUebernehmen(von: q, auf: z) }
    }
    func dateiAnlegen(_ p: Commander.Pfad, inhalt: Data, eltern: Commander.Kennung?) throws -> Commander.Kennung {
        try schritt("dateiAnlegen") { try echt.dateiAnlegen(p, inhalt: inhalt, eltern: eltern) }
    }
    func modusSetzen(_ p: Commander.Pfad, modus: UInt16) throws { try schritt("modusSetzen") { try echt.modusSetzen(p, modus: modus) } }
    func aclEntfernen(_ p: Commander.Pfad) throws { try schritt("aclEntfernen") { try echt.aclEntfernen(p) } }
    func leerenOrdnerEntfernen(_ p: Commander.Pfad, erwartet: Commander.Kennung) throws {
        try schritt("ordnerEntfernen") { try echt.leerenOrdnerEntfernen(p, erwartet: erwartet) }
    }
}

/// Volume-Auskunft für die S-Tests: ein oder mehrere Volumes, längster Einhängepunkt gewinnt.
struct SimVolumes: VolumeAuskunft {
    var volumes: [VolumeFaehigkeiten]

    static func standard(mount: String, geraet: Int32 = 101, uuid: String = "UUID-A") -> VolumeFaehigkeiten {
        VolumeFaehigkeiten(mountpunkt: mount, dateisystem: "apfs", geraet: geraet, nurLesen: false, lokal: true,
                           papierkorb: .ja, renameExcl: true, dauerhafteIDs: true, volumeUUID: uuid,
                           grossKleinUnterscheidend: false, normalisierung: .unempfindlich)
    }
    static func ein(_ mount: String) -> SimVolumes { SimVolumes(volumes: [standard(mount: mount)]) }
    static func zwei(_ a: String, _ b: String) -> SimVolumes {
        SimVolumes(volumes: [standard(mount: a, geraet: 101, uuid: "UUID-A"), standard(mount: b, geraet: 102, uuid: "UUID-B")])
    }

    func mountpunkte() -> Set<String> { Set(volumes.map(\.mountpunkt)) }
    func faehigkeiten(fuer pfad: String) -> VolumeFaehigkeiten {
        let treffer = volumes.filter { pfad == $0.mountpunkt || pfad.hasPrefix($0.mountpunkt + "/") }
        return treffer.max { $0.mountpunkt.count < $1.mountpunkt.count } ?? volumes.first ?? .unbekannt()
    }
    mutating func aendere(_ index: Int, _ f: (inout VolumeFaehigkeiten) -> Void) { f(&volumes[index]) }
}

/// Ein Testaufbau: Quelle, Ziel, Papierkorb, Journalordner und alles Nötige.
final class SWelt {
    let b: TestBaum
    let src: String, dst: String, journal: URL
    let ds: TestDS
    var vol: SimVolumes
    let umgebung: CommanderSchutz.Umgebung
    /// Inhalte, die nie ganz verschwinden dürfen.
    var inhalte: Set<String> = []

    init(zweiVolumes: Bool = false, klonen: Bool = true) throws {
        b = try TestBaum()
        src = try b.ordner("src")
        dst = try b.ordner("dst")
        _ = try b.ordner("trash")
        _ = try b.ordner("home")
        journal = URL(fileURLWithPath: b.p("journal"))
        ds = TestDS(papierkorb: b.p("trash"), klonen: klonen)
        vol = zweiVolumes ? SimVolumes.zwei(b.p("src"), b.p("dst")) : SimVolumes.ein(b.pfad)
        // Papierkorb zählt zum Quellvolume (gleicher Baum): bei zwei Volumes gehört er dem Quellvolume nicht, ist aber nur Ablage.
        umgebung = CommanderSchutz.Umgebung(home: b.p("home"), datenordner: b.p("home/Library/Application Support/Ordnerwerk"), mountpunkte: [])
    }

    deinit { aufraeumen() }

    func aufraeumen() {
        // Alles wieder anfassbar machen (`nouchg`, Rechte), dann der Ordner entfernt sich selbst im TestBaum.
        if let e = FileManager.default.enumerator(atPath: b.pfad) {
            for case let r as String in e { let p = b.p(r); _ = chflags(p, 0); chmod(p, 0o755) }
        }
    }

    @discardableResult func datei(_ pfad: String, _ inhalt: String? = nil) throws -> String {
        let text = inhalt ?? "inhalt-\(UUID().uuidString)"
        inhalte.insert(text)
        return try b.datei(pfad, text)
    }

    @discardableResult func ordner(_ pfad: String) throws -> String { try b.ordner(pfad) }
    func lies(_ pfad: String) -> String? { try? String(contentsOfFile: pfad, encoding: .utf8) }
    func gibtEs(_ pfad: String) -> Bool { var s = stat(); return lstat(pfad, &s) == 0 }

    func plan(_ aktion: Commander.Aktion, quellen: [Commander.Pfad], ziel: String) throws -> Commander.Plan {
        var e = Commander.PlanEingabe(aktion: aktion, quellen: quellen, zielordner: Commander.Pfad(ziel))
        e.journalOrdner = journal
        return try CommanderPlaner.erstellen(e, fs: ds, volumes: vol, umgebung: umgebung)
    }

    func plan(_ aktion: Commander.Aktion, quellen: [String], ziel: String? = nil, entscheidung: Commander.Entscheidung = .ueberspringen,
              entscheidungen: [String: Commander.Entscheidung] = [:], ersetzen: Bool = false, name: String? = nil) throws -> Commander.Plan {
        var e = Commander.PlanEingabe(aktion: aktion, quellen: quellen.map { Commander.Pfad($0) }, zielordner: ziel.map { Commander.Pfad($0) })
        e.standard = entscheidung
        e.ersetzenFreigegeben = ersetzen
        e.journalOrdner = journal
        for (k, v) in entscheidungen { e.entscheidungen[Commander.Pfad(k)] = v }
        if let name { e.neuerName = Commander.rohbytes(name) }
        return try CommanderPlaner.erstellen(e, fs: ds, volumes: vol, umgebung: umgebung)
    }

    func ausfuehrer(ersetzen: Bool = false, abbruch: @escaping @Sendable () -> Bool = { false },
                    senke: (@Sendable (URL) throws -> Commander.JournalSenke)? = nil) -> CommanderAusfuehrer {
        var o = CommanderAusfuehrer.Optionen()
        o.ersetzenErlaubt = ersetzen
        o.abbruch = abbruch
        o.senke = senke
        return CommanderAusfuehrer(fs: ds, volumes: vol, journalOrdner: journal, optionen: o)
    }

    func lauf(_ plan: Commander.Plan, ersetzen: Bool = false, abbruch: @escaping @Sendable () -> Bool = { false }) throws -> CommanderAusfuehrer.Bericht {
        guard let t = plan.bestaetigen(angezeigteAnzahl: plan.anzahl) else { throw TestFehler("kein Token: \(plan.fehler)") }
        return try ausfuehrer(ersetzen: ersetzen, abbruch: abbruch).ausfuehren(plan, bestaetigung: t)
    }

    /// Alle Dateiinhalte im ganzen Testbaum (Quelle, Ziel, Papierkorb, Zwischendateien), Symlinks nicht verfolgt.
    func alleInhalte() -> Set<String> {
        var r = Set<String>()
        guard let e = FileManager.default.enumerator(atPath: b.pfad) else { return r }
        for case let rel as String in e {
            let p = b.p(rel)
            var s = stat()
            guard lstat(p, &s) == 0, s.st_mode & S_IFMT == S_IFREG else { continue }
            if rel.hasPrefix("journal") { continue }
            if let t = try? String(contentsOfFile: p, encoding: .utf8) { r.insert(t) }
        }
        return r
    }

    /// Invariante (10.13): Der Inhalt jeder beteiligten Datei existiert mindestens einmal irgendwo im Baum.
    func inhaltErhalten() -> [String] { inhalte.subtracting(alleInhalte()).sorted() }

    func journalDateien() -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: journal, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "jsonl" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
    func letztesJournal() -> Commander.JournalInhalt? { journalDateien().last.flatMap { try? Commander.Journal.lesen(url: $0) } }
}

struct TestFehler: Error, CustomStringConvertible {
    let description: String
    init(_ d: String) { description = d }
}

/// Journal-Senke für Tests: schreibt in den Speicher oder wirft; zählt die Syncs.
final class SpeicherSenke: Commander.JournalSenke, @unchecked Sendable {
    private let lock = NSLock()
    private(set) var daten = Data()
    private(set) var syncs = 0
    /// Fehler ab dem n-ten `anhaengen` (1-basiert).
    var fehlerAbAnhaengen: Int?
    var fehlerBeiSync = false
    private var n = 0
    var ereignisse: [String] = []
    func anhaengen(_ d: Data) throws {
        lock.lock(); defer { lock.unlock() }
        n += 1
        if let f = fehlerAbAnhaengen, n >= f { throw Commander.JournalFehler.schreiben(ENOSPC) }
        daten.append(d)
        ereignisse.append("schreiben")
    }
    func vollSync() throws {
        lock.lock(); defer { lock.unlock() }
        if fehlerBeiSync { throw Commander.JournalFehler.schreiben(EIO) }
        syncs += 1
        ereignisse.append("sync")
    }
}
