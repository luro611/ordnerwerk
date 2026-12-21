import SwiftUI

/// Der Inspektor im Betrachter (⌥⌘I): zeigt die Metadaten der gewählten Datei, gruppiert und durchsuchbar.
/// Alle Werte sind Text (`Text(verbatim:)`), keine Markdown-Auswertung, keine Links.
struct MetadatenInspektor: View {
    @Bindable var steuerung: MetadatenSteuerung
    @State private var offen: Set<MetadatenGruppe> = [.exif, .iptc, .xmp]
    @State private var langeOffen: Set<String> = []

    var body: some View {
        VStack(spacing: 0) {
            kopf
            Divider()
            inhalt.opacity(veraltet ? 0.35 : 1).allowsHitTesting(!veraltet)
        }
        .frame(minWidth: 260, idealWidth: 320, maxWidth: 520, maxHeight: .infinity)
        .background(.background)
    }

    /// Beim Blättern liegt kurz noch die Ansicht der vorigen Datei vor: Sie wird abgeblendet, damit Felder nie unter dem Namen einer
    /// anderen Datei stehen (Kopf, GPS-Hinweis und Kamera erscheinen erst, wenn die neue Datei gelesen ist).
    private var veraltet: Bool {
        guard steuerung.zustand == .laedt, let a = steuerung.ansicht else { return false }
        return a.pfad != steuerung.url?.path
    }

    // MARK: Kopf

    private var kopf: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("meta.titel").font(.headline)
                Spacer()
                if steuerung.zustand == .laedt { ProgressView().controlSize(.small) }
            }
            if let u = steuerung.url {
                Text(verbatim: u.lastPathComponent).font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            if let a = steuerung.ansicht, a.problem == nil, !veraltet { info(a) }
        }
        .padding(12)
    }

    @ViewBuilder private func info(_ a: MetadatenAnsicht) -> some View {
        let kamera = [a.wert(logisch: "make"), a.wert(logisch: "model")].compactMap { $0 }.joined(separator: " ")
        let aufnahme = [a.wert(logisch: "focal"), a.wert(logisch: "fnumber").map { "f/\($0)" }, a.wert(logisch: "iso").map { "ISO \($0)" }]
            .compactMap { $0 }.joined(separator: " · ")
        VStack(alignment: .leading, spacing: 2) {
            if !kamera.isEmpty { Text(verbatim: kamera).font(.callout) }
            if let l = a.wert(logisch: "lens") { Text(verbatim: l).font(.callout).foregroundStyle(.secondary) }
            if !aufnahme.isEmpty { Text(verbatim: aufnahme).font(.callout).foregroundStyle(.secondary) }
            if let d = a.wert(logisch: "datum") { Text(verbatim: d).font(.callout).foregroundStyle(.secondary) }
            if let m = a.feld("Composite:ImageSize")?.wert { Text(verbatim: m).font(.callout).foregroundStyle(.secondary) }
            if a.hatGPS || a.hatGeraeteKennung {
                Label("meta.hinweisOrt", systemImage: "mappin.and.ellipse").font(.caption).foregroundStyle(.secondary).padding(.top, 2)
            }
        }
    }

    // MARK: Inhalt

    @ViewBuilder private var inhalt: some View {
        switch steuerung.zustand {
        case .leer: BetrachterHinweis(symbol: "info.circle", text: "meta.leer")
        case .perlFehlt: BetrachterHinweis(symbol: "exclamationmark.triangle", text: "meta.perlFehlt")
        case .exifToolFehlt: BetrachterHinweis(symbol: "exclamationmark.triangle", text: "meta.exifToolFehlt")
        case .fehler(let t): BetrachterHinweis(symbol: "exclamationmark.triangle", text: "meta.fehler \(t)")
        case .laedt where steuerung.ansicht == nil: Color.clear
        default:
            if let a = steuerung.ansicht {
                if let p = a.problem { problemAnsicht(p) } else { felderAnsicht(a) }
            } else { Color.clear }
        }
    }

    @ViewBuilder private func problemAnsicht(_ p: MetadatenProblem) -> some View {
        switch p {
        case .fehlt: BetrachterHinweis(symbol: "questionmark.folder", text: "meta.fehlt")
        case .ordner: BetrachterHinweis(symbol: "folder", text: "meta.keinBild")
        case .nurCloud: BetrachterHinweis(symbol: "icloud.and.arrow.down", text: "meta.icloud")
        case .exifTool(let t): BetrachterHinweis(symbol: "eye.slash", text: "meta.nichtLesbar \(t)")
        }
    }

    private func felderAnsicht(_ a: MetadatenAnsicht) -> some View {
        let sichtbar = MetadatenAnzeige.sichtbar(a.felder, suche: steuerung.suche, technisch: steuerung.technischZeigen)
        let sucht = !steuerung.suche.trimmingCharacters(in: .whitespaces).isEmpty
        return VStack(spacing: 0) {
            VStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                    TextField("meta.suche", text: $steuerung.suche).textFieldStyle(.plain)
                    if sucht { Text("meta.treffer \(sichtbar.count) \(a.felder.count)").font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                }
                .padding(6).background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
                Picker("", selection: $steuerung.unstimmigkeitenZeigen) {
                    Text("meta.reiter.felder").tag(false)
                    Text("meta.reiter.unstimmig \(a.unstimmigkeiten.count)").tag(true)
                }.pickerStyle(.segmented).labelsHidden()
                HStack {
                    Toggle("meta.technisch", isOn: $steuerung.technischZeigen).toggleStyle(.checkbox)
                    Toggle("meta.roh", isOn: $steuerung.rohZeigen).toggleStyle(.checkbox)
                }.font(.caption)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(a.warnungen, id: \.self) { w in
                        Label { Text("meta.warnung \(w)") } icon: { Image(systemName: "exclamationmark.circle") }
                            .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 12).padding(.vertical, 4)
                    }
                    if steuerung.unstimmigkeitenZeigen { unstimmigkeiten(a) } else { gruppen(sichtbar, sucht: sucht) }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private func gruppen(_ felder: [MetadatenFeld], sucht: Bool) -> some View {
        ForEach(MetadatenAnzeige.gruppiert(felder), id: \.gruppe) { g in
            DisclosureGroup(isExpanded: Binding(
                get: { sucht || offen.contains(g.gruppe) },
                set: { if $0 { offen.insert(g.gruppe) } else { offen.remove(g.gruppe) } })
            ) {
                ForEach(g.felder) { f in zeile(f) }
            } label: {
                HStack {
                    Text(LocalizedStringKey("meta.gruppe.\(g.gruppe.rawValue)")).font(.subheadline.weight(.semibold))
                    Text(verbatim: "\(g.felder.count)").font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 3)
        }
    }

    private func zeile(_ f: MetadatenFeld) -> some View {
        let lang = f.istLang && !langeOffen.contains(f.id)
        let text = lang ? String(f.wert.prefix(MetadatenFeld.kuerzeGrenze)) + "…" : f.wert
        return VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                Text(verbatim: f.name).font(.caption).foregroundStyle(.secondary)
                if f.kopie != nil { Text(verbatim: "(\(f.kopie!))").font(.caption2).foregroundStyle(.tertiary) }
                marken(f)
            }
            Text(verbatim: steuerung.rohZeigen ? (steuerung.roh[f.schluessel]?.wert ?? text) : text)
                .font(.callout).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            if steuerung.rohZeigen, let r = steuerung.roh[f.schluessel], !r.id.isEmpty {
                Text(verbatim: "ID \(r.id) · \(f.schluessel)").font(.system(size: 10, design: .monospaced)).foregroundStyle(.tertiary)
            }
            if f.istLang {
                Button(langeOffen.contains(f.id) ? "meta.weniger" : "meta.mehr") {
                    if langeOffen.contains(f.id) { langeOffen.remove(f.id) } else { langeOffen.insert(f.id) }
                }.buttonStyle(.link).font(.caption)
            }
        }
        .padding(.vertical, 2).padding(.leading, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func marken(_ f: MetadatenFeld) -> some View {
        if f.datenschutz.contains(.location) { Image(systemName: "mappin").font(.caption2).foregroundStyle(.orange).help("meta.marke.ort") }
        if f.datenschutz.contains(.deviceID) { Image(systemName: "number").font(.caption2).foregroundStyle(.orange).help("meta.marke.geraet") }
        if f.datenschutz.contains(.person) { Image(systemName: "person").font(.caption2).foregroundStyle(.orange).help("meta.marke.person") }
        if f.merker.contains(.charsetGuessed) { Image(systemName: "textformat").font(.caption2).foregroundStyle(.orange).help("meta.marke.zeichensatz") }
        if f.merker.contains(.duplicate) { Image(systemName: "square.on.square").font(.caption2).foregroundStyle(.secondary).help("meta.marke.doppelt") }
        if f.merker.contains(.unknown) { Image(systemName: "questionmark").font(.caption2).foregroundStyle(.secondary).help("meta.marke.unbekannt") }
    }

    @ViewBuilder private func unstimmigkeiten(_ a: MetadatenAnsicht) -> some View {
        if a.unstimmigkeiten.isEmpty {
            Text("meta.keineUnstimmig").font(.callout).foregroundStyle(.secondary).padding(12)
        } else {
            ForEach(a.unstimmigkeiten) { u in
                VStack(alignment: .leading, spacing: 3) {
                    Text(LocalizedStringKey("meta.logisch.\(u.logisch)")).font(.subheadline.weight(.semibold))
                    ForEach(u.eintraege, id: \.feld) { e in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(LocalizedStringKey("meta.gruppe.\(MetadatenGruppe(e.quelle).rawValue)")).font(.caption).foregroundStyle(.secondary)
                                .frame(width: 48, alignment: .leading)
                            Text(verbatim: e.wert).font(.callout).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }.padding(.horizontal, 12).padding(.vertical, 6)
                Divider()
            }
        }
    }
}
