import SwiftUI
import AppKit

/// Baustein „Verlauf“: Liste aller echten Läufe mit Protokoll zum Nachlesen.
struct VerlaufView: View {
    @State private var eintraege: [LaufEintrag] = []
    @State private var auswahl: LaufEintrag.ID?
    @State private var auftragFilter: UUID?
    @State private var nurProbleme = false
    @State private var protokollText = ""
    @AppStorage(VerlaufSpeicher.schluesselTage) private var tage = VerlaufSpeicher.tageStandard
    private let speicher = VerlaufSpeicher()

    private var gefiltert: [LaufEintrag] {
        eintraege.filter { e in
            (auftragFilter == nil || e.auftragID == auftragFilter) && (!nurProbleme || e.ergebnis != .ok)
        }
    }

    /// Aufträge, die im Verlauf vorkommen (Name vom jüngsten Eintrag).
    private var auftraege: [(id: UUID, name: String)] {
        var gesehen = Set<UUID>()
        return eintraege.compactMap { e in gesehen.insert(e.auftragID).inserted ? (e.auftragID, e.auftragName) : nil }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            kopf
            Divider()
            if gefiltert.isEmpty {
                Leerzustand(symbol: eintraege.isEmpty ? Baustein.verlauf.symbol : "line.3.horizontal.decrease.circle",
                            lead: "vl.leer.lead", accent: "vl.leer.accent", intro: eintraege.isEmpty ? "vl.leer" : "vl.keine") { EmptyView() }
            } else {
                HStack(spacing: 0) {
                    liste.frame(minWidth: 380, idealWidth: 460)
                    Divider()
                    detail
                }
            }
        }
        .task { neuLaden() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in neuLaden() }
        .onChange(of: auswahl) { _, _ in ladeProtokoll() }
        .onChange(of: tage) { _, _ in speicher.bereinige(tage: tage); neuLaden() }
    }

    private var kopf: some View {
        VStack(alignment: .leading, spacing: 0) {
            SeitenTitel(symbol: Baustein.verlauf.symbol, lead: "vl.lead", accent: "vl.accent", intro: "vl.intro") {
                Button { neuLaden() } label: { Label("vl.neu", systemImage: "arrow.clockwise") }
                    .knopf().keyboardShortcut("r", modifiers: .command)
            }
            HStack(spacing: 14) {
                Picker("vl.auftrag", selection: $auftragFilter) {
                    Text("vl.alle").tag(UUID?.none)
                    ForEach(auftraege, id: \.id) { Text(verbatim: $0.name.isEmpty ? tr("job.untitled") : $0.name).tag(UUID?.some($0.id)) }
                }
                .frame(maxWidth: 260)
                Toggle("vl.probleme", isOn: $nurProbleme).toggleStyle(.checkbox)
                Spacer(minLength: 0)
                Picker("vl.aufbewahren", selection: $tage) {
                    Text("vl.tage \(30)").tag(30)
                    Text("vl.tage \(90)").tag(90)
                    Text("vl.tage \(365)").tag(365)
                    Text("vl.unbegrenzt").tag(0)
                }
                .frame(maxWidth: 240)
            }
            .padding(.horizontal, 24).padding(.bottom, 12)
        }
    }

    private var liste: some View {
        List(selection: $auswahl) {
            ForEach(gefiltert) { e in
                HStack(spacing: 10) {
                    Image(systemName: symbol(e.ergebnis)).foregroundStyle(farbe(e.ergebnis)).frame(width: 18)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: e.auftragName.isEmpty ? tr("job.untitled") : e.auftragName).lineLimit(1)
                        Text(e.start.formatted(date: .abbreviated, time: .shortened))
                            .font(.system(size: 11)).foregroundStyle(Theme.muted)
                    }
                    Spacer(minLength: 0)
                    Text(ergebnisText(e.ergebnis)).font(.system(size: 11)).foregroundStyle(Theme.muted)
                }
                .tag(e.id)
            }
        }
        .listStyle(.inset)
    }

    @ViewBuilder private var detail: some View {
        if let e = eintraege.first(where: { $0.id == auswahl }) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(verbatim: e.auftragName.isEmpty ? tr("job.untitled") : e.auftragName).font(.title2.weight(.semibold))
                    Label(ergebnisText(e.ergebnis), systemImage: symbol(e.ergebnis)).foregroundStyle(farbe(e.ergebnis))
                    Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                        zeile("vl.art", Text(e.art == .exakteKopie ? "vl.art.exakt" : (e.art == .wiederherstellen ? "vl.art.wiederherstellen" : "vl.art.kopie")))
                        if let st = e.stand { zeile("vl.stand", Text(verbatim: st)) }
                        zeile("vl.ausgeloest", Text(e.ausloeser == .zeitplan ? "vl.von.zeitplan" : "vl.von.hand"))
                        zeile("vl.start", Text(e.start.formatted(date: .abbreviated, time: .standard)))
                        zeile("vl.dauer", Text(Duration.seconds(e.dauer).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated))))
                        zeile("vl.zahlen", Text("vl.zahlen.wert \(e.neu) \(e.geaendert) \(e.geloescht)"))
                        zeile("vl.groesse", Text(ByteCountFormatter.string(fromByteCount: e.bytes, countStyle: .file)))
                        if let c = e.exitCode { zeile("vl.code", Text(verbatim: "\(c)")) }
                    }
                    .font(.system(size: 12))
                    HStack {
                        if let u = speicher.protokollURL(e) {
                            Button("vl.finder") { NSWorkspace.shared.activateFileViewerSelecting([u]) }.knopf()
                        }
                        Button("vl.loeschen", role: .destructive) { loeschen(e) }.knopf()
                    }
                    if !protokollText.isEmpty {
                        Text("tab.log").font(.caption.weight(.semibold)).foregroundStyle(Theme.muted)
                        Text(verbatim: protokollText)
                            .font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.surface))
                            .overlay(RoundedRectangle(cornerRadius: Theme.radius).stroke(Theme.line, lineWidth: 1))
                    }
                }
                .padding(24)
            }
            .frame(maxWidth: .infinity)
        } else {
            Text("vl.waehle").font(.system(size: 13)).foregroundStyle(Theme.muted)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func zeile(_ titel: LocalizedStringKey, _ wert: Text) -> some View {
        GridRow {
            Text(titel).foregroundStyle(Theme.muted)
            wert
        }
    }

    private func symbol(_ e: LaufEintrag.Ergebnis) -> String {
        switch e {
        case .ok: "checkmark.circle.fill"
        case .fehler: "xmark.octagon.fill"
        case .abgebrochen: "stop.circle.fill"
        case .zielFehlt: "externaldrive.badge.xmark"
        case .uebersprungen: "forward.circle.fill"
        }
    }

    private func farbe(_ e: LaufEintrag.Ergebnis) -> Color {
        switch e {
        case .ok: .green
        case .fehler, .zielFehlt: Theme.warnung
        case .abgebrochen, .uebersprungen: .orange
        }
    }

    private func ergebnisText(_ e: LaufEintrag.Ergebnis) -> LocalizedStringKey {
        switch e {
        case .ok: "vl.erg.ok"
        case .fehler: "vl.erg.fehler"
        case .abgebrochen: "vl.erg.abgebrochen"
        case .zielFehlt: "vl.erg.zielfehlt"
        case .uebersprungen: "vl.erg.uebersprungen"
        }
    }

    private func neuLaden() {
        speicher.bereinige(tage: tage)
        eintraege = speicher.lade()
        if let a = auswahl, !eintraege.contains(where: { $0.id == a }) { auswahl = nil }
        ladeProtokoll()
    }

    /// Liest höchstens die letzten 200.000 Zeichen des Protokolls.
    private func ladeProtokoll() {
        guard let e = eintraege.first(where: { $0.id == auswahl }), let u = speicher.protokollURL(e),
              let t = try? String(contentsOf: u, encoding: .utf8) else { protokollText = ""; return }
        protokollText = t.count > 200_000 ? "…\n" + String(t.suffix(200_000)) : t
    }

    private func loeschen(_ e: LaufEintrag) {
        speicher.entferne(e)
        neuLaden()
    }
}
