import SwiftUI
import AppKit
import Quartz

/// Brücke zwischen SwiftUI und der `NSTableView` eines Panels.
struct CommanderPanelTabelle: NSViewRepresentable {
    let panel: CommanderPanel
    let steuerung: CommanderSteuerung

    func makeCoordinator() -> Koordinator { Koordinator(panel: panel, steuerung: steuerung) }

    func makeNSView(context: Context) -> NSScrollView {
        let k = context.coordinator
        let tabelle = CommanderTabelle()
        let spalte = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("zeile"))
        spalte.resizingMask = .autoresizingMask
        spalte.minWidth = 100
        tabelle.addTableColumn(spalte)
        tabelle.headerView = nil
        tabelle.style = .plain
        tabelle.rowHeight = CommanderMasse.zeilenhoehe
        tabelle.intercellSpacing = .zero
        tabelle.backgroundColor = .clear
        tabelle.usesAlternatingRowBackgroundColors = false
        tabelle.focusRingType = .none
        tabelle.allowsMultipleSelection = false
        tabelle.allowsEmptySelection = false
        tabelle.allowsColumnReordering = false
        tabelle.allowsColumnResizing = false
        tabelle.allowsTypeSelect = true
        tabelle.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        tabelle.selectionHighlightStyle = .regular
        tabelle.dataSource = k
        tabelle.delegate = k
        tabelle.doubleAction = #selector(Koordinator.doppelklick)
        tabelle.target = k
        tabelle.registerForDraggedTypes([.fileURL])
        tabelle.setDraggingSourceOperationMask(CommanderDrag.quellOperation(imProgramm: true), forLocal: true)
        tabelle.setDraggingSourceOperationMask(CommanderDrag.quellOperation(imProgramm: false), forLocal: false)
        tabelle.setAccessibilityLabel(panel.seite == .links ? "Commander links" : "Commander rechts")
        let seite = panel.seite
        tabelle.befehl = { [weak steuerung] b in steuerung?.fuehreAus(b, in: seite) }
        tabelle.wirdAktiv = { [weak steuerung] in steuerung?.aktiviere(seite) }
        tabelle.kontextPunkte = { [weak steuerung] z in steuerung?.kontextPunkte(seite: seite, zeile: z) ?? [] }
        tabelle.vorKontextmenue = { [weak steuerung] z in steuerung?.vorKontextmenue(seite: seite, zeile: z) }
        tabelle.schnellblickQuelle = context.coordinator
        k.tabelle = tabelle

        let scroll = NSScrollView()
        scroll.documentView = tabelle
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.scrollerStyle = .overlay
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let k = context.coordinator
        // Diese Werte lesen, damit SwiftUI bei Änderung wieder hierher kommt.
        let stand = panel.stand, markStand = panel.markStand, aktiv = steuerung.aktiv, fokus = steuerung.fokusZaehler
        k.aktualisiere(stand: stand, markStand: markStand, aktiv: aktiv == panel.seite)
        let blick = steuerung.schnellblickZaehler
        if aktiv == panel.seite, blick != k.letzterSchnellblick {
            k.letzterSchnellblick = blick
            k.schaltSchnellblickUm()
        }
        if aktiv == panel.seite, fokus != k.letzterFokus, let t = k.tabelle {
            k.letzterFokus = fokus
            DispatchQueue.main.async { if t.window?.firstResponder !== t { t.window?.makeFirstResponder(t) } }
        }
    }

    @MainActor
    final class Koordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
        let panel: CommanderPanel
        let steuerung: CommanderSteuerung
        weak var tabelle: CommanderTabelle?
        var letzterStand = -1, letzterMarkStand = -1, letzterFokus = -1
        var letzterSchnellblick = 0
        var panelAktiv = true
        private var synchronisiert = false

        init(panel: CommanderPanel, steuerung: CommanderSteuerung) { self.panel = panel; self.steuerung = steuerung }

        // MARK: Schnellansicht (Quick Look, F3 und ⌘Y)

        /// Zeigt oder schließt die Schnellansicht für den Eintrag unter dem Cursor.
        func schaltSchnellblickUm() {
            guard let t = tabelle, let bild = QLPreviewPanel.shared() else { return }
            t.window?.makeFirstResponder(t)
            if QLPreviewPanel.sharedPreviewPanelExists(), bild.isVisible { bild.orderOut(nil); return }
            guard steuerung.schnellblickURL() != nil else { return }
            bild.makeKeyAndOrderFront(nil)
            bild.reloadData()
        }

        nonisolated func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
            MainActor.assumeIsolated { steuerung.schnellblickURL() == nil ? 0 : 1 }
        }
        nonisolated func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
            MainActor.assumeIsolated { steuerung.schnellblickURL() as NSURL? }
        }

        func aktualisiere(stand: Int, markStand: Int, aktiv: Bool) {
            guard let t = tabelle else { return }
            let aktivGeaendert = aktiv != panelAktiv
            panelAktiv = aktiv
            if stand != letzterStand {
                letzterStand = stand; letzterMarkStand = markStand
                synchronisiert = true
                t.reloadData()
                waehle(panel.cursor)
                synchronisiert = false
            } else if markStand != letzterMarkStand || aktivGeaendert {
                letzterMarkStand = markStand
                let sichtbar = t.rows(in: t.visibleRect)
                if sichtbar.length > 0 {
                    synchronisiert = true
                    t.reloadData(forRowIndexes: IndexSet(integersIn: sichtbar.location..<(sichtbar.location + sichtbar.length)),
                                 columnIndexes: [0])
                    t.enumerateAvailableRowViews { rv, _ in (rv as? CommanderZeilenKoerper)?.panelAktiv = aktiv; rv.needsDisplay = true }
                    waehle(panel.cursor)
                    synchronisiert = false
                }
            }
        }

        private func waehle(_ zeile: Int) {
            guard let t = tabelle, t.numberOfRows > 0 else { return }
            let z = min(max(0, zeile), t.numberOfRows - 1)
            if t.selectedRow != z { t.selectRowIndexes([z], byExtendingSelection: false) }
            t.scrollRowToVisible(z)
        }

        // MARK: Daten

        func numberOfRows(in tableView: NSTableView) -> Int { panel.zeilenAnzahl }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            let zelle = (tableView.makeView(withIdentifier: CommanderZeilenZelle.kennung, owner: nil) as? CommanderZeilenZelle) ?? {
                let z = CommanderZeilenZelle(); z.identifier = CommanderZeilenZelle.kennung; return z
            }()
            if let z = panel.zeile(row) {
                zelle.konfiguriere(z, markiert: z.eintrag.map { panel.istMarkiert($0) } ?? false)
            }
            return zelle
        }

        func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
            let id = NSUserInterfaceItemIdentifier("CommanderKoerper")
            let rv = (tableView.makeView(withIdentifier: id, owner: nil) as? CommanderZeilenKoerper) ?? {
                let r = CommanderZeilenKoerper(); r.identifier = id; return r
            }()
            rv.panelAktiv = panelAktiv
            return rv
        }

        func tableView(_ tableView: NSTableView, typeSelectStringFor tableColumn: NSTableColumn?, row: Int) -> String? {
            panel.eintrag(zeile: row)?.name
        }

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard !synchronisiert, let t = tabelle else { return }
            let z = t.selectedRow
            if z >= 0, z != panel.cursor {
                panel.cursor = z
                if QLPreviewPanel.sharedPreviewPanelExists(), QLPreviewPanel.shared().isVisible { QLPreviewPanel.shared().reloadData() }
            }
            // Eine Cursorbewegung ohne Umschalt-Taste beendet einen laufenden Bereich.
            if !NSEvent.modifierFlags.contains(.shift) { panel.endeBereich() }
        }

        // MARK: Drag-and-drop (nur Kopieren, immer mit Bestätigungsblatt)

        func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
            guard let e = panel.eintrag(zeile: row) else { return nil }
            return URL(fileURLWithPath: (panel.pfad == "/" ? "" : panel.pfad) + "/" + e.name) as NSURL
        }

        func tableView(_ tableView: NSTableView, draggingSession session: NSDraggingSession, willBeginAt screenPoint: NSPoint,
                       forRowIndexes rowIndexes: IndexSet) {
            // Sind Einträge markiert und gehört die gezogene Zeile dazu, wird die Markierung gezogen, sonst nur die Zeile.
            guard let zeile = rowIndexes.first, let e = panel.eintrag(zeile: zeile) else { steuerung.ziehQuellen = []; return }
            let basis = Commander.Pfad(panel.pfad)
            let eintraege = panel.istMarkiert(e) ? panel.markierte : [e]
            steuerung.ziehQuellen = eintraege.map { CommanderQuelle(pfad: basis.anhaengen($0.bytes), inode: $0.inode, geraet: $0.geraet, name: $0.name) }
            // Für andere Programme: alle gezogenen Dateien als URLs (nur Kopieren).
            let weitere = eintraege.filter { $0.bytes != e.bytes }.map {
                URL(fileURLWithPath: (panel.pfad == "/" ? "" : panel.pfad) + "/" + $0.name) as NSURL
            }
            if !weitere.isEmpty { session.draggingPasteboard.writeObjects(weitere) }
        }

        func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int,
                       proposedDropOperation dropOperation: NSTableView.DropOperation) -> NSDragOperation {
            let op = CommanderDrag.dropOperation(angeboten: info.draggingSourceOperationMask, ausPanel: info.draggingSource is CommanderTabelle,
                                                 befehlGedrueckt: NSEvent.modifierFlags.contains(.command))
            guard op != [], steuerung.anfrage == nil, !steuerung.lauf.aktiv, !panel.pfad.isEmpty else { return [] }
            if dropOperation == .on, let e = panel.eintrag(zeile: row), e.istOrdner { return op }   // auf einen Ordner
            tableView.setDropRow(-1, dropOperation: .on)                                           // sonst: in den Ordner des Panels
            return op
        }

        func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int,
                       dropOperation: NSTableView.DropOperation) -> Bool {
            var ordner = panel.pfad
            if dropOperation == .on, let e = panel.eintrag(zeile: row), e.istOrdner {
                ordner = (panel.pfad == "/" ? "" : panel.pfad) + "/" + e.name
            }
            if info.draggingSource is CommanderTabelle, !steuerung.ziehQuellen.isEmpty {
                let aktion = CommanderDrag.dropAktion(angeboten: info.draggingSourceOperationMask, ausPanel: true,
                                                      befehlGedrueckt: NSEvent.modifierFlags.contains(.command)) ?? .kopieren
                steuerung.ablegenAusPanel(nach: ordner, quellSeite: panel.seite == .links ? .rechts : .links, aktion: aktion)
                return true
            }
            let urls = (info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
            let pfade = urls.map { u in
                u.withUnsafeFileSystemRepresentation { p -> Commander.Pfad in
                    guard let p else { return Commander.Pfad(bytes: []) }
                    return Commander.Pfad(bytes: (0..<strlen(p)).map { UInt8(bitPattern: p[$0]) })
                }
            }.filter { !$0.bytes.isEmpty }
            guard !pfade.isEmpty else { return false }
            steuerung.ablegen(quellen: pfade, nach: ordner)
            return true
        }

        @objc func doppelklick() {
            guard let t = tabelle, t.clickedRow >= 0 else { return }
            steuerung.fuehreAus(.betreten(zeile: t.clickedRow), in: panel.seite)
        }
    }
}
