import SwiftUI
import AppKit

/// Baustein „Platzbelegung“.
struct PlatzbelegungView: View {
    @State private var s = PlatzbelegungSteuerung()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            kopf
            Divider()
            inhalt
        }
    }

    private var kopf: some View {
        VStack(alignment: .leading, spacing: 12) {
            Eyebrow("nav.platzbelegung")
            AkzentTitel(lead: "plz.lead", accent: "plz.accent", size: 34)
            Text("plz.intro").font(.system(size: 13)).foregroundStyle(Theme.muted)
                .frame(maxWidth: 720, alignment: .leading)
            HStack(spacing: 10) {
                Button("plz.choose") { if let u = ordnerWaehlen() { s.messen(u) } }
                    .knopf(s.wurzel == nil).disabled(s.misst)
                Text(s.wurzel?.path ?? "").font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.muted)
                    .lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 28).padding(.vertical, 22)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var inhalt: some View {
        if s.misst {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    if let f = s.fortschritt {
                        Text("plz.measuring \(f.dateien) \(groesse(f.bytes))").font(.system(size: 13)).foregroundStyle(Theme.ink)
                    } else {
                        Text("plz.starting").font(.system(size: 13)).foregroundStyle(Theme.muted)
                    }
                    Button("run.cancel") { s.abbrechen() }.knopf()
                }
                if let p = s.fortschritt?.pfad {
                    Text(verbatim: p).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.muted)
                        .lineLimit(1).truncationMode(.middle)
                }
            }
            .padding(.horizontal, 28).padding(.top, 16)
            Spacer()
        } else if let m = s.meldung {
            Text(verbatim: m).font(.system(size: 13)).foregroundStyle(Theme.warnung)
                .padding(.horizontal, 28).padding(.top, 16)
            Spacer()
        } else if let k = s.aktuell {
            ergebnis(k)
        } else {
            Spacer()
        }
    }

    private func ergebnis(_ k: Platzbelegung.Knoten) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Button { s.hinauf() } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(.borderless).disabled(s.weg.isEmpty).help(Text("plz.up"))
                ForEach(Array(s.pfadNamen.enumerated()), id: \.offset) { i, n in
                    if i > 0 { Image(systemName: "chevron.right").font(.system(size: 9)).foregroundStyle(Theme.muted) }
                    Button { s.springe(zu: i) } label: { Text(verbatim: n).font(.system(size: 12, weight: i == s.weg.count ? .semibold : .regular)) }
                        .buttonStyle(.borderless)
                }
                Spacer(minLength: 8)
                Text("plz.total \(groesse(k.bytes)) \(k.dateien)").font(.system(size: 12)).foregroundStyle(Theme.muted)
                Button("plz.finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: k.pfad)]) }.knopf()
            }
            .padding(.horizontal, 28).padding(.vertical, 10)
            Divider()
            if k.kinder.isEmpty {
                Text("plz.empty").font(.system(size: 13)).foregroundStyle(Theme.muted).padding(.horizontal, 28).padding(.top, 16)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(k.kinder) { z in zeile(z, gesamt: k.bytes) }
                        if let r = k.rest {
                            Text("plz.rest \(r.anzahl) \(groesse(r.bytes))").font(.system(size: 12)).foregroundStyle(Theme.muted)
                                .padding(.horizontal, 28).padding(.vertical, 8)
                        }
                    }
                }
            }
        }
    }

    private func zeile(_ z: Platzbelegung.Knoten, gesamt: Int64) -> some View {
        let anteil = gesamt > 0 ? Double(z.bytes) / Double(gesamt) : 0
        let tief = z.istOrdner && !z.istPaket && !z.kinder.isEmpty
        return HStack(spacing: 10) {
            Image(systemName: z.istPaket ? "shippingbox" : z.istOrdner ? "folder" : "doc")
                .foregroundStyle(z.istOrdner ? Theme.accent : Theme.muted).frame(width: 18)
            Text(verbatim: z.name).font(.system(size: 13)).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 8)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 2).fill(Theme.soft)
                    RoundedRectangle(cornerRadius: 2).fill(Theme.accent).frame(width: max(2, g.size.width * anteil))
                }
            }
            .frame(width: 160, height: 8)
            Text(verbatim: String(format: "%.0f %%", anteil * 100)).font(.system(size: 11, design: .monospaced))
                .foregroundStyle(Theme.muted).frame(width: 44, alignment: .trailing)
            Text(verbatim: groesse(z.bytes)).font(.system(size: 12, design: .monospaced)).foregroundStyle(Theme.ink)
                .frame(width: 80, alignment: .trailing)
            if tief { Image(systemName: "chevron.right").font(.system(size: 10)).foregroundStyle(Theme.muted) }
            else { Color.clear.frame(width: 10, height: 1) }
        }
        .padding(.horizontal, 28).padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture { s.hinein(z) }
        .contextMenu {
            Button("plz.finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: z.pfad)]) }
        }
    }

    private func groesse(_ b: Int64) -> String { ByteCountFormatter.string(fromByteCount: b, countStyle: .file) }

    private func ordnerWaehlen() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        return panel.runModal() == .OK ? panel.url : nil
    }
}
