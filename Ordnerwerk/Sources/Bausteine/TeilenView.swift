import SwiftUI
import AppKit

/// Baustein „Teilen“: große Dateien in Teile zerlegen und Teile wieder zusammenfügen.
struct TeilenView: View {
    @State private var s = TeilenSteuerung()
    @State private var undoFrage = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView { VStack(alignment: .leading, spacing: 0) { kopf; Divider(); inhalt } }
            if s.anzahlFuerBestaetigung > 0 { Divider(); fuss }
        }
        .alert(Text(s.reiter == .teilen ? "tei.confirm.split.title" : "tei.confirm.join.title"),
               isPresented: Binding(get: { s.fragtNach }, set: { if !$0 { s.nachfrageVerwerfen() } })) {
            Button(s.reiter == .teilen ? "tei.confirm.split.go" : "tei.confirm.join.go") { s.bestaetigen() }
            Button("run.cancel", role: .cancel) { s.nachfrageVerwerfen() }
        } message: {
            if s.reiter == .teilen, let v = s.teilenVorschau { Text("tei.confirm.split.text \(v.anzahl) \(v.zielPfad)") }
            if s.reiter == .zusammenfuegen, let v = s.fuegenVorschau { Text("tei.confirm.join.text \(v.anzahl) \(v.zielPfad)") }
        }
        .alert(Text("tei.undo.title"), isPresented: $undoFrage) {
            Button("tei.undo.go") { s.rueckgaengig() }
            Button("run.cancel", role: .cancel) {}
        } message: {
            if let p = s.letztes { Text("tei.undo.text \(p.ziel)") }
        }
    }

    private var kopf: some View {
        VStack(alignment: .leading, spacing: 12) {
            Eyebrow("nav.teilen")
            AkzentTitel(lead: "tei.lead", accent: "tei.accent", size: 34)
            Text("tei.intro").font(.system(size: 13)).foregroundStyle(Theme.muted).frame(maxWidth: 720, alignment: .leading)
            Picker("", selection: Bindable(s).reiter) {
                Text("tei.tab.split").tag(TeilenSteuerung.Reiter.teilen)
                Text("tei.tab.join").tag(TeilenSteuerung.Reiter.zusammenfuegen)
            }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 360)
            if s.reiter == .teilen { teilenKopf } else { fuegenKopf }
            HStack(spacing: 10) {
                Button("tei.choose.target") { if let u = ordnerWaehlen() { s.waehleZiel(u) } }
                    .knopf(s.zielBasis == nil && (s.quelle != nil || s.satz != nil))
                Text(verbatim: s.zielBasis?.path ?? "").font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.muted)
                    .lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 28).padding(.vertical, 22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .disabled(s.arbeitet)
    }

    private var teilenKopf: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Button("tei.choose.file") { if let u = dateiWaehlen() { s.waehleQuelle(u) } }.knopf(s.quelle == nil)
                Text(verbatim: s.quelle?.path ?? "").font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.muted)
                    .lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                Text("tei.size").font(.system(size: 12)).foregroundStyle(Theme.muted)
                TextField("", text: Bindable(s).teilMB).luroFeld().frame(width: 80)
                Text(verbatim: "MB").font(.system(size: 12)).foregroundStyle(Theme.muted)
                ForEach([("100 MB", "100"), ("700 MB", "700"), ("1 GB", "1000"), ("4 GB", "4000")], id: \.1) { l in
                    Button(l.0) { s.teilMB = l.1 }.buttonStyle(.borderless).font(.system(size: 11))
                }
                Spacer(minLength: 0)
            }
        }
    }

    private var fuegenKopf: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Button("tei.choose.parts") { if let u = dateiWaehlen() { s.waehleTeile(u) } }.knopf(s.satz == nil)
                Text(verbatim: s.satz?.name ?? "").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.ink)
                Spacer(minLength: 0)
            }
            Text("tei.join.hint").font(.system(size: 12)).foregroundStyle(Theme.muted).frame(maxWidth: 720, alignment: .leading)
            if let f = s.satzFehler { Text(verbatim: f).font(.system(size: 12)).foregroundStyle(Theme.warnung) }
        }
    }

    @ViewBuilder private var inhalt: some View {
        if let m = s.meldung { zeile(Text(verbatim: m), Theme.muted) }
        if s.arbeitet {
            VStack(alignment: .leading, spacing: 6) {
                ProgressView(value: Double(s.gelesen), total: Double(max(s.gesamtBytes, 1)))
                Button("run.cancel") { s.abbrechen() }.knopf()
            }.padding(.horizontal, 28).padding(.top, 14)
        }
        if let b = s.bericht { berichtZeile(b) }
        if let m = s.rueckgaengigMeldung { zeile(Text(verbatim: m), Theme.ink) }
        if let p = s.letztes {
            HStack(spacing: 10) {
                Text("tei.last \(p.anzahl) \(p.datum.formatted(date: .abbreviated, time: .shortened))").font(.system(size: 12)).foregroundStyle(Theme.muted)
                Button("tei.undo") { undoFrage = true }.knopf().disabled(s.arbeitet)
                Spacer(minLength: 0)
            }.padding(.horizontal, 28).padding(.top, 14)
        }
        if s.reiter == .teilen, let v = s.teilenVorschau { vorschauTeilen(v) }
        if s.reiter == .zusammenfuegen, let v = s.fuegenVorschau { vorschauFuegen(v) }
    }

    private func berichtZeile(_ b: Teilen.Bericht) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            switch b.ausgang {
            case .fertig: Text("tei.report \(b.protokoll?.anzahl ?? 0)").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
            case .abgebrochen: Text("tei.report.cancel").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.warnung)
            case .fehler: Text("tei.report.error").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.warnung)
            case .pruefsummeFalsch: Text("tei.report.sum").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.warnung)
            case .quelleGeaendert: Text("tei.report.changed").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.warnung)
            }
            ForEach(b.hinweise, id: \.self) { Text(verbatim: $0).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.muted) }
            if b.ausgang == .fertig {
                Button("plz.finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: b.zielPfad)]) }
                    .buttonStyle(.borderless).font(.system(size: 12))
            }
        }.padding(.horizontal, 28).padding(.top, 14).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func zeile(_ t: Text, _ farbe: Color) -> some View {
        t.font(.system(size: 13)).foregroundStyle(farbe).padding(.horizontal, 28).padding(.top, 14).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func vorschauTeilen(_ v: Teilen.TeilenVorschau) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let k = v.konflikt { Text(LocalizedStringKey("tei.conflict." + k.rawValue)).font(.system(size: 12)).foregroundStyle(Theme.warnung) }
            else {
                Text("tei.preview.split \(v.anzahl) \(Anzeige.bytes(v.teilGroesse))").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
                Text(verbatim: v.zielPfad).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.muted).lineLimit(1).truncationMode(.middle)
            }
        }.padding(.horizontal, 28).padding(.top, 14).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func vorschauFuegen(_ v: Teilen.FuegenVorschau) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("tei.preview.join \(v.anzahl) \(Anzeige.bytes(v.satz.gesamtGroesse))").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
            Text(verbatim: v.zielPfad).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.muted).lineLimit(1).truncationMode(.middle)
            if let k = v.konflikt { Text(LocalizedStringKey("tei.conflict." + k.rawValue)).font(.system(size: 12)).foregroundStyle(Theme.warnung) }
            ForEach(v.satz.fehlend + v.satz.falscheGroesse, id: \.self) { Text(verbatim: $0).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.warnung) }
            if v.satz.manifest != nil { Text("tei.verified").font(.system(size: 12)).foregroundStyle(Theme.muted) }
        }.padding(.horizontal, 28).padding(.top, 14).frame(maxWidth: .infinity, alignment: .leading)
    }

    private var fuss: some View {
        HStack(spacing: 10) {
            Text("tei.foot").font(.system(size: 12)).foregroundStyle(Theme.muted).lineLimit(1)
            Spacer(minLength: 8)
            Button(s.reiter == .teilen ? "tei.go.split" : "tei.go.join") { s.nachfragen() }.knopf(true).disabled(!s.kannStarten)
        }.padding(.horizontal, 28).padding(.vertical, 12).background(Theme.surface)
    }

    private func dateiWaehlen() -> URL? {
        let p = NSOpenPanel(); p.canChooseFiles = true; p.canChooseDirectories = false; p.allowsMultipleSelection = false
        return p.runModal() == .OK ? p.url : nil
    }
    private func ordnerWaehlen() -> URL? {
        let p = NSOpenPanel(); p.canChooseFiles = false; p.canChooseDirectories = true; p.canCreateDirectories = true; p.allowsMultipleSelection = false
        return p.runModal() == .OK ? p.url : nil
    }
}
