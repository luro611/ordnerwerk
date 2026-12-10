import SwiftUI
import AppKit

/// Baustein „Komprimieren“: Dateien und Ordner zu einer ZIP-Datei packen.
struct KomprimierenView: View {
    @State private var s = KomprimierenSteuerung()
    @State private var undoFrage = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView { VStack(alignment: .leading, spacing: 0) { kopf; Divider(); inhalt } }
            if let v = s.vorschau, v.anzahl > 0 { Divider(); fuss }
        }
        .alert(Text("kmp.confirm.title"), isPresented: Binding(get: { s.fragtNach }, set: { if !$0 { s.nachfrageVerwerfen() } })) {
            Button("kmp.confirm.go") { s.bestaetigen() }
            Button("run.cancel", role: .cancel) { s.nachfrageVerwerfen() }
        } message: {
            if let v = s.vorschau { Text("kmp.confirm.text \(v.anzahl) \(v.zielPfad)") }
        }
        .alert(Text("kmp.undo.title"), isPresented: $undoFrage) {
            Button("kmp.undo.go") { s.rueckgaengig() }
            Button("run.cancel", role: .cancel) {}
        } message: {
            if let p = s.letztes { Text("kmp.undo.text \(p.ziel)") }
        }
    }

    private var kopf: some View {
        VStack(alignment: .leading, spacing: 12) {
            Eyebrow("nav.komprimieren")
            AkzentTitel(lead: "kmp.lead", accent: "kmp.accent", size: 34)
            Text("kmp.intro").font(.system(size: 13)).foregroundStyle(Theme.muted).frame(maxWidth: 720, alignment: .leading)
            HStack(spacing: 10) {
                Button("kmp.choose.source") { if let u = quellenWaehlen() { s.waehleQuellen(u) } }.knopf(s.quellen.isEmpty)
                Text(verbatim: quellenText).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.muted)
                    .lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
            }
            HStack(spacing: 10) {
                Button("kmp.choose.target") { if let u = ordnerWaehlen() { s.waehleZiel(u) } }.knopf(s.zielBasis == nil && !s.quellen.isEmpty)
                Text(verbatim: s.zielBasis?.path ?? "").font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.muted)
                    .lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
            }
            Toggle("kmp.windows", isOn: Bindable(s).fuerWindows)
            Text("kmp.windows.hint").font(.system(size: 12)).foregroundStyle(Theme.muted).frame(maxWidth: 720, alignment: .leading)
            Toggle("kmp.password", isOn: Bindable(s).mitPasswort)
            if s.mitPasswort {
                VStack(alignment: .leading, spacing: 6) {
                    SecureField("kmp.password.field", text: Bindable(s).passwort).textFieldStyle(.roundedBorder).frame(width: 260)
                    SecureField("kmp.password.repeat", text: Bindable(s).passwort2).textFieldStyle(.roundedBorder).frame(width: 260)
                    Text("kmp.password.hint").font(.system(size: 12)).foregroundStyle(Theme.muted).frame(maxWidth: 720, alignment: .leading)
                }
            }
            Toggle("kmp.split", isOn: Bindable(s).zerlegen)
            if s.zerlegen {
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
        .padding(.horizontal, 28).padding(.vertical, 22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .disabled(s.arbeitet)
    }

    private var quellenText: String {
        switch s.quellen.count {
        case 0: return ""
        case 1: return s.quellen[0].path
        default: return s.quellen.map(\.lastPathComponent).joined(separator: ", ")
        }
    }

    @ViewBuilder private var inhalt: some View {
        if let m = s.meldung { zeile(Text(verbatim: m), Theme.muted) }
        if s.arbeitet {
            VStack(alignment: .leading, spacing: 6) {
                ProgressView()
                Button("run.cancel") { s.abbrechen() }.knopf()
            }.padding(.horizontal, 28).padding(.top, 14)
        }
        if let b = s.bericht { berichtZeile(b) }
        if let m = s.rueckgaengigMeldung { zeile(Text(verbatim: m), Theme.ink) }
        if let p = s.letztes {
            HStack(spacing: 10) {
                Text("kmp.last \(p.anzahl) \(p.datum.formatted(date: .abbreviated, time: .shortened))").font(.system(size: 12)).foregroundStyle(Theme.muted)
                Button("kmp.undo") { undoFrage = true }.knopf().disabled(s.arbeitet)
                Spacer(minLength: 0)
            }.padding(.horizontal, 28).padding(.top, 14)
        }
        if let v = s.vorschau { vorschauZeile(v) }
        if s.passwortUngleich { zeile(Text("kmp.err.pwmismatch"), Theme.warnung) }
        if s.teilungUngueltig { zeile(Text("kmp.err.size"), Theme.warnung) }
    }

    private func berichtZeile(_ b: Komprimieren.Bericht) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            switch b.ausgang {
            case .fertig: Text("kmp.report \(b.protokoll?.anzahl ?? 0) \(Anzeige.bytes(b.zipGroesse))").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
            case .abgebrochen: Text("kmp.report.cancel").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.warnung)
            case .fehler: Text("kmp.report.error").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.warnung)
            }
            if b.nichtZerlegt { Text("kmp.report.small").font(.system(size: 12)).foregroundStyle(Theme.muted) }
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

    private func vorschauZeile(_ v: Komprimieren.Vorschau) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let k = v.konflikt { Text(LocalizedStringKey("kmp.conflict." + k.rawValue)).font(.system(size: 12)).foregroundStyle(Theme.warnung) }
            else {
                Text("kmp.preview \(v.anzahl) \(Anzeige.bytes(v.groesse))").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
                Text(verbatim: v.zielPfad).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.muted).lineLimit(1).truncationMode(.middle)
            }
        }.padding(.horizontal, 28).padding(.top, 14).frame(maxWidth: .infinity, alignment: .leading)
    }

    private var fuss: some View {
        HStack(spacing: 10) {
            Text("kmp.foot").font(.system(size: 12)).foregroundStyle(Theme.muted).lineLimit(1)
            Spacer(minLength: 8)
            Button("kmp.go") { s.nachfragen() }.knopf(true).disabled(!s.kannStarten)
        }.padding(.horizontal, 28).padding(.vertical, 12).background(Theme.surface)
    }

    private func quellenWaehlen() -> [URL]? {
        let p = NSOpenPanel(); p.canChooseFiles = true; p.canChooseDirectories = true; p.allowsMultipleSelection = true
        return p.runModal() == .OK ? p.urls : nil
    }
    private func ordnerWaehlen() -> URL? {
        let p = NSOpenPanel(); p.canChooseFiles = false; p.canChooseDirectories = true; p.canCreateDirectories = true; p.allowsMultipleSelection = false
        return p.runModal() == .OK ? p.url : nil
    }
}
