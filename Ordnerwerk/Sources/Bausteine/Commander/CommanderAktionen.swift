import Foundation
import AppKit
import Observation

/// Zustand der Aktionen des Commanders (Schritt 3: Kopieren): Bestätigungsblatt, Fortschritt, Bericht.
/// Reine Zustandsobjekte; die Dateioperationen laufen im Ausführer (Plan, Journal, Sperre), nie hier.

/// Eine Quelle, wie das Panel sie zeigte: Pfad plus Inode und Gerät der Anzeige (10.11: eine veraltete Zeile wird übersprungen).
struct CommanderQuelle: Sendable, Equatable {
    var pfad: Commander.Pfad
    var inode: UInt64?
    var geraet: Int32?
    var name: String
}

/// Das Bestätigungsblatt vor jeder verändernden Aktion: Quellen, Zielordner, Plan mit Konflikten und Hinweisen.
@MainActor @Observable
final class CommanderAnfrage: Identifiable {
    let id = UUID()
    let aktion: Commander.Aktion
    let quellen: [CommanderQuelle]
    /// Der Ordner des Panels, zu dem eine Eingabe im Zielfeld relativ aufgelöst wird.
    let basisPfad: String
    var zielText: String
    /// Umbenennen (F2) und Ordner anlegen (F7): der Name im Eingabefeld des Blatts.
    var neuerName = ""
    /// Der Name, für den der gezeigte Plan gebaut wurde: ein Plan zu einem älteren Namen startet nie (Enter vor dem Ergebnis).
    @ObservationIgnored var geplanterName: String?
    /// Entscheidung für alle Konflikte, solange keine einzelne gewählt wurde. `ersetzen` setzt nur die zweite Bestätigung
    /// (`CommanderSteuerung.alleErsetzenBestaetigen`), nie ein einzelner Klick.
    var standard: Commander.Entscheidung = .ueberspringen
    var einzeln: [Commander.Pfad: Commander.Entscheidung] = [:]
    var iCloudLaden = true
    /// „Alle ersetzen“ wurde gewählt, die zweite Bestätigung steht aus (zeigt die Rückfrage).
    var alleErsetzenFrage = false
    /// Panel, aus dem die Quellen stammen (dort wird nach dem Lauf die Markierung gelöscht); `nil` bei einem Drop von außen.
    var quellSeite: CommanderPanel.Seite?
    private(set) var plan: Commander.Plan?
    private(set) var plant = true
    private(set) var veraltet = 0
    private(set) var fehlertext: String?
    /// Das Blatt reagiert erst nach 400 ms auf Enter und Leertaste (10.9: Type-ahead bestätigt nie sofort).
    var freigegeben = false
    /// Kopieren, Verschieben und Papierkorb starten ohne Blatt, wenn der Plan unproblematisch ist (Entscheidung von Lutz, 06.12.2026):
    /// keine Konflikte, kein Fehler, keine Warnung. Sonst wird das Blatt gezeigt (`direkt` wird `false`).
    var direkt = false
    @ObservationIgnored var generation = 0
    @ObservationIgnored var abbruch = Abbruchzeichen()

    init(aktion: Commander.Aktion, quellen: [CommanderQuelle], zielText: String, basisPfad: String) {
        self.aktion = aktion; self.quellen = quellen; self.zielText = zielText; self.basisPfad = basisPfad
    }

    var namen: [String] { quellen.map(\.name) }
    var systemWarnung: Bool { plan?.hinweise.contains(.warnungSystemordner) ?? false }
    var nimmtName: Bool { aktion == .umbenennen || aktion == .ordnerAnlegen }
    var kannStarten: Bool {
        freigegeben && !plant && fehlertext == nil && (plan?.fehler.isEmpty ?? false) && !(plan?.zuege.isEmpty ?? true)
            && (!nimmtName || geplanterName == neuerName)
    }

    func beginnePlanung() { plant = true; fehlertext = nil }
    func uebernehme(plan: Commander.Plan, veraltet: Int) {
        self.plan = plan; self.veraltet = veraltet; plant = false; fehlertext = nil
    }
    func scheitere(_ text: String) { plan = nil; plant = false; fehlertext = text }
}

/// Fortschritt eines laufenden Kopierlaufs. Eigenes kleines Objekt, **nicht** die Panelzustände (4.2): die Oberfläche
/// aktualisiert höchstens zehnmal je Sekunde.
@MainActor @Observable
final class CommanderLaufAnzeige {
    var aktiv = false
    var abbrechend = false
    var fortschritt = CommanderAusfuehrer.Fortschritt() {
        didSet { messeTempo() }
    }
    /// Geglättete Geschwindigkeit in Bytes je Sekunde (`nil`, bis genug Messwerte da sind). Rechnet nur aus den ohnehin
    /// höchstens zehnmal je Sekunde gemeldeten Ständen auf dem Hauptthread; der Kopierweg selbst wird nicht berührt.
    private(set) var bytesProSekunde: Double?
    @ObservationIgnored private var messZeit: Date?
    @ObservationIgnored private var messBytes: Int64 = 0

    private func messeTempo() {
        let jetzt = Date(), b = fortschritt.bytesErledigt
        guard let t = messZeit else { messZeit = jetzt; messBytes = b; return }
        let dt = jetzt.timeIntervalSince(t)
        guard dt >= 0.5 else { return }
        if b >= messBytes {
            let aktuell = Double(b - messBytes) / dt
            bytesProSekunde = bytesProSekunde.map { $0 * 0.7 + aktuell * 0.3 } ?? aktuell
        }
        messZeit = jetzt; messBytes = b
    }
    var titel = ""
    /// Kurze Aktionen (Umbenennen, Ordner anlegen) zeigen kein Fortschrittsblatt; die Aktionssperre in der Steuerung gilt trotzdem.
    var still = false

    func starte(titel: String, gesamt: CommanderAusfuehrer.Fortschritt, still: Bool = false) {
        aktiv = true; abbrechend = false; bytesProSekunde = nil; messZeit = nil; fortschritt = gesamt; self.titel = titel; self.still = still
    }
    func ende() { aktiv = false; abbrechend = false; still = false }

    /// Anteil 0…1 nach Bytes, sonst nach Einträgen.
    var anteil: Double {
        if fortschritt.bytesGesamt > 0 { return min(1, Double(fortschritt.bytesErledigt) / Double(fortschritt.bytesGesamt)) }
        if fortschritt.eintraegeGesamt > 0 { return min(1, Double(fortschritt.eintraegeErledigt) / Double(fortschritt.eintraegeGesamt)) }
        return 0
    }
}

/// Eine Zeile im Bericht: übersprungen oder fehlgeschlagen, mit Grund.
struct CommanderBerichtZeile: Identifiable, Sendable, Equatable {
    var id = UUID()
    var name: String
    var grund: String
    var fehler: Bool
}

/// Das Ergebnis eines Laufs (Karte unter den Panels) und, falls möglich, der Weg zurück (Journal der Aktion).
struct CommanderBericht: Identifiable, Sendable, Equatable {
    let id = UUID()
    var aktion: Commander.Aktion
    var kopiert = 0
    /// F8: Einträge, die in den Papierkorb gelegt wurden.
    var weggelegt = 0
    /// Verschieben: Einträge, deren Quelle entfernt wurde (`rename` oder Papierkorb).
    var verschoben = 0
    /// Ersetzen: vorhandene Dateien am Ziel, die durch neue ersetzt wurden (die alten liegen im Papierkorb).
    var ersetzt = 0
    /// Umbenennen (F2) bzw. Ordner anlegen (F7): gelungen (0 oder 1).
    var umbenannt = 0
    var angelegt = 0
    /// Verschieben: Quellen, die stehen blieben (kopiert, aber nicht entfernt, 10.3 Phase C).
    var quelleBleibt = 0
    var uebersprungen = 0
    var fehler = 0
    var abgebrochen = false
    var erledigtVonGesamt: (Int, Int) = (0, 0)
    var attributeNichtGesetzt = 0
    var journal: URL
    var rueckgaengigMoeglich = false
    var zeilen: [CommanderBerichtZeile] = []
    /// Nach „Rückgängig“: zurückgenommen und nicht zurückgenommen.
    var zurueck: (ok: Int, nein: Int)?
    var zurueckZeilen: [CommanderBerichtZeile] = []
    var meldung: String?

    static func == (a: CommanderBericht, b: CommanderBericht) -> Bool { a.id == b.id && a.zurueck?.ok == b.zurueck?.ok && a.zurueck?.nein == b.zurueck?.nein }
}

/// Welches Blatt der Commander zeigt (höchstens eines zugleich).
enum CommanderBlatt: Identifiable {
    case anfrage(CommanderAnfrage)
    case lauf
    var id: String {
        switch self {
        case .anfrage(let a): "anfrage-\(a.id)"
        case .lauf: "lauf"
        }
    }
}

/// Wer läuft gerade? Für die Rückfrage bei ⌘Q („Läuft noch (n von m): abbrechen und beenden?“, 10.11).
final class CommanderLaufRegister: @unchecked Sendable {
    static let shared = CommanderLaufRegister()
    private let lock = NSLock()
    private var _stand: (erledigt: Int, gesamt: Int)?
    private var _abbruch: Abbruchzeichen?
    private var _beiEnde: (@MainActor @Sendable () -> Void)?

    var stand: (erledigt: Int, gesamt: Int)? { lock.lock(); defer { lock.unlock() }; return _stand }

    func beginne(abbruch: Abbruchzeichen, gesamt: Int) {
        lock.lock(); _stand = (0, gesamt); _abbruch = abbruch; _beiEnde = nil; lock.unlock()
    }
    func melde(erledigt: Int, gesamt: Int) { lock.lock(); if _stand != nil { _stand = (erledigt, gesamt) }; lock.unlock() }

    /// Bricht den Lauf ab; `beiEnde` wird gerufen, sobald er sauber beendet ist.
    func abbrechenUndMelden(_ beiEnde: @escaping @MainActor @Sendable () -> Void) {
        lock.lock(); _beiEnde = beiEnde; let a = _abbruch; lock.unlock()
        a?.setzen()
    }

    @MainActor func ende() {
        lock.lock(); let f = _beiEnde; _stand = nil; _abbruch = nil; _beiEnde = nil; lock.unlock()
        f?()
    }
}

/// Reine Entscheidungen für Drag-and-drop (Schritt 3, 10.11 „Drag“): getrennt von der Oberfläche testbar.
enum CommanderDrag {
    /// Nach außen erlaubt die Ziehquelle **nur Kopieren**: Finder und andere Programme verschieben nie selbst. Innerhalb der App
    /// (zwischen den zwei Panels) ist zusätzlich Verschieben angeboten; es geschieht nur mit gedrückter ⌘-Taste und nach der
    /// Bestätigung im Blatt (10.11 „Drag“, Schritt 4).
    static func quellOperation(imProgramm: Bool) -> NSDragOperation { imProgramm ? [.copy, .move] : .copy }

    /// Was ein Drop bewirkt: Verschieben nur aus einem Panel dieser App, mit ⌘ und wenn die Quelle Verschieben anbietet.
    /// Alles andere wird nur als Kopieren angenommen; bietet die Quelle Kopieren nicht an, wird abgelehnt (`nil`).
    static func dropAktion(angeboten: NSDragOperation, ausPanel: Bool, befehlGedrueckt: Bool) -> Commander.Aktion? {
        if ausPanel, befehlGedrueckt, angeboten.contains(.move) { return .verschieben }
        return angeboten.contains(.copy) || angeboten.contains(.generic) ? .kopieren : nil
    }

    static func dropOperation(angeboten: NSDragOperation, ausPanel: Bool = false, befehlGedrueckt: Bool = false) -> NSDragOperation {
        switch dropAktion(angeboten: angeboten, ausPanel: ausPanel, befehlGedrueckt: befehlGedrueckt) {
        case .verschieben?: .move
        case .kopieren?: .copy
        default: []
        }
    }
}
