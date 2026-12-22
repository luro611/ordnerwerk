import Foundation
import Darwin

/// Bericht eines Metadaten-Laufs (Block 5, Entwurf 11 Nr. 4). Texte und Oberfläche folgen in 5f.
struct MetadatenBericht: Sendable, Equatable {
    struct Eintrag: Sendable, Equatable {
        var pfad: Commander.Pfad
        var ausgang: MetadatenDateiAusgang
    }
    var eintraege: [Eintrag] = []
    var geaendert = 0
    var unveraendert = 0
    var uebersprungen = 0
    var fehlgeschlagen = 0
    /// Nicht bearbeitet (Abbruch, Notbremse, Stopp).
    var offen = 0
    var abgebrochen = false
    /// Notbremse: Code (`dreiFehler`, `ENOSPC`, `journal`, `laufwerk`).
    var notbremse: String?
    /// Z4 ohne Ausweg: Code und Hinweis („Original liegt unter …“); das Journal bleibt offen.
    var gestoppt: (code: String, hinweis: String)?
    var quarantaeneErneuert = 0
    var attributeNichtGesetzt = 0
    var journal: URL?

    static func == (a: Self, b: Self) -> Bool {
        a.eintraege == b.eintraege && a.geaendert == b.geaendert && a.unveraendert == b.unveraendert && a.uebersprungen == b.uebersprungen
            && a.fehlgeschlagen == b.fehlgeschlagen && a.offen == b.offen && a.abgebrochen == b.abgebrochen && a.notbremse == b.notbremse
            && a.gestoppt?.code == b.gestoppt?.code && a.gestoppt?.hinweis == b.gestoppt?.hinweis
    }
}

/// Der Lauf über alle Dateien eines Plans (Block 5, Entwurf 4 Schritt 0, Fehlerverhalten, 8.4). **Schreibt nur, wenn der Schalter es erlaubt**
/// (`MetadatenSchalter.schreibenFreigegeben`, im Release `false`); die Sperre sitzt hier, nicht in der Oberfläche.
final class MetadatenLauf: @unchecked Sendable {
    struct Optionen: Sendable {
        /// Änderungsdatum beibehalten (Entwurf 6.2); Standard: aktualisieren.
        var aenderungsdatumBeibehalten = false
        /// Prüfstufe „Gründlich“ (Bild-Hash). Netzlaufwerke: in 5f über die Einstellungen „Schnell“.
        var gruendlich = true
        /// Der `aktion.lock` ist der des Commanders, **nicht** der Metadaten-Journalordner (Entwurf 2, Test `sperreIstDieDesCommanders`).
        var sperreOrdner = Commander.Journal.standardOrdner
        var journalOrdner = MetadatenLauf.standardJournalOrdner
        var umgebung = CommanderSchutz.Umgebung.system()
        /// Nur Tests: andere Senke (Fehler und Sync-Zähler beobachten).
        var senke: (@Sendable (URL) throws -> Commander.JournalSenke)?
        /// Mindestens so viel frei auf dem Volume des Journals, sonst kein Start (50 MB).
        var journalMindestPlatz: Int64 = 50 * 1_048_576
        var merkmale: (@Sendable (Commander.Pfad, CommanderSchutz.Umgebung) -> MetadatenDateiMerkmale)?
        #if DEBUG
        /// Nur Tests: erlaubt das Schreiben bei `schreibenFreigegeben == false`, wenn jedes Ziel unter diesem Ordner liegt (im Temp-Ordner).
        var testFreigabeOrdner: String?
        #endif
        init() {}
    }

    enum StartFehler: Error, Equatable, Sendable {
        /// `schreibenFreigegeben` ist aus (und keine Test-Ausnahme).
        case gesperrt
        case tokenUngueltig
        case tokenVerbraucht
        case laeuftSchon
        /// Ein früherer Lauf ist unterbrochen und gehört zu denselben Dateien: erst den Befund ansehen (Entwurf 4 Schritt 0, 9.2).
        case unterbrochenerLauf
        case exifToolFehlt
        case journalPlatz
        case journalNichtSchreibbar(Int32)
    }

    static var standardJournalOrdner: URL { AppOrdner.basis.appendingPathComponent("Metadaten/Journal", isDirectory: true) }

    private let plan: MetadatenPlan
    private let bestaetigung: MetadatenPlan.Bestaetigung
    private let fs: CommanderDateisystem
    private let volumes: VolumeAuskunft
    private let werkzeug: MetadatenWerkzeug
    private let optionen: Optionen
    private let sperre = NSLock()
    private var verbraucht = false
    let laufName = UUID().uuidString

    init(plan: MetadatenPlan, bestaetigung: MetadatenPlan.Bestaetigung, fs: CommanderDateisystem = SystemDateisystem(),
         volumes: VolumeAuskunft = SystemVolumeAuskunft(), werkzeug: MetadatenWerkzeug = ExifToolWerkzeug(), optionen: Optionen = Optionen()) {
        self.plan = plan; self.bestaetigung = bestaetigung; self.fs = fs; self.volumes = volumes
        self.werkzeug = werkzeug; self.optionen = optionen
    }

    /// Alle Ziele des Plans (zum Prüfen der Test-Ausnahme).
    private var ziele: [Commander.Pfad] {
        plan.dateien.filter(\.wirdGeaendert).map { $0.zielRoh ?? $0.pfadRoh ?? Commander.Pfad($0.pfad) }
    }

    private var freigegeben: Bool { Self.istFreigegeben(plan: plan, optionen: optionen) }

    /// Darf dieser Plan mit diesen Optionen schreiben? Dieselbe Entscheidung wie in `start` (die Oberfläche fragt vorher, damit sie
    /// ehrlich „noch nicht freigeschaltet“ sagen kann; die Sperre selbst bleibt in `start`).
    static func istFreigegeben(plan: MetadatenPlan, optionen: Optionen) -> Bool {
        if MetadatenSchalter.schreibenFreigegeben { return true }
        #if DEBUG
        let ziele = plan.dateien.filter(\.wirdGeaendert).map { $0.zielRoh ?? $0.pfadRoh ?? Commander.Pfad($0.pfad) }
        return MetadatenSchalter.testFreigabeGilt(praefix: optionen.testFreigabeOrdner, ziele: ziele)
        #else
        return false
        #endif
    }

    private static let laufwerkWeg: Set<Int32> = [ENXIO, EIO, ENOTCONN, EHOSTDOWN, ETIMEDOUT]

    /// Läuft synchron (der Aufrufer ruft es aus einem Hintergrund-Task). Wirft nur `SimulierterAbsturz` (Tests).
    func start(abbruch: @escaping @Sendable () -> Bool = { false },
               fortschritt: @escaping @Sendable (_ erledigt: Int, _ gesamt: Int, _ name: String) -> Void = { _, _, _ in }) throws -> Result<MetadatenBericht, StartFehler> {
        // 0. Schalter (unterste Schicht), Token (einmalig), Sperre
        guard freigegeben else { return .failure(.gesperrt) }
        guard plan.passt(bestaetigung) else { return .failure(.tokenUngueltig) }
        sperre.lock()
        if verbraucht { sperre.unlock(); return .failure(.tokenVerbraucht) }
        verbraucht = true
        sperre.unlock()

        let aktionsSperre: CommanderSperre
        do { aktionsSperre = try CommanderSperre.nehmen(in: optionen.sperreOrdner) }
        catch { return .failure(.laeuftSchon) }
        defer { aktionsSperre.freigeben() }
        let aktivitaet = CommanderAktivitaet("Ordnerwerk Metadaten schreiben")
        defer { _ = aktivitaet }

        // Offene Journale früherer Läufe zu denselben Dateien: kein neuer Lauf, bis der Befund angesehen wurde (Schritt 0).
        // Unter der Aktionssperre gelesen, damit kein laufendes Journal als unterbrochen gilt.
        if !MetadatenWiederanlauf.konflikte(mit: ziele, journalOrdner: optionen.journalOrdner, volumes: volumes).isEmpty { return .failure(.unterbrochenerLauf) }

        guard werkzeug.bereit() else { return .failure(.exifToolFehlt) }

        // Journal: kann es nicht geschrieben werden, schreibt der Lauf nichts.
        let url = optionen.journalOrdner.appendingPathComponent(laufName + ".jsonl")
        do { try FileManager.default.createDirectory(at: optionen.journalOrdner, withIntermediateDirectories: true) }
        catch { return .failure(.journalNichtSchreibbar(Int32((error as NSError).code))) }
        guard let frei = fs.freierPlatz(bei: Commander.Pfad(optionen.journalOrdner.path)), frei >= optionen.journalMindestPlatz else {
            return .failure(.journalPlatz)
        }
        let journal: Commander.JournalSchreiber
        do {
            let senke = try optionen.senke?(url) ?? Commander.DateiJournalSenke(url: url)
            journal = Commander.JournalSchreiber(senke: senke)
            var kopf = Commander.JournalZeile(t: "kopf")
            kopf.version = Commander.Journal.version
            kopf.aktion = "metadaten"
            kopf.start = ISO8601DateFormatter().string(from: Date())
            kopf.planHash = plan.planHash
            kopf.extra = ["anzahl": String(plan.zuAendern), "lauf": laufName]
            try journal.fest(kopf)
        } catch {
            return .failure(.journalNichtSchreibbar(MetadatenDatei.errnoVon(error) ?? EIO))
        }

        var bericht = MetadatenBericht()
        bericht.journal = url
        var swapGesperrt = Set<String>()
        var hintereinander = 0
        let gesamt = plan.dateien.count
        var stopp = false

        for (i, d) in plan.dateien.enumerated() {
            let pfad = d.pfadRoh ?? Commander.Pfad(d.pfad)
            if stopp || bericht.abgebrochen || bericht.notbremse != nil {
                if d.wirdGeaendert { bericht.offen += 1; bericht.eintraege.append(.init(pfad: pfad, ausgang: .abgebrochen)) }
                else { eintragen(&bericht, pfad, d.uebersprungen.map { .uebersprungen($0) } ?? .unveraendert) }
                continue
            }
            if abbruch() { bericht.abgebrochen = true; i0(&bericht, d, pfad); continue }
            guard d.wirdGeaendert else {
                eintragen(&bericht, pfad, d.uebersprungen.map { .uebersprungen($0) } ?? .unveraendert)
                continue
            }
            fortschritt(i, gesamt, String(decoding: pfad.name, as: UTF8.self))

            var ausgang = try datei(d, nr: i + 1, journal: journal, swapErlaubt: !swapGesperrt.contains(d.volumeSchluessel), abbruch: abbruch)
            if ausgang == .swapUnbrauchbar {
                // Einmal je Volume auf die Kopie umschalten und die Datei wiederholen (Entwurf 9.2, Befund N2-6).
                swapGesperrt.insert(d.volumeSchluessel)
                ausgang = try datei(d, nr: i + 1, journal: journal, swapErlaubt: false, abbruch: abbruch)
            }
            eintragen(&bericht, pfad, ausgang)

            switch ausgang {
            case .geaendert(let info):
                hintereinander = 0
                if info.journalDefekt { bericht.notbremse = "journal"; stopp = true }
            case .fehlgeschlagen(_, _, let e, let j, _):
                hintereinander += 1
                if j { bericht.notbremse = "journal" }
                else if e == ENOSPC { bericht.notbremse = "ENOSPC" }
                else if let e, Self.laufwerkWeg.contains(e) { bericht.notbremse = "laufwerk" }
                else if hintereinander >= 3 { bericht.notbremse = "dreiFehler" }
            case .gestoppt(let code, let hinweis):
                bericht.gestoppt = (code, hinweis)
                stopp = true
            case .abgebrochen:
                bericht.abgebrochen = true
            default: break
            }
        }

        // Ende: nur wenn kein Z4-Stopp offen ist (dann bleibt das Journal offen, Wiederanlauf, Entwurf 9.2).
        if bericht.gestoppt == nil {
            var ende = Commander.JournalZeile(t: "ende")
            ende.ergebnis = bericht.notbremse != nil ? "notbremse" : (bericht.abgebrochen ? "abgebrochen" : "fertig")
            ende.grund = bericht.notbremse
            ende.extra = ["geaendert": String(bericht.geaendert), "fehlgeschlagen": String(bericht.fehlgeschlagen),
                          "offen": String(bericht.offen), "uebersprungen": String(bericht.uebersprungen)]
            try MetadatenRueckgaengig.weich { try journal.fest(ende) }
        }
        try MetadatenRueckgaengig.weich { try journal.abschliessen() }
        return .success(bericht)
    }

    private func i0(_ b: inout MetadatenBericht, _ d: MetadatenPlanDatei, _ pfad: Commander.Pfad) {
        if d.wirdGeaendert { b.offen += 1; b.eintraege.append(.init(pfad: pfad, ausgang: .abgebrochen)) }
        else { eintragen(&b, pfad, d.uebersprungen.map { .uebersprungen($0) } ?? .unveraendert) }
    }

    private func datei(_ d: MetadatenPlanDatei, nr: Int, journal: Commander.JournalSchreiber, swapErlaubt: Bool,
                       abbruch: @escaping @Sendable () -> Bool) throws -> MetadatenDateiAusgang {
        var k = MetadatenDateiKontext(fs: fs, volumes: volumes, werkzeug: werkzeug, journal: journal, lauf: laufName,
                                      umgebung: optionen.umgebung)
        k.gruendlich = optionen.gruendlich
        k.aenderungsdatumBeibehalten = optionen.aenderungsdatumBeibehalten
        k.abbruch = abbruch
        k.swapErlaubt = swapErlaubt
        if let m = optionen.merkmale { k.merkmale = m }
        return try MetadatenDatei(datei: d, nr: nr, kontext: k).ausfuehren()
    }

    private func eintragen(_ b: inout MetadatenBericht, _ pfad: Commander.Pfad, _ a: MetadatenDateiAusgang) {
        b.eintraege.append(.init(pfad: pfad, ausgang: a))
        switch a {
        case .geaendert(let info):
            b.geaendert += 1
            b.attributeNichtGesetzt += info.attributeNichtGesetzt
            if info.quarantaeneErneuert { b.quarantaeneErneuert += 1 }
        case .unveraendert: b.unveraendert += 1
        case .uebersprungen, .uebersprungenIntern: b.uebersprungen += 1
        case .fehlgeschlagen: b.fehlgeschlagen += 1
        case .abgebrochen: b.offen += 1
        case .gestoppt: b.offen += 1
        case .swapUnbrauchbar: b.fehlgeschlagen += 1
        }
    }
}
