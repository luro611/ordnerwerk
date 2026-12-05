import SwiftUI
import AppKit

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
        tabelle.setAccessibilityLabel(panel.seite == .links ? "Commander links" : "Commander rechts")
        let seite = panel.seite
        tabelle.befehl = { [weak steuerung] b in steuerung?.fuehreAus(b, in: seite) }
        tabelle.wirdAktiv = { [weak steuerung] in steuerung?.aktiviere(seite) }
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
        if aktiv == panel.seite, fokus != k.letzterFokus, let t = k.tabelle {
            k.letzterFokus = fokus
            DispatchQueue.main.async { if t.window?.firstResponder !== t { t.window?.makeFirstResponder(t) } }
        }
    }

    @MainActor
    final class Koordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        let panel: CommanderPanel
        let steuerung: CommanderSteuerung
        weak var tabelle: CommanderTabelle?
        var letzterStand = -1, letzterMarkStand = -1, letzterFokus = -1
        var panelAktiv = true
        private var synchronisiert = false

        init(panel: CommanderPanel, steuerung: CommanderSteuerung) { self.panel = panel; self.steuerung = steuerung }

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
            if z >= 0, z != panel.cursor { panel.cursor = z }
            // Eine Cursorbewegung ohne Umschalt-Taste beendet einen laufenden Bereich.
            if !NSEvent.modifierFlags.contains(.shift) { panel.endeBereich() }
        }

        @objc func doppelklick() {
            guard let t = tabelle, t.clickedRow >= 0 else { return }
            steuerung.fuehreAus(.betreten(zeile: t.clickedRow), in: panel.seite)
        }
    }
}
