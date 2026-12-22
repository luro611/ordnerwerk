import Foundation
import Observation

/// Wie die Oberfläche einen Lauf startet. Der echte Weg ist `MetadatenLauf`; Tests und die Entwickler-Vorschau setzen eigene Wege ein
/// (Fake-Werkzeug, Testordner, erfundener Bericht). **Die Sperre `schreibenFreigegeben` bleibt unten im Lauf** (`MetadatenLauf.start`);
/// `freigegeben` fragt dieselbe Entscheidung vorab, damit die Oberfläche ehrlich „noch nicht freigeschaltet“ sagen kann.
struct MetadatenLaufAnbindung: Sendable {
    typealias Abbruch = @Sendable () -> Bool
    typealias Fortschritt = @Sendable (_ index: Int, _ gesamt: Int, _ name: String) -> Void

    var freigegeben: @Sendable (MetadatenPlan, MetadatenLauf.Optionen) -> Bool
    var schreiben: @Sendable (MetadatenPlan, MetadatenPlan.Bestaetigung, MetadatenLauf.Optionen, @escaping Abbruch, @escaping Fortschritt) throws
        -> Result<MetadatenBericht, MetadatenLauf.StartFehler>
    var rueckVorschau: @Sendable (URL) -> Result<[MetadatenRueckgaengig.Eintrag], MetadatenRueckgaengig.StartFehler>
    var rueckAusfuehren: @Sendable (URL, [MetadatenRueckgaengig.Auftrag], @escaping Abbruch) throws
        -> Result<MetadatenRueckgaengig.Bericht, MetadatenRueckgaengig.StartFehler>

    /// Der echte Weg: `MetadatenLauf` mit dem System-Dateisystem und ExifTool aus dem App-Paket.
    static let echt = MetadatenLaufAnbindung(
        freigegeben: { MetadatenLauf.istFreigegeben(plan: $0, optionen: $1) },
        schreiben: { plan, token, optionen, abbruch, fortschritt in
            try MetadatenLauf(plan: plan, bestaetigung: token, optionen: optionen).start(abbruch: abbruch, fortschritt: fortschritt)
        },
        rueckVorschau: { MetadatenRueckgaengig.vorschau(journal: $0, fs: SystemDateisystem(), volumes: SystemVolumeAuskunft()) },
        rueckAusfuehren: { url, auftraege, abbruch in
            try MetadatenRueckgaengig.ausfuehren(journal: url, auftraege: auftraege, fs: SystemDateisystem(), volumes: SystemVolumeAuskunft(),
                                                 abbruch: abbruch)
        })
}

/// Zustand von Bestätigung → Fortschritt → Bericht → Rückgängig (Entwurf 11). Hält den Plan und das einmalige Token, startet den Lauf
/// im Hintergrund, meldet sich beim `CommanderLaufRegister` (⌘Q-Rückfrage) und kennt **keinen** Weg am Schalter vorbei.
@MainActor @Observable
final class MetadatenSchreibSteuerung {
    enum Phase: Equatable { case bestaetigung, laeuft, bericht }

    /// Warum der Lauf nicht begonnen hat (nichts wurde geschrieben) oder was sonst zu sagen ist.
    enum Hinweis: Equatable {
        case nichtFreigeschaltet, tokenUngueltig, laeuftSchon, unterbrochenerLauf, exifToolFehlt, journalPlatz, journalNichtSchreibbar
        case unerwartet
    }

    enum Rueck: Equatable {
        case aus
        case liest
        case vorschau([MetadatenRueckgaengig.Eintrag])
        case laeuft
        case bericht(MetadatenRueckgaengig.Bericht)
    }

    let plan: MetadatenPlan
    let summe: MetadatenBestaetigungsSumme
    private(set) var phase = Phase.bestaetigung
    private(set) var hinweis: Hinweis?
    private(set) var bericht: MetadatenBericht?
    private(set) var abbrechend = false
    /// „Datei n von N“ (n zählt die Dateien, die geschrieben werden; N ist deren Zahl).
    private(set) var aktuelleDatei = 0
    private(set) var aktuellerName = ""
    private(set) var rueck = Rueck.aus
    private(set) var rueckHinweis: Hinweis?
    /// Ein Rückgängig dieses Laufs ist gelaufen (der Knopf erscheint nicht noch einmal).
    private(set) var rueckAbgeschlossen = false
    /// Seit wann das Bestätigungsblatt steht (400-ms-Sperre der Tasten).
    private(set) var blattSeit = Date()
    /// Das einmalige Token: entsteht nur über `plan.bestaetigen`, wird beim Beginn des Laufs verbraucht.
    private var token: MetadatenPlan.Bestaetigung?
    @ObservationIgnored private var zeichen: Abbruchzeichen?
    @ObservationIgnored private let anbindung: MetadatenLaufAnbindung
    @ObservationIgnored private let einstellungen: MetadatenSchreibEinstellungen
    @ObservationIgnored private let basisOptionen: MetadatenLauf.Optionen
    /// Beim Aufbau des Blatts eingefroren (Gesamtprüfung Block 5, Befund 5): Was das Bestätigungsblatt zeigt, gilt; spätere Änderungen
    /// der Einstellungen wirken erst auf ein neues Blatt.
    @ObservationIgnored private let laufOptionen: MetadatenLauf.Optionen
    @ObservationIgnored private let register: CommanderLaufRegister
    @ObservationIgnored private var aufgabe: Task<Void, Never>?
    /// Dateien in der Reihenfolge der Plan-Indizes, die geschrieben werden (für „n von N“).
    @ObservationIgnored private let ordinal: [Int: Int]

    init(plan: MetadatenPlan, anbindung: MetadatenLaufAnbindung = .echt, einstellungen: MetadatenSchreibEinstellungen = .shared,
         basisOptionen: MetadatenLauf.Optionen = MetadatenLauf.Optionen(), register: CommanderLaufRegister = .shared) {
        self.plan = plan
        self.anbindung = anbindung; self.einstellungen = einstellungen; self.basisOptionen = basisOptionen; self.register = register
        laufOptionen = einstellungen.optionen(fuer: plan, basis: basisOptionen)
        summe = MetadatenBestaetigungsSumme(plan: plan, aenderungsdatumBeibehalten: laufOptionen.aenderungsdatumBeibehalten)
        var o: [Int: Int] = [:], n = 0
        for (i, d) in plan.dateien.enumerated() where d.wirdGeaendert { n += 1; o[i] = n }
        ordinal = o
        token = plan.bestaetigen(angezeigteAnzahl: plan.zuAendern)
    }

    var kannSchreiben: Bool { phase == .bestaetigung && token != nil }
    var tokenVorhanden: Bool { token != nil }
    var gesamtZuSchreiben: Int { plan.zuAendern }

    /// Wie lange das Blatt schon steht (für die Tastensperre).
    func seitSekunden(_ jetzt: Date = Date()) -> TimeInterval { jetzt.timeIntervalSince(blattSeit) }

    // MARK: Schreiben

    /// „Schreiben“. Ohne Freigabe geschieht **nichts** außer dem ehrlichen Hinweis; das Token bleibt gültig.
    func schreiben() {
        guard phase == .bestaetigung, let t = token else { return }
        let optionen = laufOptionen
        guard anbindung.freigegeben(plan, optionen) else { hinweis = .nichtFreigeschaltet; return }
        // Läuft schon etwas anderes (Commander, Spiegeln …), meldet sich dieser Lauf nicht beim Register an (⌘Q-Rückfrage bliebe sonst falsch).
        guard register.stand == nil else { hinweis = .laeuftSchon; return }
        // Token einmalig: ab hier verbraucht (Fehler vor dem Beginn geben ein neues, siehe `nichtBegonnen`).
        token = nil
        hinweis = nil
        phase = .laeuft
        abbrechend = false
        aktuelleDatei = 0; aktuellerName = ""
        let z = Abbruchzeichen()
        zeichen = z
        register.beginne(abbruch: z, gesamt: plan.zuAendern)
        let plan = self.plan, anbindung = self.anbindung, ordinal = self.ordinal, register = self.register
        aufgabe = Task { [weak self] in
            let r = await Task.detached(priority: .userInitiated) { () -> Result<Result<MetadatenBericht, MetadatenLauf.StartFehler>, Error> in
                Result {
                    try anbindung.schreiben(plan, t, optionen, { z.gesetzt }, { i, _, name in
                        let n = ordinal[i] ?? 0
                        register.melde(erledigt: max(0, n - 1), gesamt: plan.zuAendern)
                        Task { @MainActor in self?.fortschritt(n, name) }
                    })
                }
            }.value
            // Gesamtprüfung Block 5, Befund 1: Das Register wird über das erfasste `register` frei, auch wenn die Steuerung schon weg ist.
            register.ende()
            self?.beendet(r)
        }
    }

    private func fortschritt(_ n: Int, _ name: String) {
        guard phase == .laeuft else { return }
        aktuelleDatei = n; aktuellerName = name
    }

    /// „Abbrechen“ während des Laufs: wirkt zwischen zwei Dateien; bis zum Austausch auch in der laufenden Datei, danach erst nach ihr
    /// (Entwurf 9.1). Der Text sagt deshalb immer „nach dieser Datei“.
    func abbrechenLauf() {
        guard phase == .laeuft else { return }
        abbrechend = true
        zeichen?.setzen()
    }

    private func beendet(_ r: Result<Result<MetadatenBericht, MetadatenLauf.StartFehler>, Error>) {
        zeichen = nil
        switch r {
        case .success(.success(let b)):
            bericht = b
            phase = .bericht
        case .success(.failure(let f)):
            nichtBegonnen(Self.hinweis(f))
        case .failure:
            nichtBegonnen(.unerwartet)
        }
    }

    /// Der Lauf hat nicht begonnen (nichts geschrieben): zurück zum Blatt, mit neuem Token und neuer Tastensperre.
    private func nichtBegonnen(_ h: Hinweis) {
        hinweis = h
        phase = .bestaetigung
        token = plan.bestaetigen(angezeigteAnzahl: plan.zuAendern)
        blattSeit = Date()
    }

    nonisolated static func hinweis(_ f: MetadatenLauf.StartFehler) -> Hinweis {
        switch f {
        case .gesperrt: .nichtFreigeschaltet
        case .tokenUngueltig, .tokenVerbraucht: .tokenUngueltig
        case .laeuftSchon: .laeuftSchon
        case .unterbrochenerLauf: .unterbrochenerLauf
        case .exifToolFehlt: .exifToolFehlt
        case .journalPlatz: .journalPlatz
        case .journalNichtSchreibbar: .journalNichtSchreibbar
        }
    }

    /// Für Tests: wartet, bis der Lauf zu Ende ist.
    func warten() async { await aufgabe?.value }

    // MARK: Rückgängig (ganzer Lauf)

    /// Rückgängig ist nur für einen **beendeten** Lauf mit geänderten Dateien angeboten (ein gestoppter Lauf geht über den Wiederanlauf).
    var rueckgaengigMoeglich: Bool {
        guard phase == .bericht, let b = bericht, b.journal != nil, b.geaendert > 0, b.gestoppt == nil else { return false }
        if case .aus = rueck { return !rueckAbgeschlossen }
        return false
    }

    /// Liest, was Rückgängig täte (nur Lesen), und zeigt die Vorschau mit den Gründen.
    func rueckgaengigVorschau() {
        guard rueckgaengigMoeglich, let url = bericht?.journal else { return }
        rueck = .liest; rueckHinweis = nil
        let a = anbindung
        aufgabe = Task { [weak self] in
            let r = await Task.detached(priority: .userInitiated) { a.rueckVorschau(url) }.value
            guard let self else { return }
            switch r {
            case .success(let e): self.rueck = .vorschau(e)
            case .failure: self.rueck = .aus; self.rueckHinweis = .unerwartet
            }
        }
    }

    func rueckgaengigVerwerfen() { if case .laeuft = rueck { return }; rueck = .aus }

    /// Alle Dateien der Vorschau, die möglich sind (auch mit der Sicherung im Papierkorb: die Vorschau nannte es, das Bestätigen deckt es).
    var rueckAuftraege: [MetadatenRueckgaengig.Auftrag] {
        guard case .vorschau(let e) = rueck else { return [] }
        return e.compactMap { x in
            switch x.status {
            case .moeglich: MetadatenRueckgaengig.Auftrag(nr: x.nr)
            case .sicherungImPapierkorb: MetadatenRueckgaengig.Auftrag(nr: x.nr, sicherungAusPapierkorbHolen: true)
            case .nein: nil
            }
        }
    }

    /// „Rückgängig“ bestätigt. Ohne Freigabe antwortet der Lauf mit `gesperrt`; die Oberfläche sagt es ehrlich.
    func rueckgaengigAusfuehren() {
        guard case .vorschau = rueck, let url = bericht?.journal else { return }
        let auftraege = rueckAuftraege
        guard !auftraege.isEmpty else { return }
        guard register.stand == nil else { rueckHinweis = .laeuftSchon; return }
        rueck = .laeuft; rueckHinweis = nil
        let z = Abbruchzeichen()
        zeichen = z
        register.beginne(abbruch: z, gesamt: auftraege.count)
        let a = anbindung, register = self.register
        aufgabe = Task { [weak self] in
            let r = await Task.detached(priority: .userInitiated) { () -> Result<Result<MetadatenRueckgaengig.Bericht, MetadatenRueckgaengig.StartFehler>, Error> in
                Result { try a.rueckAusfuehren(url, auftraege, { z.gesetzt }) }
            }.value
            register.ende()   // unabhängig von `self` (Befund 1): das Blatt kann während des Rückgängig geschlossen worden sein
            guard let self else { return }
            self.zeichen = nil
            switch r {
            case .success(.success(let b)):
                self.rueck = .bericht(b)
                // Nach Abbruch oder Teilfehler bleibt „Rückgängig“ verfügbar (schon Zurückgenommenes erkennt der Lauf).
                self.rueckAbgeschlossen = b.offen == 0 && b.fehlgeschlagen == 0 && b.uebersprungen == 0 && b.gestoppt == nil
            case .success(.failure(.gesperrt)): self.rueck = .aus; self.rueckHinweis = .nichtFreigeschaltet
            case .success(.failure(.laeuftSchon)): self.rueck = .aus; self.rueckHinweis = .laeuftSchon
            case .success(.failure): self.rueck = .aus; self.rueckHinweis = .journalNichtSchreibbar
            case .failure: self.rueck = .aus; self.rueckHinweis = .unerwartet
            }
        }
    }

    func rueckgaengigAbbrechen() { if case .laeuft = rueck { zeichen?.setzen() } }
}
