import SwiftUI
import AppKit

/// Baustein „Backup prüfen“: Stichprobe oder alle Dateien der Quelle nach Inhalt mit dem Backup vergleichen.
struct PruefenView: View {
    @Environment(AuftragsSpeicher.self) private var speicher
    @State private var s = PruefenSteuerung()
    @State private var auswahlID: Auftrag.ID?
    @State private var rsyncInfo: Result<RsyncInfo, RsyncFehler>?
    @AppStorage("rsyncPfad") private var rsyncPfad: String = ""

    private var info: RsyncInfo? { if case .success(let i)? = rsyncInfo { return i }; return nil }

    var body: some View {
        HStack(spacing: 0) {
            liste.frame(width: 240)
            Divider()
            detail
        }
        .task { rsyncInfo = await RsyncLocator.pruefen(pfad: rsyncPfad.isEmpty ? (RsyncLocator.bevorzugterPfad() ?? "/usr/bin/rsync") : rsyncPfad) }
        .onChange(of: auswahlID) { _, neu in s.waehle(speicher.auftraege.first { $0.id == neu }) }
    }

    private var liste: some View {
        VStack(alignment: .leading, spacing: 0) {
            Eyebrow("nav.pruefen").padding(16)
            Divider()
            List(selection: Binding<Auftrag.ID?>(get: { auswahlID }, set: { if !s.laeuft { auswahlID = $0 } })) {
                ForEach(speicher.auftraege) { a in
                    Text(verbatim: a.name.isEmpty ? tr("job.untitled") : a.name).lineLimit(1).tag(a.id)
                }
            }
            .listStyle(.inset)
        }
    }

    @ViewBuilder private var detail: some View {
        if let a = s.auftrag {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Eyebrow("nav.pruefen")
                    Text(verbatim: a.name.isEmpty ? tr("job.untitled") : a.name).font(.title.weight(.semibold))
                }
                HStack(spacing: 12) {
                    Picker("pruef.umfang", selection: Binding(get: { s.umfang }, set: { s.umfang = $0 })) {
                        Text("pruef.u100").tag(PruefenSteuerung.Umfang.stichprobe(100))
                        Text("pruef.u500").tag(PruefenSteuerung.Umfang.stichprobe(500))
                        Text("pruef.u2000").tag(PruefenSteuerung.Umfang.stichprobe(2000))
                        Text("pruef.alle").tag(PruefenSteuerung.Umfang.alle)
                    }
                    .frame(maxWidth: 360).disabled(s.laeuft)
                    Spacer(minLength: 0)
                }
                Text(s.umfang == .alle ? "pruef.alle.hint" : "pruef.stich.hint").font(.system(size: 11)).foregroundStyle(Theme.muted)
                HStack(spacing: 10) {
                    Button("pruef.start") { if let i = info { s.starte(rsync: i) } }
                        .knopf(true).disabled(s.laeuft || info == nil)
                    Button("run.cancel") { s.abbrechen() }.knopf().disabled(!s.laeuft)
                    statusText
                    Spacer(minLength: 0)
                }
                if case .pruefen(let i, let n) = s.phase { ProgressView(value: Double(i), total: Double(max(n, 1))) }
                if let m = s.meldung { Text(verbatim: m).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.warnung) }
                if let e = s.ergebnis { ergebnisBereich(e) }
                Spacer(minLength: 0)
            }
            .padding(28).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                Eyebrow("nav.pruefen")
                AkzentTitel(lead: "pruef.lead", accent: "pruef.accent", size: 34)
                Text("pruef.intro").font(.system(size: 13)).foregroundStyle(Theme.muted).frame(maxWidth: 640, alignment: .leading)
                Spacer()
            }
            .padding(28).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private var statusText: some View {
        switch s.phase {
        case .liste: Text("pruef.status.liste").font(.system(size: 12)).foregroundStyle(Theme.muted)
        case .pruefen(let i, let n): Text("pruef.status.lauf \(i) \(n) \(ByteCountFormatter.string(fromByteCount: s.bytes, countStyle: .file))").font(.system(size: 12)).foregroundStyle(Theme.muted)
        default: EmptyView()
        }
    }

    private func ergebnisBereich(_ e: Pruefen.Ergebnis) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if e.abgebrochen { Text("pruef.res.abgebrochen").font(.system(size: 12)).foregroundStyle(Theme.warnung) }
            Text("pruef.res.summe \(e.geprueft) \(e.gleich) \(ByteCountFormatter.string(fromByteCount: e.bytes, countStyle: .file))")
                .font(.system(size: 13, weight: .medium))
            if e.problemeGesamt == 0 {
                Label("pruef.res.gut", systemImage: "checkmark.circle").foregroundStyle(.green).font(.system(size: 13))
            } else {
                zeile(e, .verdacht, "pruef.res.verdacht", "exclamationmark.triangle.fill", .red)
                zeile(e, .fehlt, "pruef.res.fehlt", "questionmark.folder", Theme.warnung)
                zeile(e, .nichtLesbar, "pruef.res.nichtlesbar", "lock", Theme.warnung)
                zeile(e, .quelleWeg, "pruef.res.quelleweg", "minus.circle", Theme.muted)
                zeile(e, .geaendertSeither, "pruef.res.neuer", "arrow.triangle.2.circlepath", Theme.muted)
                List(e.probleme) { p in
                    HStack(spacing: 8) {
                        Text(label(p.befund)).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.muted).frame(width: 150, alignment: .leading)
                        Text(verbatim: p.rel).font(.system(size: 11, design: .monospaced)).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 0)
                        Button { zeigeImFinder(p) } label: { Image(systemName: "magnifyingglass") }.buttonStyle(.plain).help(Text("pruef.finder"))
                    }
                }
                .listStyle(.inset).frame(minHeight: 160)
                if e.problemeGesamt > e.probleme.count {
                    Text("pruef.res.mehr \(e.problemeGesamt - e.probleme.count)").font(.system(size: 11)).foregroundStyle(Theme.muted)
                }
            }
        }
    }

    @ViewBuilder private func zeile(_ e: Pruefen.Ergebnis, _ b: Pruefen.Befund, _ key: LocalizedStringKey, _ symbol: String, _ farbe: Color) -> some View {
        if let n = e.zaehler[b], n > 0 {
            Label { Text(key).font(.system(size: 12)) + Text(verbatim: " · \(n)").font(.system(size: 12, weight: .medium)) } icon: { Image(systemName: symbol).foregroundStyle(farbe) }
        }
    }

    private func label(_ b: Pruefen.Befund) -> LocalizedStringKey {
        switch b {
        case .verdacht: "pruef.l.verdacht"
        case .fehlt: "pruef.l.fehlt"
        case .nichtLesbar: "pruef.l.nichtlesbar"
        case .quelleWeg: "pruef.l.quelleweg"
        case .geaendertSeither: "pruef.l.neuer"
        }
    }

    private func zeigeImFinder(_ p: Pruefen.Problem) {
        guard let a = s.auftrag else { return }
        // Zeigt beide Dateien (Quelle und Backup), soweit sie existieren.
        let q = URL(fileURLWithPath: RsyncArguments.ohneSchraegstrich(a.quelle) + "/" + p.rel)
        let b = URL(fileURLWithPath: RsyncArguments.ohneSchraegstrich(s.backupPfad ?? a.ziel) + "/" + p.rel)
        let urls = [q, b].filter { FileManager.default.fileExists(atPath: $0.path) }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }
}
