import SwiftUI
import AppKit

/// Baustein „Rechte“: Zugriffsrechte und Gruppe ändern (Vorschau, Bestätigung, Rückgängig).
struct RechteView: View {
    @State private var s = RechteSteuerung()
    @State private var undoFrage = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView { VStack(alignment: .leading, spacing: 0) { kopf; Divider(); inhalt } }
            if s.anzahlFuerBestaetigung > 0 {
                Divider()
                fuss
            }
        }
        .sheet(isPresented: Binding(get: { s.fragtNach }, set: { if !$0 { s.nachfrageVerwerfen() } })) { RechteBestaetigung(s: s) }
        .alert(Text("rch.undo.title"), isPresented: $undoFrage) {
            Button("rch.undo.go") { s.rueckgaengig() }
            Button("run.cancel", role: .cancel) {}
        } message: {
            if let p = s.letztes { Text("rch.undo.text \(p.schritte.count)") }
        }
    }

    // MARK: Kopf

    private var kopf: some View {
        VStack(alignment: .leading, spacing: 12) {
            Eyebrow("nav.rechte")
            AkzentTitel(lead: "rch.lead", accent: "rch.accent", size: 34)
            Text("rch.intro").font(.system(size: 13)).foregroundStyle(Theme.muted).frame(maxWidth: 720, alignment: .leading)
            HStack(spacing: 10) {
                Button("rch.choose") { if let u = waehlen() { s.waehle(u) } }.knopf(s.pfade.isEmpty)
                Text(verbatim: s.pfade.count == 1 ? s.pfade[0] : (s.pfade.isEmpty ? "" : "\(s.pfade.count) ×"))
                    .font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.muted).lineLimit(1).truncationMode(.middle)
                if s.liest { ProgressView().controlSize(.small) }
                Spacer(minLength: 0)
            }
            if !s.pfade.isEmpty {
                Toggle("rch.opt.recursive", isOn: Bindable(s).rekursiv).toggleStyle(.checkbox).font(.system(size: 12))
                HStack(alignment: .top, spacing: 28) {
                    ModusGitter(titel: "rch.files", eingabe: Bindable(s).dateien)
                    ModusGitter(titel: "rch.folders", eingabe: Bindable(s).ordner)
                    gruppeAuswahl
                    Spacer(minLength: 0)
                }
                Text("rch.safe").font(.system(size: 11)).foregroundStyle(Theme.muted).frame(maxWidth: 720, alignment: .leading)
            }
        }
        .padding(.horizontal, 28).padding(.vertical, 22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .disabled(s.arbeitet)
    }

    private var gruppeAuswahl: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("rch.group").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.ink)
            Picker("", selection: Bindable(s).gruppe) {
                Text("rch.unchanged").tag(gid_t?.none)
                ForEach(s.gruppen, id: \.self) { Text(verbatim: Rechte.gruppenName($0)).tag(gid_t?.some($0)) }
            }
            .labelsHidden().frame(width: 180)
            Text("rch.owner.note").font(.system(size: 11)).foregroundStyle(Theme.muted).frame(width: 180, alignment: .leading)
        }
    }

    // MARK: Inhalt

    @ViewBuilder private var inhalt: some View {
        if let m = s.meldung { zeile(Text(verbatim: m), Theme.muted) }
        if let m = s.fehlt { zeile(Text(verbatim: m), Theme.warnung) }
        if let b = s.bericht {
            VStack(alignment: .leading, spacing: 4) {
                if b.ohneProtokoll { Text("rch.report.noLog").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.warnung) }
                else { Text("rch.report \(b.geaendert)").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink) }
                if !b.uebersprungen.isEmpty {
                    Text("rch.report.skipped \(b.uebersprungen.count)").font(.system(size: 12)).foregroundStyle(Theme.warnung)
                }
            }
            .padding(.horizontal, 28).padding(.top, 14).frame(maxWidth: .infinity, alignment: .leading)
        }
        if let r = s.rueckgaengigBericht { zeile(Text("rch.undone \(r.zurueck) \(r.uebersprungen.count)"), Theme.ink) }
        if let p = s.letztes {
            HStack(spacing: 10) {
                Text("rch.last \(p.schritte.count) \(p.datum.formatted(date: .abbreviated, time: .shortened))")
                    .font(.system(size: 12)).foregroundStyle(Theme.muted)
                Button("rch.undo") { undoFrage = true }.knopf().disabled(s.arbeitet)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 28).padding(.top, 14)
        }
        if let v = s.vorschau { vorschauListe(v) }
    }

    private func zeile(_ t: Text, _ farbe: Color) -> some View {
        t.font(.system(size: 13)).foregroundStyle(farbe)
            .padding(.horizontal, 28).padding(.top, 14).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func vorschauListe(_ v: Rechte.Vorschau) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                Text("rch.summary \(v.auszufuehren.count) \(v.schonSo) \(v.fremde + v.uebersprungen)")
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
                if v.zuViele { Text("rch.conflict.tooMany \(Rechte.maxEintraege)").font(.system(size: 12)).foregroundStyle(Theme.warnung) }
                ForEach(Array(v.warnungen).sorted { $0.rawValue < $1.rawValue }, id: \.self) {
                    Text(ls("rch.warn." + $0.rawValue)).font(.system(size: 12)).foregroundStyle(Theme.warnung)
                }
            }
            .padding(.horizontal, 28).padding(.vertical, 12)
            Divider()
            // Nur die ersten 500 Zeilen zeigen: Die Liste ist eine Übersicht, ausgeführt wird immer alles Angezeigte (Zahl oben).
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(v.zeilen.filter { $0.aendert || $0.konflikt != nil }.prefix(500)) { z in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: z.pfad).font(.system(size: 11, design: .monospaced)).foregroundStyle(z.konflikt == nil ? Theme.ink : Theme.muted)
                            .lineLimit(1).truncationMode(.middle)
                        HStack(spacing: 6) {
                            Text(verbatim: Rechte.symbolisch(z.altModus) + " " + Rechte.oktal(z.altModus))
                                .font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.muted)
                            Text("→").font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.accent)
                            Text(verbatim: Rechte.symbolisch(z.neuModus) + " " + Rechte.oktal(z.neuModus))
                                .font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.ink)
                            if z.altGid != z.neuGid {
                                Text(verbatim: Rechte.gruppenName(z.altGid) + " → " + Rechte.gruppenName(z.neuGid))
                                    .font(.system(size: 11)).foregroundStyle(Theme.ink)
                            }
                            Text(verbatim: Rechte.benutzerName(z.uid)).font(.system(size: 11)).foregroundStyle(Theme.muted)
                            if let k = z.konflikt { Text(ls("rch.conflict." + k.rawValue)).font(.system(size: 11)).foregroundStyle(Theme.warnung) }
                        }
                    }
                    .padding(.horizontal, 28).padding(.vertical, 4).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private var fuss: some View {
        HStack(spacing: 10) {
            Text("rch.foot").font(.system(size: 12)).foregroundStyle(Theme.muted).lineLimit(1)
            Spacer(minLength: 8)
            Button("rch.go") { s.nachfragen() }.knopf(true).disabled(!s.kannStarten)
        }
        .padding(.horizontal, 28).padding(.vertical, 12)
        .background(Theme.surface)
    }

    private func waehlen() -> [URL]? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        return panel.runModal() == .OK ? panel.urls : nil
    }
}

/// 3×3-Kästchen für lesen, schreiben, ausführen.
private struct ModusGitter: View {
    let titel: LocalizedStringKey
    @Binding var eingabe: RechteSteuerung.ModusEingabe

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: $eingabe.aendern) { Text(titel).font(.system(size: 12, weight: .medium)) }.toggleStyle(.checkbox)
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 4) {
                GridRow {
                    Text(verbatim: "")
                    ForEach(["rch.r", "rch.w", "rch.x"], id: \.self) { Text(ls($0)).font(.system(size: 11)).foregroundStyle(Theme.muted) }
                }
                ForEach(0..<3, id: \.self) { zeile in
                    GridRow {
                        Text(ls(["rch.owner", "rch.grp", "rch.others"][zeile])).font(.system(size: 11)).foregroundStyle(Theme.muted)
                        ForEach(0..<3, id: \.self) { spalte in
                            let bit = UInt16(0o400) >> UInt16(zeile * 3 + spalte)
                            Toggle("", isOn: Binding(get: { eingabe.bits & bit != 0 },
                                                     set: { if $0 { eingabe.bits |= bit } else { eingabe.bits &= ~bit } }))
                                .toggleStyle(.checkbox).labelsHidden()
                        }
                    }
                }
            }
            .disabled(!eingabe.aendern).opacity(eingabe.aendern ? 1 : 0.45)
            Text(verbatim: Rechte.symbolisch(eingabe.bits) + "  " + Rechte.oktal(eingabe.bits))
                .font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.muted)
        }
    }
}

/// Bestätigungsblatt: nennt die Zahl, bei Bedarf muss das Wort getippt werden.
private struct RechteBestaetigung: View {
    let s: RechteSteuerung

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            AkzentTitel(lead: "rch.confirm.lead", accent: "rch.confirm.accent", size: 28)
            Text("rch.confirm.text \(s.anzahlFuerBestaetigung)").font(.system(size: 13)).foregroundStyle(Theme.ink)
            if let v = s.vorschau {
                ForEach(Array(v.warnungen).sorted { $0.rawValue < $1.rawValue }, id: \.self) {
                    Text(ls("rch.warn." + $0.rawValue)).font(.system(size: 12)).foregroundStyle(Theme.warnung)
                }
            }
            if s.brauchtWort {
                Text("rch.confirm.type \(RechteSteuerung.bestaetigungswort)").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.warnung)
                TextField("", text: Bindable(s).wort).luroFeld()
            }
            Text("rch.confirm.undo").font(.system(size: 12)).foregroundStyle(Theme.muted)
            HStack {
                Spacer()
                Button("run.cancel") { s.nachfrageVerwerfen() }.knopf(true).keyboardShortcut(.defaultAction)
                Button("rch.confirm.go") { s.bestaetigen() }.knopf().disabled(s.brauchtWort && !s.wortOk)
            }
        }
        .padding(28).frame(width: 480).background(Theme.bg)
    }
}

private func ls(_ schluessel: String) -> LocalizedStringKey { LocalizedStringKey(schluessel) }
