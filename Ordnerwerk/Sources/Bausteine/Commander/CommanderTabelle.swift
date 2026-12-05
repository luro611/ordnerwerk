import SwiftUI
import AppKit
import UniformTypeIdentifiers
import Quartz

/// Befehle, die die Tabelle an die Steuerung meldet (Tastatur und Maus).
enum CommanderBefehl: Equatable {
    case panelWechseln
    case betreten(zeile: Int)
    case betretenAuchPaket(zeile: Int)
    case hoch, zurueck, vor
    case pfadEingeben
    case versteckteUmschalten
    case sortieren(Commander.Spalte)
    case aktualisieren
    case markierenUndWeiter
    case markiereZeile(Int)
    case bereich(bis: Int)
    case alleMarkieren, umkehren
    case musterMarkieren, musterAufheben
    case kopieren                                   // F5
    case verschieben                                // F6
    case papierkorb                                 // F8
    case rueckgaengig                               // F10, ⌘Z (nur letzte Aktion dieser Sitzung)
    case umbenennen                                 // F2, ⇧F6
    case ordnerAnlegen                              // F7
    case vergleichen                                // F9
    case ansehen                                    // F3, ⌘Y: Schnellansicht, bei Ordnern Info mit Größe
    case oeffnen                                    // F4, Enter auf Dateien: Standard-App (Programme nur nach Rückfrage)
    case info                                       // Kontextmenü, ⌘I
    case imFinder, pfadKopieren                     // Kontextmenü
}

/// Die Panelliste: `NSTableView` mit eigenen, selbst gezeichneten Zeilen (Gate G1, 10.8/10.9).
/// Gründe: Tastatur, Schnellsuche (Tottasten, Eingabemethoden) und Tempo bei 100.000 Zeilen kommen vom System.
final class CommanderTabelle: NSTableView {
    var befehl: (CommanderBefehl) -> Void = { _ in }
    var wirdAktiv: () -> Void = {}
    /// Zeitpunkt des letzten Zeichens der Schnellsuche (für „läuft noch“: 1,5 s).
    private var letzteSuche: TimeInterval = 0
    static let suchPause: TimeInterval = 1.5

    override var acceptsFirstResponder: Bool { true }
    override func becomeFirstResponder() -> Bool {
        let r = super.becomeFirstResponder()
        if r { wirdAktiv() }
        return r
    }

    private var sucheLaeuft: Bool { ProcessInfo.processInfo.systemUptime - letzteSuche < Self.suchPause }

    override func keyDown(with event: NSEvent) {
        let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let zeile = max(0, selectedRow)

        // Cursorbewegung: Pfeile, Pos1/Ende, Bild↑/↓ (Schnellsuche endet).
        switch event.keyCode {
        case 126, 125:                                                          // ↑ ↓
            letzteSuche = 0
            if mods == .shift {
                let ziel = min(max(0, zeile + (event.keyCode == 125 ? 1 : -1)), max(0, numberOfRows - 1))
                befehl(.bereich(bis: ziel)); selectRowIndexes([ziel], byExtendingSelection: false); scrollRowToVisible(ziel); return
            }
            if mods.contains(.command) { return }                               // ⌘↑/⌘↓ laufen über performKeyEquivalent
            super.keyDown(with: event); return
        case 115, 119, 116, 121:                                                // Pos1, Ende, Bild↑, Bild↓
            letzteSuche = 0
            let sicht = max(1, rows(in: visibleRect).length - 1)
            let ziel: Int
            switch event.keyCode {
            case 115: ziel = 0
            case 119: ziel = max(0, numberOfRows - 1)
            case 116: ziel = max(0, zeile - sicht)
            default: ziel = min(max(0, numberOfRows - 1), zeile + sicht)
            }
            selectRowIndexes([ziel], byExtendingSelection: false); scrollRowToVisible(ziel); return
        default: break
        }

        // Alles andere entscheidet die reine Funktion (10.9): Wiederholung, Schnellsuche, Befehlszeichen.
        switch CommanderTasten.deute(keyCode: event.keyCode, mods: mods, zeichen: event.characters ?? "", zeile: zeile,
                                     wiederholung: event.isARepeat, sucheLaeuft: sucheLaeuft) {
        case .ignorieren: return
        case .befehl(let b, let beendet):
            if beendet { letzteSuche = 0 }
            befehl(b)
        case .beendeSuche:
            letzteSuche = 0
            super.keyDown(with: event)
        case .system(let sucheZeichen):
            if sucheZeichen { letzteSuche = ProcessInfo.processInfo.systemUptime }
            super.keyDown(with: event)      // Schnellsuche mit Tottasten und Eingabemethoden: macht das System
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self else { return super.performKeyEquivalent(with: event) }
        let zeile = max(0, selectedRow)
        // Die Kürzel stehen in `CommanderKuerzel.tabelle` (dort gegen Systemkürzel geprüft). ⌘Z gilt nur hier, nie in Textfeldern.
        if let k = CommanderKuerzel.finde(keyCode: event.keyCode, mods: event.modifierFlags,
                                          zeichenOhneMods: event.charactersIgnoringModifiers) {
            befehl(k.befehl(zeile)); return true
        }
        return super.performKeyEquivalent(with: event)
    }

    // MARK: Kontextmenü (Rechtsklick)

    /// Liefert die Menüpunkte zur angeklickten Zeile; setzt die Steuerung.
    var kontextPunkte: (Int) -> [CommanderKontextmenue.Punkt] = { _ in [] }
    /// Vor dem Menü: Zeile zum Cursor machen. Gehört sie nicht zur Markierung, wird die Markierung aufgehoben, damit das
    /// Menü auf genau das wirkt, worauf geklickt wurde (nie auf unsichtbar andere markierte Einträge).
    var vorKontextmenue: (Int) -> Void = { _ in }

    override func menu(for event: NSEvent) -> NSMenu? {
        let z = row(at: convert(event.locationInWindow, from: nil))
        guard z >= 0 else { return nil }
        window?.makeFirstResponder(self)
        selectRowIndexes([z], byExtendingSelection: false)
        vorKontextmenue(z)
        let punkte = kontextPunkte(z)
        guard !punkte.isEmpty else { return nil }
        let m = NSMenu()
        m.autoenablesItems = false
        for p in punkte {
            if p.istTrenner { m.addItem(.separator()); continue }
            let i = NSMenuItem(title: NSLocalizedString(p.titel, comment: ""), action: #selector(kontextAktion(_:)), keyEquivalent: "")
            i.target = self
            i.isEnabled = p.aktiv
            if let s = p.symbol { i.image = NSImage(systemSymbolName: s, accessibilityDescription: nil) }
            i.representedObject = BefehlBox(p.befehl!)
            m.addItem(i)
        }
        return m
    }

    @objc private func kontextAktion(_ item: NSMenuItem) {
        if let b = (item.representedObject as? BefehlBox)?.befehl { befehl(b) }
    }

    private final class BefehlBox: NSObject {
        let befehl: CommanderBefehl
        init(_ b: CommanderBefehl) { befehl = b }
    }

    // MARK: Schnellansicht (Quick Look)

    /// Quelle der Vorschau-Einträge; wird beim Öffnen der Schnellansicht gesetzt.
    weak var schnellblickQuelle: (any QLPreviewPanelDataSource & QLPreviewPanelDelegate)?
    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { true }
    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = schnellblickQuelle
        panel.delegate = schnellblickQuelle
    }
    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = nil
        panel.delegate = nil
    }

    /// Die Ziehquelle erlaubt **nur Kopieren**, im Programm und nach außen (10.11 „Drag“): Finder und andere Programme
    /// verschieben nie selbst und können die Quelle so nicht am Schutz des Commanders vorbei verändern.
    override func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        CommanderDrag.quellOperation(imProgramm: context == .withinApplication)
    }

    override func selectAll(_ sender: Any?) { befehl(.alleMarkieren) }   // ⌘A markiert, statt den Cursor zu verändern

    override func mouseDown(with event: NSEvent) {
        let punkt = convert(event.locationInWindow, from: nil)
        let zeile = row(at: punkt)
        let mods = event.modifierFlags.intersection([.command, .shift, .option, .control])
        window?.makeFirstResponder(self)
        if zeile >= 0, mods == .command { selectRowIndexes([zeile], byExtendingSelection: false); befehl(.markiereZeile(zeile)); return }
        if zeile >= 0, mods == .shift { befehl(.bereich(bis: zeile)); selectRowIndexes([zeile], byExtendingSelection: false); return }
        letzteSuche = 0
        super.mouseDown(with: event)
    }
}

// MARK: Zeichnen

/// Zeilenhintergrund: Cursorzeile in `soft` mit 2-pt-Balken (Terrakotta im aktiven Panel, Haarlinienfarbe sonst).
final class CommanderZeilenKoerper: NSTableRowView {
    var panelAktiv = true
    override var isEmphasized: Bool { get { false } set {} }
    override func drawSelection(in dirtyRect: NSRect) {
        Theme.NS.soft.setFill()
        bounds.fill()
        (panelAktiv ? Theme.NS.accent : Theme.NS.line).setFill()
        NSRect(x: 0, y: 0, width: 2, height: bounds.height).fill()
    }
    override func drawBackground(in dirtyRect: NSRect) {}
}

/// Gemeinsame Maße von Zeilen und Spaltenkopf (damit beide fluchten).
enum CommanderMasse {
    static let zeilenhoehe: CGFloat = 22
    static let markierungX: CGFloat = 12
    static let symbolX: CGFloat = 28
    static let nameX: CGFloat = 50
    static let groesseBreite: CGFloat = 64
    static let datumBreite: CGFloat = 124
    static let rand: CGFloat = 10
    /// Ab dieser Panelbreite steht die Datumsspalte da (10.x: darunter fällt sie weg).
    static let datumAb: CGFloat = 360
    static func zeigtDatum(breite: CGFloat) -> Bool { breite >= datumAb }
}

@MainActor enum CommanderSchriften {
    static func nsFont(_ name: String, _ groesse: CGFloat, fallback: NSFont.Weight = .regular, mono: Bool = false) -> NSFont {
        NSFont(name: name, size: groesse)
            ?? (mono ? NSFont.monospacedSystemFont(ofSize: groesse, weight: fallback) : NSFont.systemFont(ofSize: groesse, weight: fallback))
    }
    static let name = nsFont("Inter-Regular", 13)
    static let nameFett = nsFont("Inter-SemiBold", 13, fallback: .semibold)
    static let zahl = nsFont("GeistMono-Regular", 11, mono: true)
    static let klein = nsFont("GeistMono-Regular", 11, mono: true)
}

/// Eine Zeile: Markierungspunkt, Symbol, Name, Größe, Datum; selbst gezeichnet, nur für sichtbare Zeilen angelegt.
final class CommanderZeilenZelle: NSView {
    static let kennung = NSUserInterfaceItemIdentifier("CommanderZeile")

    private(set) var zeile: Commander.Zeile = .hoch
    private var markiert = false
    private static let datum: DateFormatter = {
        let f = DateFormatter(); f.dateStyle = .short; f.timeStyle = .short; return f
    }()
    private static let groesse: ByteCountFormatter = {
        let f = ByteCountFormatter(); f.countStyle = .file; f.allowedUnits = [.useAll]; return f
    }()
    @MainActor private static var symbole: [String: NSImage] = [:]

    func konfiguriere(_ z: Commander.Zeile, markiert: Bool) {
        zeile = z; self.markiert = markiert
        needsDisplay = true
        setAccessibilityElement(true)
        switch z {
        case .hoch: setAccessibilityLabel("..")
        case .eintrag(let e): setAccessibilityLabel(e.name + (markiert ? " ✓" : ""))
        }
    }

    override var isFlipped: Bool { true }

    @MainActor private static func symbol(fuer e: Commander.Eintrag) -> NSImage {
        let schluessel: String
        let typ: UTType
        switch e.art {
        case .ordner where e.istPaket: schluessel = "paket"; typ = .applicationBundle
        case .ordner: schluessel = "ordner"; typ = .folder
        case .symlink: schluessel = "link"; typ = .aliasFile
        case .datei:
            let x = e.endung
            schluessel = "d." + x
            typ = (x.isEmpty ? nil : UTType(filenameExtension: x)) ?? .data
        case .sonstiges: schluessel = "sonst"; typ = .data
        }
        if let b = symbole[schluessel] { return b }
        let bild = NSWorkspace.shared.icon(for: typ)
        bild.size = NSSize(width: 16, height: 16)
        symbole[schluessel] = bild
        return bild
    }

    override func draw(_ dirtyRect: NSRect) {
        let b = bounds
        let m = CommanderMasse.self
        let y = (b.height - 16) / 2
        let rechts = b.width - m.rand
        let datumB: CGFloat = m.zeigtDatum(breite: b.width) ? m.datumBreite : 0
        let groesseRechts = rechts - datumB
        let nameBis = groesseRechts - m.groesseBreite - 8

        func text(_ s: String, in r: NSRect, font: NSFont, farbe: NSColor, ausrichtung: NSTextAlignment = .left, mitte: Bool = false) {
            let p = NSMutableParagraphStyle()
            p.alignment = ausrichtung
            p.lineBreakMode = mitte ? .byTruncatingMiddle : .byTruncatingTail
            let h = font.boundingRectForFont.height
            let rr = NSRect(x: r.minX, y: r.minY + (r.height - h) / 2, width: r.width, height: h)
            (s as NSString).draw(with: rr, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                                 attributes: [.font: font, .foregroundColor: farbe, .paragraphStyle: p])
        }

        switch zeile {
        case .hoch:
            text("..", in: NSRect(x: m.nameX, y: 0, width: nameBis - m.nameX, height: b.height),
                 font: CommanderSchriften.name, farbe: Theme.NS.muted)
        case .eintrag(let e):
            let farbe = markiert ? Theme.NS.accent : Theme.NS.ink
            if markiert {
                // Punkt und Terrakotta: nicht nur Farbe (Farbenblindheit).
                Theme.NS.accent.setFill()
                NSBezierPath(ovalIn: NSRect(x: m.markierungX - 3, y: b.height / 2 - 3, width: 6, height: 6)).fill()
            }
            let bild = Self.symbol(fuer: e)
            bild.draw(in: NSRect(x: m.symbolX, y: y, width: 16, height: 16), from: .zero, operation: .sourceOver,
                      fraction: e.istVersteckt ? 0.5 : (e.kannLesen ? 1 : 0.45), respectFlipped: true, hints: nil)

            var name = e.name
            if e.art == .symlink { name += " ↪" }
            text(name, in: NSRect(x: m.nameX, y: 0, width: max(20, nameBis - m.nameX), height: b.height),
                 font: markiert ? CommanderSchriften.nameFett : CommanderSchriften.name,
                 farbe: e.istVersteckt && !markiert ? Theme.NS.muted : farbe, mitte: true)

            let groesseText: String
            if !e.kannLesen { groesseText = NSLocalizedString("cmd.art.gesperrt", comment: "") }
            else { switch e.art {
            case .ordner: groesseText = e.istPaket ? NSLocalizedString("cmd.art.paket", comment: "") : NSLocalizedString("cmd.art.ordner", comment: "")
            case .datei: groesseText = Self.groesse.string(fromByteCount: e.groesse)
            case .symlink: groesseText = NSLocalizedString("cmd.art.link", comment: "")
            case .sonstiges: groesseText = "–"
            } }
            text(groesseText, in: NSRect(x: groesseRechts - m.groesseBreite, y: 0, width: m.groesseBreite, height: b.height),
                 font: CommanderSchriften.zahl, farbe: Theme.NS.muted, ausrichtung: .right)
            if datumB > 0, e.geaendertNs != 0 {
                let d = Date(timeIntervalSince1970: TimeInterval(e.geaendertNs) / 1_000_000_000)
                text(Self.datum.string(from: d), in: NSRect(x: rechts - datumB + 8, y: 0, width: datumB - 8, height: b.height),
                     font: CommanderSchriften.zahl, farbe: Theme.NS.muted)
            }
        }
        // Haarlinie unter der Zeile entfällt: ruhiger Stil, Cursorzeile reicht.
    }
}
