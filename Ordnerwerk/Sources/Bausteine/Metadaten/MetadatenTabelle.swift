import SwiftUI
import AppKit

/// Zweite Ansicht im Blatt „Metadaten bearbeiten“ (Entwurf 7.3): Titelmuster und eine Zeile je Datei.
struct MetadatenTabellenAnsicht: View {
    @Bindable var steuerung: MetadatenBlattSteuerung

    var body: some View {
        // Über der Obergrenze gibt es ohnehin keine Vorschau: dann auch keine Tabelle aufbauen.
        if steuerung.zuViele {
            Text("mbl.zuViele \(MetadatenPlan.obergrenze)").foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity).padding(12)
        } else {
            inhalt
        }
    }

    @ViewBuilder private var inhalt: some View {
        let pfade = steuerung.tabellenPfade
        let fehler = steuerung.fehler.filter { $0.datei != nil }
        VStack(alignment: .leading, spacing: 8) {
            muster
            Text("mbl.tabelle.hinweis").font(.caption).foregroundStyle(.secondary)
            MetadatenTabelle(zeilen: Self.zeilen(pfade, steuerung.eingabe), werte: steuerung.eingabe.einzelwerte,
                             fehlerZellen: Set(fehler.map { MetadatenTabelle.schluessel($0.datei ?? "", $0.feld) })) { pfad, spalte, text in
                var w = steuerung.eingabe.einzelwerte[pfad] ?? MetadatenEinzelwerte()
                w[keyPath: spalte.pfad] = text
                // Erst ganz ohne Text weg: sonst verschwände ein gerade getipptes Leerzeichen aus der Zelle.
                steuerung.eingabe.einzelwerte[pfad] = w == MetadatenEinzelwerte() ? nil : w
            }
            // Fehler immer auch als Text, nicht nur als rote Zelle.
            ForEach(Array(fehler.prefix(3).enumerated()), id: \.offset) { _, f in
                HStack(spacing: 4) {
                    Image(systemName: "exclamationmark.triangle")
                    Text(verbatim: "\((f.datei! as NSString).lastPathComponent) · \(Self.spaltenName(f.feld)):")
                    Text(metadatenFehlerText(f.grund))
                }
                .font(.caption).foregroundStyle(.red).lineLimit(1)
            }
            if fehler.count > 3 { Text("mbl.fehler.weitere \(fehler.count - 3)").font(.caption).foregroundStyle(.red) }
        }
        .padding(12)
    }

    private var muster: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                TextField("mbl.titelmuster", text: $steuerung.eingabe.titelmuster.muster).textFieldStyle(.roundedBorder)
                Text("mbl.titelmuster.start")
                TextField("", value: $steuerung.eingabe.titelmuster.start, format: .number.grouping(.never))
                    .textFieldStyle(.roundedBorder).frame(width: 70).accessibilityLabel(Text("mbl.titelmuster.start"))
                Text("mbl.titelmuster.stellen")
                TextField("", value: $steuerung.eingabe.titelmuster.stellen, format: .number)
                    .textFieldStyle(.roundedBorder).frame(width: 40).accessibilityLabel(Text("mbl.titelmuster.stellen"))
            }
            Text("mbl.titelmuster.hinweis").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if !steuerung.eingabe.titelmuster.gueltig {
                Text(metadatenFehlerText(.muster)).font(.caption).foregroundStyle(.red)
            }
        }
    }

    static func spaltenName(_ feld: String) -> String {
        switch MetadatenSpalte(rawValue: feld) {
        case .blende: String(localized: "mbl.feld.blende")
        case .brennweite: String(localized: "mbl.feld.brennweite")
        case .titel: String(localized: "mbl.feld.titel")
        case .beschreibung: String(localized: "mbl.feld.beschreibung")
        case nil: feld
        }
    }

    /// `pfade` sind schon nach Dateiname sortiert. Je Zeile, was eine leere Zelle übernimmt (als Platzhalter): Feld oder Titelmuster.
    static func zeilen(_ pfade: [String], _ e: MetadatenEingabe) -> [MetadatenTabelle.Zeile] {
        let nummern = e.titelmuster.aktiv ? e.titelmuster.nummern(sortiert: pfade) : [:]
        var ohne = e
        ohne.einzelwerte = [:]
        return pfade.map { p in
            let f = ohne.fuer(pfad: p, nummer: nummern[p] ?? 0)
            func text<T>(_ a: MetadatenAktion<T>, _ zeige: (T) -> String) -> String {
                switch a {
                case .nichtAendern: ""
                case .leeren: String(localized: "mbl.wirdGeleert")
                case .setzen(let w): zeige(w)
                }
            }
            return MetadatenTabelle.Zeile(pfad: p, vorgaben: [
                .blende: text(f.blende) { $0.formatted(.number) },
                .brennweite: text(f.brennweite) { $0.formatted(.number.grouping(.never)) },
                .titel: text(f.titel) { $0 },
                .beschreibung: text(f.beschreibung) { $0 },
            ])
        }
    }
}

/// `NSTableView` mit editierbaren Zellen: Tab und ⇧Tab laufen zuverlässig durch alle Zellen, auch über den sichtbaren
/// Ausschnitt hinaus (in einer SwiftUI-Liste endet die Tab-Folge an den sichtbaren Zeilen).
struct MetadatenTabelle: NSViewRepresentable {
    struct Zeile: Equatable {
        var pfad: String
        var vorgaben: [MetadatenSpalte: String]
    }

    let zeilen: [Zeile]
    let werte: [String: MetadatenEinzelwerte]
    let fehlerZellen: Set<String>
    let aendern: (String, MetadatenSpalte, String) -> Void

    static func schluessel(_ pfad: String, _ spalte: String) -> String { spalte + "|" + pfad }
    static let dateiSpalte = "datei"

    func makeCoordinator() -> Koordinator { Koordinator(self) }

    func makeNSView(context: Context) -> NSScrollView { context.coordinator.ansicht() }

    func updateNSView(_ view: NSScrollView, context: Context) { context.coordinator.neu(self) }

    @MainActor final class Koordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
        private(set) var daten: MetadatenTabelle
        let tabelle = NSTableView()

        init(_ daten: MetadatenTabelle) { self.daten = daten }

        func ansicht() -> NSScrollView {
            func spalte(_ id: String, _ titel: String, _ breite: CGFloat) {
                let s = NSTableColumn(identifier: .init(id))
                s.title = titel; s.width = breite; s.minWidth = 50
                tabelle.addTableColumn(s)
            }
            spalte(MetadatenTabelle.dateiSpalte, String(localized: "mbl.tabelle.datei"), 160)
            for (s, b) in zip(MetadatenSpalte.allCases, [70, 90, 180, 220] as [CGFloat]) {
                spalte(s.rawValue, MetadatenTabellenAnsicht.spaltenName(s.rawValue), b)
            }
            tabelle.dataSource = self
            tabelle.delegate = self
            tabelle.usesAlternatingRowBackgroundColors = true
            tabelle.selectionHighlightStyle = .none
            tabelle.rowHeight = 24
            let rollen = NSScrollView()
            rollen.documentView = tabelle
            rollen.hasVerticalScroller = true
            rollen.hasHorizontalScroller = true
            rollen.borderType = .bezelBorder
            return rollen
        }

        func neu(_ d: MetadatenTabelle) {
            let dieselben = d.zeilen.map(\.pfad) == daten.zeilen.map(\.pfad)
            daten = d
            guard dieselben else { tabelle.reloadData(); return }
            // Nur die vorhandenen Zellen auffrischen; ein Neuladen nähme der gerade bearbeiteten Zelle den Fokus.
            tabelle.enumerateAvailableRowViews { _, zeile in
                for (i, c) in tabelle.tableColumns.enumerated() {
                    if let f = tabelle.view(atColumn: i, row: zeile, makeIfNecessary: false) as? NSTextField { fuellen(f, c.identifier.rawValue, zeile) }
                }
            }
        }

        private func fuellen(_ feld: NSTextField, _ id: String, _ zeile: Int) {
            guard zeile < daten.zeilen.count else { return }
            let z = daten.zeilen[zeile]
            let name = (z.pfad as NSString).lastPathComponent
            guard let spalte = MetadatenSpalte(rawValue: id) else {
                feld.stringValue = name; feld.toolTip = z.pfad
                return
            }
            let wert = daten.werte[z.pfad]?[keyPath: spalte.pfad] ?? ""
            if feld.stringValue != wert { feld.stringValue = wert }
            feld.placeholderString = z.vorgaben[spalte]
            feld.textColor = daten.fehlerZellen.contains(MetadatenTabelle.schluessel(z.pfad, id)) ? .systemRed : .labelColor
            feld.setAccessibilityLabel("\(name), \(MetadatenTabellenAnsicht.spaltenName(id))")
        }

        func numberOfRows(in tableView: NSTableView) -> Int { daten.zeilen.count }

        func tableView(_ t: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
            guard let id = column?.identifier else { return nil }
            var feld = t.makeView(withIdentifier: id, owner: self) as? NSTextField
            if feld == nil {
                let f = NSTextField()
                f.identifier = id
                f.isBordered = false
                f.drawsBackground = false
                f.lineBreakMode = .byTruncatingTail
                f.cell?.isScrollable = true
                f.cell?.wraps = false
                f.isEditable = MetadatenSpalte(rawValue: id.rawValue) != nil
                f.delegate = self
                if id.rawValue == MetadatenTabelle.dateiSpalte { f.lineBreakMode = .byTruncatingMiddle }
                feld = f
            }
            fuellen(feld!, id.rawValue, row)
            return feld
        }

        func controlTextDidChange(_ n: Notification) {
            guard let f = n.object as? NSTextField, let (zeile, spalte) = ort(f) else { return }
            daten.aendern(daten.zeilen[zeile].pfad, spalte, f.stringValue)
        }

        private func ort(_ feld: NSView) -> (Int, MetadatenSpalte)? {
            let z = tabelle.row(for: feld), c = tabelle.column(for: feld)
            guard z >= 0, z < daten.zeilen.count, c >= 0, let s = MetadatenSpalte(rawValue: tabelle.tableColumns[c].identifier.rawValue) else { return nil }
            return (z, s)
        }

        /// Setzt die Schreibmarke in eine Zelle (scrollt sie dazu ins Bild).
        func bearbeite(zeile: Int, spalte: MetadatenSpalte) {
            let c = tabelle.column(withIdentifier: .init(spalte.rawValue))
            guard c >= 0, zeile >= 0, zeile < daten.zeilen.count else { return }
            tabelle.scrollRowToVisible(zeile)
            tabelle.scrollColumnToVisible(c)
            if let f = tabelle.view(atColumn: c, row: zeile, makeIfNecessary: true) { tabelle.window?.makeFirstResponder(f) }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy befehl: Selector) -> Bool {
            guard let (zeile, spalte) = ort(control), let i = MetadatenSpalte.allCases.firstIndex(of: spalte) else { return false }
            switch befehl {
            case #selector(NSResponder.insertTab(_:)), #selector(NSResponder.insertBacktab(_:)):
                let zurueck = befehl == #selector(NSResponder.insertBacktab(_:))
                // Hinter der letzten (vor der ersten) Zelle übernimmt wieder die Tab-Folge des Fensters.
                guard let n = MetadatenSpalte.naechste(zeile: zeile, spalte: i, rueckwaerts: zurueck, zeilen: daten.zeilen.count) else { return false }
                bearbeite(zeile: n.zeile, spalte: MetadatenSpalte.allCases[n.spalte])
                return true
            case #selector(NSResponder.insertNewline(_:)):
                // Eingabetaste: eine Zeile tiefer (nie die Vorschau auslösen).
                if zeile + 1 < daten.zeilen.count { bearbeite(zeile: zeile + 1, spalte: spalte) } else { tabelle.window?.makeFirstResponder(tabelle) }
                return true
            default:
                return false
            }
        }
    }
}
