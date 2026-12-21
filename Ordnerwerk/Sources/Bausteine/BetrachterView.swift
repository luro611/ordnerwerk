import SwiftUI
import AppKit

/// Die Seite im Hauptfenster.
struct BetrachterSeite: View {
    var body: some View { BetrachterView(modell: .seite, imFenster: false) }
}

/// Das eigene Fenster (⌥⌘Y im Commander, Symbol in der Menüleiste).
struct BetrachterFenster: View {
    var body: some View {
        @Bindable var m = BetrachterModell.fenster
        BetrachterView(modell: m, imFenster: true)
            .frame(minWidth: 720, minHeight: 440)
            .background(FensterEbene(vorn: m.immerVorn))
            .navigationTitle(m.gross ? (m.aktuell?.lastPathComponent ?? String(localized: "btr.titel")) : String(localized: "btr.titel"))
            .onChange(of: m.kennung) { m.uebernehmen() }
    }
}

struct BetrachterView: View {
    @Bindable var modell: BetrachterModell
    let imFenster: Bool
    @State private var baum = BetrachterBaumModell()
    @State private var zoom = BetrachterZoom()
    @State private var meta = MetadatenSteuerung()
    @State private var metaSichtbar = false
    @State private var blatt: BlattAuftrag?

    var body: some View {
        HSplitView {
            BetrachterBaum(modell: modell, baum: baum)
                .frame(minWidth: 200, maxWidth: 420, maxHeight: .infinity)
                .background(SpaltenBreite())
            VStack(spacing: 0) {
                Group { if modell.gross { grossLeiste } else { rasterLeiste } }
                    .padding(.horizontal, 12).frame(height: 40)
                Divider()
                ZStack {
                    BetrachterRaster(modell: modell, listenStand: modell.listenStand, massStand: modell.massStand,
                                     groesse: modell.groesse, aktuell: modell.aktuell, gross: modell.gross, auswahlStand: modell.auswahlStand)
                        .opacity(modell.gross ? 0 : 1)
                        .accessibilityHidden(modell.gross)
                        .overlay { if !modell.gross { leerHinweis } }
                    if modell.gross, let u = modell.aktuell {
                        BetrachterGross(url: u, zoom: zoom)
                            .id(u)
                            .background(Color(nsColor: .underPageBackgroundColor))
                            .background(TastenWache(taste: taste))
                    }
                }
                if modell.abgeschnitten {
                    Text("btr.abgeschnitten \(Betrachter.hoechstens)").font(.caption).foregroundStyle(.secondary).padding(6)
                }
            }
            .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
            .layoutPriority(1)
            if metaSichtbar { MetadatenInspektor(steuerung: meta) }
        }
        .onAppear { modell.beginnen() }
        .onChange(of: metaSichtbar) { _, an in meta.folge(an ? modell.aktuell : nil) }
        .onChange(of: modell.aktuell) { _, neu in if metaSichtbar { meta.folge(neu) } }
        .sheet(item: $blatt) { b in
            MetadatenBlatt(steuerung: MetadatenBlattSteuerung(urls: b.urls)) { blatt = nil }
        }
        .dropDestination(for: URL.self) { urls, _ in modell.ablegen(urls) }
    }

    // MARK: Leisten

    private var rasterLeiste: some View {
        HStack(spacing: 10) {
            Text(modell.ordner.map { FileManager.default.displayName(atPath: $0.path) } ?? "")
                .font(.headline).lineLimit(1).truncationMode(.middle).help(modell.ordner?.path ?? "")
            if modell.liest { ProgressView().controlSize(.small) }
            Text("btr.anzahl \(modell.dateien.count)").font(.callout).foregroundStyle(.secondary).lineLimit(1)
            Spacer(minLength: 8)
            Toggle("btr.unterordner", isOn: $modell.mitUnterordnern).toggleStyle(.checkbox).fixedSize()
            Image(systemName: "square.grid.3x3").foregroundStyle(.secondary).accessibilityHidden(true)
            Slider(value: $modell.groesse, in: BetrachterModell.groessen) { Text("btr.groesse") }
                .labelsHidden().frame(width: 110).help("btr.groesse")
            Image(systemName: "square.grid.2x2").foregroundStyle(.secondary).accessibilityHidden(true)
            Button { modell.neuLesen(); baum.neuLesen(); BetrachterVorschauen.shared.leeren() } label: { Label("btr.neuladen", systemImage: "arrow.clockwise") }
                .labelStyle(.iconOnly).help("btr.neuladen")
                .keyboardShortcut("r", modifiers: .command)
            metaKnopf
            bearbeitenKnopf
            vorn
        }
    }

    struct BlattAuftrag: Identifiable { let id = UUID(); let urls: [URL] }

    /// „Metadaten bearbeiten …“ für die Mehrfachauswahl, sonst für die gezeigte Datei.
    private var bearbeitenKnopf: some View {
        Button { blatt = BlattAuftrag(urls: modell.gewaehlteDateien) } label: { Label("mbl.knopf", systemImage: "square.and.pencil") }
            .labelStyle(.iconOnly).help("mbl.knopf.hilfe")
            .disabled(modell.gewaehlteDateien.isEmpty)
            .keyboardShortcut("e", modifiers: [.command, .option])
    }

    private var grossLeiste: some View {
        HStack(spacing: 10) {
            Button { modell.schliesseGross() } label: { Label("btr.uebersicht", systemImage: "square.grid.2x2") }
                .help("btr.uebersicht.hilfe")
            Button { modell.blaettern(-1) } label: { Label("btr.zurueck", systemImage: "chevron.left") }
                .labelStyle(.iconOnly).help("btr.zurueck")
            Button { modell.blaettern(1) } label: { Label("btr.weiter", systemImage: "chevron.right") }
                .labelStyle(.iconOnly).help("btr.weiter")
            Text(modell.aktuell?.lastPathComponent ?? "").font(.headline).lineLimit(1).truncationMode(.middle)
                .help(modell.aktuell?.path ?? "")
            if let p = modell.position {
                Text("btr.position \(p.nummer) \(p.von)").font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            if modell.folgtCommander {
                Text("btr.folgt").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            if zoombar {
                Button { zoom.zoomen?(1 / 1.4) } label: { Label("btr.kleiner", systemImage: "minus.magnifyingglass") }
                    .labelStyle(.iconOnly).help("btr.kleiner")
                Button { zoom.passen?() } label: { Label("btr.passen", systemImage: "arrow.up.left.and.down.right.magnifyingglass") }
                    .labelStyle(.iconOnly).help("btr.passen")
                Button { zoom.zoomen?(1.4) } label: { Label("btr.groesser", systemImage: "plus.magnifyingglass") }
                    .labelStyle(.iconOnly).help("btr.groesser")
            }
            metaKnopf
            bearbeitenKnopf
            vorn
        }
    }

    /// Vergrößern gibt es nur bei Bildern und PDFs (Videos und andere Dateien haben ihre eigenen Bedienelemente).
    private var zoombar: Bool {
        guard let u = modell.aktuell else { return false }
        let art = Betrachter.art(u.lastPathComponent)
        return art == .bild || art == .pdf
    }

    /// Inspektor ein- und ausblenden (⌥⌘I). Nur ein Knopf je Leiste ist zugleich da, darum gibt es kein Doppel der Taste.
    private var metaKnopf: some View {
        Toggle(isOn: $metaSichtbar) { Label("meta.knopf", systemImage: "info.circle") }
            .toggleStyle(.button).labelStyle(.iconOnly).help("meta.knopf.hilfe")
            .keyboardShortcut("i", modifiers: [.command, .option])
    }

    @ViewBuilder private var vorn: some View {
        if imFenster {
            Toggle(isOn: $modell.immerVorn) { Label("btr.vorn", systemImage: modell.immerVorn ? "pin.fill" : "pin") }
                .toggleStyle(.button).labelStyle(.iconOnly).help("btr.vorn.hilfe")
        }
    }

    @ViewBuilder private var leerHinweis: some View {
        if modell.fehler {
            BetrachterHinweis(symbol: "lock", text: "btr.fehler")
        } else if modell.dateien.isEmpty && !modell.liest {
            BetrachterHinweis(symbol: "photo.on.rectangle", text: modell.mitUnterordnern ? "btr.leer" : "btr.leer.unterordner")
        }
    }

    /// Tasten in der Großansicht. `true`: verbraucht.
    private func taste(_ e: NSEvent) -> Bool {
        let befehl = e.modifierFlags.contains(.command)
        if e.modifierFlags.intersection([.control, .option]) != [] { return false }
        switch e.keyCode {
        case 53: modell.schliesseGross(); return true                        // Esc
        case 123 where !befehl: modell.blaettern(-1); return true
        case 124 where !befehl: modell.blaettern(1); return true
        case 49 where !befehl && zoom.abspielen != nil: zoom.abspielen?(); return true
        default: break
        }
        switch e.charactersIgnoringModifiers {
        case "+", "=": guard let z = zoom.zoomen else { return false }; z(1.4); return true
        case "-": guard let z = zoom.zoomen else { return false }; z(1 / 1.4); return true
        case "0": guard let p = zoom.passen else { return false }; p(); return true
        default: return false
        }
    }
}

/// Breite der linken Spalte: `HSplitView` öffnet sie sonst ganz schmal und merkt sich nichts.
/// Setzt beim Öffnen die gemerkte Breite und speichert sie, wenn am Trenner gezogen wird.
private struct SpaltenBreite: NSViewRepresentable {
    static let schluessel = "betrachter.baumbreite"
    static let anfang = 260.0

    func makeNSView(context: Context) -> Sucher { Sucher() }
    func updateNSView(_ v: Sucher, context: Context) {}

    final class Sucher: NSView {
        private var wache: NSObjectProtocol?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let wache { NotificationCenter.default.removeObserver(wache); self.wache = nil }
            guard window != nil else { return }
            // Erst nach dem ersten Aufbau steht die Teilung mit ihrer Größe.
            DispatchQueue.main.async { [weak self] in self?.einrichten() }
        }

        private var superviewTeilung: NSSplitView? {
            var v = superview
            while let x = v, !(x is NSSplitView) { v = x.superview }
            return v as? NSSplitView
        }

        private func einrichten() {
            guard window != nil, wache == nil, let teilung = superviewTeilung else { return }
            let gemerkt = UserDefaults.standard.double(forKey: SpaltenBreite.schluessel)
            // Unter der Seitenleiste liegt das linke Feld mit: Deren Breite zählt bei der Trennerstelle mit.
            guard let feld = teilung.arrangedSubviews.first else { return }
            let versatz = convert(bounds, to: feld).minX
            teilung.setPosition(versatz + (gemerkt > 0 ? gemerkt : SpaltenBreite.anfang), ofDividerAt: 0)
            wache = NotificationCenter.default.addObserver(forName: NSSplitView.didResizeSubviewsNotification, object: teilung, queue: .main) { [weak self] n in
                guard n.userInfo?["NSSplitViewDividerIndex"] != nil else { return }
                MainActor.assumeIsolated {
                    // Nur echtes Ziehen am Trenner merken, nicht das Verkleinern des Fensters oder ein Umbau von selbst.
                    guard let self, let fenster = self.window, !fenster.inLiveResize, NSApp.currentEvent?.type == .leftMouseDragged,
                          let feld = self.superviewTeilung?.arrangedSubviews.first else { return }
                    // Am Feld der Teilung ablesen (diese Ansicht selbst zieht erst einen Schritt später nach).
                    let breite = feld.frame.width - self.convert(self.bounds, to: feld).minX
                    guard breite > 0 else { return }
                    UserDefaults.standard.set(Double(breite), forKey: SpaltenBreite.schluessel)
                }
            }
        }
    }
}

/// Fängt die Tasten im eigenen Fenster ab, solange die Großansicht zu sehen ist
/// (Video- und PDF-Ansicht würden die Pfeiltasten sonst selbst verbrauchen).
private struct TastenWache: NSViewRepresentable {
    let taste: (NSEvent) -> Bool

    func makeNSView(context: Context) -> Wache { let w = Wache(); w.taste = taste; return w }
    func updateNSView(_ w: Wache, context: Context) { w.taste = taste }

    final class Wache: NSView {
        var taste: ((NSEvent) -> Bool)?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
                // Ein lokaler Monitor läuft immer auf dem Hauptfaden.
                let verbraucht = MainActor.assumeIsolated { () -> Bool in
                    guard let self, let w = self.window, e.window === w, w.attachedSheet == nil,
                          !(w.firstResponder is NSText) else { return false }
                    return self.taste?(e) ?? false
                }
                return verbraucht ? nil : e
            }
        }
    }
}

/// Setzt die Fensterebene („immer im Vordergrund“).
private struct FensterEbene: NSViewRepresentable {
    let vorn: Bool
    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ v: NSView, context: Context) {
        DispatchQueue.main.async { v.window?.level = vorn ? .floating : .normal }
    }
}
