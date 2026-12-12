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
        .sheet(isPresented: Binding(get: { s.geprueft != nil }, set: { if !$0 { s.loeschenVerwerfen() } })) {
            if let g = s.geprueft { LoeschBestaetigung(s: s, g: g) }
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
        ForEach(s.offeneLaeufe) { l in offenZeile(l) }
        if s.arbeitet {
            VStack(alignment: .leading, spacing: 6) {
                phasenAnzeige
                Button("run.cancel") { s.abbrechen() }.knopf()
            }.padding(.horizontal, 28).padding(.top, 14)
        }
        if let x = s.loeschSperre { sperrZeile(x) }
        if let f = s.loeschFehler { fehlerZeile(f) }
        if let z = s.nurGepackt { zeile(Text("pl.nurgepackt \(z)"), Theme.ink) }
        if let b = s.loeschBericht { loeschZeile(b) }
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
        if let g = s.loeschGrund, !s.quellen.isEmpty, !s.arbeitet {
            zeile(Text("pl.button.hint") + Text(verbatim: " ") + Text(LocalizedStringKey("pl.sperre." + g.rawValue)), Theme.muted)
        }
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
            Button("pl.button") { s.packenUndLoeschen() }.knopf().disabled(!s.kannPackenUndLoeschen)
            Spacer(minLength: 24)
            Text("kmp.foot").font(.system(size: 12)).foregroundStyle(Theme.muted).lineLimit(1)
            Button(s.zielBasis == nil ? "kmp.go.here" : "kmp.go") { s.nachfragen() }.knopf(true).disabled(!s.kannStarten)
        }.padding(.horizontal, 28).padding(.vertical, 12).background(Theme.surface)
    }

    @ViewBuilder private var phasenAnzeige: some View {
        switch s.phase {
        case .erfassen: balken(Text("pl.phase.erfassen"))
        case .packen: balken(Text("pl.phase.packen"))
        case .sichern: balken(Text("pl.phase.sichern"))
        case .entpacken: balken(Text("pl.phase.entpacken"))
        case .vergleichen(let n, let m):
            Text("pl.phase.vergleichen \(n) \(m)").font(.system(size: 12))
            ProgressView(value: Double(n), total: Double(max(m, 1)))
        case .loeschen(let n, let m):
            Text("pl.phase.loeschen \(n) \(m)").font(.system(size: 12))
            ProgressView(value: Double(n), total: Double(max(m, 1)))
        case nil: ProgressView()
        }
    }

    private func balken(_ t: Text) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            t.font(.system(size: 12))
            ProgressView().progressViewStyle(.linear)
        }
    }

    private func meldungsBlock(_ titel: Text, _ zeilen: [String]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            titel.font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.warnung).fixedSize(horizontal: false, vertical: true)
            ForEach(zeilen, id: \.self) { Text(verbatim: $0).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.muted).textSelection(.enabled) }
        }.padding(.horizontal, 28).padding(.top, 14).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func sperrZeile(_ x: PackenLoeschen.Sperre) -> some View {
        let platz = x.grund == .platzZiel || x.grund == .platzMac
        return meldungsBlock(Text("pl.button.hint") + Text(verbatim: " ") + Text(LocalizedStringKey("pl.sperre." + x.grund.rawValue))
                             + (platz && x.betroffen.count == 2 ? Text(verbatim: " ") + Text("pl.platz \(x.betroffen[0]) \(x.betroffen[1])") : Text(verbatim: "")),
                             platz ? [] : x.betroffen)
    }

    private func fehlerZeile(_ f: PackenLoeschen.Fehler) -> some View {
        meldungsBlock(Text(LocalizedStringKey("pl.fehler." + f.art.rawValue)), f.hinweise)
    }

    private func loeschZeile(_ b: PackenLoeschen.LoeschBericht) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("pl.bericht \(b.geloescht) \(b.uebrig)").font(.system(size: 13, weight: .medium))
                .foregroundStyle(b.ende == .vollstaendig ? Theme.ink : Theme.warnung)
            if b.ende == .zipWeg { Text("pl.bericht.zipweg").font(.system(size: 12)).foregroundStyle(Theme.warnung) }
            if b.ende == .nichtBegonnen { Text("pl.bericht.nicht").font(.system(size: 12)).foregroundStyle(Theme.warnung) }
            if b.ende == .abgebrochen || b.ende == .teilweise { Text("pl.bericht.rest").font(.system(size: 12)).foregroundStyle(Theme.muted) }
            ForEach(b.beispiele, id: \.self) { Text(verbatim: $0).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.muted) }
            Text(verbatim: b.zip).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.muted).textSelection(.enabled)
            Button("plz.finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: b.zip)]) }
                .buttonStyle(.borderless).font(.system(size: 12))
        }.padding(.horizontal, 28).padding(.top, 14).frame(maxWidth: .infinity, alignment: .leading)
            .onAppear { s.berichtGezeigt() }
    }

    private func offenZeile(_ l: PackenLoeschen.Laufliste) -> some View {
        let n = s.geloescht(l)
        return HStack(alignment: .top, spacing: 10) {
            Text("pl.offen.text \(n) \(l.dateien.count - n) \(l.zip)").font(.system(size: 12)).foregroundStyle(Theme.warnung)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button("pl.offen.ok") { s.offenGesehen(l) }.knopf()
        }.padding(.horizontal, 28).padding(.top, 14)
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

/// Letzte Frage vor dem endgültigen Löschen: Erst wenn die Zahl der Dateien eingetippt ist, geht der Knopf.
/// Er ist nie der Standardknopf; die Eingabetaste löscht nichts.
private struct LoeschBestaetigung: View {
    let s: KomprimierenSteuerung
    let g: PackenLoeschen.Geprueft
    @State private var eingabe = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("pl.blatt.titel").font(.title2.weight(.semibold))
            Text("pl.blatt.geprueft \(g.plan.dateiAnzahl)")
            Text(verbatim: g.zip).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Text("pl.blatt.weg").fontWeight(.semibold).foregroundStyle(Theme.warnung)
                    Text("pl.blatt.verlust")
                    if g.plan.mitPasswort { Text("pl.blatt.passwort").fontWeight(.semibold) }
                    if g.cloud { Text("pl.blatt.cloud") }
                    if g.grobesDateisystem { Text("pl.blatt.fat") }
                    if g.mehrfachVerknuepft > 0 { Text("pl.blatt.hardlinks \(g.mehrfachVerknuepft)") }
                    if g.windowsAnzahl > 0 {
                        Text("pl.blatt.windows \(g.windowsAnzahl)")
                        ForEach(g.windowsNamen, id: \.self) { Text(verbatim: $0).font(.system(size: 11, design: .monospaced)) }
                    }
                }
                .font(.callout)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxHeight: 220)
            Text("pl.blatt.eintippen \(g.plan.dateiAnzahl)")
            TextField("", text: $eingabe).textFieldStyle(.roundedBorder).frame(width: 140)
            HStack {
                Button("pl.blatt.abbrechen", role: .cancel) { s.loeschenVerwerfen() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("pl.blatt.loeschen", role: .destructive) { s.loeschen(eingabe: eingabe) }
                    .disabled(g.bestaetigen(eingabe: eingabe) == nil)
            }
        }
        .padding(24)
        .frame(width: 520)
    }
}
