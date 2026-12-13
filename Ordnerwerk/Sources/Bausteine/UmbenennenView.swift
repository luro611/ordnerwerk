import SwiftUI
import AppKit

/// Baustein „Umbenennen“.
struct UmbenennenView: View {
    @State private var s = UmbenennenSteuerung()
    @State private var undoFrage = false
    @State private var vorlageFrage = false
    @State private var vorlageName = ""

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
        .alert(Text("ren.tpl.save.title"), isPresented: $vorlageFrage) {
            TextField("ren.tpl.name", text: $vorlageName)
            Button("ren.tpl.save.go") { s.vorlageSpeichern(vorlageName) }
            Button("run.cancel", role: .cancel) {}
        } message: {
            Text("ren.tpl.save.text")
        }
    }

    private func waehlen() { if let u = ordnerWaehlen() { s.waehleOrdner(u) } }

    private var seite: some View {
        VStack(alignment: .leading, spacing: 0) {
            if s.wurzel == nil {
                ScrollView { kopf }.fixedSize(horizontal: false, vertical: true)
                Divider()
                inhalt
            } else {
                VSplitView {
                    ScrollView { kopf }.frame(minHeight: 160, idealHeight: 640, maxHeight: .infinity).layoutPriority(1)
                    VStack(alignment: .leading, spacing: 0) { inhalt }.frame(minHeight: 230, idealHeight: 240, maxHeight: .infinity)
                }
            }
            if let v = s.vorschau, !v.aenderungen.isEmpty || !v.konflikte.isEmpty {
                Divider()
                fuss(v)
            }
        }
        .alert(Text("ren.confirm.title"), isPresented: Binding(get: { s.fragtNach }, set: { if !$0 { s.nachfrageVerwerfen() } })) {
            Button("ren.confirm.go", role: .destructive) { s.bestaetigen() }
            Button("run.cancel", role: .cancel) { s.nachfrageVerwerfen() }
        } message: {
            if let v = s.vorschau {
                if v.anzahlBegleiter > 0 { Text("ren.confirm.textx \(v.aenderungen.count) \(v.anzahlBegleiter)") }
                else { Text("ren.confirm.text \(v.aenderungen.count)") }
            }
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
                    Abschnitt(titel: "ren.select") { auswahlFelder }
                    Abschnitt(titel: "ren.rules") {
                        regelListe
                        vorlagenZeile
                    }
                }
            }
            .padding(.horizontal, 24).padding(.bottom, 16)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .disabled(s.arbeitet)
    }

    // MARK: Auswahl und Vorlagen

    private var auswahlFelder: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("ren.sel.from")
                TextField("", text: Bindable(s).von).luroFeld().frame(width: 80)
                Text("ren.sel.to")
                TextField("", text: Bindable(s).bis).luroFeld().frame(width: 80)
                Spacer(minLength: 12)
                Button("ren.sel.all") { s.alleWaehlen() }.knopf()
                Button("ren.sel.none") { s.keineWaehlen() }.knopf()
            }
            if s.bereichUngueltig { Text("ren.sel.invalid").font(.callout).foregroundStyle(Theme.warnung) }
            Hinweistext("ren.sel.hint")
            Hinweistext("ren.xmp.hint")
        }
    }

    private var vorlagenZeile: some View {
        HStack(spacing: 8) {
            Menu("ren.tpl.menu") {
                ForEach(s.vorlagen) { v in Button { s.vorlageLaden(v) } label: { Text(verbatim: v.name) } }
                if !s.vorlagen.isEmpty { Divider() }
                Button("ren.tpl.save") { vorlageName = ""; vorlageFrage = true }.disabled(s.regeln.isEmpty)
                if !s.vorlagen.isEmpty {
                    Menu("ren.tpl.delete") {
                        ForEach(s.vorlagen) { v in Button(role: .destructive) { s.vorlageLoeschen(v.name) } label: { Text(verbatim: v.name) } }
                    }
                }
            }
            .fixedSize()
            Spacer(minLength: 0)
        }
    }

    // MARK: Regeln

    private var regelListe: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Bindable(s).regeln) { $r in
              VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 8) {
                    Picker("", selection: $r.art) {
                        ForEach(Umbenennen.Regel.Art.allCases, id: \.self) { Text(ls("ren.kind." + $0.rawValue)).tag($0) }
                    }
                    .labelsHidden().fixedSize()
                    .onChange(of: r.art) { alt, art in
                        // „Nummer ändern“ beginnt mit „Stellen wie bisher“ (0).
                        if art == .nummerAendern { r.stellen = 0 }
                            else if art == .nameUndNummer { r.stellen = r.alteNummer == true ? 0 : 3 }
                            else if alt == .nummerAendern || alt == .nameUndNummer, r.stellen == 0 { r.stellen = 3 }
                    }
                    felder($r)
                    Spacer(minLength: 0)
                    Button { s.regelVerschieben(r.id, um: -1) } label: { Image(systemName: "chevron.up") }
                        .buttonStyle(.borderless).help(Text("ren.rule.up"))
                    Button { s.regelVerschieben(r.id, um: 1) } label: { Image(systemName: "chevron.down") }
                        .buttonStyle(.borderless).help(Text("ren.rule.down"))
                    Button { s.regelWeg(r.id) } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless).help(Text("ren.rule.remove"))
                }
                if r.art == .nameUndNummer {
                    nummerZeile($r).padding(.leading, 20)
                    Hinweistext("ren.newnum.hint").padding(.leading, 20)
                }
                if r.art == .nummerAendern { Hinweistext("ren.renum.hint").padding(.leading, 20) }
                if r.art == .neuerName { BausteinEditor(regel: $r).padding(.leading, 20) }
              }
            }
            Button { s.regelHinzu() } label: { Label("ren.rule.add", systemImage: "plus") }.knopf()
        }
    }

    /// Zweite Zeile von „Neuer Name + Nummer“.
    private func nummerZeile(_ r: Binding<Umbenennen.Regel>) -> some View {
        HStack(spacing: 8) {
            Picker("", selection: Binding(get: { r.wrappedValue.alteNummer == true }, set: { alt in
                r.wrappedValue.alteNummer = alt
                r.wrappedValue.stellen = alt ? 0 : 3
            })) {
                Text("ren.num.new").tag(false)
                Text("ren.num.keep").tag(true)
            }
            .labelsHidden().fixedSize()
            if r.wrappedValue.alteNummer != true { zahlFeld("ren.f.start", r.start) }
            zahlFeld("ren.f.digits", r.stellen)
            Text("ren.f.sep").font(.system(size: 12)).foregroundStyle(Theme.muted)
            TextField("", text: r.trenner).luroFeld().frame(width: 50).accessibilityLabel("ren.f.sep")
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder private func felder(_ r: Binding<Umbenennen.Regel>) -> some View {
        switch r.wrappedValue.art {
        case .nameUndNummer:
            TextField("ren.f.newName", text: Binding(get: { r.wrappedValue.neuerNameText ?? "" }, set: { r.wrappedValue.neuerNameText = $0 })).luroFeld().frame(minWidth: 140, maxWidth: 320)
        case .neuerName:
            EmptyView()
        case .nummerAendern:
            zahlFeld("ren.f.start", r.start)
            zahlFeld("ren.f.digits", r.stellen)
            Text("ren.part.asis").font(.caption).foregroundStyle(.secondary)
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
                Text("ren.summary \(v.aenderungen.count) \(v.zeilen.count - v.aenderungen.count - v.konflikte.count - v.ausgeschlossen.count)")
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
                if !v.ausgeschlossen.isEmpty {
                    Text("ren.excluded \(v.ausgeschlossen.count)").font(.system(size: 12)).foregroundStyle(Theme.muted)
                }
                if v.anzahlBegleiter > 0 {
                    Text("ren.sidecars \(v.anzahlBegleiter)").font(.system(size: 12)).foregroundStyle(Theme.muted)
                }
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
        var aus: Umbenennen.Ausschluss?
        if case .aus(let a) = z.status { aus = a }
        // Außerhalb von Bereich oder Serien lässt sich nichts anhaken.
        let fest = aus == .bereich || aus == .ohneSerie || aus == .ohneNummer
        let gewaehlt = !s.abgewaehlt.contains(z.eintrag.pfad) && !fest
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Toggle("", isOn: Binding(get: { gewaehlt }, set: { _ in s.umschalten(z.eintrag.pfad) }))
                .toggleStyle(.checkbox).labelsHidden()
                .disabled(fest || s.arbeitet)
                .accessibilityLabel(Text(verbatim: z.eintrag.name))
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(verbatim: ordner + z.eintrag.name).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.muted)
                        .lineLimit(1).truncationMode(.middle)
                    ForEach(z.eintrag.begleiter, id: \.name) { b in
                        Text(verbatim: "+ " + b.name).font(.system(size: 11, design: .monospaced)).foregroundStyle(.tertiary).lineLimit(1)
                    }
                    if let aus { Text(ls("ren.aus." + aus.rawValue)).font(.system(size: 11)).foregroundStyle(Theme.muted) }
                }
                if aus == nil, z.status != .gleich {
                    HStack(spacing: 6) {
                        Text("→").font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.accent)
                        Text(verbatim: z.neuerName).font(.system(size: 12, design: .monospaced)).foregroundStyle(farbe)
                            .lineLimit(1).truncationMode(.middle)
                        if case .konflikt(let k) = z.status {
                            Text(ls("ren.k." + k.rawValue)).font(.system(size: 11)).foregroundStyle(Theme.warnung)
                        }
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
                .knopf(true).disabled(s.arbeitet || !v.konflikte.isEmpty || v.aenderungen.isEmpty || s.bereichUngueltig)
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

/// Die Bausteine der Regel „Neuer Name“ (in beliebiger Reihenfolge) und die Serien-Tabelle.
private struct BausteinEditor: View {
    @Binding var regel: Umbenennen.Regel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach($regel.bausteine) { $b in
                HStack(spacing: 8) {
                    Text(ls("ren.part." + b.art.rawValue)).font(.callout.weight(.medium)).frame(width: 110, alignment: .leading)
                    felder($b)
                    Spacer(minLength: 0)
                    Button { verschieben(b.id, um: -1) } label: { Image(systemName: "chevron.up") }
                        .buttonStyle(.borderless).help(Text("ren.rule.up"))
                    Button { verschieben(b.id, um: 1) } label: { Image(systemName: "chevron.down") }
                        .buttonStyle(.borderless).help(Text("ren.rule.down"))
                    Button { regel.bausteine.removeAll { $0.id == b.id } } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless).help(Text("ren.part.remove"))
                }
            }
            HStack(spacing: 10) {
                Menu("ren.part.add") {
                    ForEach(Umbenennen.Baustein.Art.allCases, id: \.self) { art in
                        Button(ls("ren.part." + art.rawValue)) { hinzu(art) }
                    }
                }
                .fixedSize()
                if regel.bausteine.isEmpty { Text("ren.part.empty").font(.callout).foregroundStyle(.secondary) }
            }
            if regel.brauchtSerie || !regel.serien.isEmpty { serienTabelle }
        }
    }

    private func hinzu(_ art: Umbenennen.Baustein.Art) {
        regel.bausteine.append(Umbenennen.Baustein(art))
        if art == .serie, regel.serien.isEmpty { regel.serien.append(.init()) }
    }

    private func verschieben(_ id: UUID, um d: Int) {
        guard let i = regel.bausteine.firstIndex(where: { $0.id == id }), regel.bausteine.indices.contains(i + d) else { return }
        regel.bausteine.swapAt(i, i + d)
    }

    @ViewBuilder private func felder(_ b: Binding<Umbenennen.Baustein>) -> some View {
        switch b.wrappedValue.art {
        case .text:
            TextField("ren.part.text", text: b.text).luroFeld().frame(minWidth: 120, maxWidth: 260)
        case .zaehler:
            zahl("ren.f.digits", b.stellen)
            zahl("ren.f.start", b.start)
            Toggle("ren.part.perFolder", isOn: b.jeOrdner).toggleStyle(.checkbox).font(.system(size: 12))
        case .alteNummer:
            zahl("ren.f.digits", b.nummerStellen)
            Text("ren.part.asis").font(.caption).foregroundStyle(.secondary)
        case .ordner:
            Text("ren.part.spaces").font(.system(size: 12)).foregroundStyle(Theme.muted)
            TextField("", text: b.leerErsatz).luroFeld().frame(width: 44)
            Text("ren.part.dots").font(.system(size: 12)).foregroundStyle(Theme.muted)
            TextField("", text: b.punktErsatz).luroFeld().frame(width: 44)
        case .datum:
            Picker("", selection: b.datumQuelle) {
                ForEach(Umbenennen.DatumQuelle.allCases, id: \.self) { Text(ls("ren.src." + $0.rawValue)).tag($0) }
            }
            .labelsHidden().fixedSize()
            Picker("", selection: b.datumFormat) {
                ForEach(Umbenennen.DatumFormat.allCases, id: \.self) { Text(verbatim: $0.muster).tag($0) }
            }
            .labelsHidden().fixedSize()
        case .alterName, .serie:
            EmptyView()
        }
    }

    private func zahl(_ titel: LocalizedStringKey, _ wert: Binding<Int>) -> some View {
        HStack(spacing: 4) {
            Text(titel).font(.system(size: 12)).foregroundStyle(Theme.muted)
            TextField("", value: wert, format: .number.grouping(.never)).luroFeld().frame(width: 72)
        }
    }

    private var serienTabelle: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("ren.series.title").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).padding(.top, 4)
            ForEach($regel.serien) { $serie in
                HStack(spacing: 8) {
                    Text("ren.sel.from")
                    TextField("", value: $serie.von, format: .number.grouping(.never)).luroFeld().frame(width: 80)
                    Text("ren.sel.to")
                    TextField("", value: $serie.bis, format: .number.grouping(.never)).luroFeld().frame(width: 80)
                    Image(systemName: "arrow.right").foregroundStyle(Theme.muted)
                    TextField("ren.series.name", text: $serie.name).luroFeld().frame(minWidth: 120, maxWidth: 220)
                    Button { regel.serien.removeAll { $0.id == serie.id } } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless).help(Text("ren.series.remove"))
                }
            }
            Button {
                let naechste = regel.serien.map { max($0.von, $0.bis) }.max().map { $0 &+ 1 } ?? 1
                regel.serien.append(.init(von: naechste, bis: naechste &+ 99))
            } label: { Label("ren.series.add", systemImage: "plus") }.knopf()
            Hinweistext("ren.series.hint")
        }
    }
}
