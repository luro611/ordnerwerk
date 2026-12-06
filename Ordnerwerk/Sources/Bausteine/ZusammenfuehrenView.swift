import SwiftUI
import AppKit

/// Baustein „Ordner zusammenführen“.
struct ZusammenfuehrenView: View {
    @State private var s = ZusammenfuehrenSteuerung()
    @State private var undoFrage = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            kopf
            Rectangle().fill(Theme.line).frame(height: 1)
            inhalt
            if let v = s.vorschau, !v.zuege.isEmpty {
                Rectangle().fill(Theme.line).frame(height: 1)
                fuss(v)
            }
        }
        .alert(Text("merge.confirm.title"), isPresented: Binding(get: { s.fragtNach }, set: { if !$0 { s.nachfrageVerwerfen() } })) {
            Button("merge.confirm.go", role: .destructive) { s.bestaetigen() }
            Button("run.cancel", role: .cancel) { s.nachfrageVerwerfen() }
        } message: {
            if let v = s.vorschau {
                Text("merge.confirm.text \(v.zuege.count) \(Anzeige.bytes(v.bytes)) \(v.umbenennungen) \(v.uebersprungen.count)")
            }
        }
        .alert(Text("merge.undo.title"), isPresented: $undoFrage) {
            Button("merge.undo.go") { s.rueckgaengig() }
            Button("run.cancel", role: .cancel) {}
        } message: {
            if let p = s.letztes { Text("merge.undo.text \(p.zuege.count)") }
        }
    }

    // MARK: Kopf mit Einstellungen

    private var kopf: some View {
        VStack(alignment: .leading, spacing: 12) {
            Eyebrow("nav.zusammenfuehren")
            AkzentTitel(lead: "merge.lead", accent: "merge.accent", size: 34)
            Text("merge.intro").font(AppFont.text(13)).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button("merge.choose") { if let u = ordnerWaehlen() { Task { _ = await Zugriff.bereitMachen(u.path); s.waehleOrdner(u) } } }
                    .buttonStyle(LuroKnopfStil(primaer: s.wurzel == nil)).disabled(s.arbeitet)
                pfadText(s.wurzel?.path)
                Spacer(minLength: 0)
            }
            if s.wurzel != nil {
                HStack(spacing: 10) {
                    Text("merge.target").font(AppFont.label(12, weight: .semibold)).foregroundStyle(Theme.muted)
                    Button(s.ziel == nil ? "merge.target.same" : "merge.target.other") { if let u = ordnerWaehlen() { Task { _ = await Zugriff.bereitMachen(u.path); s.waehleZiel(u) } } }
                        .buttonStyle(LuroKnopfStil()).disabled(s.arbeitet)
                    if s.ziel != nil {
                        pfadText(s.ziel?.path)
                        Button("merge.target.reset") { s.waehleZiel(nil) }.buttonStyle(LuroKnopfStil()).disabled(s.arbeitet)
                    }
                    Spacer(minLength: 0)
                }
                HStack(spacing: 16) {
                    Text("merge.rule").font(AppFont.label(12, weight: .semibold)).foregroundStyle(Theme.muted)
                    LuroUmschalter(auswahl: Bindable(s).regel,
                                   optionen: [(Zusammenfuehren.Konfliktregel.umbenennen, "merge.rule.rename"),
                                              (Zusammenfuehren.Konfliktregel.ueberspringen, "merge.rule.skip")])
                        .frame(width: 280)
                    Spacer(minLength: 0)
                }
                HStack(spacing: 20) {
                    Toggle("merge.opt.trash", isOn: Bindable(s).leereOrdnerInPapierkorb)
                    Toggle("merge.opt.hidden", isOn: Bindable(s).versteckte)
                    Spacer(minLength: 0)
                }
                .toggleStyle(.checkbox).font(AppFont.text(12)).foregroundStyle(Theme.ink)
                HStack(spacing: 10) {
                    Button("merge.preview") { s.vorschauErstellen() }
                        .buttonStyle(LuroKnopfStil(primaer: s.vorschau == nil)).disabled(s.arbeitet)
                    if s.arbeitet { ProgressView().controlSize(.small) }
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(.horizontal, 28).padding(.vertical, 22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .disabled(s.arbeitet && s.vorschau != nil)
    }

    private func pfadText(_ p: String?) -> some View {
        Text(p ?? "").font(AppFont.mono(11)).foregroundStyle(Theme.muted).lineLimit(1).truncationMode(.middle)
    }

    // MARK: Inhalt

    @ViewBuilder private var inhalt: some View {
        if let m = s.meldung { zeile(Text(verbatim: m), Theme.accentStrong) }
        if let b = s.bericht { berichtAnsicht(b) }
        if let r = s.rueckgaengigBericht {
            zeile(Text("merge.undone \(r.zurueck) \(r.uebersprungen.count)"), Theme.ink)
        }
        if let p = s.letztes, s.vorschau == nil {
            HStack(spacing: 10) {
                Text("merge.last \(p.zuege.count) \(p.datum.formatted(date: .abbreviated, time: .shortened))")
                    .font(AppFont.text(12)).foregroundStyle(Theme.muted)
                Button("merge.undo") { undoFrage = true }.buttonStyle(LuroKnopfStil()).disabled(s.arbeitet)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 28).padding(.top, 14)
        }
        if let v = s.vorschau, !v.zuege.isEmpty {
            vorschauAnsicht(v)
        } else {
            Spacer()
        }
    }

    private func zeile(_ t: Text, _ farbe: Color) -> some View {
        t.font(AppFont.text(13)).foregroundStyle(farbe)
            .padding(.horizontal, 28).padding(.top, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func berichtAnsicht(_ b: Zusammenfuehren.Bericht) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("merge.report \(b.verschoben) \(Anzeige.bytes(b.bytes)) \(b.ordnerImPapierkorb)")
                .font(AppFont.text(13, weight: .medium)).foregroundStyle(Theme.ink)
            if !b.uebersprungen.isEmpty {
                Text("merge.report.skipped \(b.uebersprungen.count)").font(AppFont.text(12)).foregroundStyle(Theme.accentStrong)
            }
        }
        .padding(.horizontal, 28).padding(.top, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func vorschauAnsicht(_ v: Zusammenfuehren.Vorschau) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                Text("merge.summary \(v.zuege.count) \(Anzeige.bytes(v.bytes)) \(v.umbenennungen)")
                    .font(AppFont.text(13, weight: .medium)).foregroundStyle(Theme.ink)
                if !v.uebersprungen.isEmpty {
                    Text("merge.skipped \(v.anzahl(.nameVorhanden)) \(v.anzahl(.paket)) \(v.anzahl(.anderesVolume)) \(v.anzahl(.symlink) + v.anzahl(.sonderdatei))")
                        .font(AppFont.text(12)).foregroundStyle(Theme.muted)
                }
            }
            .padding(.horizontal, 28).padding(.vertical, 12)
            Rectangle().fill(Theme.line).frame(height: 1)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(v.zuege) { z in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(relativ(z.von, v.wurzel)).font(AppFont.mono(11)).foregroundStyle(Theme.muted)
                                .lineLimit(1).truncationMode(.middle)
                            HStack(spacing: 6) {
                                Text("→").font(AppFont.mono(11)).foregroundStyle(Theme.accent)
                                Text(relativ(z.nach, v.ziel)).font(AppFont.mono(11))
                                    .foregroundStyle(z.umbenannt ? Theme.accentStrong : Theme.ink)
                                    .lineLimit(1).truncationMode(.middle)
                            }
                        }
                        .padding(.horizontal, 28).padding(.vertical, 5)
                    }
                }
            }
        }
    }

    private func relativ(_ pfad: String, _ basis: String) -> String {
        pfad.hasPrefix(basis + "/") ? String(pfad.dropFirst(basis.count + 1)) : pfad
    }

    private func fuss(_ v: Zusammenfuehren.Vorschau) -> some View {
        HStack(spacing: 10) {
            if v.optionen.leereOrdnerInPapierkorb {
                Text("merge.foot.trash").font(AppFont.text(12)).foregroundStyle(Theme.muted).lineLimit(1)
            }
            Spacer(minLength: 8)
            Button("merge.go") { s.nachfragen() }
                .buttonStyle(LuroKnopfStil(primaer: true)).disabled(s.arbeitet)
        }
        .padding(.horizontal, 28).padding(.vertical, 12)
        .background(Theme.surface)
    }

    private func ordnerWaehlen() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        return panel.runModal() == .OK ? panel.url : nil
    }
}
