import SwiftUI
import AppKit

/// Baustein „Commander“: zwei Panels nebeneinander. Schritte 1–2: Lesen, Navigieren, Markieren (nichts wird geändert).
struct CommanderView: View {
    @State private var s = CommanderSteuerung()
    @State private var hoehe: CGFloat = 800

    var body: some View {
        VStack(spacing: 0) {
            if hoehe >= 700 { titel }
            Rectangle().fill(Theme.line).frame(height: 1)
            HStack(spacing: 0) {
                CommanderPanelView(panel: s.links, steuerung: s)
                Rectangle().fill(Theme.line).frame(width: 1)
                CommanderPanelView(panel: s.rechts, steuerung: s)
            }
            Rectangle().fill(Theme.line).frame(height: 1)
            meldungen
            tastenzeile
        }
        .background(Theme.bg)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { hoehe = $0 }
        .task { s.start() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in s.aktualisiereAlle() }
        .sheet(item: $s.musterDialog, onDismiss: { s.fokusZurueck() }) { d in MusterBlatt(steuerung: s, dialog: d) }
        .sheet(item: Binding(get: { s.blatt }, set: { if $0 == nil, s.anfrage != nil, !s.lauf.aktiv { s.anfrageVerwerfen() } }),
               onDismiss: { s.fokusZurueck() }) { b in
            switch b {
            case .anfrage(let a): CommanderAnfrageBlatt(steuerung: s, anfrage: a)
            case .lauf: CommanderLaufBlatt(steuerung: s, lauf: s.lauf)
            }
        }
        .sheet(isPresented: $s.verlaufOffen, onDismiss: { s.fokusZurueck() }) { CommanderVerlaufBlatt(steuerung: s) }
        .sheet(isPresented: $s.wiederanlaufOffen, onDismiss: { s.fokusZurueck() }) { CommanderWiederanlaufBlatt(steuerung: s) }
        .sheet(isPresented: $s.detailsOffen) { if let b = s.bericht { CommanderDetailsBlatt(steuerung: s, bericht: b) } }
        .focusedSceneValue(\.commanderSteuerung, s)
    }

    /// Ergebniskarte und Meldungen unter den Panels (bis die nächste Aktion beginnt).
    @ViewBuilder private var meldungen: some View {
        if !s.unterbrochene.isEmpty {
            CommanderWiederanlaufBanner(steuerung: s)
            Rectangle().fill(Theme.line).frame(height: 1)
        }
        if let h = s.hinweisText {
            HStack {
                Image(systemName: "exclamationmark.triangle").font(.system(size: 12)).foregroundStyle(Theme.accentStrong)
                Text(verbatim: h).font(AppFont.text(12)).foregroundStyle(Theme.ink).lineLimit(2)
                Spacer()
                Button { s.hinweisText = nil } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .medium)) }
                    .buttonStyle(.plain).foregroundStyle(Theme.muted)
            }
            .padding(.horizontal, 16).padding(.vertical, 7).background(Theme.surface)
            Rectangle().fill(Theme.line).frame(height: 1)
        }
        if let b = s.bericht {
            CommanderBerichtKarte(steuerung: s, bericht: b)
            Rectangle().fill(Theme.line).frame(height: 1)
        }
    }

    private var titel: some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Eyebrow("nav.commander")
            AkzentTitel(lead: "cmd.lead", accent: "cmd.accent", size: 24)
            Spacer()
            Button("cmd.verlauf.knopf") { s.verlaufOeffnen() }.buttonStyle(LuroKnopfStil())
        }
        .padding(.horizontal, 20).padding(.vertical, 10)
    }

    private var tastenzeile: some View {
        Text("cmd.tasten")
            .font(AppFont.mono(10)).foregroundStyle(Theme.muted).lineLimit(1).truncationMode(.tail)
            .padding(.horizontal, 20).frame(maxWidth: .infinity, alignment: .leading).frame(height: 26)
            .background(Theme.surface)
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
                .luroFeld().font(AppFont.mono(13)).focused($fokus)
                .onSubmit { steuerung.wendeMusterAn(dialog) }
            Text("cmd.muster.hilfe").font(AppFont.text(12)).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("run.cancel") { steuerung.musterDialog = nil }.keyboardShortcut(.cancelAction).buttonStyle(LuroKnopfStil())
                Button("cmd.muster.anwenden") { steuerung.wendeMusterAn(dialog) }
                    .keyboardShortcut(.defaultAction).buttonStyle(LuroKnopfStil(primaer: true))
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
