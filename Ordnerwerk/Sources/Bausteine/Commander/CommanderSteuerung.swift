import Foundation
import AppKit
import Observation

/// Steuerung des Commanders: zwei Panels, aktives Panel, Orte, gemerkte Einstellungen. Nur Lesen und Anzeigen.
@MainActor @Observable
final class CommanderSteuerung {
    let links: CommanderPanel
    let rechts: CommanderPanel
    private(set) var aktiv: CommanderPanel.Seite = .links
    /// Steigt, wenn die Tabelle des aktiven Panels den Tastaturfokus zurückbekommen soll.
    private(set) var fokusZaehler = 0
    /// Offener Dialog „Markieren nach Muster“.
    var musterDialog: MusterDialog?
    /// Pfadeingabe (⌘L) in diesem Panel.
    var pfadEingabe: CommanderPanel.Seite?
    private(set) var zuletzt: [String] = []

    // MARK: Aktionen (Schritt 3: Kopieren)
    /// Offenes Bestätigungsblatt (F5, Drop).
    var anfrage: CommanderAnfrage?
    /// Fortschritt des laufenden Laufs (eigenes Objekt, nicht die Panelzustände).
    let lauf = CommanderLaufAnzeige()
    /// Karte „fertig“ unter den Panels, bis die nächste Aktion beginnt.
    var bericht: CommanderBericht?
    var detailsOffen = false
    var rueckgaengigLaeuft = false
    /// Meldung unter den Panels (z. B. „Es läuft schon eine Aktion.“).
    var hinweisText: String?
    // MARK: Schritt 7: Vergleichen (F9), nur lesend
    var vergleichLaeuft = false
    /// Prüfsumme bei gleich großen Dateien (Menü „Vergleichen ▸ Mit Prüfsumme“); Standard aus, weil sie liest.
    var vergleichPruefsumme = false
    @ObservationIgnored var vergleichAbbruch: Abbruchzeichen?

    // MARK: Schritt 5: Rückgängig (nur Sitzung), Verlauf, Wiederanlauf
    /// Journal der **letzten** Aktion seit dem Start der App, falls sie sich zurücknehmen lässt (⌘Z, F10; E5, 10.9).
    var letzteAktion: URL?
    /// Alle Journale, die diese Sitzung geschrieben hat (der Verlauf kennzeichnet sie).
    // MARK: Schritt 8: Ansehen, Öffnen, Info, Ordnergröße
    /// Rückfrage vor dem Öffnen eines Programms oder Skripts.
    var oeffnenFrage: CommanderOeffnenFrage?
    /// Info-Blatt (Name, Art, Größe, Zeiten, Rechte, bei Ordnern die berechnete Größe).
    var info: CommanderInfoAnfrage?
    /// Steigt, wenn die Schnellansicht (Quick Look) des aktiven Panels umgeschaltet werden soll.
    private(set) var schnellblickZaehler = 0
    func schnellblickUmschalten() { schnellblickZaehler += 1 }
    @ObservationIgnored let oeffner: any CommanderOeffner
    @ObservationIgnored var sitzungsJournale: Set<URL> = []
    var verlaufOffen = false
    /// Offene Suche (⌘F), nur lesend.
    /// Wird das Blatt geschlossen (auch vom System), endet die Arbeit dahinter.
    var suche: CommanderSucheSteuerung? { didSet { if suche !== oldValue { oldValue?.abbrechen() } } }
    var pruefsummen: CommanderPruefsummenSteuerung? { didSet { if pruefsummen !== oldValue { oldValue?.abbrechen() } } }
    var verlauf: [CommanderVerlauf.Eintrag] = []
    var verlaufLaedt = false
    /// Ergebnis eines Zurücknehmens aus dem Verlauf, je Journal.
    var verlaufErgebnis: [URL: String] = [:]
    /// Unterbrochene Aktionen (Journale ohne `ende`), eingeordnet. **Nichts davon geschieht automatisch.**
    var unterbrochene: [CommanderWiederanlauf.Befund] = []
    var wiederanlaufOffen = false
    var wiederanlaufMeldung: String?
    var wiederanlaufArbeitet = false
    /// Quellen der laufenden Ziehbewegung (nur innerhalb der App, nur Kopieren).
    @ObservationIgnored var ziehQuellen: [CommanderQuelle] = []
    @ObservationIgnored let fs: CommanderDateisystem
    @ObservationIgnored let volumen: VolumeAuskunft
    @ObservationIgnored let umgebungQuelle: () -> CommanderSchutz.Umgebung
    @ObservationIgnored let journalOrdner: URL
    @ObservationIgnored var abbruchLauf: Abbruchzeichen?
    @ObservationIgnored var planAufgabe: Task<Void, Never>?

    struct MusterDialog: Identifiable, Equatable {
        let id = UUID()
        var markieren: Bool
        var seite: CommanderPanel.Seite
        var text = ""
    }

    @ObservationIgnored private let defaults: UserDefaults
    private static let schluesselZuletzt = "commander.zuletzt"

    init(defaults: UserDefaults = .standard, volumes: VolumeAuskunft = SystemVolumeAuskunft(),
         umgebung: @escaping () -> CommanderSchutz.Umgebung = { CommanderSchutz.Umgebung.system() },
         dateisystem: CommanderDateisystem = SystemDateisystem(),
         journalOrdner: URL = Commander.Journal.standardOrdner,
         oeffner: any CommanderOeffner = SystemOeffner()) {
        self.defaults = defaults
        self.oeffner = oeffner
        fs = dateisystem
        volumen = volumes
        umgebungQuelle = umgebung
        self.journalOrdner = journalOrdner
        links = CommanderPanel(seite: .links, volumes: volumes, umgebung: umgebung)
        rechts = CommanderPanel(seite: .rechts, volumes: volumes, umgebung: umgebung)
        zuletzt = defaults.stringArray(forKey: Self.schluesselZuletzt) ?? []
    }

    func panel(_ s: CommanderPanel.Seite) -> CommanderPanel { s == .links ? links : rechts }
    var aktivesPanel: CommanderPanel { panel(aktiv) }
    /// Welches Blatt gerade offen ist (Bestätigung oder Fortschritt).
    var blatt: CommanderBlatt? {
        if lauf.aktiv { return lauf.still ? nil : .lauf }
        if let a = anfrage, !a.direkt { return .anfrage(a) }
        return nil
    }
    var anderesPanel: CommanderPanel { aktiv == .links ? rechts : links }

    // MARK: Start und Merken

    /// Stellt Orte, Sortierung und „Versteckte“ wieder her. Fehlt ein Ordner, wird der Benutzerordner genommen.
    func start() {
        guard links.zustand == .leer, rechts.zustand == .leer else { return }
        for p in [links, rechts] {
            let k = "commander.\(p.seite.rawValue)."
            let spalte = Commander.Spalte(rawValue: defaults.string(forKey: k + "spalte") ?? "") ?? .name
            let auf = defaults.object(forKey: k + "aufsteigend") as? Bool ?? true
            p.stelleWiederHer(sortierung: Commander.Sortierung(spalte: spalte, aufsteigend: auf, ordnerZuerst: true),
                              versteckte: defaults.bool(forKey: k + "versteckte"))
            p.nachLaden = { [weak self] in self?.merke() }
            let gemerkt = defaults.string(forKey: k + "pfad")
            let ziel = gemerkt.flatMap { Self.istLesbarerOrdner($0) ? $0 : nil } ?? NSHomeDirectory()
            p.gehe(zu: ziel)
        }
        fokusZaehler += 1
        sucheUnterbrochene()
        raeumeVerlaufAuf()
    }

    static func istLesbarerOrdner(_ pfad: String) -> Bool {
        var s = stat()
        return stat(pfad, &s) == 0 && s.st_mode & S_IFMT == S_IFDIR && Darwin.access(pfad, R_OK | X_OK) == 0
    }

    private func merke() {
        for p in [links, rechts] where !p.pfad.isEmpty {
            let k = "commander.\(p.seite.rawValue)."
            defaults.set(p.pfad, forKey: k + "pfad")
            defaults.set(p.sortierung.spalte.rawValue, forKey: k + "spalte")
            defaults.set(p.sortierung.aufsteigend, forKey: k + "aufsteigend")
            defaults.set(p.versteckte, forKey: k + "versteckte")
        }
        var z = zuletzt
        for p in [links.pfad, rechts.pfad] where !p.isEmpty { z.removeAll { $0 == p }; z.insert(p, at: 0) }
        zuletzt = Array(z.prefix(8))
        defaults.set(zuletzt, forKey: Self.schluesselZuletzt)
    }

    /// Übergibt Pfade an „Komprimieren“ und zeigt die Seite; `false`, solange dort noch etwas läuft. Setzt die Ansicht,
    /// damit nur ihr eigenes Fenster die Seite wechselt.
    @ObservationIgnored var anKomprimieren: ([URL]) -> Bool = { _ in false }
    /// Offenes Blatt „Metadaten bearbeiten“ für die Übergabe aus dem Commander.
    var metadatenAuftrag: MetadatenAuftrag?

    struct MetadatenAuftrag: Identifiable { let id = UUID(); let urls: [URL] }
    /// Öffnet das Betrachter-Fenster; setzt die Ansicht (sie kennt `openWindow`).
    @ObservationIgnored var betrachterFenster: (() -> Void)?

    // MARK: Aktives Panel

    func aktiviere(_ s: CommanderPanel.Seite) {
        guard aktiv != s else { return }
        aktiv = s
        links.anzeigeNeu(); rechts.anzeigeNeu()
    }

    func wechsle() {
        aktiviere(aktiv == .links ? .rechts : .links)
        fokusZaehler += 1
    }

    func fokusZurueck() { fokusZaehler += 1 }

    func aktualisiereAlle() { links.neuLesen(); rechts.neuLesen() }

    // MARK: Befehle der Tabelle

    func fuehreAus(_ b: CommanderBefehl, in seite: CommanderPanel.Seite) {
        let p = panel(seite)
        switch b {
        case .panelWechseln: wechsle()
        case .betreten(let z):
            if oeffnetAlsDatei(p, zeile: z) { oeffnen(von: seite, zeile: z) } else { p.betrete(zeile: z) }
        case .betretenAuchPaket(let z): p.betreteAuchPaket(zeile: z)
        case .hoch: p.hoch()
        case .zurueck: p.zurueck()
        case .vor: p.vor()
        case .pfadEingeben: pfadEingabe = seite
        case .versteckteUmschalten: p.setzeVersteckte(!p.versteckte)
        case .sortieren(let s): p.sortiere(nach: s)
        case .aktualisieren: p.neuLesen()
        case .markierenUndWeiter: _ = p.umschaltenUndWeiter()
        case .markiereZeile(let z): p.umschalten(zeile: z)
        case .bereich(let z): p.bereich(bis: z)
        case .alleMarkieren: p.markiereAlle()
        case .umkehren: p.markierungUmkehren()
        case .musterMarkieren: musterDialog = MusterDialog(markieren: true, seite: seite)
        case .musterAufheben: musterDialog = MusterDialog(markieren: false, seite: seite)
        case .kopieren: kopierenVorbereiten(von: seite)
        case .verschieben: verschiebenVorbereiten(von: seite)
        case .papierkorb: papierkorbVorbereiten(von: seite)
        case .rueckgaengig: rueckgaengig()
        case .umbenennen: umbenennenVorbereiten(von: seite)
        case .ordnerAnlegen: ordnerAnlegenVorbereiten(von: seite)
        case .vergleichen: vergleichen(.standard)
        case .ansehen: ansehen(von: seite)
        case .oeffnen: oeffnen(von: seite)
        case .info: infoOeffnen(von: seite)
        case .betrachter: betrachterOeffnen(von: seite)
        case .imFinder: imFinderZeigen(von: seite)
        case .pfadKopieren: pfadKopieren(von: seite)
        case .pruefsummen: pruefsummenOeffnen(von: seite)
        case .terminalHier: terminalHierOeffnen(von: seite)
        case .komprimieren: komprimierenOeffnen(von: seite)
        case .metadaten: metadatenOeffnen(von: seite)
        }
    }

    func wendeMusterAn(_ d: MusterDialog) {
        panel(d.seite).nachMuster(d.text, markieren: d.markieren)
        musterDialog = nil
        fokusZaehler += 1
    }
}
