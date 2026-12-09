import SwiftUI
import AppKit

/// Baustein „Links“: Verknüpfungen anlegen (Symlink, Alias, Hardlink) und anzeigen.
struct LinksView: View {
    @State private var s = LinksSteuerung()
    @State private var undoFrage = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            kopf
            Divider()
            inhalt
            if s.reiter == .anlegen, s.anzahlFuerBestaetigung > 0 {
                Divider()
                fuss
            }
        }
        .alert(Text("lnk.confirm.title"), isPresented: Binding(get: { s.fragtNach }, set: { if !$0 { s.nachfrageVerwerfen() } })) {
            Button("lnk.confirm.go") { s.bestaetigen() }
            Button("run.cancel", role: .cancel) { s.nachfrageVerwerfen() }
        } message: {
            Text("lnk.confirm.text \(s.anzahlFuerBestaetigung)")
        }
        .alert(Text("lnk.undo.title"), isPresented: $undoFrage) {
            Button("lnk.undo.go") { s.rueckgaengig() }
            Button("run.cancel", role: .cancel) {}
        } message: {
            if let p = s.letztes { Text("lnk.undo.text \(p.schritte.count)") }
        }
    }

    // MARK: Kopf

    private var kopf: some View {
        VStack(alignment: .leading, spacing: 12) {
            Eyebrow("nav.links")
            AkzentTitel(lead: "lnk.lead", accent: "lnk.accent", size: 34)
            Text("lnk.intro").font(.system(size: 13)).foregroundStyle(Theme.muted).frame(maxWidth: 720, alignment: .leading)
            Picker("", selection: Bindable(s).reiter) {
                Text("lnk.tab.create").tag(LinksSteuerung.Reiter.anlegen)
                Text("lnk.tab.show").tag(LinksSteuerung.Reiter.anzeigen)
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
            if s.reiter == .anlegen { anlegenKopf } else { anzeigenKopf }
        }
        .padding(.horizontal, 28).padding(.vertical, 22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .disabled(s.arbeitet)
    }

    private var anlegenKopf: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Button("lnk.choose.original") { if let u = oeffnen(dateien: true, mehrere: true) { s.waehleOriginale(u) } }.knopf(s.originale.isEmpty)
                Text(verbatim: s.originale.count == 1 ? s.originale[0].path : (s.originale.isEmpty ? "" : "\(s.originale.count) ×"))
                    .font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.muted).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
            }
            HStack(spacing: 10) {
                Button("lnk.choose.folder") { if let u = oeffnen(dateien: false, mehrere: false)?.first { s.waehleOrdner(u) } }
                    .knopf(!s.originale.isEmpty && s.ordner == nil)
                Text(verbatim: s.ordner?.path ?? "").font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.muted)
                    .lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
            }
            HStack(spacing: 14) {
                Picker("", selection: Bindable(s).art) {
                    ForEach(Links.Art.allCases, id: \.self) { Text(ls("lnk.art." + $0.rawValue)).tag($0) }
                }
                .labelsHidden().fixedSize()
                if s.art == .symlink {
                    Toggle("lnk.opt.relative", isOn: Bindable(s).relativ).toggleStyle(.checkbox).font(.system(size: 12))
                }
                Spacer(minLength: 0)
            }
            Text(ls("lnk.hint." + s.art.rawValue)).font(.system(size: 12)).foregroundStyle(Theme.muted).frame(maxWidth: 720, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            if s.nameMoeglich {
                TextField("lnk.name", text: Bindable(s).name).luroFeld().frame(maxWidth: 360)
            }
        }
    }

    private var anzeigenKopf: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Button("auf.choose") { if let u = oeffnen(dateien: false, mehrere: false)?.first { s.waehleWurzel(u) } }.knopf(s.wurzel == nil)
                Text(verbatim: s.wurzel?.path ?? "").font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.muted)
                    .lineLimit(1).truncationMode(.middle)
                if s.liest { ProgressView().controlSize(.small) }
                Spacer(minLength: 0)
            }
            if s.wurzel != nil {
                HStack(spacing: 14) {
                    Picker("", selection: Bindable(s).filter) {
                        Text("lnk.filter.all").tag(Links.Art?.none)
                        ForEach(Links.Art.allCases, id: \.self) { Text(ls("lnk.art." + $0.rawValue)).tag(Links.Art?.some($0)) }
                    }
                    .labelsHidden().fixedSize()
                    Toggle("lnk.opt.sub", isOn: Bindable(s).unterordner).toggleStyle(.checkbox).font(.system(size: 12))
                    Toggle("auf.opt.hidden", isOn: Bindable(s).versteckte).toggleStyle(.checkbox).font(.system(size: 12))
                    Spacer(minLength: 0)
                }
            }
        }
    }

    // MARK: Inhalt

    @ViewBuilder private var inhalt: some View {
        if s.reiter == .anlegen { anlegenInhalt } else { anzeigenInhalt }
    }

    @ViewBuilder private var anlegenInhalt: some View {
        if let m = s.meldung { zeile(Text(verbatim: m), Theme.muted) }
        if let b = s.bericht {
            VStack(alignment: .leading, spacing: 4) {
                Text("lnk.report \(b.erledigt)").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
                if !b.uebersprungen.isEmpty {
                    Text("lnk.report.skipped \(b.uebersprungen.count)").font(.system(size: 12)).foregroundStyle(Theme.warnung)
                }
            }
            .padding(.horizontal, 28).padding(.top, 14).frame(maxWidth: .infinity, alignment: .leading)
        }
        if let r = s.rueckgaengigBericht { zeile(Text("lnk.undone \(r.zurueck) \(r.uebersprungen.count)"), Theme.ink) }
        if let p = s.letztes {
            HStack(spacing: 10) {
                Text("lnk.last \(p.schritte.count) \(p.datum.formatted(date: .abbreviated, time: .shortened))")
                    .font(.system(size: 12)).foregroundStyle(Theme.muted)
                Button("lnk.undo") { undoFrage = true }.knopf().disabled(s.arbeitet)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 28).padding(.top, 14)
        }
        if let v = s.vorschau, !v.zeilen.isEmpty { vorschauListe(v) } else { Spacer() }
    }

    private func vorschauListe(_ v: Links.Vorschau) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("lnk.summary \(v.zeilen.count)").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
                .padding(.horizontal, 28).padding(.vertical, 12)
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(v.zeilen) { z in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(verbatim: z.linkPfad).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.ink)
                                .lineLimit(1).truncationMode(.middle)
                            HStack(spacing: 6) {
                                Text("→").font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.accent)
                                Text(verbatim: z.ziel).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.muted)
                                    .lineLimit(1).truncationMode(.middle)
                            }
                            if let k = z.konflikt {
                                Text(ls("lnk.conflict." + k.rawValue)).font(.system(size: 11)).foregroundStyle(Theme.warnung)
                            }
                        }
                        .padding(.horizontal, 28).padding(.vertical, 4).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
    }

    @ViewBuilder private var anzeigenInhalt: some View {
        if let m = s.anzeigeMeldung { zeile(Text(verbatim: m), Theme.muted) }
        if let e = s.ergebnis, !e.funde.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Text(e.abgeschnitten ? "lnk.found.cut \(Links.maxFunde)" : "lnk.found \(s.sichtbareFunde.count)")
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
                    .padding(.horizontal, 28).padding(.vertical, 12)
                Divider()
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(s.sichtbareFunde) { f in
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 1) {
                                    HStack(spacing: 6) {
                                        Text(ls("lnk.art." + f.art.rawValue)).font(.system(size: 10, weight: .medium)).foregroundStyle(Theme.accent)
                                        Text(verbatim: f.pfad).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.ink)
                                            .lineLimit(1).truncationMode(.middle)
                                    }
                                    if f.art == .hardlink {
                                        Text("lnk.names \(f.namen)").font(.system(size: 11)).foregroundStyle(Theme.muted)
                                    } else {
                                        HStack(spacing: 6) {
                                            Text("→").font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.accent)
                                            Text(verbatim: f.ziel).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.muted)
                                                .lineLimit(1).truncationMode(.middle)
                                            if f.kaputt { Text("lnk.broken").font(.system(size: 11)).foregroundStyle(Theme.warnung) }
                                        }
                                    }
                                }
                                Spacer(minLength: 8)
                                Button("plz.finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: f.pfad)]) }
                                    .buttonStyle(.borderless).font(.system(size: 11))
                            }
                            .padding(.horizontal, 28).padding(.vertical, 5)
                        }
                    }
                }
            }
        } else { Spacer() }
    }

    private func zeile(_ t: Text, _ farbe: Color) -> some View {
        t.font(.system(size: 13)).foregroundStyle(farbe)
            .padding(.horizontal, 28).padding(.top, 14).frame(maxWidth: .infinity, alignment: .leading)
    }

    private var fuss: some View {
        HStack(spacing: 10) {
            Text("lnk.foot").font(.system(size: 12)).foregroundStyle(Theme.muted).lineLimit(1)
            Spacer(minLength: 8)
            Button("lnk.go") { s.nachfragen() }.knopf(true).disabled(!s.kannStarten)
        }
        .padding(.horizontal, 28).padding(.vertical, 12)
        .background(Theme.surface)
    }

    private func oeffnen(dateien: Bool, mehrere: Bool) -> [URL]? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = dateien
        panel.allowsMultipleSelection = mehrere
        return panel.runModal() == .OK ? panel.urls : nil
    }
}

private func ls(_ schluessel: String) -> LocalizedStringKey { LocalizedStringKey(schluessel) }
