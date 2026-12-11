import SwiftUI
import AppKit
import QuickLookUI

/// Quick-Look-Vorschau als Ansicht im Fenster (Bilder, PDF, Video, Text, Office …).
private struct VorschauAnsicht: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> QLPreviewView {
        let v = QLPreviewView(frame: .zero, style: .normal)!
        v.autostarts = true
        v.previewItem = url as NSURL
        return v
    }

    func updateNSView(_ v: QLPreviewView, context: Context) {
        if (v.previewItem as? NSURL) as URL? != url { v.previewItem = url as NSURL }
    }

    static func dismantleNSView(_ v: QLPreviewView, coordinator: ()) { v.close() }
}

/// Setzt die Fensterebene („immer im Vordergrund“).
private struct FensterEbene: NSViewRepresentable {
    let vorn: Bool
    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ v: NSView, context: Context) {
        DispatchQueue.main.async { v.window?.level = vorn ? .floating : .normal }
    }
}

/// Die Seite im Hauptfenster: Hinweis und Knopf, öffnet das Betrachter-Fenster (beim Anklicken von selbst).
struct BetrachterSeite: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "eye").font(.system(size: 38)).foregroundStyle(.secondary)
            Text("nav.betrachter").font(.title2.weight(.semibold))
            Text("btr.seite.text").foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 420)
            Button("btr.seite.knopf") { oeffnen() }.buttonStyle(.borderedProminent).controlSize(.large)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .dropDestination(for: URL.self) { urls, _ in
            guard BetrachterSteuerung.shared.ablegen(urls) else { return false }
            oeffnen(); return true
        }
        .onAppear { oeffnen() }
    }

    private func oeffnen() {
        BetrachterSteuerung.shared.ausSeitenleisteOeffnen()
        openWindow(id: "betrachter")
    }
}

struct BetrachterView: View {
    @State private var s = BetrachterSteuerung.shared

    var body: some View {
        Group {
            if let u = s.aktuell {
                if Betrachter.liegtNurInICloud(u) {
                    Hinweis(symbol: "icloud.and.arrow.down", text: "btr.icloud")
                } else {
                    VorschauAnsicht(url: u).id(u)
                }
            } else {
                Hinweis(symbol: "eye", text: "btr.leer")
            }
        }
        .frame(minWidth: 360, minHeight: 280)
        .background(FensterEbene(vorn: s.immerVorn))
        .navigationTitle(s.aktuell?.lastPathComponent ?? String(localized: "btr.titel"))
        .navigationSubtitle(untertitel)
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button { s.blaettern(-1) } label: { Label("btr.zurueck", systemImage: "chevron.left") }
                    .keyboardShortcut(.leftArrow, modifiers: [])
                Button { s.blaettern(1) } label: { Label("btr.weiter", systemImage: "chevron.right") }
                    .keyboardShortcut(.rightArrow, modifiers: [])
            }
            ToolbarItem {
                Button { ordnerWaehlen() } label: { Label("btr.ordner", systemImage: "folder") }
                    .help("btr.ordner.hilfe")
            }
            ToolbarItem {
                Toggle(isOn: Binding(get: { s.folgtCommander }, set: { s.folgen($0) })) { Label("btr.folgen", systemImage: "rectangle.split.2x1") }
                    .disabled(s.commander == nil)
                    .help("btr.folgen.hilfe")
            }
            ToolbarItem {
                Toggle(isOn: $s.immerVorn) { Label("btr.vorn", systemImage: s.immerVorn ? "pin.fill" : "pin") }
                    .help("btr.vorn.hilfe")
            }
        }
        .onChange(of: s.kennung) { s.uebernehmen() }
        .dropDestination(for: URL.self) { urls, _ in s.ablegen(urls) }
    }

    private func ordnerWaehlen() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false; p.allowsMultipleSelection = false
        p.prompt = String(localized: "btr.ordner.waehlen")
        if let o = s.ordner { p.directoryURL = o }
        if p.runModal() == .OK, let u = p.url { s.zeige(ordner: u) }
    }

    private var untertitel: String {
        guard let p = s.position else { return "" }
        return String(localized: "btr.position \(p.nummer) \(p.von)")
    }

    private struct Hinweis: View {
        let symbol: String
        let text: LocalizedStringKey
        var body: some View {
            VStack(spacing: 10) {
                Image(systemName: symbol).font(.system(size: 34)).foregroundStyle(.secondary)
                Text(text).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 320)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
