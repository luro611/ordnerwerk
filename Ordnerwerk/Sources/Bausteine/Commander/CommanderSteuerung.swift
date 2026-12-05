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

    struct MusterDialog: Identifiable, Equatable {
        let id = UUID()
        var markieren: Bool
        var seite: CommanderPanel.Seite
        var text = ""
    }

    @ObservationIgnored private let defaults: UserDefaults
    private static let schluesselZuletzt = "commander.zuletzt"

    init(defaults: UserDefaults = .standard, volumes: VolumeAuskunft = SystemVolumeAuskunft(),
         umgebung: @escaping () -> CommanderSchutz.Umgebung = { CommanderSchutz.Umgebung.system() }) {
        self.defaults = defaults
        links = CommanderPanel(seite: .links, volumes: volumes, umgebung: umgebung)
        rechts = CommanderPanel(seite: .rechts, volumes: volumes, umgebung: umgebung)
        zuletzt = defaults.stringArray(forKey: Self.schluesselZuletzt) ?? []
    }

    func panel(_ s: CommanderPanel.Seite) -> CommanderPanel { s == .links ? links : rechts }
    var aktivesPanel: CommanderPanel { panel(aktiv) }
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
        case .betreten(let z): p.betrete(zeile: z)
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
        }
    }

    func wendeMusterAn(_ d: MusterDialog) {
        panel(d.seite).nachMuster(d.text, markieren: d.markieren)
        musterDialog = nil
        fokusZaehler += 1
    }
}
