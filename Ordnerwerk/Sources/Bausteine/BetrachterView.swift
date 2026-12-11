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
                Toggle(isOn: $s.immerVorn) { Label("btr.vorn", systemImage: s.immerVorn ? "pin.fill" : "pin") }
                    .help("btr.vorn.hilfe")
            }
        }
        .onChange(of: s.kennung) { s.uebernehmen() }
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
