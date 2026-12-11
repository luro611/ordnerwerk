import Foundation
import Observation

/// Baustein „Betrachter“: eigenes Fenster, das die Datei unter dem Cursor des aktiven Commander-Panels zeigt (nur lesen).
/// Die Logik hier ist rein (testbar); das Fenster steht in `BetrachterView.swift`.
enum Betrachter {
    /// Dateien (und Links, Pakete) des Panels in Anzeigereihenfolge; Ordner werden übersprungen.
    @MainActor static func dateien(in panel: CommanderPanel) -> [URL] {
        guard panel.zustand == .fertig, !panel.pfad.isEmpty else { return [] }
        let basis = panel.pfad == "/" ? "" : panel.pfad
        return panel.sichtbar
            .filter { $0.art == .datei || $0.art == .symlink || $0.istPaket }
            .map { URL(fileURLWithPath: basis + "/" + $0.name) }
    }

    /// Dateien (und Pakete) eines Ordners in Finder-Reihenfolge; Unterordner und versteckte Dateien werden übersprungen. Nur Lesen.
    static func dateien(imOrdner ordner: URL) -> [URL] {
        let fm = FileManager.default
        guard let inhalt = try? fm.contentsOfDirectory(at: ordner, includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey], options: [.skipsHiddenFiles]) else { return [] }
        return inhalt.filter { u in
            let v = try? u.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            return v?.isDirectory != true || v?.isPackage == true
        }
        .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    /// Nächste oder vorige Datei; am Rand bleibt es bei der letzten (kein Umbruch). Ohne bekannte aktuelle Datei: die erste.
    static func nachbar(in liste: [URL], von aktuell: URL?, schritt: Int) -> URL? {
        guard !liste.isEmpty else { return nil }
        guard let a = aktuell, let i = liste.firstIndex(of: a) else { return liste.first }
        return liste[min(max(i + schritt, 0), liste.count - 1)]
    }

    /// „3 von 24“; `nil`, wenn die Datei nicht in der Liste steht.
    static func position(in liste: [URL], von aktuell: URL?) -> (nummer: Int, von: Int)? {
        guard let a = aktuell, let i = liste.firstIndex(of: a) else { return nil }
        return (i + 1, liste.count)
    }

    /// Liegt der Inhalt nur in iCloud (SF_DATALESS)? Bei Links zählt das Ziel. Dann zeigt der Betrachter nichts an, damit nichts heruntergeladen wird.
    static func liegtNurInICloud(_ url: URL) -> Bool {
        var s = stat()
        guard stat(url.resolvingSymlinksInPath().path, &s) == 0 else { return false }
        return s.st_flags & UInt32(SF_DATALESS) != 0
    }
}

@MainActor @Observable
final class BetrachterSteuerung {
    static let shared = BetrachterSteuerung()
    static let merkSchluessel = "betrachter.ordner"

    /// Die Commander-Steuerung, der der Betrachter folgt (die zuletzt geöffnete).
    weak var commander: CommanderSteuerung?
    private(set) var aktuell: URL?
    var immerVorn = false
    /// `true`: folgt dem aktiven Commander-Panel. `false`: zeigt den eigenen Ordner.
    private(set) var folgtCommander = false
    private(set) var ordner: URL?
    /// Dateien des eigenen Ordners, einmal beim Wählen gelesen (nicht bei jedem Neuzeichnen; ein Netzlaufwerk könnte hängen).
    private var ordnerListe: [URL] = []
    private let vorgaben: UserDefaults

    init(vorgaben: UserDefaults = .standard) {
        self.vorgaben = vorgaben
        if let p = vorgaben.string(forKey: Self.merkSchluessel) { ordner = URL(fileURLWithPath: p, isDirectory: true) }
    }

    static func istOrdner(_ pfad: String) -> Bool {
        var d: ObjCBool = false
        return FileManager.default.fileExists(atPath: pfad, isDirectory: &d) && d.boolValue
    }

    /// Ändert sich, wenn im Commander der Cursor wandert, das aktive Panel wechselt oder die Liste neu geladen wird.
    var kennung: String {
        guard folgtCommander, let c = commander else { return "" }
        let p = c.aktivesPanel
        return "\(c.aktiv.rawValue)-\(p.cursorStand)-\(p.stand)"
    }

    /// Aus dem Commander geöffnet (⌥⌘Y, Menü, Kontextmenü): folgt wieder dem aktiven Panel.
    func oeffnen(_ c: CommanderSteuerung) {
        commander = c
        folgtCommander = true
        uebernehmen()
    }

    /// Schalter „Commander folgen“. Ohne Commander nicht möglich.
    func folgen(_ an: Bool) {
        if an, commander != nil { folgtCommander = true; uebernehmen() }
        else { folgtCommander = false; if aktuell == nil || !liste.contains(aktuell!) { aktuell = liste.first } }
    }

    /// Eigenen Ordner zeigen (Auswahlfenster, Ziehen oder gemerkter Ordner). `datei`: dort beginnen, sonst bei der ersten.
    func zeige(ordner url: URL, datei: URL? = nil) {
        folgtCommander = false
        ordner = url
        vorgaben.set(url.path, forKey: Self.merkSchluessel)
        let liste = Betrachter.dateien(imOrdner: url)
        ordnerListe = liste
        // Gleiche Datei auch bei anderer Schreibweise des Pfads (/var und /private/var) erkennen.
        let gleich = { (u: URL) in u.resolvingSymlinksInPath().standardizedFileURL.path }
        aktuell = datei.flatMap { d in liste.first { gleich($0) == gleich(d) } } ?? liste.first
    }

    /// Beim Öffnen über die Seitenleiste: Ist noch nichts da, kommt der zuletzt benutzte Ordner.
    func ausSeitenleisteOeffnen() {
        guard aktuell == nil, !folgtCommander, let o = ordner else { return }
        // Der gemerkte Ordner ist erst jetzt geprüft: fehlt er, wird er vergessen.
        if Self.istOrdner(o.path) { zeige(ordner: o) } else { ordner = nil; vorgaben.removeObject(forKey: Self.merkSchluessel) }
    }

    /// Abgelegte Ordner oder Dateien: ein Ordner wird gezeigt, bei einer Datei ihr Ordner ab dieser Datei. `false`, wenn nichts passt.
    @discardableResult
    func ablegen(_ urls: [URL]) -> Bool {
        guard let u = urls.first(where: { $0.isFileURL }) else { return false }
        let std = u.standardizedFileURL
        if Self.istOrdner(std.path) {
            if (try? std.resourceValues(forKeys: [.isPackageKey]))?.isPackage == true {
                zeige(ordner: std.deletingLastPathComponent(), datei: std)
            } else { zeige(ordner: std) }
        } else if FileManager.default.fileExists(atPath: std.path) {
            zeige(ordner: std.deletingLastPathComponent(), datei: std)
        } else { return false }
        return true
    }

    /// Nimmt die Datei unter dem Cursor; steht der Cursor auf einem Ordner, bleibt die letzte Datei stehen.
    func uebernehmen() {
        guard folgtCommander else { return }
        if let u = commander?.schnellblickURL() { aktuell = u }
    }

    var liste: [URL] {
        if folgtCommander { return commander.map { Betrachter.dateien(in: $0.aktivesPanel) } ?? [] }
        return ordnerListe
    }
    var position: (nummer: Int, von: Int)? { Betrachter.position(in: liste, von: aktuell) }

    func blaettern(_ schritt: Int) {
        if let u = Betrachter.nachbar(in: liste, von: aktuell, schritt: schritt) { aktuell = u }
    }
}
