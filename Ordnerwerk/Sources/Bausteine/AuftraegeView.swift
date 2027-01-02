import SwiftUI
import AppKit

struct AuftraegeView: View {
    @Environment(AuftragsSpeicher.self) private var speicher
    @State private var auswahl: Auftrag.ID?
    @State private var steuerung = VergleichsSteuerung()
    @State private var rsyncInfo: Result<RsyncInfo, RsyncFehler>?
    @AppStorage("rsyncPfad") private var rsyncPfad: String = ""
    @State private var reiter: Reiter = .neu
    @State private var suche = ""
    @State private var sortiereNachGroesse = false
    @State private var zwischenspeicher = ListenZwischenspeicher()
    @State private var anfrage: ExaktAnfrage?
    @State private var zeigePapierkorb = false
    @State private var zeigeFolge = false
    @State private var technikOffen = false
    @State private var netzTest: String?
    @State private var netzTestLaeuft = false

    enum Reiter: Hashable { case neu, geaendert, nurImZiel, protokoll }

    var body: some View {
        HStack(spacing: 0) {
            liste.frame(width: 250)
            Divider()
            detail
        }
        .task { await rsyncPruefen() }
        .onChange(of: auswahl) { _, _ in suche = ""; steuerung.zuruecksetzen() }
        .sheet(isPresented: $zeigeFolge) { FolgeView(auftraege: speicher.auftraege) { zeigeFolge = false } }
    }

    /// rsync fehlt, ist nicht lesbar oder ist das alte macOS-rsync: Dann klappt „Technik“ von selbst auf.
    private var rsyncProblem: Bool {
        switch rsyncInfo {
        case .failure: return true
        case .success(let i): return i.art == .openrsync
        case nil: return false
        }
    }

    private var info: RsyncInfo? {
        if case .success(let i)? = rsyncInfo { return i }
        return nil
    }

    // MARK: Liste

    private var liste: some View {
        AuftragsListe(titel: "nav.auftraege", auftraege: speicher.auftraege,
                      auswahl: Binding<Auftrag.ID?>(get: { auswahl }, set: { if !steuerung.laeuft { auswahl = $0 } }),
                      symbol: { _ in (Baustein.auftraege.symbol, false) },
                      loeschen: { loeschen($0) }, loeschenGesperrt: steuerung.laeuft,
                      kopfAktionen: AnyView(HStack(spacing: 10) {
                          Button { if !steuerung.laeuft { zeigeFolge = true } } label: { Image(systemName: "play.square.stack") }
                              .buttonStyle(.borderless)
                              .disabled(speicher.auftraege.isEmpty)
                              .help(Text("folge.help"))
                          Button { if !steuerung.laeuft { neu() } } label: { Image(systemName: "plus") }
                              .buttonStyle(.borderless)
                              .help(Text("job.new"))
                      }))
    }

    // MARK: Detail

    @ViewBuilder
    private var detail: some View {
        if let id = auswahl, let index = speicher.auftraege.firstIndex(where: { $0.id == id }) {
            @Bindable var s = speicher
            // Color.clear.overlay: Das Formular darf das Fenster nicht auf seine volle Höhe zwingen (sonst fehlen bei kleinem Fenster Knopfleiste und Seitenleistenfuß).
            Color.clear.overlay(alignment: .top) { auftragsFormular($s.auftraege[index]) }
        } else {
            leer
        }
    }

    private var leer: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            Siegel(size: 120)
            Leerzustand(symbol: Baustein.auftraege.symbol, lead: "heading.auftraege.lead", accent: "heading.auftraege.accent", intro: "job.noneselected") {
                Button("job.new") { neu() }.knopf(true)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Netzlaufwerk, das vor einem Lauf verbunden wird. Nur die Adresse; das Passwort kommt aus dem Schlüsselbund.
    private func netzlaufwerkFeld(_ auftrag: Binding<Auftrag>) -> some View {
        let adresse = auftrag.wrappedValue.netzlaufwerk
        return VStack(alignment: .leading, spacing: 8) {
            TextField("job.netz.prompt", text: Binding(get: { auftrag.wrappedValue.netzlaufwerk }, set: { auftrag.wrappedValue.netzlaufwerk = NetzLaufwerk.ohneZugangsdaten($0) }))
                .textFieldStyle(.roundedBorder).frame(maxWidth: 420)
                .onChange(of: adresse) { _, _ in netzTest = nil }
            Hinweistext("job.netz.hint")
            if !adresse.isEmpty, NetzLaufwerk.pruefe(adresse) == nil {
                Text("job.netz.ungueltig").font(.callout).foregroundStyle(Theme.warnung)
            }
            HStack {
                Button("job.netz.test") {
                    netzTestLaeuft = true
                    Task {
                        let r = await NetzLaufwerk.verbinden(adresse)
                        netzTestLaeuft = false
                        switch r {
                        case .verbunden: netzTest = tr("job.netz.ok")
                        case .ungueltig: netzTest = tr("job.netz.ungueltig")
                        case .zeitueberschreitung: netzTest = tr("job.netz.zeit")
                        case .fehler: netzTest = tr("job.netz.fehler")
                        }
                    }
                }
                .disabled(adresse.isEmpty || NetzLaufwerk.pruefe(adresse) == nil || netzTestLaeuft)
                if netzTestLaeuft { ProgressView().controlSize(.small) }
                if let t = netzTest { Text(t).font(.callout).foregroundStyle(.secondary) }
            }
        }
    }

    private func auftragsFormular(_ auftrag: Binding<Auftrag>) -> some View {
        let a = auftrag.wrappedValue
        let frei = !steuerung.laeuft && info != nil
        // Das Formular darf das Fenster nicht auf seine volle Höhe zwingen (sonst wird bei kleinem Fenster oben und unten abgeschnitten).
        return VStack(spacing: 0) { ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    Image(systemName: Baustein.auftraege.symbol).font(.title2).foregroundStyle(Theme.accent)
                        .frame(width: 40, height: 40)
                        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.accent.opacity(0.12)))
                    TextField("job.name", text: auftrag.name)
                        .textFieldStyle(.plain).font(.title2.weight(.semibold))
                }

                Abschnitt(titel: "job.sec.ort") {
                feld("job.source") { pfadFeld(auftrag.quelle) }
                Divider()
                feld("job.dest") {
                    VStack(alignment: .leading, spacing: 8) {
                        Picker("", selection: Binding(
                            get: { auftrag.wrappedValue.ssh != nil },
                            set: { server in
                                guard !steuerung.laeuft else { return }
                                // Alles in einem Schreibvorgang: Mehrere Einzelschreibungen über die Bindung lasen zwischendurch den alten Stand
                                // und setzten den Server sofort wieder zurück („Server (SSH)“ ließ sich nicht wählen).
                                var neu = auftrag.wrappedValue
                                if server { neu.ssh = SSHZiel(); neu.ziel = ""; neu.modus = .spiegel } else { neu.ssh = nil }
                                auftrag.wrappedValue = neu
                            })) {
                            Text("job.dest.local").tag(false)
                            Text("job.dest.server").tag(true)
                        }
                        .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 360).disabled(steuerung.laeuft)
                        if a.ssh != nil { SSHFormView(auftrag: auftrag, rsync: info, sperre: steuerung.laeuft) }
                        else { pfadFeld(auftrag.ziel) }
                    }
                }
                if a.ssh == nil { Divider(); feld("job.modus") {
                    VStack(alignment: .leading, spacing: 6) {
                        Picker("", selection: Binding(
                            get: { auftrag.wrappedValue.modus },
                            set: { neu in
                                // Stände brauchen Hardlinks im Ziel: schon beim Umschalten prüfen, nicht erst beim Lauf.
                                if neu == .staende, !auftrag.wrappedValue.ziel.isEmpty, !Staende.hardlinksMoeglich(ziel: auftrag.wrappedValue.ziel) {
                                    steuerung.melde(tr("err.staende.hardlinks")); return
                                }
                                auftrag.wrappedValue.modus = neu
                            })) {
                            Text("job.modus.spiegel").tag(Staende.Modus.spiegel)
                            Text("job.modus.staende").tag(Staende.Modus.staende)
                        }
                        .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 360).disabled(steuerung.laeuft)
                        Text(a.modus == .staende ? "job.modus.staende.hint" : "job.modus.spiegel.hint")
                            .font(.system(size: 11)).foregroundStyle(Theme.muted)
                    }
                } }
                }

                Abschnitt(titel: "job.sec.mehr") {
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle("job.compare.checksum", isOn: auftrag.pruefsumme)
                        Hinweistext("job.compare.checksum.hint")
                        Toggle("job.compare.window", isOn: auftrag.zeittoleranz)
                        Hinweistext("job.compare.window.hint")
                    }
                    .disabled(steuerung.laeuft)
                    .padding(.top, 6)
                } label: {
                    Text("job.compare")
                }
                Divider()

                DisclosureGroup {
                    netzlaufwerkFeld(auftrag).padding(.top, 6)
                } label: {
                    Text("job.netz")
                }
                Divider()

                DisclosureGroup {
                    VStack(alignment: .leading, spacing: 6) {
                        TextEditor(text: auftrag.ausnahmen)
                            .font(.system(size: 11, design: .monospaced))
                            .scrollContentBackground(.hidden)
                            .frame(height: 90)
                            .padding(6)
                            .background(RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.surface))
                            .overlay(RoundedRectangle(cornerRadius: Theme.radius).stroke(Theme.line, lineWidth: 1))
                        Hinweistext("job.exclude.hint")
                    }
                    .padding(.top, 6)
                } label: {
                    Text("job.exclude")
                }
                Divider()
                DisclosureGroup(isExpanded: $technikOffen) {
                    rsyncZeile.padding(.top, 6)
                } label: {
                    Text("job.technik")
                }
                .onChange(of: rsyncProblem) { _, p in if p { technikOffen = true } }
                }

                if let m = steuerung.meldung {
                    Text(m)
                        .font(.callout.weight(.medium))
                        .foregroundStyle(Theme.warnung)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.warnung.opacity(0.15)))
                }

                if let p = steuerung.runner.fortschritt, steuerung.laeuft {
                    ProgressView(value: p) {
                        if let g = steuerung.runner.geschwindigkeit {
                            Text(g).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.muted)
                        }
                    }
                    
                }

                if let b = steuerung.bericht, !steuerung.laeuft { berichtKarte(b) }

                ergebnis
            }
            .padding(24)
            .frame(maxWidth: 900, alignment: .leading)
        }
        .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        aktionsLeiste(a, frei: frei) }
        .sheet(isPresented: $zeigePapierkorb) {
            PapierkorbAnsicht(auftrag: a) { zeigePapierkorb = false }
        }
        .sheet(item: $anfrage) { n in
            ExaktBestaetigung(auftrag: a, pruefung: n.pruefung) {
                anfrage = nil
                if let i = info { steuerung.exakteKopie(a, rsync: i) }
            } abbrechen: {
                anfrage = nil
            }
        }
    }

    // MARK: Aktionsleiste

    /// Feste Leiste unten: Vergleichen ist der Hauptknopf, daneben Kopieren, Exakte Kopie, Abbrechen und Papierkorb.
    private func aktionsLeiste(_ a: Auftrag, frei: Bool) -> some View {
        // Alle 20 s neu prüfen, damit ein abgelaufener Vergleich die Knöpfe sperrt.
        TimelineView(.periodic(from: .now, by: 20)) { _ in
            let gueltig = steuerung.vergleichGueltig(a, rsync: info)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    Button("run.compare") { if let i = info { steuerung.vergleichen(a, rsync: i) } }
                        .knopf(true)
                        .keyboardShortcut("r", modifiers: .command)
                        .disabled(!frei)
                    Button("run.copy") { if let i = info { steuerung.kopieren(a, rsync: i) } }
                        .knopf()
                        .disabled(!frei || !gueltig)
                    if a.modus == .spiegel, a.ssh == nil {
                        Button("run.exact") { exaktPruefen(a) }
                            .knopf()
                            .disabled(!frei || !gueltig || !steuerung.abgewaehlt.isEmpty || steuerung.markierungFehlt)
                    }
                    if steuerung.laeuft {
                        Button("run.cancel") { steuerung.abbrechen() }.knopf()
                    }
                    Spacer(minLength: 8)
                    statusText.lineLimit(2).truncationMode(.tail)
                    if a.ssh == nil {
                        Button { zeigePapierkorb = true } label: { Label("trash.button", systemImage: "trash") }
                            .knopf()
                            .disabled(!frei || !a.hatZiel)
                    }
                }
                if gueltig, steuerung.markierungFehlt, a.modus == .spiegel, a.ssh == nil {
                    Label("run.exact.locked", systemImage: "lock")
                        .font(.system(size: 12)).foregroundStyle(Theme.warnung)
                } else {
                    Hinweistext("run.hint")
                }
            }
            .padding(.horizontal, 24).padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.bar)
            .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 0.5) }
        }
    }

    // MARK: Bericht

    private func berichtKarte(_ b: LaufBericht) -> some View {
        let titel: LocalizedStringKey = switch b.ergebnis {
        case .ok: b.exakt ? "report.done.exact" : "report.done.copy"
        case .abgebrochen: "report.cancelled"
        default: "report.failed"
        }
        return VStack(alignment: .leading, spacing: 8) {
            Label(titel, systemImage: b.ergebnis == .ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 4) {
                berichtZeile("report.new", b.neu.formatted())
                berichtZeile("report.changed", b.geaendert.formatted())
                if b.exakt { berichtZeile("report.removed", b.geloescht.formatted()) }
                berichtZeile(b.ssh ? "report.size" : "vl.groesse", ByteCountFormatter.string(fromByteCount: b.bytes, countStyle: .file))
                berichtZeile("vl.dauer", Duration.seconds(b.dauer).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated)))
                if let t = b.tempo { berichtZeile("report.speed", ByteCountFormatter.string(fromByteCount: t, countStyle: .file) + "/s") }
            }
            .font(.system(size: 12))
            if b.ergebnis != .ok {
                Text("report.attempted").font(.system(size: 12)).foregroundStyle(Theme.warnung)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: Theme.radius).stroke(Theme.line, lineWidth: 1))
    }

    private func berichtZeile(_ titel: LocalizedStringKey, _ wert: String) -> some View {
        GridRow {
            Text(titel).foregroundStyle(Theme.muted)
            Text(verbatim: wert).monospacedDigit().textSelection(.enabled)
        }
    }

    // MARK: Ergebnis

    private var alle: [VergleichsEintrag] { steuerung.runner.eintraege }
    /// Nach dem Kopieren ist alles gleich: die Reiter zeigen dann 0 statt der Zähler des Vergleichs vor dem Lauf.
    private func zahl(_ z: VergleichsEintrag.Zustand) -> Int { steuerung.kopieAbgeschlossen ? 0 : (steuerung.runner.zaehler[z] ?? 0) }

    private var ergebnis: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("", selection: $reiter) {
                Text(verbatim: "\(String(localized: "tab.new")) · \(zahl(.neu))").tag(Reiter.neu)
                Text(verbatim: "\(String(localized: "tab.changed")) · \(zahl(.geaendert))").tag(Reiter.geaendert)
                Text(verbatim: "\(String(localized: "tab.onlytarget")) · \(zahl(.nurImZiel))").tag(Reiter.nurImZiel)
                Text("tab.log").tag(Reiter.protokoll)
            }
            .pickerStyle(.segmented).labelsHidden()
            if reiter != .protokoll && !steuerung.kopieAbgeschlossen {
                HStack(spacing: 10) {
                    TextField("search", text: $suche).luroFeld()
                    Picker("", selection: $sortiereNachGroesse) {
                        Text("sort.path").tag(false)
                        Text("sort.size").tag(true)
                    }
                    .pickerStyle(.menu).labelsHidden().frame(width: 100)
                }
            }

            if steuerung.kopieAbgeschlossen && reiter != .protokoll {
                Text("result.synced.short")
                    .font(.system(size: 12)).foregroundStyle(Theme.ink).padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.surface))
                    .overlay(RoundedRectangle(cornerRadius: Theme.radius).stroke(Theme.line, lineWidth: 1))
            } else if reiter == .protokoll {
                ScrollView {
                    Text(steuerung.runner.protokoll.isEmpty ? " " : steuerung.runner.protokoll)
                        .font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.ink)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                }
                .frame(minHeight: 260, maxHeight: 420)
                .background(RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.surface))
                .overlay(RoundedRectangle(cornerRadius: Theme.radius).stroke(Theme.line, lineWidth: 1))
            } else {
                eintragsListe
            }
            if !steuerung.kopieAbgeschlossen { summe }
        }
    }

    private static let maxZeilen = 3000

    private var gefiltert: [VergleichsEintrag] {
        let z: VergleichsEintrag.Zustand = switch reiter { case .neu: .neu; case .geaendert: .geaendert; default: .nurImZiel }
        let k = ListenZwischenspeicher.Schluessel(stand: steuerung.runner.stand, zustand: z, suche: suche, nachGroesse: sortiereNachGroesse)
        return zwischenspeicher.liste(k) { alle }
    }

    private var eintragsListe: some View {
        // Während des Laufs wird nichts gefiltert und sortiert (bei 100.000 Einträgen würde das jeden Zwischenstand bremsen).
        if steuerung.laeuft {
            return AnyView(Text("list.running")
                .font(.system(size: 12)).foregroundStyle(Theme.muted).padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.surface))
                .overlay(RoundedRectangle(cornerRadius: Theme.radius).stroke(Theme.line, lineWidth: 1)))
        }
        return AnyView(fertigeListe)
    }

    private var fertigeListe: some View {
        let l = gefiltert
        return VStack(alignment: .leading, spacing: 0) {
            if l.isEmpty {
                Text(alle.isEmpty ? (steuerung.stand?.exitCode == 0 ? "list.empty.same" : "list.empty.none") : "list.empty.filter")
                    .font(.system(size: 12)).foregroundStyle(Theme.muted).padding(12)
            }
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(l.prefix(Self.maxZeilen)) { e in
                        HStack(spacing: 10) {
                            if abwahlMoeglich(e) {
                                let aus = steuerung.istAbgewaehlt(e.pfad)
                                Button { steuerung.schalteAbwahl(e.pfad) } label: {
                                    Image(systemName: aus ? "square" : "checkmark.square.fill")
                                        .foregroundStyle(aus ? Theme.muted : Theme.accent)
                                }
                                .buttonStyle(.plain)
                                .disabled(aus && !steuerung.istSelbstAbgewaehlt(e.pfad))
                                .help(Text("sel.help"))
                            }
                            Image(systemName: e.art == .ordner ? "folder" : (e.art == .link ? "link" : "doc"))
                                .foregroundStyle(Theme.muted).frame(width: 16)
                            Text(e.pfad).font(.system(size: 11, design: .monospaced)).foregroundStyle(steuerung.istAbgewaehlt(e.pfad) && abwahlMoeglich(e) ? Theme.muted : Theme.ink)
                                .strikethrough(steuerung.istAbgewaehlt(e.pfad) && abwahlMoeglich(e))
                                .lineLimit(1).truncationMode(.middle)
                            Spacer()
                            if let g = e.groesse, e.art != .ordner {
                                Text(ByteCountFormatter.string(fromByteCount: g, countStyle: .file))
                                    .font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.muted)
                            }
                        }
                        .padding(.horizontal, 12).padding(.vertical, 5)
                        Rectangle().fill(Theme.line.opacity(0.5)).frame(height: 0.5)
                    }
                    if l.count > Self.maxZeilen {
                        Text("list.more \(l.count - Self.maxZeilen)").font(.system(size: 11))
                            .foregroundStyle(Theme.muted).padding(10)
                    }
                }
            }
            .frame(minHeight: 200, maxHeight: 380)
        }
        .background(RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: Theme.radius).stroke(Theme.line, lineWidth: 1))
    }

    /// Abwählen geht nur vor dem Kopieren im Modus „Spiegel“, bei neuen und geänderten Einträgen.
    private func abwahlMoeglich(_ e: VergleichsEintrag) -> Bool {
        guard (e.zustand == .neu || e.zustand == .geaendert), e.pfad != ".", !steuerung.laeuft, !steuerung.kopieAbgeschlossen else { return false }
        return aktuellerModus == .spiegel
    }

    private var aktuellerModus: Staende.Modus {
        speicher.auftraege.first { $0.id == auswahl }?.modus ?? .spiegel
    }

    private var summe: some View {
        let bytes = steuerung.runner.uebertragungsBytes
        let nurEig = zahl(.nurEigenschaften)
        return VStack(alignment: .leading, spacing: 3) {
            if !alle.isEmpty {
                Text("sum.line \(zahl(.neu)) \(zahl(.geaendert)) \(zahl(.nurImZiel)) \(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))")
                    .font(.system(size: 11, weight: .medium, design: .monospaced)).foregroundStyle(Theme.ink)
            }
            if nurEig > 0 {
                Text("sum.props \(nurEig)").font(.system(size: 11)).foregroundStyle(Theme.muted)
            }
            if !steuerung.abgewaehlt.isEmpty, !steuerung.laeuft {
                HStack(spacing: 10) {
                    Text("sel.count \(steuerung.abgewaehlt.count)").font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.accent)
                    Button("sel.reset") { steuerung.alleWiederAnwaehlen() }.knopf()
                }
            }
        }
    }

    // MARK: Felder

    private func feld<Inhalt: View>(_ titel: LocalizedStringKey, @ViewBuilder _ inhalt: () -> Inhalt) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(titel).foregroundStyle(.secondary).frame(width: 84, alignment: .leading)
            VStack(alignment: .leading, spacing: 6) { inhalt() }
        }
    }

    private func pfadFeld(_ text: Binding<String>) -> some View {
        HStack(spacing: 8) {
            TextField("", text: text).luroFeld()
            Button("job.choose") { if let p = ordnerWaehlen() { text.wrappedValue = p; Task { _ = await Zugriff.bereitMachen(p) } } }
                .knopf()
        }
    }

    private var rsyncZeile: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            switch rsyncInfo {
            case .success(let i):
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(i.pfad) · \(i.versionsZeile)").font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.ink)
                    if i.istMitgeliefert {
                        Text("rsync.bundled").font(.system(size: 11)).foregroundStyle(Theme.muted)
                    }
                    if i.art == .openrsync {
                        Text("rsync.old").font(.system(size: 11)).foregroundStyle(Theme.warnung)
                    }
                }
            case .failure(.nichtGefunden(let p)):
                Text("rsync.missing \(p)").font(.system(size: 11)).foregroundStyle(Theme.warnung)
            case .failure(.fehlgeschlagen(let t)):
                Text(t).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.warnung)
            case nil:
                Text("…").foregroundStyle(Theme.muted)
            }
            Spacer()
            Button("rsync.test") { Task { await rsyncPruefen() } }.knopf()
        }
    }

    private var statusText: some View {
        let n = alle.count
        return Group {
            switch steuerung.runner.zustand {
            case .bereit: Text("run.status.idle")
            case .laeuft: Text("run.status.running \(n)")
            case .fertig: Text("run.status.done \(n)")
            case .fehler(let c): Text("run.status.failed \(Int(c))")
            case .abgebrochen: Text("run.status.cancelled")
            case .nichtGestartet(let t): Text(t)
            }
        }
        .font(.system(size: 12)).foregroundStyle(Theme.muted)
    }

    // MARK: Aktionen

    private func exaktPruefen(_ a: Auftrag) {
        guard let i = info else { return }
        Task {
            let p = await steuerung.pruefeExakt(a, rsync: i)
            if !p.vergleichGueltig {
                steuerung.melde(tr("err.stale"))
            } else if let v = p.verstoesse.first {
                steuerung.melde(VergleichsSteuerung.text(fuer: v))
            } else {
                anfrage = ExaktAnfrage(pruefung: p)
            }
        }
    }

    private func rsyncPruefen() async {
        let pfad = rsyncPfad.isEmpty ? (RsyncLocator.bevorzugterPfad() ?? "/usr/bin/rsync") : rsyncPfad
        rsyncInfo = await RsyncLocator.pruefen(pfad: pfad)
    }

    private func neu() {
        let a = speicher.neuerAuftrag(name: String(localized: "job.new"))
        auswahl = a.id
    }

    private func loeschen(_ id: Auftrag.ID) {
        guard !steuerung.laeuft else { return }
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

/// Eine offene Anfrage zur Exakten Kopie (Auslöser für das Bestätigungsblatt).
struct ExaktAnfrage: Identifiable {
    let id = UUID()
    let pruefung: VergleichsSteuerung.ExaktPruefung
}

/// Bestätigungsfenster vor der Exakten Kopie.
struct ExaktBestaetigung: View {
    let auftrag: Auftrag
    let pruefung: VergleichsSteuerung.ExaktPruefung
    let start: () -> Void
    let abbrechen: () -> Void
    @State private var eingabe = ""

    private var bereit: Bool { !pruefung.tippenNoetig || eingabe == String(localized: "confirm.word") }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            AkzentTitel(lead: "confirm.lead", accent: "confirm.accent", size: 30)
            Text("confirm.text \(pruefung.loeschungen)").font(.system(size: 13)).foregroundStyle(Theme.ink)
            VStack(alignment: .leading, spacing: 4) {
                Text("job.source").font(.system(size: 11)).foregroundStyle(Theme.muted)
                Text(auftrag.quelle).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.ink)
                Text("job.dest").font(.system(size: 11)).foregroundStyle(Theme.muted).padding(.top, 4)
                Text(auftrag.ziel).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.ink)
            }
            Text("confirm.trash").font(.system(size: 12)).foregroundStyle(Theme.muted)
            if pruefung.tippenNoetig {
                Text("confirm.type \(pruefung.zielEintraege)").font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.warnung)
                TextField("", text: $eingabe).luroFeld()
            }
            HStack {
                Spacer()
                Button("run.cancel", action: abbrechen)
                    .knopf(true)
                    .keyboardShortcut(.defaultAction)
                Button("confirm.go", action: start)
                    .knopf()
                    .disabled(!bereit)
            }
        }
        .padding(28)
        .frame(width: 480)
        .background(Theme.bg)
    }
}

/// Papierkorb eines Ziels ansehen und aufräumen (nur mit passender Markierung, nach Bestätigung).
struct PapierkorbAnsicht: View {
    let auftrag: Auftrag
    let schliessen: () -> Void
    @State private var staende: [Papierkorb.Stand] = []
    @State private var geladen = false
    @State private var wahl: Wahl = .tage30
    @State private var fragen = false
    @State private var arbeitet = false
    @State private var hinweis: String?
    @State private var erreichbar = true
    /// Was der Nutzer im Dialog bestätigt hat; nur das wird gelöscht.
    @State private var bestaetigt: [Papierkorb.Stand] = []

    enum Wahl: Hashable { case tage7, tage30, tage90, alle
        var tage: Int? { switch self { case .tage7: 7; case .tage30: 30; case .tage90: 90; case .alle: nil } }
    }

    private func betroffen(_ jetzt: Date = Date()) -> [Papierkorb.Stand] {
        guard let t = wahl.tage else { return staende }
        let grenze = jetzt.addingTimeInterval(-Double(t) * 86_400)
        return staende.filter { $0.datum < grenze }
    }

    private func groesse(_ l: [Papierkorb.Stand]) -> String {
        ByteCountFormatter.string(fromByteCount: l.reduce(0) { $0 + $1.bytes }, countStyle: .file)
    }

    var body: some View {
        let b = betroffen()
        return VStack(alignment: .leading, spacing: 14) {
            AkzentTitel(lead: "trash.lead", accent: "trash.accent", size: 30)
            Text("trash.hint").font(.system(size: 12)).foregroundStyle(Theme.muted)
            Text(auftrag.ziel).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.ink)

            if !geladen {
                ProgressView().controlSize(.small)
            } else if !erreichbar {
                Text("trash.err.unreachable").font(.system(size: 13)).foregroundStyle(Theme.warnung)
            } else if staende.isEmpty {
                Text("trash.empty").font(.system(size: 13)).foregroundStyle(Theme.muted)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(staende) { s in
                            HStack {
                                Text(s.name).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.ink)
                                Spacer()
                                Text("trash.items \(s.eintraege) \(ByteCountFormatter.string(fromByteCount: s.bytes, countStyle: .file))")
                                    .font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.muted)
                            }
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            Rectangle().fill(Theme.line.opacity(0.5)).frame(height: 0.5)
                        }
                    }
                }
                .frame(minHeight: 80, maxHeight: 220)
                .background(RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.surface))
                .overlay(RoundedRectangle(cornerRadius: Theme.radius).stroke(Theme.line, lineWidth: 1))
                Text("trash.total \(staende.count) \(groesse(staende))")
                    .font(.system(size: 11, weight: .medium, design: .monospaced)).foregroundStyle(Theme.ink)

                HStack {
                    Text("trash.older").font(.system(size: 12)).foregroundStyle(Theme.muted)
                    Picker("", selection: $wahl) {
                        Text("trash.d7").tag(Wahl.tage7)
                        Text("trash.d30").tag(Wahl.tage30)
                        Text("trash.d90").tag(Wahl.tage90)
                        Text("trash.all").tag(Wahl.alle)
                    }
                    .pickerStyle(.menu).labelsHidden().frame(width: 140)
                }
            }

            if let h = hinweis {
                Text(h).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.warnung)
            }

            HStack {
                Spacer()
                Button("trash.close", action: schliessen)
                    .knopf(true)
                    .keyboardShortcut(.defaultAction)
                    .disabled(arbeitet)
                Button("trash.clean") {
                    if b.isEmpty { hinweis = tr("trash.nothing") } else { hinweis = nil; bestaetigt = b; fragen = true }
                }
                .knopf()
                .disabled(!geladen || staende.isEmpty || arbeitet)
            }
        }
        .padding(28)
        .frame(width: 520)
        .background(Theme.bg)
        .task { await laden() }
        .confirmationDialog(Text("trash.confirm.title"), isPresented: $fragen, titleVisibility: .visible) {
            Button("trash.confirm.go", role: .destructive) { Task { await aufraeumen() } }
            Button("run.cancel", role: .cancel) {}
        } message: {
            Text("trash.confirm.msg \(bestaetigt.count) \(groesse(bestaetigt))")
        }
    }

    private func laden() async {
        let ziel = auftrag.ziel
        let (liste, da) = await Task.detached { (Papierkorb.auflisten(ziel: ziel), Papierkorb.zielErreichbar(ziel)) }.value
        staende = liste
        erreichbar = da
        geladen = true
    }

    private func aufraeumen() async {
        // Endgültiges Löschen ist ein verändernder Lauf: app-weite Sperre wie alle anderen (auch gegen ein Update
        // mitten im Löschen). Sie gehört dieser Funktion und bleibt bis zum Ende, auch wenn das Blatt zugeht.
        let sperre = AktionsSperrenHalter()
        guard sperre.nehmen(grund: "Ordnerwerk Papierkorb") else { hinweis = AktionsSperrenHalter.meldung; return }
        defer { sperre.freigeben() }
        arbeitet = true
        defer { arbeitet = false }
        let ziel = auftrag.ziel, id = auftrag.id, tage = wahl.tage
        let namen = Set(bestaetigt.map(\.name))
        let r = await Task.detached { Result { try Papierkorb.aufraeumen(ziel: ziel, auftragsID: id, aelterAlsTage: tage, nurNamen: namen) } }.value
        switch r {
        case .success(let e):
            var t = tr("trash.done \(e.geloescht) \(ByteCountFormatter.string(fromByteCount: e.bytes, countStyle: .file))")
            if !e.fehler.isEmpty { t += "\n" + tr("trash.err.failed") + " " + e.fehler.joined(separator: "; ") }
            hinweis = t
        case .failure(let f):
            switch f as? Papierkorb.Fehler {
            case .markierungFehlt: hinweis = tr("trash.err.marker")
            case .zielGesperrt: hinweis = tr("trash.err.target")
            case .pfadUngueltig: hinweis = tr("trash.err.path")
            case .keinOrdner, nil: hinweis = tr("trash.empty")
            }
        }
        await laden()
    }
}
