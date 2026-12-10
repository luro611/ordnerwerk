import SwiftUI
import AppKit

/// Baustein „Wiederherstellen“: einen Stand ansehen und Dateien oder Ordner zurückholen.
struct WiederherstellenView: View {
    @Environment(AuftragsSpeicher.self) private var speicher
    @State private var s = WiederherstellenSteuerung()
    @State private var auswahlID: Auftrag.ID?
    @State private var rsyncInfo: Result<RsyncInfo, RsyncFehler>?
    @State private var filter = ""
    @State private var zeigeEntfernen = false
    @AppStorage("rsyncPfad") private var rsyncPfad: String = ""

    private var info: RsyncInfo? { if case .success(let i)? = rsyncInfo { return i }; return nil }

    var body: some View {
        HStack(spacing: 0) {
            liste.frame(width: 240)
            Divider()
            detail
        }
        .task { rsyncInfo = await RsyncLocator.pruefen(pfad: rsyncPfad.isEmpty ? (RsyncLocator.bevorzugterPfad() ?? "/usr/bin/rsync") : rsyncPfad) }
        .onChange(of: auswahlID) { _, neu in
            filter = ""
            s.waehle(speicher.auftraege.first { $0.id == neu })
        }
        .sheet(isPresented: $zeigeEntfernen) {
            if let a = s.auftrag { StaendeEntfernenView(auftrag: a) { zeigeEntfernen = false; s.neuLadenDerStaende() } }
        }
    }

    // MARK: Liste

    private var liste: some View {
        VStack(alignment: .leading, spacing: 0) {
            Eyebrow("nav.wiederherstellen").padding(16)
            Divider()
            List(selection: Binding<Auftrag.ID?>(get: { auswahlID }, set: { if !s.laeuft { auswahlID = $0 } })) {
                ForEach(speicher.auftraege) { a in
                    Text(verbatim: a.name.isEmpty ? tr("job.untitled") : a.name).lineLimit(1).tag(a.id)
                }
            }
            .listStyle(.inset)
        }
    }

    // MARK: Detail

    @ViewBuilder private var detail: some View {
        if let a = s.auftrag {
            if s.staende.isEmpty {
                kopf(a)
                Text(a.ziel.isEmpty ? "wh.keinziel" : "wh.keinestaende").font(.system(size: 13)).foregroundStyle(Theme.muted).padding(28)
                Spacer()
            } else {
                formular(a)
            }
        } else {
            VStack(alignment: .leading, spacing: 12) {
                Eyebrow("nav.wiederherstellen")
                AkzentTitel(lead: "wh.lead", accent: "wh.accent", size: 34)
                Text("wh.intro").font(.system(size: 13)).foregroundStyle(Theme.muted).frame(maxWidth: 640, alignment: .leading)
                Spacer()
            }
            .padding(28).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func kopf(_ a: Auftrag) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Eyebrow("nav.wiederherstellen")
            Text(verbatim: a.name.isEmpty ? tr("job.untitled") : a.name).font(.title.weight(.semibold))
        }
        .padding(.horizontal, 28).padding(.top, 22)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func formular(_ a: Auftrag) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            kopf(a).padding(.horizontal, -28)
            HStack(spacing: 12) {
                Picker("wh.stand", selection: Binding(get: { s.stand?.name }, set: { n in s.waehleStand(s.staende.first { $0.name == n }) })) {
                    ForEach(s.staende) { st in
                        Text(verbatim: standTitel(st)).tag(String?.some(st.name))
                    }
                }
                .frame(maxWidth: 360).disabled(s.laeuft)
                if a.modus == .staende, Staende.entfernbar(s.staende).count > 0 {
                    Button("wh.entfernen") { zeigeEntfernen = true }.knopf().disabled(s.laeuft)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                Button { s.eineEbeneHoch() } label: { Image(systemName: "chevron.up") }
                    .disabled(s.unterordner.isEmpty || s.laeuft).help(Text("wh.hoch"))
                Text(verbatim: "/" + s.unterordner).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.muted)
                    .lineLimit(1).truncationMode(.head)
                Spacer(minLength: 0)
                TextField("wh.filter", text: $filter).luroFeld().frame(maxWidth: 200)
            }
            dateiListe
            zielBereich(a)
            laufBereich
        }
        .padding(.horizontal, 28).padding(.bottom, 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func standTitel(_ st: Staende.Stand) -> String {
        if let d = st.datum { return d.formatted(date: .abbreviated, time: .standard) }
        return tr("wh.aktuell")
    }

    private var sichtbar: [Wiederherstellen.Eintrag] {
        let f = filter.trimmingCharacters(in: .whitespaces)
        return f.isEmpty ? s.eintraege : s.eintraege.filter { $0.name.localizedCaseInsensitiveContains(f) }
    }

    private var dateiListe: some View {
        List(selection: Binding(get: { s.auswahl }, set: { s.auswahl = $0 })) {
            ForEach(sichtbar) { e in
                HStack(spacing: 8) {
                    Image(systemName: e.istOrdner ? "folder" : (e.istLink ? "link" : "doc")).foregroundStyle(Theme.muted).frame(width: 18)
                    Text(verbatim: e.name).lineLimit(1)
                    Spacer(minLength: 0)
                    if e.istOrdner && !e.istLink {
                        Button { s.oeffne(e) } label: { Image(systemName: "chevron.right") }.buttonStyle(.plain).foregroundStyle(Theme.muted)
                            .help(Text("wh.oeffnen"))
                    } else if !e.istLink {
                        Text(ByteCountFormatter.string(fromByteCount: e.groesse, countStyle: .file)).font(.system(size: 11)).foregroundStyle(Theme.muted)
                    }
                }
                .tag(e.id)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { s.oeffne(e) }
            }
        }
        .listStyle(.inset)
        .frame(minHeight: 180)
        .overlay { if sichtbar.isEmpty { Text("wh.leer").font(.system(size: 12)).foregroundStyle(Theme.muted) } }
        .disabled(s.laeuft)
    }

    private func zielBereich(_ a: Auftrag) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("wh.wohin", selection: Binding(get: { s.zielArt }, set: { s.zielArt = $0 })) {
                Text("wh.neuerordner").tag(WiederherstellenSteuerung.ZielArt.neuerOrdner)
                Text("wh.altort").tag(WiederherstellenSteuerung.ZielArt.altOrt)
            }
            .pickerStyle(.segmented).frame(maxWidth: 460).disabled(s.laeuft)
            if s.zielArt == .neuerOrdner {
                HStack(spacing: 10) {
                    Button("wh.waehle") { if let u = ordnerWaehlen() { s.neuerOrdnerBasis = u } }.knopf().disabled(s.laeuft)
                    Text(verbatim: s.neuerOrdnerBasis?.path ?? "").font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.muted)
                        .lineLimit(1).truncationMode(.middle)
                }
                Text("wh.neuerordner.hint").font(.system(size: 11)).foregroundStyle(Theme.muted)
            } else {
                Text(verbatim: a.quelle).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.muted).lineLimit(1).truncationMode(.middle)
                Text("wh.altort.hint").font(.system(size: 11)).foregroundStyle(Theme.warnung)
                if !s.zielOk { Text("wh.altort.fehlt").font(.system(size: 11)).foregroundStyle(Theme.warnung) }
            }
        }
    }

    private var laufBereich: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Button("wh.vorschau") { if let i = info { s.vorschau(rsync: i) } }.knopf(!s.vorschauGueltig)
                    .disabled(!s.kannVorschau || info == nil)
                Button("wh.start") { if let i = info { s.wiederherstellen(rsync: i) } }.knopf(s.vorschauGueltig)
                    .disabled(!s.kannStarten || info == nil)
                Button("run.cancel") { s.abbrechen() }.knopf().disabled(!s.laeuft)
                if s.laeuft { ProgressView().controlSize(.small) }
                Spacer(minLength: 0)
            }
            if s.zielArt == .altOrt, s.vorschauGueltig {
                HStack(spacing: 8) {
                    Text("wh.type \(WiederherstellenSteuerung.bestaetigungswort)").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.warnung)
                    TextField("", text: Binding(get: { s.wort }, set: { s.wort = $0 })).luroFeld().frame(width: 140)
                }
            }
            if s.vorschauGueltig, s.runner.zustand == .fertig, s.laufArt == .vorschau {
                Text("wh.vorschau.zahlen \(s.runner.zaehler[.neu] ?? 0) \(s.runner.zaehler[.geaendert] ?? 0)")
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.ink)
            }
            if let t = s.ergebnisText { Label(t, systemImage: "checkmark.circle.fill").font(.system(size: 12, weight: .medium)).foregroundStyle(.green) }
            if let m = s.meldung { Text(verbatim: m).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.warnung) }
        }
    }

    private func ordnerWaehlen() -> URL? {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true; p.allowsMultipleSelection = false
        return p.runModal() == .OK ? p.url : nil
    }
}

/// Alte Stände entfernen: Liste mit „gibt mindestens … frei“, Bestätigung mit Wort. Die neuesten drei sind geschützt.
struct StaendeEntfernenView: View {
    let auftrag: Auftrag
    let fertig: () -> Void
    @State private var kandidaten: [Staende.Stand] = []
    @State private var auswahl: Set<String> = []
    @State private var bytes: [String: Int64] = [:]
    @State private var wort = ""
    @State private var arbeitet = false
    @State private var fehler = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            AkzentTitel(lead: "wh.ent.lead", accent: "wh.ent.accent", size: 28)
            Text("wh.ent.text \(Staende.geschuetzteAnzahl)").font(.system(size: 13)).foregroundStyle(Theme.ink)
            List(selection: $auswahl) {
                ForEach(kandidaten) { st in
                    HStack {
                        Text(verbatim: st.datum.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? st.name)
                        Spacer()
                        if let b = bytes[st.name] { Text("wh.ent.frei \(ByteCountFormatter.string(fromByteCount: b, countStyle: .file))").font(.system(size: 11)).foregroundStyle(Theme.muted) }
                        else { ProgressView().controlSize(.mini) }
                    }
                    .tag(st.name)
                }
            }
            .frame(minHeight: 180)
            Text("wh.ent.undo").font(.system(size: 12)).foregroundStyle(Theme.warnung)
            HStack(spacing: 8) {
                Text("wh.ent.type \(WiederherstellenSteuerung.entfernenWort)").font(.system(size: 12, weight: .medium))
                TextField("", text: $wort).luroFeld().frame(width: 140)
            }
            if fehler { Text("wh.ent.fehler").font(.system(size: 12)).foregroundStyle(Theme.warnung) }
            HStack {
                Spacer()
                Button("run.cancel") { fertig() }.knopf().keyboardShortcut(.cancelAction).disabled(arbeitet)
                Button("wh.ent.go") { entfernen() }.knopf(true)
                    .disabled(auswahl.isEmpty || arbeitet || wort.trimmingCharacters(in: .whitespaces) != WiederherstellenSteuerung.entfernenWort)
            }
        }
        .padding(24).frame(width: 520)
        .task {
            kandidaten = Staende.entfernbar(Staende.liste(ziel: auftrag.ziel))
            for st in kandidaten {
                let b = await Task.detached { Staende.eigeneBytes(st) }.value
                bytes[st.name] = b
            }
        }
    }

    private func entfernen() {
        arbeitet = true; fehler = false
        let ziel = auftrag.ziel
        let ausgewaehlt = kandidaten.filter { auswahl.contains($0.name) }
        Task {
            let alleOk = await Task.detached { ausgewaehlt.allSatisfy { Staende.entferne($0, ziel: ziel) } }.value
            arbeitet = false
            if alleOk { fertig() } else { fehler = true; kandidaten = Staende.entfernbar(Staende.liste(ziel: ziel)); auswahl = [] }
        }
    }
}

extension WiederherstellenSteuerung {
    /// Das Wort, das zum Entfernen alter Stände getippt werden muss.
    static var entfernenWort: String { String(localized: "wh.ent.word") }
}
