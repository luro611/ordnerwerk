import SwiftUI
import AppKit

struct AuftraegeView: View {
    @Environment(AuftragsSpeicher.self) private var speicher
    @State private var auswahl: Auftrag.ID?
    @State private var runner = RsyncRunner()
    @State private var rsyncInfo: Result<RsyncInfo, RsyncFehler>?
    @AppStorage("rsyncPfad") private var rsyncPfad: String = ""
    @State private var meldung: LocalizedStringKey?

    var body: some View {
        HStack(spacing: 0) {
            liste
                .frame(width: 220)
            Rectangle().fill(Theme.line).frame(width: 1)
            detail
        }
        .task { await rsyncPruefen() }
    }

    // MARK: Liste

    private var liste: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Eyebrow("nav.auftraege")
                Spacer()
                Button { neu() } label: { Image(systemName: "plus") }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.accent)
                    .help(Text("job.new"))
            }
            .padding(16)
            Rectangle().fill(Theme.line).frame(height: 1)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(speicher.auftraege) { a in
                        Button { auswahl = a.id } label: {
                            Text(a.name.isEmpty ? String(localized: "job.untitled") : a.name)
                                .font(AppFont.text(13, weight: auswahl == a.id ? .medium : .regular))
                                .foregroundStyle(Theme.ink)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 16).padding(.vertical, 9)
                                .background(auswahl == a.id ? Theme.soft : Color.clear)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("job.delete", role: .destructive) { loeschen(a.id) }
                        }
                    }
                }
            }
        }
        .background(Theme.surface)
    }

    // MARK: Detail

    @ViewBuilder
    private var detail: some View {
        if let id = auswahl, let index = speicher.auftraege.firstIndex(where: { $0.id == id }) {
            @Bindable var s = speicher
            auftragsFormular($s.auftraege[index])
        } else {
            leer
        }
    }

    private var leer: some View {
        VStack(spacing: 18) {
            Siegel(size: 140)
            AkzentTitel(lead: "heading.auftraege.lead", accent: "heading.auftraege.accent", size: 36)
            Text("job.noneselected").font(AppFont.text(13)).foregroundStyle(Theme.muted)
            Button("job.new") { neu() }.buttonStyle(LuroKnopfStil(primaer: true))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func auftragsFormular(_ auftrag: Binding<Auftrag>) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 6) {
                    Eyebrow("eyebrow.baustein")
                    AkzentTitel(lead: "heading.auftraege.lead", accent: "heading.auftraege.accent")
                }

                feld("job.name") {
                    TextField("", text: auftrag.name).luroFeld()
                }
                feld("job.source") {
                    pfadFeld(auftrag.quelle)
                }
                feld("job.dest") {
                    pfadFeld(auftrag.ziel)
                }

                rsyncZeile

                HStack(spacing: 10) {
                    Button("run.dryrun") { probelauf(auftrag.wrappedValue) }
                        .buttonStyle(LuroKnopfStil(primaer: true))
                        .disabled(runner.laeuft || !rsyncBereit)
                    Button("run.cancel") { runner.abbrechen() }
                        .buttonStyle(LuroKnopfStil())
                        .disabled(!runner.laeuft)
                    Spacer()
                    statusText
                }
                Text("run.hint").font(AppFont.text(12)).foregroundStyle(Theme.muted)
                if let meldung {
                    Text(meldung).font(AppFont.text(12)).foregroundStyle(Theme.accentStrong)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Eyebrow("log.title")
                    ScrollView {
                        Text(runner.protokoll.isEmpty ? " " : runner.protokoll)
                            .font(AppFont.mono(11))
                            .foregroundStyle(Theme.ink)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                    }
                    .frame(minHeight: 220)
                    .background(RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.surface))
                    .overlay(RoundedRectangle(cornerRadius: Theme.radius).stroke(Theme.line, lineWidth: 1))
                }
            }
            .padding(32)
            .frame(maxWidth: 820, alignment: .leading)
        }
        .frame(maxWidth: .infinity)
    }

    private func feld<Inhalt: View>(_ titel: LocalizedStringKey, @ViewBuilder _ inhalt: () -> Inhalt) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(titel).font(AppFont.label(12)).foregroundStyle(Theme.muted)
            inhalt()
        }
    }

    private func pfadFeld(_ text: Binding<String>) -> some View {
        HStack(spacing: 8) {
            TextField("", text: text)
                .font(AppFont.mono(12))
                .luroFeld()
            Button("job.choose") { if let p = ordnerWaehlen() { text.wrappedValue = p } }
                .buttonStyle(LuroKnopfStil())
        }
    }

    // MARK: rsync

    private var rsyncBereit: Bool {
        if case .success = rsyncInfo { return true }
        return false
    }

    private var rsyncZeile: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("rsync").font(AppFont.label(12)).foregroundStyle(Theme.muted)
            switch rsyncInfo {
            case .success(let info):
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(info.pfad) · \(info.versionsZeile)")
                        .font(AppFont.mono(11)).foregroundStyle(Theme.ink)
                    if info.art == .openrsync {
                        Text("rsync.old").font(AppFont.text(11)).foregroundStyle(Theme.accentStrong)
                    }
                }
            case .failure(.nichtGefunden(let p)):
                Text("rsync.missing \(p)").font(AppFont.text(11)).foregroundStyle(Theme.accentStrong)
            case .failure(.fehlgeschlagen(let t)):
                Text(t).font(AppFont.mono(11)).foregroundStyle(Theme.accentStrong)
            case nil:
                Text("…").foregroundStyle(Theme.muted)
            }
            Spacer()
            Button("rsync.test") { Task { await rsyncPruefen() } }
                .buttonStyle(LuroKnopfStil())
        }
    }

    private var statusText: some View {
        Group {
            switch runner.zustand {
            case .bereit: Text("run.status.idle")
            case .laeuft: Text("run.status.running \(runner.eintraege)")
            case .fertig: Text("run.status.done \(runner.eintraege)")
            case .fehler(let c): Text("run.status.failed \(Int(c))")
            case .abgebrochen: Text("run.status.cancelled")
            case .nichtGestartet(let t): Text(t)
            }
        }
        .font(AppFont.label(12))
        .foregroundStyle(Theme.muted)
    }

    private func rsyncPruefen() async {
        let pfad = rsyncPfad.isEmpty ? (RsyncLocator.bevorzugterPfad() ?? "/usr/bin/rsync") : rsyncPfad
        rsyncInfo = await RsyncLocator.pruefen(pfad: pfad)
    }

    private func probelauf(_ a: Auftrag) {
        meldung = nil
        guard !a.quelle.isEmpty, !a.ziel.isEmpty else { meldung = "err.nopaths"; return }
        var istOrdner: ObjCBool = false
        guard FileManager.default.fileExists(atPath: a.quelle, isDirectory: &istOrdner), istOrdner.boolValue else {
            meldung = "err.sourcenotdir"; return
        }
        guard case .success(let info)? = rsyncInfo else { return }
        runner.starte(rsync: info.pfad, argumente: RsyncArguments.probelauf(quelle: a.quelle, ziel: a.ziel))
    }

    // MARK: Hilfen

    private func neu() {
        let a = speicher.neuerAuftrag(name: String(localized: "job.new"))
        auswahl = a.id
    }

    private func loeschen(_ id: Auftrag.ID) {
        speicher.loeschen(id)
        if auswahl == id { auswahl = nil }
    }

    private func ordnerWaehlen() -> String? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        return panel.runModal() == .OK ? panel.url?.path : nil
    }
}
