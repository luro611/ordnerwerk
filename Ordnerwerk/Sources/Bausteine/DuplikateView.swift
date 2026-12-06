import SwiftUI
import AppKit

/// Baustein „Duplikate finden“.
struct DuplikateView: View {
    @State private var s = DuplikateSteuerung()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            kopf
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
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(e.gruppen) { g in
                            GruppenZeile(gruppe: g, s: s)
                            Rectangle().fill(Theme.line).frame(height: 1)
                        }
                    }
                }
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

    private func zusammenfassung(_ e: Duplikate.Ergebnis) -> some View {
        HStack(spacing: 8) {
            Text("dup.summary \(e.gruppen.count) \(e.anzahlDateien) \(Anzeige.bytes(e.ersparnis))")
                .font(AppFont.text(13)).foregroundStyle(Theme.ink)
            Spacer()
        }
        .padding(.horizontal, 28).padding(.vertical, 12)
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
            Button("dup.default") { s.standardWaehlen() }.buttonStyle(LuroKnopfStil())
            Button("dup.clear") { s.nichtsWaehlen() }.buttonStyle(LuroKnopfStil())
            Spacer(minLength: 8)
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

/// Eine Gruppe gleicher Dateien: je Kopie ein Häkchen „in den Papierkorb“.
private struct GruppenZeile: View {
    let gruppe: Duplikate.Gruppe
    let s: DuplikateSteuerung

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(Anzeige.bytes(gruppe.groesse)).font(AppFont.mono(12, medium: true)).foregroundStyle(Theme.ink)
                Text("dup.group \(gruppe.dateien.count) \(Anzeige.bytes(gruppe.ersparnis))")
                    .font(AppFont.text(12)).foregroundStyle(Theme.muted)
                Spacer()
            }
            ForEach(gruppe.dateien, id: \.pfad) { d in
                let markiert = s.istMarkiert(gruppe.id, d.pfad)
                HStack(spacing: 10) {
                    Button { s.umschalten(gruppe.id, d.pfad) } label: {
                        Image(systemName: markiert ? "checkmark.square.fill" : "square")
                            .foregroundStyle(markiert ? Theme.accent : Theme.muted)
                    }
                    .buttonStyle(.plain)
                    .disabled(!s.darfMarkieren(gruppe.id, d.pfad))
                    .help(Text("dup.toggle.help"))
                    Text(d.pfad).font(AppFont.mono(11)).foregroundStyle(markiert ? Theme.muted : Theme.ink)
                        .lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 8)
                    Text(d.datum.formatted(date: .abbreviated, time: .omitted))
                        .font(AppFont.text(11)).foregroundStyle(Theme.muted).lineLimit(1)
                    if markiert {
                        Button("dup.keep") { s.nurBehalten(gruppe.id, d.pfad) }
                            .buttonStyle(LuroKnopfStil())
                    } else {
                        Text("dup.kept").font(AppFont.label(12, weight: .semibold)).foregroundStyle(Theme.accent)
                            .lineLimit(1).frame(width: 90, alignment: .trailing)
                    }
                }
            }
        }
        .padding(.horizontal, 28).padding(.vertical, 10)
    }
}
