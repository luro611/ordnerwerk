import SwiftUI

struct ContentView: View {
    @Environment(AuftragsSpeicher.self) private var speicher
    @State private var auswahl: Baustein = .auftraege
    /// Unterbrochene Metadaten-Läufe (Block 5c): nur ein Hinweis beim Start, nichts geschieht von selbst.
    @State private var metadatenWiederanlauf = MetadatenWiederanlaufSteuerung()

    var body: some View {
        NavigationSplitView {
            seitenleiste
                .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 230)
        } detail: {
            // Color.clear.overlay: Keine Seite darf die Mindesthöhe des Fensters bestimmen (sonst fehlen bei kleinem Fenster Teile oben oder unten).
            Color.clear.overlay(alignment: .topLeading) { detailSeite.frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        // Beim Start die LaunchAgents mit den Aufträgen abgleichen (z. B. nach gelöschtem Auftrag oder verschobener App).
        .task { if !speicher.ladefehler { ZeitplanAbgleich.starten(speicher.auftraege) } }
        // Überfällige Backups: beim Start, beim Zurückkehren zur App und alle 15 Minuten prüfen; höchstens eine Mitteilung je Auftrag und Tag.
        .task {
            while !Task.isCancelled {
                let eintraege = VerlaufSpeicher().lade()
                UeberfaelligStatus.shared.aktualisieren(auftraege: speicher.auftraege, eintraege: eintraege)
                await Ueberfaellig.melden(auftraege: speicher.auftraege, eintraege: eintraege)
                try? await Task.sleep(for: .seconds(900))
            }
        }
        .task { metadatenWiederanlauf.suche() }
        .sheet(isPresented: $metadatenWiederanlauf.blattOffen) { MetadatenWiederanlaufBlatt(steuerung: metadatenWiederanlauf) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            UeberfaelligStatus.shared.aktualisieren(auftraege: speicher.auftraege)
        }
        .onReceive(NotificationCenter.default.publisher(for: .ordnerwerkZeige)) { n in
            if let roh = n.object as? String, let b = Baustein(rawValue: roh) { auswahl = b }
        }
    }

    @ViewBuilder private var detailSeite: some View {
        switch auswahl {
            case .auftraege: AuftraegeView()
            case .verlauf: VerlaufView()
            case .zeitplan: ZeitplanView()
            case .wiederherstellen: WiederherstellenView()
            case .duplikate: DuplikateView()
            case .zusammenfuehren: ZusammenfuehrenView()
            case .umbenennen: UmbenennenView()
            case .platzbelegung: PlatzbelegungView()
            case .aufraeumen: AufraeumenView()
            case .links: LinksView()
            case .rechte: RechteView()
            case .archive: ArchiveView()
            case .komprimieren: KomprimierenView()
            case .teilen: TeilenView()
            case .commander: CommanderView(zuKomprimieren: { auswahl = .komprimieren })
            case .betrachter: BetrachterSeite()
            case .pruefen: PruefenView()
            default: BausteinPlatzhalter(baustein: auswahl)
        }
    }

    private var seitenleiste: some View {
        List(selection: Binding<Baustein?>(get: { auswahl }, set: { if let b = $0 { auswahl = b } })) {
            HStack(spacing: 8) {
                Siegel(size: 28)
                Text("about.lead").font(.headline) + Text("about.accent").font(.headline)
            }
            .padding(.vertical, 4)
            .selectionDisabled()
            .listRowSeparator(.hidden)
            ForEach(Baustein.Bereich.allCases, id: \.self) { bereich in
                Section(bereich.titel) {
                    ForEach(bereich.bausteine.filter(\.inSeitenleiste)) { b in
                        Label(b.titel, systemImage: b.symbol)
                            .foregroundStyle(b.verfuegbar ? .primary : .secondary)
                            .badge(b == .zeitplan ? UeberfaelligStatus.shared.anzahl : 0)
                            .tag(b)
                    }
                }
            }
            // Commander und Betrachter stehen abgesetzt unter den drei Bereichen (Wunsch von Lutz, 10.12.2026).
            Section("section.dateimanager") {
                Label(Baustein.commander.titel, systemImage: Baustein.commander.symbol).tag(Baustein.commander)
                Label(Baustein.betrachter.titel, systemImage: Baustein.betrachter.symbol).tag(Baustein.betrachter)
                    .dropDestination(for: URL.self) { urls, _ in
                        guard BetrachterModell.seite.ablegen(urls) else { return false }
                        auswahl = .betrachter
                        return true
                    }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Divider()
                if UpdateSteuerung.shared.wache.wartet { UpdateWartet() }
                HStack {
                    Text("v\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
                        .font(.caption).foregroundStyle(Theme.muted)
                    Spacer()
                    Wortmarke(size: 18)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 6)
            // Deckend, damit bei Mindesthöhe keine Zeilen der Liste unter dem Fuß durchscheinen.
            .background(.bar)
        }
    }
}

/// Info-Fenster mit Siegel und Wortmarke.
struct InfoView: View {
    /// ExifTool-Version: wird im Hintergrund ermittelt (startet Perl), damit das Fenster nicht auf den Prozess wartet.
    @State private var exifToolVersion = "…"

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
                .multilineTextAlignment(.center)
            Text("about.7zip").font(.system(size: 11)).foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            Text("about.exiftool \(exifToolVersion)").font(.system(size: 11)).foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            Wortmarke(size: 24)
        }
        .padding(36)
        .frame(width: 420)
        .task {
            if case .success(let info) = await ExifToolLocator.pruefen() { exifToolVersion = info.version } else { exifToolVersion = "?" }
        }
    }
}

extension Notification.Name {
    /// Wählt einen Baustein im Hauptfenster (Objekt: Roh-Wert des `Baustein`), zum Beispiel aus der Menüleiste.
    static let ordnerwerkZeige = Notification.Name("de.lurohome.ordnerwerk.zeige")
}

