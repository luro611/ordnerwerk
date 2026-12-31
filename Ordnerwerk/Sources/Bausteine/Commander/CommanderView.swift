import SwiftUI
import AppKit

/// Baustein „Commander“: zwei Panels nebeneinander. Schritte 1–2: Lesen, Navigieren, Markieren (nichts wird geändert).
struct CommanderView: View {
    /// Wechselt die Seite dieses Fensters zu „Komprimieren“.
    var zuKomprimieren: () -> Void = {}
    @State private var s = CommanderSteuerung()
    @State private var hoehe: CGFloat = 800
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 0) {
            if hoehe >= 700 { titel }
            Divider()
            HStack(spacing: 0) {
                CommanderPanelView(panel: s.links, steuerung: s)
                Divider()
                CommanderPanelView(panel: s.rechts, steuerung: s)
            }
            Divider()
            meldungen
            CommanderFLeiste(steuerung: s)
        }
        .background(Theme.bg)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { hoehe = $0 }
        .task { s.start() }
        .onAppear {
            s.betrachterFenster = { openWindow(id: "betrachter") }
            s.anKomprimieren = { urls in
                guard KomprimierenSteuerung.shared.uebernehmen(urls) else { return false }
                zuKomprimieren()
                return true
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in s.aktualisiereAlle() }
        .sheet(item: $s.musterDialog, onDismiss: { s.fokusZurueck() }) { d in MusterBlatt(steuerung: s, dialog: d) }
        .sheet(item: Binding(get: { s.blatt }, set: { if $0 == nil, s.anfrage != nil, !s.lauf.aktiv { s.anfrageVerwerfen() } }),
               onDismiss: { s.fokusZurueck() }) { b in
            switch b {
            case .anfrage(let a): CommanderAnfrageBlatt(steuerung: s, anfrage: a)
            case .lauf: CommanderLaufBlatt(steuerung: s, lauf: s.lauf)
            }
        }
        .sheet(item: Binding(get: { s.suche }, set: { s.suche = $0 }), onDismiss: { s.fokusZurueck() }) { x in CommanderSucheBlatt(steuerung: s, s: x) }
        .sheet(item: Binding(get: { s.pruefsummen }, set: { s.pruefsummen = $0 }), onDismiss: { s.fokusZurueck() }) { x in CommanderPruefsummenBlatt(steuerung: s, s: x) }
        .sheet(isPresented: $s.verlaufOffen, onDismiss: { s.fokusZurueck() }) { CommanderVerlaufBlatt(steuerung: s) }
        .sheet(isPresented: $s.wiederanlaufOffen, onDismiss: { s.fokusZurueck() }) { CommanderWiederanlaufBlatt(steuerung: s) }
        .sheet(item: $s.oeffnenFrage, onDismiss: { s.fokusZurueck() }) { f in CommanderOeffnenFrageBlatt(steuerung: s, frage: f) }
        .sheet(item: $s.info, onDismiss: { s.fokusZurueck() }) { i in CommanderInfoBlatt(steuerung: s, info: i) }
        .sheet(isPresented: $s.detailsOffen) { if let b = s.bericht { CommanderDetailsBlatt(steuerung: s, bericht: b) } }
        .sheet(item: $s.metadatenAuftrag, onDismiss: { s.aktualisiereAlle(); s.fokusZurueck() }) { a in
            MetadatenBlatt(steuerung: MetadatenBlattSteuerung(urls: a.urls)) { s.metadatenAuftrag = nil }
        }
        .focusedSceneValue(\.commanderSteuerung, s)
    }

    /// Ergebniskarte und Meldungen unter den Panels (bis die nächste Aktion beginnt).
    @ViewBuilder private var meldungen: some View {
        if !s.unterbrochene.isEmpty {
            CommanderWiederanlaufBanner(steuerung: s)
            Divider()
        }
        if let h = s.hinweisText {
            HStack {
                Image(systemName: "exclamationmark.triangle").font(.system(size: 12)).foregroundStyle(Theme.warnung)
                Text(verbatim: h).font(.system(size: 12)).foregroundStyle(Theme.ink).lineLimit(2)
                Spacer()
                Button { s.hinweisText = nil } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .medium)) }
                    .buttonStyle(.plain).foregroundStyle(Theme.muted)
            }
            .padding(.horizontal, 16).padding(.vertical, 7).background(Theme.surface)
            Divider()
        }
        if let b = s.bericht {
            CommanderBerichtKarte(steuerung: s, bericht: b)
            Divider()
        }
    }

    private var titel: some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Label { AkzentTitel(lead: "cmd.lead", accent: "cmd.accent", size: 24) } icon: { Image(systemName: Baustein.commander.symbol).foregroundStyle(Theme.accent) }
            Spacer()
            Button { s.verlaufOeffnen() } label: { Label("cmd.verlauf.knopf", systemImage: "clock.arrow.circlepath") }.knopf()
        }
        .padding(.horizontal, 20).padding(.vertical, 10)
    }
}

/// „Markieren nach Muster“ und „Markierung nach Muster aufheben“.
private struct MusterBlatt: View {
    let steuerung: CommanderSteuerung
    @State var dialog: CommanderSteuerung.MusterDialog
    @FocusState private var fokus: Bool

    init(steuerung: CommanderSteuerung, dialog: CommanderSteuerung.MusterDialog) {
        self.steuerung = steuerung
        _dialog = State(initialValue: dialog)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Eyebrow(dialog.markieren ? "cmd.muster.markieren" : "cmd.muster.aufheben")
            TextField("cmd.muster.prompt", text: $dialog.text)
                .luroFeld().font(.system(size: 13, design: .monospaced)).focused($fokus)
                .onSubmit { steuerung.wendeMusterAn(dialog) }
            Text("cmd.muster.hilfe").font(.system(size: 12)).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("run.cancel") { steuerung.musterDialog = nil }.keyboardShortcut(.cancelAction).knopf()
                Button("cmd.muster.anwenden") { steuerung.wendeMusterAn(dialog) }
                    .keyboardShortcut(.defaultAction).knopf(true)
                    .disabled(dialog.text.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(24).frame(width: 420)
        .background(Theme.bg)
        .onAppear { fokus = true }
    }
}


/// Damit das Menü „Commander“ die Steuerung der offenen Ansicht erreicht.
struct CommanderSteuerungSchluessel: FocusedValueKey { typealias Value = CommanderSteuerung }
extension FocusedValues {
    var commanderSteuerung: CommanderSteuerung? {
        get { self[CommanderSteuerungSchluessel.self] }
        set { self[CommanderSteuerungSchluessel.self] = newValue }
    }
}
