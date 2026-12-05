import SwiftUI
import AppKit

/// Verlauf-Blatt und Wiederanlauf-Oberfläche (Schritt 5). Nichts hier geschieht von selbst: jeder verändernde Schritt
/// braucht einen Klick und eine Rückfrage.

// MARK: Verlauf

struct CommanderVerlaufBlatt: View {
    let steuerung: CommanderSteuerung
    @State private var frage: CommanderVerlauf.Eintrag?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Eyebrow("nav.commander")
            AkzentTitel(lead: "cmd.verlauf.lead", accent: "cmd.verlauf.accent", size: 26)
            Text("cmd.verlauf.hinweis").font(AppFont.text(12)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            if steuerung.verlauf.isEmpty {
                Text(steuerung.verlaufLaedt ? "" : tr("cmd.verlauf.leer")).font(AppFont.text(13)).foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, minHeight: 80, alignment: .center)
            } else {
                ScrollView {
                    VStack(spacing: 0) { ForEach(steuerung.verlauf) { zeile($0) } }
                }
                .frame(height: 300)
                .overlay(RoundedRectangle(cornerRadius: Theme.radius).stroke(Theme.line, lineWidth: 1))
            }
            HStack {
                Spacer()
                Button("cmd.rep.schliessen") { steuerung.verlaufOffen = false }.keyboardShortcut(.defaultAction)
                    .buttonStyle(LuroKnopfStil(primaer: true))
            }
        }
        .padding(24).frame(width: 660)
        .background(Theme.bg)
        .confirmationDialog(Text("cmd.verlauf.frage"), isPresented: Binding(get: { frage != nil }, set: { if !$0 { frage = nil } }),
                            titleVisibility: .visible, presenting: frage) { e in
            Button("cmd.verlauf.zuruecknehmen") { steuerung.verlaufZuruecknehmen(e) }
            Button("run.cancel", role: .cancel) {}
        } message: { _ in Text("cmd.verlauf.frage.text") }
    }

    private func zeile(_ e: CommanderVerlauf.Eintrag) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: CommanderVerlaufTexte.aktion(e.aktion)).font(AppFont.text(13, weight: .medium)).foregroundStyle(Theme.ink)
                Text(verbatim: untertitel(e)).font(AppFont.mono(11)).foregroundStyle(Theme.muted).lineLimit(2)
                if let t = steuerung.verlaufErgebnis[e.url] {
                    Text(verbatim: t).font(AppFont.text(11)).foregroundStyle(Theme.accentStrong)
                }
            }
            Spacer(minLength: 8)
            if e.kannZurueck {
                Button("cmd.verlauf.zuruecknehmen") { frage = e }
                    .buttonStyle(LuroKnopfStil()).disabled(steuerung.rueckgaengigLaeuft || steuerung.lauf.aktiv)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
    }

    private func untertitel(_ e: CommanderVerlauf.Eintrag) -> String {
        var teile = [e.start.formatted(date: .abbreviated, time: .shortened)]
        if steuerung.sitzungsJournale.contains(e.url) { teile.append(tr("cmd.verlauf.sitzung")) }
        let ende = CommanderVerlaufTexte.ende(e)
        if !ende.isEmpty { teile.append(ende) }
        if e.zurueckgenommen { teile.append(tr("cmd.verlauf.zurueckgenommen")) }
        else if e.kannZurueck { teile.append(tr("cmd.verlauf.schritte \(e.schritte)")) }
        else { teile.append(tr("cmd.verlauf.nichtsZurueck")) }
        return teile.joined(separator: " · ")
    }
}

// MARK: Wiederanlauf: Hinweiszeile und Blatt „Unterbrochene Aktion“

struct CommanderWiederanlaufBanner: View {
    let steuerung: CommanderSteuerung

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle").font(.system(size: 13)).foregroundStyle(Theme.accentStrong)
            Text("cmd.wa.banner \(steuerung.unterbrochene.count)").font(AppFont.text(12)).foregroundStyle(Theme.ink).lineLimit(2)
            Spacer(minLength: 8)
            Button("cmd.wa.ansehen") { steuerung.wiederanlaufOeffnen() }.buttonStyle(LuroKnopfStil(primaer: true))
        }
        .padding(.horizontal, 16).padding(.vertical, 7)
        .background(Theme.surface)
    }
}

struct CommanderWiederanlaufBlatt: View {
    let steuerung: CommanderSteuerung
    @State private var frage: Frage?

    struct Frage: Identifiable {
        let id = UUID()
        var url: URL
        var schritt: CommanderWiederanlauf.Schritt
        var titel: String
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Eyebrow("nav.commander")
            AkzentTitel(lead: "cmd.wa.lead", accent: "cmd.wa.accent", size: 26)
            Text("cmd.wa.hinweis").font(AppFont.text(12)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(steuerung.unterbrochene, id: \.url) { karte($0) }
                }
            }
            .frame(minHeight: 120, maxHeight: 340)
            if let m = steuerung.wiederanlaufMeldung { Text(verbatim: m).font(AppFont.text(12)).foregroundStyle(Theme.accentStrong) }
            HStack {
                if steuerung.wiederanlaufArbeitet { ProgressView().controlSize(.small) }
                Spacer()
                Button("cmd.rep.schliessen") { steuerung.wiederanlaufOffen = false }.keyboardShortcut(.defaultAction)
                    .buttonStyle(LuroKnopfStil(primaer: true))
            }
        }
        .padding(24).frame(width: 680)
        .background(Theme.bg)
        .confirmationDialog(Text("cmd.wa.frage"), isPresented: Binding(get: { frage != nil }, set: { if !$0 { frage = nil } }),
                            titleVisibility: .visible, presenting: frage) { f in
            Button(f.titel) { steuerung.wiederanlauf(f.schritt, fuer: f.url) }
            Button("run.cancel", role: .cancel) {}
        }
    }

    private func karte(_ b: CommanderWiederanlauf.Befund) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            let wann = b.start.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "–"
            Text(verbatim: tr("cmd.wa.vom \(CommanderVerlaufTexte.aktion(b.aktion)) \(wann)")).font(AppFont.text(14, weight: .medium)).foregroundStyle(Theme.ink)
            if b.beschaedigt { Text("cmd.wa.beschaedigt").font(AppFont.text(12)).foregroundStyle(Theme.accentStrong) }
            if b.offene.isEmpty && b.zwischendateien.isEmpty {
                Text("cmd.wa.nichts").font(AppFont.text(12)).foregroundStyle(Theme.muted)
            }
            ForEach(Array(b.offene.enumerated()), id: \.offset) { _, o in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: "#\(o.nr)").font(AppFont.mono(11)).foregroundStyle(Theme.muted)
                    Text(verbatim: CommanderVerlaufTexte.status(o.status)).font(AppFont.text(12)).foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if !b.zwischendateien.isEmpty {
                Text("cmd.wa.zwischen \(b.zwischendateien.count)").font(AppFont.text(12)).foregroundStyle(Theme.muted)
            }
            ForEach(b.halbe, id: \.nr) { h in
                Text("cmd.wa.halbzeile \(h.ziel.text)").font(AppFont.mono(11)).foregroundStyle(Theme.muted).lineLimit(1).truncationMode(.middle)
            }
            FlowKnoepfe {
                if b.angebote.contains(.erledigtesEintragen) { knopf(tr("cmd.wa.erledigt"), b, .erledigtesEintragen) }
                if b.angebote.contains(.rueckgaengigDesErledigten) { knopf(tr("cmd.wa.rueck"), b, .erledigtesZurueck) }
                if !b.zwischendateien.isEmpty { knopf(tr("cmd.wa.tmp \(b.zwischendateien.count)"), b, .zwischendateien) }
                ForEach(b.halbe, id: \.nr) { h in
                    knopf(tr(h.rueckgaengig ? "cmd.wa.rueckfertig" : "cmd.wa.fertigstellen"), b, .fertigstellen(nr: h.nr))
                    if h.alt != nil, !h.rueckgaengig { knopf(tr("cmd.wa.alte"), b, .alteFassung(nr: h.nr)) }
                }
                knopf(tr("cmd.wa.abschliessen"), b, .abschliessen)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: Theme.radius).stroke(Theme.line, lineWidth: 1))
    }

    private func knopf(_ titel: String, _ b: CommanderWiederanlauf.Befund, _ s: CommanderWiederanlauf.Schritt) -> some View {
        Button(titel) { frage = Frage(url: b.url, schritt: s, titel: titel) }
            .buttonStyle(LuroKnopfStil()).disabled(steuerung.wiederanlaufArbeitet)
    }
}

/// Knöpfe nebeneinander, bei Platzmangel in die nächste Zeile.
private struct FlowKnoepfe<Inhalt: View>: View {
    @ViewBuilder var inhalt: Inhalt
    var body: some View {
        // Einfach und robust: senkrecht gestapelt (die Liste ist kurz).
        VStack(alignment: .leading, spacing: 6) { inhalt }
    }
}
