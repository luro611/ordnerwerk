import SwiftUI

struct ContentView: View {
    @State private var auswahl: Baustein = .auftraege

    var body: some View {
        HStack(spacing: 0) {
            seitenleiste.frame(width: 230)
            Rectangle().fill(Theme.line).frame(width: 1)
            Group {
                switch auswahl {
                case .auftraege: AuftraegeView()
                case .duplikate: DuplikateView()
                case .zusammenfuehren: ZusammenfuehrenView()
                case .commander: CommanderView()
                default: BausteinPlatzhalter(baustein: auswahl)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Theme.bg)
    }

    private var seitenleiste: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                AkzentTitel(lead: "about.lead", accent: "about.accent", size: 30)
                Text("app.untertitel").font(AppFont.text(12)).foregroundStyle(Theme.muted)
            }
            .padding(.horizontal, 20).padding(.top, 28).padding(.bottom, 22)

            Eyebrow("sidebar.bausteine").padding(.horizontal, 20).padding(.bottom, 8)

            ForEach(Baustein.allCases.filter { $0 != .commander }) { b in
                eintrag(b)
            }

            Spacer()
            if UpdateSteuerung.shared.wache.wartet {
                UpdateWartet().padding(.horizontal, 12).padding(.bottom, 10)
            }
            Rectangle().fill(Theme.line).frame(height: 1)
            eintrag(.commander)
            Rectangle().fill(Theme.line).frame(height: 1)
            HStack {
                Text("v\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
                    .font(AppFont.mono(10)).foregroundStyle(Theme.muted)
                Spacer()
                Wortmarke(size: 20)
            }
            .padding(.horizontal, 20).padding(.vertical, 14)
        }
        .background(Theme.surface)
    }

    private func eintrag(_ b: Baustein) -> some View {
        Button { auswahl = b } label: {
            HStack(spacing: 10) {
                Image(systemName: b.symbol).frame(width: 18)
                    .foregroundStyle(auswahl == b ? Theme.accent : Theme.muted)
                Text(b.titel).font(AppFont.label(13, weight: auswahl == b ? .semibold : .medium))
                    .foregroundStyle(b.verfuegbar ? Theme.ink : Theme.muted)
                Spacer()
            }
            .padding(.horizontal, 20).padding(.vertical, 8)
            .background(auswahl == b ? Theme.soft : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Info-Fenster mit Siegel und Wortmarke.
struct InfoView: View {
    var body: some View {
        VStack(spacing: 16) {
            Siegel(size: 280)
            AkzentTitel(lead: "about.lead", accent: "about.accent", size: 34)
            Text("app.untertitel").font(AppFont.text(13)).foregroundStyle(Theme.muted)
            Text("about.text").font(AppFont.text(12)).foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center)
            Text("v\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") · GPL-3.0")
                .font(AppFont.mono(11)).foregroundStyle(Theme.muted)
            Text("about.rsync \(RsyncLocator.mitgeliefertVersion)").font(AppFont.text(11)).foregroundStyle(Theme.muted)
            Wortmarke(size: 24)
        }
        .padding(36)
        .frame(width: 420)
        .background(Theme.bg)
    }
}
