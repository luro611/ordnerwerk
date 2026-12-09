import SwiftUI

struct ContentView: View {
    @State private var auswahl: Baustein = .auftraege

    var body: some View {
        NavigationSplitView {
            seitenleiste
                .navigationSplitViewColumnWidth(min: 190, ideal: 220, max: 280)
        } detail: {
            switch auswahl {
            case .auftraege: AuftraegeView()
            case .duplikate: DuplikateView()
            case .zusammenfuehren: ZusammenfuehrenView()
            case .commander: CommanderView()
            default: BausteinPlatzhalter(baustein: auswahl)
            }
        }
    }

    private var seitenleiste: some View {
        List(selection: Binding<Baustein?>(get: { auswahl }, set: { if let b = $0 { auswahl = b } })) {
            Section {
                ForEach(Baustein.allCases) { b in
                    Label(b.titel, systemImage: b.symbol)
                        .foregroundStyle(b.verfuegbar ? Theme.ink : Theme.muted)
                        .tag(b)
                }
            } header: {
                HStack(spacing: 8) {
                    Siegel(size: 28)
                    Text("about.lead").font(.headline) + Text("about.accent").font(.headline)
                }
                .padding(.bottom, 6)
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                if UpdateSteuerung.shared.wache.wartet { UpdateWartet() }
                HStack {
                    Text("v\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
                        .font(.caption).foregroundStyle(Theme.muted)
                    Spacer()
                    Wortmarke(size: 18)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
        }
    }
}

/// Info-Fenster mit Siegel und Wortmarke.
struct InfoView: View {
    var body: some View {
        VStack(spacing: 16) {
            Siegel(size: 280)
            AkzentTitel(lead: "about.lead", accent: "about.accent", size: 34)
            Text("app.untertitel").font(.system(size: 13)).foregroundStyle(Theme.muted)
            Text("about.text").font(.system(size: 12)).foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center)
            Text("v\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") · GPL-3.0")
                .font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.muted)
            Text("about.rsync \(RsyncLocator.mitgeliefertVersion)").font(.system(size: 11)).foregroundStyle(Theme.muted)
            Wortmarke(size: 24)
        }
        .padding(36)
        .frame(width: 420)
    }
}
