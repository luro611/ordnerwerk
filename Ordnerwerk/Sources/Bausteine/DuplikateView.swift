import SwiftUI
import AppKit
import QuickLookThumbnailing
import UniformTypeIdentifiers

/// Baustein „Duplikate finden“.
struct DuplikateView: View {
    @State private var s = DuplikateSteuerung()

    var body: some View {
        if s.wurzel == nil && !s.laeuft {
            Leerzustand(symbol: Baustein.duplikate.symbol, lead: "dup.lead", accent: "dup.accent", intro: "dup.intro") {
                Button("dup.choose") { waehlen() }.knopf(true).keyboardShortcut("o", modifiers: .command)
            }
        } else { seite }
    }

    private func waehlen() {
        if let u = ordnerWaehlen() { Task { _ = await Zugriff.bereitMachen(u.path); s.suchen(in: u) } }
    }

    private var seite: some View {
        VStack(alignment: .leading, spacing: 0) {
            kopf
                .alert(Text("dup.ask.title"), isPresented: Binding(get: { s.vorschlagFrage != nil }, set: { if !$0 { s.vorschlagVerwerfen() } })) {
                    Button("dup.ask.go") {
                        // Erst im nächsten Durchlauf: Die Bestätigung zum Papierkorb ist ein eigenes Fenster.
                        let art = s.vorschlagFrage
                        s.vorschlagVerwerfen()
                        if let art { Task { @MainActor in s.vorschlagErsetzen(art) } }
                    }
                    Button("run.cancel", role: .cancel) { s.vorschlagVerwerfen() }
                } message: {
                    Text("dup.ask.text")
                }
            Divider()
            inhalt
            if s.zustand == .fertig, !s.gruppen.isEmpty {
                Divider()
                fuss
            }
        }
        .alert(Text("dup.confirm.title"), isPresented: Binding(get: { s.anfrage != nil }, set: { if !$0 { s.anfrageVerwerfen() } })) {
            Button("dup.confirm.go", role: .destructive) { s.bestaetigen() }
            Button("run.cancel", role: .cancel) { s.anfrageVerwerfen() }
        } message: {
            if let p = s.anfrage {
                Text("dup.confirm.text \(p.anzahl) \(Anzeige.bytes(p.bytes)) \(p.anzahlGruppen)")
            }
        }
    }

    private var kopf: some View {
        VStack(alignment: .leading, spacing: 0) {
            SeitenTitel(symbol: Baustein.duplikate.symbol, lead: "dup.lead", accent: "dup.accent", intro: "dup.intro") {
                if s.laeuft && s.anfrage == nil {
                    Button("run.cancel") { s.abbrechen() }.knopf()
                }
                Button("dup.choose") { waehlen() }.knopf(true).disabled(s.laeuft).keyboardShortcut("o", modifiers: .command)
            }
            if let w = s.wurzel {
                PfadAnzeige(pfad: w.path).padding(.horizontal, 24).padding(.bottom, 12)
            }
        }
    }

    @ViewBuilder private var inhalt: some View {
        if let m = s.meldung {
            hinweis(Text(verbatim: m), farbe: Theme.warnung)
        }
        if s.laeuft {
            VStack(alignment: .leading, spacing: 10) {
                ProgressView().controlSize(.small)
                if let f = s.fortschritt {
                    switch f.phase {
                    case .suchen: Text("dup.progress.search \(f.erledigt)")
                    case .vergleichen: Text("dup.progress.compare \(f.erledigt) \(f.gesamt)")
                    }
                } else { Text("dup.progress.start") }
            }
            .font(.system(size: 13)).foregroundStyle(Theme.muted)
            .padding(28)
            Spacer()
        } else if let e = s.ergebnis {
            if s.abgebrochen { hinweis(Text("dup.cancelled"), farbe: Theme.muted) }
            if let b = s.bericht { berichtZeile(b) }
            if e.gruppen.isEmpty {
                hinweis(Text("dup.none \(e.dateienGesehen)"), farbe: Theme.muted)
                Spacer()
            } else {
                if !s.gruppen.isEmpty {
                    zusammenfassung
                    Divider()
                }
                leiste
                Divider()
                if s.gruppen.isEmpty {
                    hinweis(Text("dup.samename.none"), farbe: Theme.muted)
                    Spacer()
                } else if s.ansicht == .ordner { ordnerListe } else { gruppenListe }
            }
        } else {
            if s.abgebrochen { hinweis(Text("dup.cancelled"), farbe: Theme.muted) }
            Spacer()
        }
    }

    private func hinweis(_ t: Text, farbe: Color) -> some View {
        t.font(.system(size: 13)).foregroundStyle(farbe)
            .padding(.horizontal, 28).padding(.top, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Der klare Satz oben und der große Knopf.
    private var zusammenfassung: some View {
        let summe = s.vorschlagSumme
        return HStack(alignment: .center, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text("dup.headline \(summe.anzahl) \(Anzeige.bytes(summe.bytes))")
                    .font(Font.title2.weight(.semibold)).foregroundStyle(Theme.ink)
                Text("dup.headline.sub").font(.system(size: 12)).foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 8)
            Button("dup.apply") { s.vorschlagAnfordern(.uebernehmen) }
                .knopf(true)
                .controlSize(.large)
                .disabled(s.laeuft || summe.anzahl == 0)
                .help(Text("dup.apply.help"))
        }
        .padding(.horizontal, 28).padding(.vertical, 16)
    }

    /// „Nur bei gleichem Namen“, Umschalter Ordner/Einzeln, Mindestgröße, Ein-/Ausklappen.
    private var leiste: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Toggle("dup.samename", isOn: Binding(get: { s.nurGleicheNamen }, set: { s.nurGleicheNamen = $0 }))
                    .toggleStyle(.switch).controlSize(.small)
                    .help(Text("dup.samename.help"))
                    .disabled(s.laeuft)
                if s.ausgeblendeteBloecke > 0 {
                    Text("dup.samename.hidden \(s.ausgeblendeteBloecke)").font(.callout).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 12) {
                LuroUmschalter(auswahl: Binding(get: { s.ansicht }, set: { s.ansicht = $0 }),
                               optionen: [(wert: DuplikateSteuerung.Ansicht.ordner, titel: LocalizedStringKey("dup.view.folders")),
                                          (wert: DuplikateSteuerung.Ansicht.gruppen, titel: LocalizedStringKey("dup.view.files"))])
                    .frame(maxWidth: 260, alignment: .leading).fixedSize()
                if s.ansicht == .gruppen {
                    Text("dup.minsize").font(.system(size: 12)).foregroundStyle(Theme.muted)
                    Picker("", selection: Binding(get: { s.mindestgroesse }, set: { s.mindestgroesse = $0 })) {
                        Text("dup.min.all").tag(Int64(0))
                        ForEach([Int64(1_000_000), 10_000_000, 100_000_000], id: \.self) { n in
                            Text(verbatim: Anzeige.bytes(n)).tag(n)
                        }
                    }
                    .pickerStyle(.menu).labelsHidden().frame(width: 100)
                    Spacer(minLength: 8)
                    Button("dup.collapse") { s.alleEinklappen() }.knopf()
                    Button("dup.expand") { s.alleAusklappen() }.knopf()
                } else {
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(.horizontal, 28).padding(.vertical, 10)
    }

    private var ordnerListe: some View {
        Group {
            if s.ordnerPaare.isEmpty {
                hinweis(Text("dup.pairs.empty"), farbe: Theme.muted)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        Text("dup.pairs.hint").font(.system(size: 12)).foregroundStyle(Theme.muted)
                            .padding(.horizontal, 28).padding(.vertical, 10)
                        ForEach(s.ordnerPaare) { p in
                            PaarZeile(paar: p, wurzel: s.wurzel?.path, s: s)
                            Divider()
                        }
                    }
                }
            }
        }
    }

    private var gruppenListe: some View {
        let sichtbar = s.sichtbareGruppen
        return VStack(alignment: .leading, spacing: 0) {
            if let p = s.paarFilter {
                HStack(spacing: 10) {
                    Text("dup.filter.pair \(DuplikateAnsicht.relativ(p.a, zu: s.wurzel?.path)) \(DuplikateAnsicht.relativ(p.b, zu: s.wurzel?.path))")
                        .font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.muted).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 8)
                    Button("dup.filter.clear") { s.paarFilterLoeschen() }.knopf()
                }
                .padding(.horizontal, 28).padding(.vertical, 8)
                Divider()
            }
            if sichtbar.isEmpty {
                hinweis(Text("dup.list.empty"), farbe: Theme.muted)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(sichtbar) { g in
                            GruppenZeile(gruppe: g, s: s)
                        }
                    }
                    .padding(.horizontal, 20).padding(.vertical, 14)
                }
            }
        }
    }

    private func berichtZeile(_ b: DuplikatPapierkorb.Ergebnis) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("dup.report \(b.verschoben.count) \(Anzeige.bytes(b.bytes))")
                .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
            if !b.uebersprungen.isEmpty {
                Text("dup.report.skipped \(b.uebersprungen.count)")
                    .font(.system(size: 12)).foregroundStyle(Theme.warnung)
            }
        }
        .padding(.horizontal, 28).padding(.top, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var fuss: some View {
        HStack(spacing: 10) {
            Button("dup.default") { s.vorschlagAnfordern(.nurWaehlen) }.knopf()
            Button("dup.clear") { s.nichtsWaehlen() }.knopf()
            Spacer(minLength: 8)
            if s.ausgeblendetMarkiert > 0 {
                Text("dup.hidden \(s.ausgeblendetMarkiert)")
                    .font(.system(size: 12)).foregroundStyle(Theme.warnung).lineLimit(2)
            }
            Text("dup.marked \(s.markierteAnzahl) \(Anzeige.bytes(s.markierteBytes))")
                .font(.system(size: 12)).foregroundStyle(Theme.muted).lineLimit(1)
            Button("dup.trash") { s.vorbereiten() }
                .knopf(true)
                .disabled(s.markierteAnzahl == 0 || s.laeuft)
        }
        .padding(.horizontal, 28).padding(.vertical, 12)
        .background(Theme.surface)
    }

    private func ordnerWaehlen() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        return panel.runModal() == .OK ? panel.url : nil
    }
}

/// Ein Ordnerpaar: „Ordner A und Ordner B teilen N Dateien“.
private struct PaarZeile: View {
    let paar: DuplikateAnsicht.OrdnerPaar
    let wurzel: String?
    let s: DuplikateSteuerung

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "folder.fill.badge.plus").foregroundStyle(Theme.accent).font(.system(size: 18))
            VStack(alignment: .leading, spacing: 3) {
                Text("dup.pair \(DuplikateAnsicht.relativ(paar.a, zu: wurzel)) \(DuplikateAnsicht.relativ(paar.b, zu: wurzel)) \(paar.anzahl)")
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text("dup.pair.size \(Anzeige.bytes(paar.bytes))")
                    .font(.system(size: 12)).foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 8)
            Button { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: paar.a), URL(fileURLWithPath: paar.b)]) } label: {
                Image(systemName: "magnifyingglass")
            }
            .buttonStyle(.plain).foregroundStyle(Theme.muted).help(Text("dup.finder"))
            Button("dup.pair.show") { s.zeigeGruppen(von: paar) }.knopf()
        }
        .padding(.horizontal, 28).padding(.vertical, 12)
    }
}

/// Ein Block mit gleichem Inhalt als eigener Kasten: je Datei der ganze Name, darunter der Ordner,
/// und ob sie bleibt oder in den Papierkorb kommt.
private struct GruppenZeile: View {
    let gruppe: Duplikate.Gruppe
    let s: DuplikateSteuerung

    var body: some View {
        let eingeklappt = s.istEingeklappt(gruppe.id)
        let abweichend = DuplikateAnsicht.abweichendeNamen(gruppe)
        let layout = s.layoutPfade
        VStack(alignment: .leading, spacing: 0) {
            kopf(eingeklappt: eingeklappt, abweichend: !abweichend.isEmpty)
            if gruppe.dateien.contains(where: { layout.contains($0.pfad) }) {
                Label("dup.layout.warn", systemImage: "exclamationmark.triangle.fill")
                    .symbolRenderingMode(.multicolor)
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14).padding(.bottom, 10)
            }
            if !eingeklappt {
                ForEach(gruppe.dateien, id: \.pfad) { d in
                    Divider()
                    kopie(d, anders: abweichend.contains(d.pfad), imLayout: layout.contains(d.pfad))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.line, lineWidth: 1))
    }

    private func kopf(eingeklappt: Bool, abweichend: Bool) -> some View {
        Button { s.einklappenUmschalten(gruppe.id) } label: {
            HStack(spacing: 12) {
                Image(systemName: eingeklappt ? "chevron.right" : "chevron.down")
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.muted).frame(width: 12)
                VorschauBild(pfad: gruppe.dateien[0].pfad)
                VStack(alignment: .leading, spacing: 3) {
                    Text("dup.block \(gruppe.dateien.count)").font(.headline)
                    HStack(spacing: 8) {
                        Text("dup.block.size \(Anzeige.bytes(gruppe.groesse))").font(.callout).foregroundStyle(.secondary)
                        if gruppe.ausgeblendet > 0 {
                            Text("dup.block.hidden \(gruppe.ausgeblendet)").font(.callout).foregroundStyle(.secondary)
                        }
                        if abweichend { Gelb { Text("dup.othername").font(.callout.weight(.medium)) } }
                    }
                    if eingeklappt {
                        Text(verbatim: (gruppe.dateien[0].pfad as NSString).lastPathComponent)
                            .font(.callout).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
            }
            .padding(14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func kopie(_ d: Duplikate.Datei, anders: Bool, imLayout: Bool) -> some View {
        let markiert = s.istMarkiert(gruppe.id, d.pfad)
        let ordner = DuplikateAnsicht.relativ(DuplikateAnsicht.ordner(von: d.pfad), zu: s.wurzel?.path)
        let name = Text(verbatim: (d.pfad as NSString).lastPathComponent)
            .font(.title3.weight(.medium))
            .foregroundStyle(markiert ? Theme.muted : Theme.ink)
        return HStack(alignment: .top, spacing: 10) {
            Button { s.umschalten(gruppe.id, d.pfad) } label: {
                Image(systemName: markiert ? "trash.square.fill" : "checkmark.square.fill")
                    .font(.title3)
                    .foregroundStyle(markiert ? Theme.accent : Theme.muted)
            }
            .buttonStyle(.plain)
            .disabled(!s.darfMarkieren(gruppe.id, d.pfad))
            .help(Text("dup.toggle.help"))
            VStack(alignment: .leading, spacing: 3) {
                Group {
                    if anders { Gelb { name } } else { name }
                }
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                Label { Text(verbatim: ordner) } icon: { Image(systemName: "folder") }
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(Text(verbatim: d.pfad))
                HStack(spacing: 8) {
                    Text(markiert ? "dup.trashed" : "dup.stays")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(markiert ? Theme.accent : Theme.ink)
                    Text(d.datum.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption).foregroundStyle(.secondary)
                    if imLayout { Text("dup.layout.badge").font(.caption.weight(.medium)).foregroundStyle(.orange) }
                }
            }
            Spacer(minLength: 8)
            Button { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: d.pfad)]) } label: {
                Image(systemName: "magnifyingglass")
            }
            .buttonStyle(.plain).foregroundStyle(Theme.muted).help(Text("dup.finder"))
            if markiert {
                Button("dup.keep") { s.nurBehalten(gruppe.id, d.pfad) }.knopf()
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
    }
}

/// Gelb hinterlegt (wie ein Textmarker), in Hell und Dunkel lesbar.
private struct Gelb<Inhalt: View>: View {
    @ViewBuilder var inhalt: () -> Inhalt
    var body: some View {
        inhalt()
            .padding(.horizontal, 4)
            .background(RoundedRectangle(cornerRadius: 4).fill(Color.yellow.opacity(0.32)))
    }
}

/// Kleines Vorschaubild, nur bei Bildern. Wird im Hintergrund über QuickLook geladen und blockiert nichts.
private struct VorschauBild: View {
    let pfad: String
    @State private var bild: NSImage?
    private static let kante: CGFloat = 40

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.soft)
            if let bild {
                Image(nsImage: bild).resizable().scaledToFill()
            } else {
                Image(systemName: Self.istBild(pfad) ? "photo" : "doc")
                    .foregroundStyle(Theme.muted).font(.system(size: 15))
            }
        }
        .frame(width: Self.kante, height: Self.kante)
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
        .overlay(RoundedRectangle(cornerRadius: Theme.radius).stroke(Theme.line, lineWidth: 1))
        .task(id: pfad) {
            bild = nil
            guard Self.istBild(pfad) else { return }
            let anfrage = QLThumbnailGenerator.Request(fileAt: URL(fileURLWithPath: pfad),
                                                       size: CGSize(width: Self.kante, height: Self.kante),
                                                       scale: NSScreen.main?.backingScaleFactor ?? 2,
                                                       representationTypes: .thumbnail)
            if let r = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: anfrage) {
                bild = r.nsImage
            }
        }
    }

    static func istBild(_ pfad: String) -> Bool {
        UTType(filenameExtension: (pfad as NSString).pathExtension)?.conforms(to: .image) ?? false
    }
}
