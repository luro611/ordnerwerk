import SwiftUI
import AppKit

/// Baustein „Aufräumen“: Sortieren nach Regeln und Leere Ordner finden.
struct AufraeumenView: View {
    @State private var s = AufraeumenSteuerung()
    @State private var undoFrage = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            kopf
            Divider()
            inhalt
            if s.anzahlFuerBestaetigung > 0 {
                Divider()
                fuss
            }
        }
        .alert(Text(s.reiter == .sortieren ? "auf.confirm.sort.title" : "auf.confirm.empty.title"),
               isPresented: Binding(get: { s.fragtNach }, set: { if !$0 { s.nachfrageVerwerfen() } })) {
            Button(s.reiter == .sortieren ? "auf.confirm.sort.go" : "auf.confirm.empty.go", role: .destructive) { s.bestaetigen() }
            Button("run.cancel", role: .cancel) { s.nachfrageVerwerfen() }
        } message: {
            Text(s.reiter == .sortieren ? "auf.confirm.sort.text \(s.anzahlFuerBestaetigung)" : "auf.confirm.empty.text \(s.anzahlFuerBestaetigung)")
        }
        .alert(Text("auf.undo.title"), isPresented: $undoFrage) {
            Button("auf.undo.go") { s.rueckgaengig() }
            Button("run.cancel", role: .cancel) {}
        } message: {
            if let p = s.letztes { Text("auf.undo.text \(p.schritte.count)") }
        }
    }

    // MARK: Kopf

    private var kopf: some View {
        VStack(alignment: .leading, spacing: 12) {
            Eyebrow("nav.aufraeumen")
            AkzentTitel(lead: "auf.lead", accent: "auf.accent", size: 34)
            Text("auf.intro").font(.system(size: 13)).foregroundStyle(Theme.muted).frame(maxWidth: 720, alignment: .leading)
            HStack(spacing: 10) {
                Button("auf.choose") { if let u = ordnerWaehlen() { s.waehleOrdner(u) } }.knopf(s.wurzel == nil).disabled(s.arbeitet)
                Text(s.wurzel?.path ?? "").font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.muted)
                    .lineLimit(1).truncationMode(.middle)
                if s.liest { ProgressView().controlSize(.small) }
                Spacer(minLength: 0)
            }
            if s.wurzel != nil {
                Picker("", selection: Bindable(s).reiter) {
                    Text("auf.tab.sort").tag(AufraeumenSteuerung.Reiter.sortieren)
                    Text("auf.tab.empty").tag(AufraeumenSteuerung.Reiter.leere)
                }
                .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 360)
                if s.reiter == .sortieren {
                    HStack(spacing: 14) {
                        Picker("", selection: Bindable(s).modus) {
                            ForEach(Aufraeumen.Modus.allCases, id: \.self) { Text(ls("auf.mode." + $0.rawValue)).tag($0) }
                        }
                        .labelsHidden().frame(width: 260)
                        Toggle("auf.opt.hidden", isOn: Bindable(s).versteckte).toggleStyle(.checkbox).font(.system(size: 12))
                        Spacer(minLength: 0)
                    }
                    Text("auf.merge.hint").font(.system(size: 12)).foregroundStyle(Theme.muted)
                }
            }
        }
        .padding(.horizontal, 28).padding(.vertical, 22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .disabled(s.arbeitet)
    }

    // MARK: Inhalt

    @ViewBuilder private var inhalt: some View {
        if let m = s.meldung { zeile(Text(verbatim: m), Theme.muted) }
        if let b = s.bericht {
            VStack(alignment: .leading, spacing: 4) {
                Text(b.protokoll.art == .sortieren ? "auf.report.sort \(b.erledigt)" : "auf.report.empty \(b.erledigt)")
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
                if !b.uebersprungen.isEmpty {
                    Text("auf.report.skipped \(b.uebersprungen.count)").font(.system(size: 12)).foregroundStyle(Theme.warnung)
                }
            }
            .padding(.horizontal, 28).padding(.top, 14).frame(maxWidth: .infinity, alignment: .leading)
        }
        if let r = s.rueckgaengigBericht { zeile(Text("auf.undone \(r.zurueck) \(r.uebersprungen.count)"), Theme.ink) }
        if let p = s.letztes {
            HStack(spacing: 10) {
                Text("auf.last \(p.schritte.count) \(p.datum.formatted(date: .abbreviated, time: .shortened))")
                    .font(.system(size: 12)).foregroundStyle(Theme.muted)
                Button("auf.undo") { undoFrage = true }.knopf().disabled(s.arbeitet)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 28).padding(.top, 14)
        }
        if s.reiter == .sortieren, let v = s.sortierVorschau, !v.zeilen.isEmpty { sortierListe(v) }
        else if s.reiter == .leere, !s.leere.isEmpty { leereListe }
        else { Spacer() }
    }

    private func zeile(_ t: Text, _ farbe: Color) -> some View {
        t.font(.system(size: 13)).foregroundStyle(farbe)
            .padding(.horizontal, 28).padding(.top, 14).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func sortierListe(_ v: Aufraeumen.Vorschau) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("auf.summary.sort \(v.zeilen.count)").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
                .padding(.horizontal, 28).padding(.vertical, 12)
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(v.zeilen) { z in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(verbatim: z.eintrag.name).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.muted)
                                .lineLimit(1).truncationMode(.middle)
                            HStack(spacing: 6) {
                                Text("→").font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.accent)
                                Text(verbatim: z.zielOrdner + "/" + z.neuerName).font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.middle)
                                if z.umbenannt { Text("auf.renamed").font(.system(size: 11)).foregroundStyle(Theme.muted) }
                            }
                        }
                        .padding(.horizontal, 28).padding(.vertical, 4).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
    }

    private var leereListe: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("auf.summary.empty \(s.leere.count)").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
                Spacer(minLength: 8)
                Button("auf.select.all") { s.auswahl = Set(s.leere.map(\.pfad)) }.knopf()
                Button("auf.select.none") { s.auswahl = [] }.knopf()
            }
            .padding(.horizontal, 28).padding(.vertical, 12)
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(s.leere) { o in
                        HStack(spacing: 10) {
                            Toggle("", isOn: Binding(get: { s.auswahl.contains(o.pfad) },
                                                     set: { if $0 { s.auswahl.insert(o.pfad) } else { s.auswahl.remove(o.pfad) } }))
                                .toggleStyle(.checkbox).labelsHidden()
                            Text(verbatim: o.pfad).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.ink)
                                .lineLimit(1).truncationMode(.middle)
                            if o.anzahl > 1 { Text("auf.nested \(o.anzahl)").font(.system(size: 11)).foregroundStyle(Theme.muted) }
                            Spacer(minLength: 0)
                            Button("plz.finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: o.pfad)]) }
                                .buttonStyle(.borderless).font(.system(size: 11))
                        }
                        .padding(.horizontal, 28).padding(.vertical, 5)
                    }
                }
            }
        }
    }

    private var fuss: some View {
        HStack(spacing: 10) {
            if s.reiter == .leere { Text("auf.foot.trash").font(.system(size: 12)).foregroundStyle(Theme.muted).lineLimit(1) }
            Spacer(minLength: 8)
            Button(s.reiter == .sortieren ? "auf.go.sort" : "auf.go.empty") { s.nachfragen() }.knopf(true).disabled(!s.kannStarten)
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

private func ls(_ schluessel: String) -> LocalizedStringKey { LocalizedStringKey(schluessel) }
