import SwiftUI
import AppKit

/// Baustein „Umbenennen“.
struct UmbenennenView: View {
    @State private var s = UmbenennenSteuerung()
    @State private var undoFrage = false

    @ViewBuilder private var inhaltOderLeer: some View {
        if s.wurzel == nil && !s.liest {
            Leerzustand(symbol: Baustein.umbenennen.symbol, lead: "ren.lead", accent: "ren.accent", intro: "ren.intro") {
                Button("ren.choose") { waehlen() }.knopf(true).keyboardShortcut("o", modifiers: .command)
                if let p = s.letztes {
                    Text("ren.last \(p.schritte.count) \(p.datum.formatted(date: .abbreviated, time: .shortened))")
                        .font(.callout).foregroundStyle(.secondary)
                    Button("ren.undo") { undoFrage = true }.knopf().disabled(s.arbeitet)
                }
            }
        } else { seite }
    }

    var body: some View {
        inhaltOderLeer
        .alert(Text("ren.undo.title"), isPresented: $undoFrage) {
            Button("ren.undo.go") { s.rueckgaengig() }
            Button("run.cancel", role: .cancel) {}
        } message: {
            if let p = s.letztes { Text("ren.undo.text \(p.schritte.count)") }
        }
    }

    private func waehlen() { if let u = ordnerWaehlen() { s.waehleOrdner(u) } }

    private var seite: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView { kopf }.frame(maxHeight: 460).fixedSize(horizontal: false, vertical: s.wurzel == nil)
            Divider()
            inhalt
            if let v = s.vorschau, !v.aenderungen.isEmpty || !v.konflikte.isEmpty {
                Divider()
                fuss(v)
            }
        }
        .alert(Text("ren.confirm.title"), isPresented: Binding(get: { s.fragtNach }, set: { if !$0 { s.nachfrageVerwerfen() } })) {
            Button("ren.confirm.go", role: .destructive) { s.bestaetigen() }
            Button("run.cancel", role: .cancel) { s.nachfrageVerwerfen() }
        } message: {
            if let v = s.vorschau { Text("ren.confirm.text \(v.aenderungen.count)") }
        }
    }

    // MARK: Kopf

    private var kopf: some View {
        VStack(alignment: .leading, spacing: 0) {
            SeitenTitel(symbol: Baustein.umbenennen.symbol, lead: "ren.lead", accent: "ren.accent", intro: "ren.intro") {
                if s.liest { ProgressView().controlSize(.small) }
                Button("ren.choose") { waehlen() }.knopf(true).disabled(s.arbeitet).keyboardShortcut("o", modifiers: .command)
            }
            VStack(alignment: .leading, spacing: 14) {
                PfadAnzeige(pfad: s.wurzel?.path)
                if s.wurzel != nil {
                    Abschnitt(titel: "ren.opt.title") {
                        HStack(spacing: 20) {
                            Toggle("ren.opt.sub", isOn: Bindable(s).unterordner)
                            Toggle("ren.opt.hidden", isOn: Bindable(s).versteckte)
                            Toggle("ren.opt.ext", isOn: Bindable(s).mitEndung)
                            Spacer(minLength: 0)
                        }
                        .toggleStyle(.checkbox)
                        HStack(spacing: 8) {
                            Text("ren.filter").foregroundStyle(.secondary)
                            TextField("ren.filter.hint", text: Bindable(s).nurEndungen).luroFeld().frame(maxWidth: 220)
                            Spacer(minLength: 0)
                        }
                    }
                    Abschnitt(titel: "ren.rules") { regelListe }
                }
            }
            .padding(.horizontal, 24).padding(.bottom, 16)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .disabled(s.arbeitet)
    }

    // MARK: Regeln

    private var regelListe: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Bindable(s).regeln) { $r in
                HStack(alignment: .center, spacing: 8) {
                    Picker("", selection: $r.art) {
                        ForEach(Umbenennen.Regel.Art.allCases, id: \.self) { Text(ls("ren.kind." + $0.rawValue)).tag($0) }
                    }
                    .labelsHidden().fixedSize()
                    felder($r)
                    Spacer(minLength: 0)
                    Button { s.regelVerschieben(r.id, um: -1) } label: { Image(systemName: "chevron.up") }
                        .buttonStyle(.borderless).help(Text("ren.rule.up"))
                    Button { s.regelVerschieben(r.id, um: 1) } label: { Image(systemName: "chevron.down") }
                        .buttonStyle(.borderless).help(Text("ren.rule.down"))
                    Button { s.regelWeg(r.id) } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless).help(Text("ren.rule.remove"))
                }
            }
            Button { s.regelHinzu() } label: { Label("ren.rule.add", systemImage: "plus") }.knopf()
        }
    }

    @ViewBuilder private func felder(_ r: Binding<Umbenennen.Regel>) -> some View {
        switch r.wrappedValue.art {
        case .ersetzen:
            TextField("ren.f.search", text: r.suche).luroFeld().frame(minWidth: 110, maxWidth: 190)
            Image(systemName: "arrow.right").foregroundStyle(Theme.muted)
            TextField("ren.f.replace", text: r.durch).luroFeld().frame(minWidth: 110, maxWidth: 190)
            Toggle("ren.f.case", isOn: r.gleichGrossKlein).toggleStyle(.checkbox).font(.system(size: 12))
        case .schreibweise:
            Picker("", selection: r.schreibweise) {
                ForEach(Umbenennen.Schreibweise.allCases, id: \.self) { Text(ls("ren.case." + $0.rawValue)).tag($0) }
            }
            .labelsHidden().fixedSize()
        case .nummer:
            zahlFeld("ren.f.start", r.start)
            zahlFeld("ren.f.step", r.schritt)
            zahlFeld("ren.f.digits", r.stellen)
            TextField("ren.f.sep", text: r.trenner).luroFeld().frame(width: 60)
            Toggle("ren.f.front", isOn: r.vorn).toggleStyle(.checkbox).font(.system(size: 12))
        case .datum:
            Picker("", selection: r.datumQuelle) {
                ForEach(Umbenennen.DatumQuelle.allCases, id: \.self) { Text(ls("ren.src." + $0.rawValue)).tag($0) }
            }
            .labelsHidden().fixedSize()
            Picker("", selection: r.datumFormat) {
                ForEach(Umbenennen.DatumFormat.allCases, id: \.self) { Text(verbatim: $0.muster).tag($0) }
            }
            .labelsHidden().fixedSize()
            TextField("ren.f.sep", text: r.trenner).luroFeld().frame(width: 60)
            Toggle("ren.f.front", isOn: r.vorn).toggleStyle(.checkbox).font(.system(size: 12))
        case .text:
            TextField("ren.f.textFront", text: r.textVorn).luroFeld().frame(minWidth: 110, maxWidth: 190)
            TextField("ren.f.textBack", text: r.textHinten).luroFeld().frame(minWidth: 110, maxWidth: 190)
        case .leerzeichen:
            Image(systemName: "arrow.right").foregroundStyle(Theme.muted)
            TextField("ren.f.replace", text: r.ersatz).luroFeld().frame(width: 100)
        }
    }

    private func zahlFeld(_ titel: LocalizedStringKey, _ wert: Binding<Int>) -> some View {
        HStack(spacing: 4) {
            Text(titel).font(.system(size: 12)).foregroundStyle(Theme.muted)
            TextField("", value: wert, format: .number.grouping(.never)).luroFeld().frame(width: 56)
        }
    }

    // MARK: Inhalt

    @ViewBuilder private var inhalt: some View {
        if let m = s.meldung { zeile(Text(verbatim: m), Theme.warnung) }
        if let b = s.bericht {
            VStack(alignment: .leading, spacing: 4) {
                Text("ren.report \(b.umbenannt)").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
                if !b.uebersprungen.isEmpty {
                    Text("ren.report.skipped \(b.uebersprungen.count)").font(.system(size: 12)).foregroundStyle(Theme.warnung)
                }
            }
            .padding(.horizontal, 28).padding(.top, 14).frame(maxWidth: .infinity, alignment: .leading)
        }
        if let r = s.rueckgaengigBericht { zeile(Text("ren.undone \(r.zurueck) \(r.uebersprungen.count)"), Theme.ink) }
        if let p = s.letztes {
            HStack(spacing: 10) {
                Text("ren.last \(p.schritte.count) \(p.datum.formatted(date: .abbreviated, time: .shortened))")
                    .font(.system(size: 12)).foregroundStyle(Theme.muted)
                Button("ren.undo") { undoFrage = true }.knopf().disabled(s.arbeitet)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 28).padding(.top, 14)
        }
        if let v = s.vorschau, !v.zeilen.isEmpty { vorschauAnsicht(v) } else { Spacer() }
    }

    private func zeile(_ t: Text, _ farbe: Color) -> some View {
        t.font(.system(size: 13)).foregroundStyle(farbe)
            .padding(.horizontal, 28).padding(.top, 14).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func vorschauAnsicht(_ v: Umbenennen.Vorschau) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                Text("ren.summary \(v.aenderungen.count) \(v.zeilen.count - v.aenderungen.count - v.konflikte.count)")
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
                if !v.konflikte.isEmpty {
                    Text("ren.conflicts \(v.konflikte.count)").font(.system(size: 12)).foregroundStyle(Theme.warnung)
                }
            }
            .padding(.horizontal, 28).padding(.vertical, 12)
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(v.zeilen) { z in zeileAnsicht(z, v.wurzel) }
                }
            }
        }
    }

    private func zeileAnsicht(_ z: Umbenennen.Zeile, _ wurzel: String) -> some View {
        let ordner = z.eintrag.ordner == wurzel ? "" : String(z.eintrag.ordner.dropFirst(wurzel.count + 1)) + "/"
        var farbe = Theme.ink
        if z.status == .gleich { farbe = Theme.muted }
        if case .konflikt = z.status { farbe = Theme.warnung }
        return VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: ordner + z.eintrag.name).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.muted)
                .lineLimit(1).truncationMode(.middle)
            if z.status != .gleich {
                HStack(spacing: 6) {
                    Text("→").font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.accent)
                    Text(verbatim: z.neuerName).font(.system(size: 11, design: .monospaced)).foregroundStyle(farbe)
                        .lineLimit(1).truncationMode(.middle)
                    if case .konflikt(let k) = z.status {
                        Text(ls("ren.k." + k.rawValue)).font(.system(size: 11)).foregroundStyle(Theme.warnung)
                    }
                }
            }
        }
        .padding(.horizontal, 28).padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func fuss(_ v: Umbenennen.Vorschau) -> some View {
        HStack(spacing: 10) {
            if !v.konflikte.isEmpty {
                Text("ren.foot.blocked").font(.system(size: 12)).foregroundStyle(Theme.warnung).lineLimit(1)
            }
            Spacer(minLength: 8)
            Button("ren.go") { s.nachfragen() }
                .knopf(true).disabled(s.arbeitet || !v.konflikte.isEmpty || v.aenderungen.isEmpty)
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

/// Schlüssel aus einem zusammengesetzten Text (ein Literal mit Einsetzung würde als Platzhalter-Schlüssel gesucht).
private func ls(_ schluessel: String) -> LocalizedStringKey { LocalizedStringKey(schluessel) }
