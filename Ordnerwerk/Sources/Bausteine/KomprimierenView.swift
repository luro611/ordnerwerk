import SwiftUI
import AppKit

/// Baustein „Komprimieren“: Dateien und Ordner zu einer ZIP-Datei packen.
struct KomprimierenView: View {
    @State private var s = KomprimierenSteuerung.shared
    @State private var undoFrage = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView { VStack(alignment: .leading, spacing: 0) { kopf; Divider(); inhalt } }
            if let v = s.vorschau, v.anzahl > 0 { Divider(); fuss }
        }
        .onDisappear { s.seiteVerlassen() }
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
        VStack(alignment: .leading, spacing: 0) {
            SeitenTitel(symbol: Baustein.komprimieren.symbol, lead: "kmp.lead", accent: "kmp.accent", intro: "kmp.intro")
            VStack(alignment: .leading, spacing: 16) {
                Abschnitt {
                    AuswahlZeile(knopf: "kmp.choose.source", pfad: quellenText, symbol: "doc.on.doc", hervorgehoben: s.quellen.isEmpty) {
                        if let u = quellenWaehlen() { s.waehleQuellen(u) }
                    }
                    Divider()
                    HStack(spacing: 12) {
                        AuswahlZeile(knopf: "kmp.choose.other", pfad: s.zielBasis?.path, platzhalter: "kmp.target.same") {
                            if let u = ordnerWaehlen() { s.waehleZiel(u) }
                        }
                        if s.zielBasis != nil {
                            Button { s.zielZuruecksetzen() } label: { Image(systemName: "xmark.circle.fill") }
                                .buttonStyle(.borderless).help("kmp.target.reset").accessibilityLabel("kmp.target.reset")
                        }
                    }
                    Divider()
                    HStack(spacing: 8) {
                        Text("kmp.name").foregroundStyle(.secondary)
                        TextField("", text: Bindable(s).archivName,
                                  prompt: s.quellen.isEmpty ? Text("kmp.name.hint") : Text(verbatim: Komprimieren.standardName(s.quellen.map(\.path))))
                            .luroFeld().frame(maxWidth: 320).accessibilityLabel("kmp.name")
                        Text(verbatim: ".zip").foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                    }
                }
                Abschnitt(titel: "auswahl.optionen") {
                    Toggle("kmp.windows", isOn: Bindable(s).fuerWindows)
                    Hinweistext("kmp.windows.hint")
                    Divider()
                    Toggle("kmp.password", isOn: Bindable(s).mitPasswort)
                    if s.mitPasswort {
                        VStack(alignment: .leading, spacing: 6) {
                            SecureField("kmp.password.field", text: Bindable(s).passwort).textFieldStyle(.roundedBorder).frame(width: 260)
                            SecureField("kmp.password.repeat", text: Bindable(s).passwort2).textFieldStyle(.roundedBorder).frame(width: 260)
                            Hinweistext("kmp.password.hint")
                        }
                    }
                    Divider()
                    Toggle("kmp.split", isOn: Bindable(s).zerlegen)
                    if s.zerlegen { groessenZeile(Bindable(s).teilMB) { s.teilMB = $0 } }
                }
            }
            .padding(.horizontal, 24).padding(.bottom, 16)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .disabled(s.arbeitet)
    }

    private func groessenZeile(_ wert: Binding<String>, setze: @escaping (String) -> Void) -> some View {
        HStack(spacing: 8) {
            Text("tei.size").foregroundStyle(.secondary)
            TextField("", text: wert).luroFeld().frame(width: 80)
            Text(verbatim: "MB").foregroundStyle(.secondary)
            Menu("tei.preset") {
                ForEach([("100 MB", "100"), ("700 MB", "700"), ("1 GB", "1000"), ("4 GB", "4000")], id: \.1) { l in
                    Button(l.0) { setze(l.1) }
                }
            }
            .fixedSize()
            Spacer(minLength: 0)
        }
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
            VStack(alignment: .leading, spacing: 8) {
                fortschritt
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
        if let n = s.gezaehlt, !s.arbeitet {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                if n > 0 { Text("kmp.step.count.n \(n)") } else { Text("kmp.step.count") }
            }
            .font(.system(size: 13)).foregroundStyle(Theme.muted).padding(.horizontal, 28).padding(.top, 14)
        }
        if let v = s.vorschau, !s.arbeitet { vorschauZeile(v) }
        if s.passwortUngleich { zeile(Text("kmp.err.pwmismatch"), Theme.warnung) }
        if s.teilungUngueltig { zeile(Text("kmp.err.size"), Theme.warnung) }
    }

    @ViewBuilder private var fortschritt: some View {
        if let st = s.stand {
            switch st.phase {
            case .packen: FortschrittsAnzeige(titel: "kmp.step.pack", fertig: st.fertig, gesamt: st.gesamt, rest: s.rest)
            case .abschliessen: FortschrittsAnzeige(titel: "kmp.step.finish", fertig: st.fertig, gesamt: st.gesamt, unbestimmt: true)
            case .zerlegen: FortschrittsAnzeige(titel: "kmp.step.split", fertig: st.fertig, gesamt: st.gesamt, rest: s.rest)
            }
        } else {
            FortschrittsAnzeige(titel: "kmp.step.prepare", fertig: 0, gesamt: 0)
        }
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
            Spacer(minLength: 0)
            Text("kmp.foot").font(.system(size: 12)).foregroundStyle(Theme.muted).lineLimit(1)
            Button(s.zielBasis == nil ? "kmp.go.here" : "kmp.go") { s.nachfragen() }.knopf(true).disabled(!s.kannStarten)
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
