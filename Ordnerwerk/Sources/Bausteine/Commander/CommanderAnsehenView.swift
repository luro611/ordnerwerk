import SwiftUI
import AppKit

// MARK: F-Tasten-Leiste

/// Die Leiste unten: F2 … F10, durch Haarlinien getrennt. Jede Zelle ist klickbar und grau, wenn sie gerade nicht geht.
/// Auf Mac-Tastaturen brauchen F-Tasten oft `fn`; dieselben Befehle stehen im Menü „Commander“.
struct CommanderFLeiste: View {
    let steuerung: CommanderSteuerung

    var body: some View {
        HStack(spacing: 6) {
            ForEach(CommanderFTaste.allCases, id: \.self) { t in zelle(t) }
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .frame(height: 58)
        .background(Theme.surface)
    }

    private func zelle(_ t: CommanderFTaste) -> some View {
        let an = steuerung.istMoeglich(t)
        return Button { steuerung.fuehreAus(t.befehl, in: steuerung.aktiv) } label: {
            // Taste über der Beschriftung: so passt auch „Umbenennen“ oder „Verschieben“ in die schmale Zelle (Mindestfenster).
            VStack(spacing: 2) {
                Text(verbatim: t.taste).font(AppFont.mono(13, medium: true)).foregroundStyle(an ? Theme.accent : Theme.muted)
                Text(LocalizedStringKey(t.kurz)).font(AppFont.label(13, weight: .medium)).foregroundStyle(an ? Theme.ink : Theme.muted)
                    .lineLimit(1).minimumScaleFactor(0.75).padding(.horizontal, 4)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Capsule().fill(an ? Theme.bg : Color.clear))
            .overlay(Capsule().stroke(Theme.line, lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!an)
        .help(Text(LocalizedStringKey(t.lang)))
        .accessibilityLabel(Text(LocalizedStringKey(t.lang)))
        .accessibilityHint(Text(verbatim: t.taste))
    }
}

// MARK: Rückfrage „Programm öffnen?“

struct CommanderOeffnenFrageBlatt: View {
    let steuerung: CommanderSteuerung
    @Bindable var frage: CommanderOeffnenFrage
    @State private var falle: Any?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Eyebrow("nav.commander")
            if frage.art == .skript { AkzentTitel(lead: "cmd.open.skript.lead", accent: "cmd.open.skript.accent", size: 26) }
            else { AkzentTitel(lead: "cmd.open.prog.lead", accent: "cmd.open.prog.accent", size: 26) }
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: frage.name).font(AppFont.mono(13, medium: true)).foregroundStyle(Theme.ink)
                    .lineLimit(2).truncationMode(.middle)
                Text(verbatim: frage.pfad).font(AppFont.mono(11)).foregroundStyle(Theme.muted)
                    .lineLimit(2).truncationMode(.middle)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10).background(RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: Theme.radius).stroke(Theme.line, lineWidth: 1))
            Text(frage.art == .skript ? "cmd.open.skript.text" : "cmd.open.prog.text")
                .font(AppFont.text(13)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                // Der Standardknopf ist „Abbrechen“ (Enter), nie „Öffnen“.
                Button("cmd.open.ja") { steuerung.oeffnenBestaetigen() }
                    .buttonStyle(LuroKnopfStil()).disabled(!frage.freigegeben)
                Button("run.cancel") { steuerung.oeffnenAbbrechen() }
                    .keyboardShortcut(.defaultAction).keyboardShortcut(.cancelAction).buttonStyle(LuroKnopfStil(primaer: true))
            }
        }
        .padding(24).frame(width: 520)
        .background(Theme.bg)
        .onExitCommand { steuerung.oeffnenAbbrechen() }
        .onAppear {
            falle = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
                CommanderTasten.blattVerschluckt(keyCode: e.keyCode, wiederholung: e.isARepeat) ? nil : e
            }
        }
        .onDisappear { if let f = falle { NSEvent.removeMonitor(f); falle = nil } }
    }
}

// MARK: Info-Blatt mit Ordnergröße

struct CommanderInfoBlatt: View {
    let steuerung: CommanderSteuerung
    @Bindable var info: CommanderInfoAnfrage

    private static let datum: DateFormatter = {
        let f = DateFormatter(); f.dateStyle = .medium; f.timeStyle = .medium; return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Eyebrow("nav.commander")
            AkzentTitel(lead: "cmd.inf.lead", accent: "cmd.inf.accent", size: 26)
            Text(verbatim: info.daten.name).font(AppFont.mono(13, medium: true)).foregroundStyle(Theme.ink)
                .lineLimit(2).truncationMode(.middle)
            VStack(alignment: .leading, spacing: 6) {
                zeile("cmd.inf.art", Text(artText))
                zeile("cmd.inf.pfad", Text(verbatim: info.daten.pfad).font(AppFont.mono(11)))
                if let z = info.daten.linkZiel { zeile("cmd.inf.linkziel", Text(verbatim: z).font(AppFont.mono(11))) }
                if info.daten.art != .ordner {
                    zeile("cmd.inf.groesse", Text(verbatim: "\(Anzeige.bytes(info.daten.groesse))  (\(info.daten.groesse.formatted()) B)"))
                }
                zeile("cmd.inf.geaendert", Text(verbatim: datum(info.daten.geaendertNs)))
                zeile("cmd.inf.erstellt", Text(verbatim: datum(info.daten.erstelltNs)))
                zeile("cmd.inf.rechte", Text(verbatim: "\(info.daten.rechteText)  ·  \(String(info.daten.modus & 0o7777, radix: 8))  ·  \(info.daten.besitzer)")
                    .font(AppFont.mono(11)))
                if info.daten.nurInICloud { zeile("cmd.inf.icloud", Text("cmd.inf.icloud.text")) }
            }
            if info.daten.art == .ordner { ordnergroesse }
            HStack {
                Spacer()
                Button("cmd.inf.schliessen") { steuerung.infoSchliessen() }
                    .keyboardShortcut(.defaultAction).keyboardShortcut(.cancelAction).buttonStyle(LuroKnopfStil(primaer: true))
            }
        }
        .padding(24).frame(width: 520)
        .background(Theme.bg)
        .onExitCommand { steuerung.infoSchliessen() }
        .onDisappear { info.abbruch.setzen() }
    }

    private var artText: LocalizedStringKey {
        switch info.daten.art {
        case .datei: "cmd.inf.art.datei"
        case .ordner: info.daten.istPaket ? "cmd.inf.art.paket" : "cmd.inf.art.ordner"
        case .symlink: "cmd.inf.art.link"
        case .sonstiges: "cmd.inf.art.sonst"
        }
    }

    private func datum(_ ns: Int64) -> String {
        ns == 0 ? "–" : Self.datum.string(from: Date(timeIntervalSince1970: TimeInterval(ns) / 1_000_000_000))
    }

    private func zeile(_ titel: LocalizedStringKey, _ wert: Text) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(titel).font(AppFont.label(11, weight: .semibold)).textCase(.uppercase).tracking(0.8)
                .foregroundStyle(Theme.muted).frame(width: 100, alignment: .leading)
            wert.font(AppFont.text(12)).foregroundStyle(Theme.ink).lineLimit(3).truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Größe des Ordnerbaums: Knopf, Fortschritt mit Abbrechen, Ergebnis.
    private var ordnergroesse: some View {
        VStack(alignment: .leading, spacing: 8) {
            Rectangle().fill(Theme.line).frame(height: 1)
            HStack(spacing: 10) {
                Text("cmd.inf.ordnergroesse").font(AppFont.label(11, weight: .semibold)).textCase(.uppercase).tracking(0.8)
                    .foregroundStyle(Theme.muted)
                Spacer()
                if info.rechnet {
                    ProgressView().controlSize(.small)
                    Button("run.cancel") { steuerung.groesseAbbrechen() }.buttonStyle(LuroKnopfStil())
                } else {
                    Button(info.groesse == nil ? "cmd.inf.berechnen" : "cmd.inf.neuberechnen") { steuerung.groesseBerechnen() }
                        .buttonStyle(LuroKnopfStil())
                }
            }
            if let g = info.groesse {
                Text("cmd.inf.summe \(g.dateien) \(g.ordner) \(Anzeige.bytes(g.bytes))")
                    .font(AppFont.text(14, weight: .medium)).foregroundStyle(Theme.ink)
                Text("cmd.inf.belegt \(Anzeige.bytes(g.belegt))").font(AppFont.text(12)).foregroundStyle(Theme.muted)
                if g.links > 0 { Text("cmd.inf.links \(g.links)").font(AppFont.text(12)).foregroundStyle(Theme.muted) }
                if g.uebersprungen > 0 { Text("cmd.inf.uebersprungen \(g.uebersprungen)").font(AppFont.text(12)).foregroundStyle(Theme.muted) }
                if g.abgebrochen { Text("cmd.inf.abgebrochen").font(AppFont.text(12)).foregroundStyle(Theme.accentStrong) }
            }
        }
    }
}
