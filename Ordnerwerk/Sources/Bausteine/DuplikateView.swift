import SwiftUI
import AppKit
import QuickLookThumbnailing
import UniformTypeIdentifiers

/// Baustein „Duplikate finden“.
struct DuplikateView: View {
    @State private var s = DuplikateSteuerung()

    var body: some View {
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
            Rectangle().fill(Theme.line).frame(height: 1)
            inhalt
            if s.zustand == .fertig, let e = s.ergebnis, !e.gruppen.isEmpty {
                Rectangle().fill(Theme.line).frame(height: 1)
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
        VStack(alignment: .leading, spacing: 10) {
            Eyebrow("nav.duplikate")
            AkzentTitel(lead: "dup.lead", accent: "dup.accent", size: 34)
            Text("dup.intro").font(AppFont.text(13)).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button("dup.choose") { if let u = ordnerWaehlen() { Task { _ = await Zugriff.bereitMachen(u.path); s.suchen(in: u) } } }
                    .buttonStyle(LuroKnopfStil(primaer: s.wurzel == nil)).disabled(s.laeuft)
                if s.laeuft && s.anfrage == nil {
                    Button("run.cancel") { s.abbrechen() }.buttonStyle(LuroKnopfStil())
                }
                if let w = s.wurzel {
                    Text(w.path).font(AppFont.mono(11)).foregroundStyle(Theme.muted)
                        .lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 28).padding(.vertical, 22)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var inhalt: some View {
        if let m = s.meldung {
            hinweis(Text(verbatim: m), farbe: Theme.accentStrong)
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
            .font(AppFont.text(13)).foregroundStyle(Theme.muted)
            .padding(28)
            Spacer()
        } else if let e = s.ergebnis {
            if s.abgebrochen { hinweis(Text("dup.cancelled"), farbe: Theme.muted) }
            if let b = s.bericht { berichtZeile(b) }
            if e.gruppen.isEmpty {
                hinweis(Text("dup.none \(e.dateienGesehen)"), farbe: Theme.muted)
                Spacer()
            } else {
                zusammenfassung(e)
                Rectangle().fill(Theme.line).frame(height: 1)
                leiste
                Rectangle().fill(Theme.line).frame(height: 1)
                if s.ansicht == .ordner { ordnerListe } else { gruppenListe }
            }
        } else {
            if s.abgebrochen { hinweis(Text("dup.cancelled"), farbe: Theme.muted) }
            Spacer()
        }
    }

    private func hinweis(_ t: Text, farbe: Color) -> some View {
        t.font(AppFont.text(13)).foregroundStyle(farbe)
            .padding(.horizontal, 28).padding(.top, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Der klare Satz oben und der große Knopf.
    private func zusammenfassung(_ e: Duplikate.Ergebnis) -> some View {
        HStack(alignment: .center, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text("dup.headline \(DuplikateAnsicht.ueberzaehlige(e.gruppen)) \(Anzeige.bytes(e.ersparnis))")
                    .font(AppFont.serif(24)).foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text("dup.headline.sub").font(AppFont.text(12)).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button("dup.apply") { s.vorschlagAnfordern(.uebernehmen) }
                .buttonStyle(LuroKnopfStil(primaer: true))
                .controlSize(.large)
                .disabled(s.laeuft)
                .help(Text("dup.apply.help"))
        }
        .padding(.horizontal, 28).padding(.vertical, 16)
    }

    /// Umschalter Ordner/Einzeln, Mindestgröße, Ein-/Ausklappen.
    private var leiste: some View {
        HStack(spacing: 12) {
            LuroUmschalter(auswahl: Binding(get: { s.ansicht }, set: { s.ansicht = $0 }),
                           optionen: [(wert: DuplikateSteuerung.Ansicht.ordner, titel: LocalizedStringKey("dup.view.folders")),
                                      (wert: DuplikateSteuerung.Ansicht.gruppen, titel: LocalizedStringKey("dup.view.files"))])
                .frame(width: 220, height: 28)
            if s.ansicht == .gruppen {
                Text("dup.minsize").font(AppFont.text(12)).foregroundStyle(Theme.muted)
                Picker("", selection: Binding(get: { s.mindestgroesse }, set: { s.mindestgroesse = $0 })) {
                    Text("dup.min.all").tag(Int64(0))
                    ForEach([Int64(1_000_000), 10_000_000, 100_000_000], id: \.self) { n in
                        Text(verbatim: Anzeige.bytes(n)).tag(n)
                    }
                }
                .pickerStyle(.menu).labelsHidden().frame(width: 100)
                Spacer(minLength: 8)
                Button("dup.collapse") { s.alleEinklappen() }.buttonStyle(LuroKnopfStil())
                Button("dup.expand") { s.alleAusklappen() }.buttonStyle(LuroKnopfStil())
            } else {
                Spacer(minLength: 0)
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
                        Text("dup.pairs.hint").font(AppFont.text(12)).foregroundStyle(Theme.muted)
                            .padding(.horizontal, 28).padding(.vertical, 10)
                        ForEach(s.ordnerPaare) { p in
                            PaarZeile(paar: p, wurzel: s.wurzel?.path, s: s)
                            Rectangle().fill(Theme.line).frame(height: 1)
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
                        .font(AppFont.mono(11)).foregroundStyle(Theme.muted).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 8)
                    Button("dup.filter.clear") { s.paarFilterLoeschen() }.buttonStyle(LuroKnopfStil())
                }
                .padding(.horizontal, 28).padding(.vertical, 8)
                Rectangle().fill(Theme.line).frame(height: 1)
            }
            if sichtbar.isEmpty {
                hinweis(Text("dup.list.empty"), farbe: Theme.muted)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(sichtbar) { g in
                            GruppenZeile(gruppe: g, s: s)
                            Rectangle().fill(Theme.line).frame(height: 1)
                        }
                    }
                }
            }
        }
    }

    private func berichtZeile(_ b: DuplikatPapierkorb.Ergebnis) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("dup.report \(b.verschoben.count) \(Anzeige.bytes(b.bytes))")
                .font(AppFont.text(13, weight: .medium)).foregroundStyle(Theme.ink)
            if !b.uebersprungen.isEmpty {
                Text("dup.report.skipped \(b.uebersprungen.count)")
                    .font(AppFont.text(12)).foregroundStyle(Theme.accentStrong)
            }
        }
        .padding(.horizontal, 28).padding(.top, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var fuss: some View {
        HStack(spacing: 10) {
            Button("dup.default") { s.vorschlagAnfordern(.nurWaehlen) }.buttonStyle(LuroKnopfStil())
            Button("dup.clear") { s.nichtsWaehlen() }.buttonStyle(LuroKnopfStil())
            Spacer(minLength: 8)
            if s.ausgeblendetMarkiert > 0 {
                Text("dup.hidden \(s.ausgeblendetMarkiert)")
                    .font(AppFont.text(12)).foregroundStyle(Theme.accentStrong).lineLimit(2)
            }
            Text("dup.marked \(s.markierteAnzahl) \(Anzeige.bytes(s.markierteBytes))")
                .font(AppFont.text(12)).foregroundStyle(Theme.muted).lineLimit(1)
            Button("dup.trash") { s.vorbereiten() }
                .buttonStyle(LuroKnopfStil(primaer: true))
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
                    .font(AppFont.text(13, weight: .medium)).foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text("dup.pair.size \(Anzeige.bytes(paar.bytes))")
                    .font(AppFont.text(12)).foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 8)
            Button { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: paar.a), URL(fileURLWithPath: paar.b)]) } label: {
                Image(systemName: "magnifyingglass")
            }
            .buttonStyle(.plain).foregroundStyle(Theme.muted).help(Text("dup.finder"))
            Button("dup.pair.show") { s.zeigeGruppen(von: paar) }.buttonStyle(LuroKnopfStil())
        }
        .padding(.horizontal, 28).padding(.vertical, 12)
    }
}

/// Eine Gruppe gleicher Dateien: Vorschau (bei Bildern), Dateiname, je Kopie „bleibt“ oder „kommt in den Papierkorb“.
private struct GruppenZeile: View {
    let gruppe: Duplikate.Gruppe
    let s: DuplikateSteuerung

    var body: some View {
        let eingeklappt = s.istEingeklappt(gruppe.id)
        let kurz = DuplikateAnsicht.kuerzen(gruppe.dateien.map(\.pfad))
        VStack(alignment: .leading, spacing: 8) {
            Button { s.einklappenUmschalten(gruppe.id) } label: {
                HStack(spacing: 12) {
                    Image(systemName: eingeklappt ? "chevron.right" : "chevron.down")
                        .font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.muted).frame(width: 12)
                    VorschauBild(pfad: gruppe.dateien[0].pfad)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: (gruppe.dateien[0].pfad as NSString).lastPathComponent)
                            .font(AppFont.text(13, weight: .medium)).foregroundStyle(Theme.ink)
                            .lineLimit(1).truncationMode(.middle)
                        HStack(spacing: 8) {
                            Text(Anzeige.bytes(gruppe.groesse)).font(AppFont.mono(11, medium: true)).foregroundStyle(Theme.ink)
                            Text("dup.group \(gruppe.dateien.count) \(Anzeige.bytes(gruppe.ersparnis))")
                                .font(AppFont.text(12)).foregroundStyle(Theme.muted)
                        }
                    }
                    Spacer(minLength: 8)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if !eingeklappt {
                ForEach(Array(gruppe.dateien.enumerated()), id: \.element.pfad) { i, d in
                    kopie(d, kurz: kurz[i])
                }
            }
        }
        .padding(.horizontal, 28).padding(.vertical, 10)
    }

    private func kopie(_ d: Duplikate.Datei, kurz: String) -> some View {
        let markiert = s.istMarkiert(gruppe.id, d.pfad)
        return HStack(spacing: 10) {
            Button { s.umschalten(gruppe.id, d.pfad) } label: {
                Image(systemName: markiert ? "trash.square.fill" : "checkmark.square.fill")
                    .foregroundStyle(markiert ? Theme.accent : Theme.muted)
            }
            .buttonStyle(.plain)
            .disabled(!s.darfMarkieren(gruppe.id, d.pfad))
            .help(Text("dup.toggle.help"))
            Text(markiert ? "dup.trashed" : "dup.stays")
                .font(AppFont.label(12, weight: .semibold))
                .foregroundStyle(markiert ? Theme.accent : Theme.ink)
                .lineLimit(1).frame(width: 170, alignment: .leading)
            Text(verbatim: kurz).font(AppFont.mono(11)).foregroundStyle(markiert ? Theme.muted : Theme.ink)
                .lineLimit(1).truncationMode(.middle)
                .help(Text(verbatim: d.pfad))
            Spacer(minLength: 8)
            Text(d.datum.formatted(date: .abbreviated, time: .omitted))
                .font(AppFont.text(11)).foregroundStyle(Theme.muted).lineLimit(1)
            Button { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: d.pfad)]) } label: {
                Image(systemName: "magnifyingglass")
            }
            .buttonStyle(.plain).foregroundStyle(Theme.muted).help(Text("dup.finder"))
            if markiert {
                Button("dup.keep") { s.nurBehalten(gruppe.id, d.pfad) }.buttonStyle(LuroKnopfStil())
            }
        }
        .padding(.leading, 24)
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
