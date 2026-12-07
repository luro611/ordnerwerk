import SwiftUI
import AppKit

/// Fenster „Anleitung“ (Menü Hilfe): links die Kapitel, rechts der Text.
struct AnleitungView: View {
    private let bloecke = Anleitung.laden()
    @State private var ziel: Int?

    private var kapitel: [(id: Int, titel: String)] {
        bloecke.enumerated().compactMap { i, b in
            if case .ueberschrift(2, let t) = b { return (i, t) }
            return nil
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Eyebrow("help.title")
                    ForEach(kapitel, id: \.id) { k in
                        Button { ziel = k.id } label: {
                            Text(verbatim: k.titel).font(AppFont.label(12, weight: .medium)).foregroundStyle(Theme.ink)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(18)
            }
            .frame(width: 240)
            .background(Theme.surface)
            Rectangle().fill(Theme.line).frame(width: 1)
            ScrollViewReader { leser in
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        if bloecke.isEmpty {
                            Text("help.missing").font(AppFont.text(13)).foregroundStyle(Theme.muted)
                        }
                        ForEach(Array(bloecke.enumerated()), id: \.offset) { i, b in
                            block(b).id(i)
                        }
                    }
                    .textSelection(.enabled)
                    .frame(maxWidth: 700, alignment: .leading)
                    .padding(32)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .onChange(of: ziel) { _, neu in
                    guard let neu else { return }
                    leser.scrollTo(neu, anchor: .top)
                    ziel = nil
                }
            }
        }
        .background(Theme.bg)
        .tint(Theme.accent)
        .frame(minWidth: 720, idealWidth: 980, minHeight: 480, idealHeight: 760)
    }

    private func inline(_ s: String) -> Text {
        let optionen = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        guard var a = try? AttributedString(markdown: s, options: optionen) else { return Text(verbatim: s) }
        // Nur Web-Adressen anklickbar; Verweise auf Dateien im Projekt führen in der App nirgends hin.
        for lauf in a.runs where lauf.link != nil && lauf.link?.scheme != "https" { a[lauf.range].link = nil }
        return Text(a)
    }

    @ViewBuilder private func block(_ b: Anleitung.Block) -> some View {
        switch b {
        case .ueberschrift(let ebene, let t):
            inline(t)
                .font(AppFont.serif(ebene == 1 ? 34 : (ebene == 2 ? 26 : 20))).foregroundStyle(Theme.ink)
                .padding(.top, ebene == 1 ? 0 : 16)
        case .absatz(let t):
            inline(t).font(AppFont.text(13)).foregroundStyle(Theme.ink).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        case .punkt(let einzug, let zeichen, let t):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: zeichen).font(AppFont.mono(11)).foregroundStyle(Theme.muted).frame(width: 22, alignment: .trailing)
                inline(t).font(AppFont.text(13)).foregroundStyle(Theme.ink).lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, CGFloat(einzug) * 14)
        case .hinweis(let t):
            inline(t).font(AppFont.text(13)).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.soft)
        case .bild(let datei, let beschreibung):
            if let url = Anleitung.ordner?.appendingPathComponent(datei), let bild = NSImage(contentsOf: url) {
                Image(nsImage: bild).resizable().scaledToFit()
                    .frame(maxWidth: min(700, bild.size.width))
                    .overlay(Rectangle().stroke(Theme.line, lineWidth: 1))
                    .accessibilityLabel(Text(verbatim: beschreibung))
            }
        case .tabelle(let zeilen):
            Grid(alignment: .topLeading, horizontalSpacing: 16, verticalSpacing: 6) {
                ForEach(Array(zeilen.enumerated()), id: \.offset) { i, zeile in
                    GridRow {
                        ForEach(Array(zeile.enumerated()), id: \.offset) { _, zelle in
                            inline(zelle).font(AppFont.text(12, weight: i == 0 ? .semibold : .regular))
                                .foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Rectangle().fill(Theme.line).frame(height: 1).gridCellUnsizedAxes(.horizontal)
                }
            }
        }
    }
}

/// Eintrag im Menü „Hilfe“.
struct AnleitungMenueKnopf: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button("help.menu") { openWindow(id: "anleitung") }
            .keyboardShortcut("?", modifiers: .command)
    }
}
