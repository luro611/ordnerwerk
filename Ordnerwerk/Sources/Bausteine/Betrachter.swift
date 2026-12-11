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

    /// Die Commander-Steuerung, der der Betrachter folgt (die zuletzt geöffnete).
    weak var commander: CommanderSteuerung?
    private(set) var aktuell: URL?
    var immerVorn = false

    /// Ändert sich, wenn im Commander der Cursor wandert, das aktive Panel wechselt oder die Liste neu geladen wird.
    var kennung: String {
        guard let c = commander else { return "" }
        let p = c.aktivesPanel
        return "\(c.aktiv.rawValue)-\(p.cursorStand)-\(p.stand)"
    }

    func oeffnen(_ c: CommanderSteuerung) {
        commander = c
        uebernehmen()
    }

    /// Nimmt die Datei unter dem Cursor; steht der Cursor auf einem Ordner, bleibt die letzte Datei stehen.
    func uebernehmen() {
        if let u = commander?.schnellblickURL() { aktuell = u }
    }

    var liste: [URL] { commander.map { Betrachter.dateien(in: $0.aktivesPanel) } ?? [] }
    var position: (nummer: Int, von: Int)? { Betrachter.position(in: liste, von: aktuell) }

    func blaettern(_ schritt: Int) {
        if let u = Betrachter.nachbar(in: liste, von: aktuell, schritt: schritt) { aktuell = u }
    }
}
