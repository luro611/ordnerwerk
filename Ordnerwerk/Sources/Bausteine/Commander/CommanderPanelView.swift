import SwiftUI
import AppKit

/// Ein Panel: Kopf mit Ort und Pfadzeile, Spaltenkopf, Liste, Infozeile.
struct CommanderPanelView: View {
    let panel: CommanderPanel
    let steuerung: CommanderSteuerung
    @State private var breite: CGFloat = 400
    @State private var eingabe = ""
    @FocusState private var feldFokus: Bool

    private var aktiv: Bool { steuerung.aktiv == panel.seite }
    private var eingabeAktiv: Bool { steuerung.pfadEingabe == panel.seite }

    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(aktiv ? Theme.accent : Theme.line).frame(height: aktiv ? 2 : 1)
            kopf
            Rectangle().fill(Theme.line).frame(height: 1)
            spaltenkopf
            Rectangle().fill(Theme.line).frame(height: 1)
            inhalt
            Rectangle().fill(Theme.line).frame(height: 1)
            fuss
        }
        .background(Theme.surface)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { breite = $0 }
        .onChange(of: steuerung.pfadEingabe) { _, neu in
            if neu == panel.seite { eingabe = panel.pfad; feldFokus = true }
        }
    }

    // MARK: Kopf

    private var kopf: some View {
        HStack(spacing: 4) {
            ortsMenu
            knopf("chevron.left", "cmd.zurueck", an: panel.historie.kannZurueck) { panel.zurueck() }
            knopf("chevron.right", "cmd.vor", an: panel.historie.kannVor) { panel.vor() }
            if eingabeAktiv {
                TextField("cmd.pfad.prompt", text: $eingabe)
                    .luroFeld()
                    .font(AppFont.mono(12))
                    .focused($feldFokus)
                    .onSubmit { panel.gehe(zu: eingabe); beendeEingabe() }
                    .onExitCommand { beendeEingabe() }
            } else {
                pfadleiste
            }
            if panel.volume?.nurLesen == true || panel.einstufung?.systembereich == true {
                Image(systemName: "lock").font(.system(size: 11)).foregroundStyle(Theme.muted)
                    .help(Text("cmd.hint.readonly"))
            }
            knopf(panel.versteckte ? "eye" : "eye.slash", "cmd.versteckte", an: true) { panel.setzeVersteckte(!panel.versteckte) }
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .frame(height: 38)
    }

    private func beendeEingabe() {
        steuerung.pfadEingabe = nil
        steuerung.fokusZurueck()
    }

    private func knopf(_ symbol: String, _ hilfe: LocalizedStringKey, an: Bool, _ aktion: @escaping () -> Void) -> some View {
        Button(action: aktion) {
            Image(systemName: symbol).font(.system(size: 12, weight: .medium)).frame(width: 22, height: 22)
                .foregroundStyle(an ? Theme.ink : Theme.muted)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(!an).help(Text(hilfe))
    }

    private var ortsMenu: some View {
        Menu {
            // Volumes zuerst (Entscheidung von Lutz, 06.12.2026), darunter die Ordner.
            ForEach(CommanderOrte.volumes()) { o in ortKnopf(o) }
            Divider()
            ForEach(CommanderOrte.standard()) { o in ortKnopf(o) }
            if !steuerung.zuletzt.isEmpty {
                Divider()
                Text("cmd.ort.zuletzt")
                ForEach(steuerung.zuletzt, id: \.self) { p in
                    Button { panel.gehe(zu: p) } label: { Text(verbatim: p) }
                }
            }
            Divider()
            Button("cmd.ort.eingeben") { steuerung.pfadEingabe = panel.seite }
        } label: {
            Image(systemName: "folder").font(.system(size: 12, weight: .medium)).frame(width: 22, height: 22)
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .help(Text("cmd.ort.hilfe"))
    }

    @ViewBuilder private func ortKnopf(_ o: CommanderOrte.Ort) -> some View {
        Button { panel.gehe(zu: o.pfad) } label: {
            Label { if let k = o.titelSchluessel { Text(LocalizedStringKey(k)) } else { Text(verbatim: o.name ?? o.pfad) } }
                icon: { Image(systemName: o.symbol) }
        }
    }

    private struct Segment: Identifiable { var id: String { pfad }; var name: String; var pfad: String }

    private var segmente: [Segment] {
        var teile: [Segment] = []
        var aktuell = ""
        for t in panel.pfad.split(separator: "/") {
            aktuell += "/" + t
            teile.append(Segment(name: String(t), pfad: aktuell))
        }
        return teile
    }

    private var pfadleiste: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
                Button { panel.gehe(zu: "/") } label: { Text(verbatim: "/").font(AppFont.mono(12)).foregroundStyle(Theme.muted) }
                    .buttonStyle(.plain)
                ForEach(Array(segmente.enumerated()), id: \.element.id) { i, s in
                    if i > 0 { Text(verbatim: "›").font(AppFont.mono(12)).foregroundStyle(Theme.line).padding(.horizontal, 4) }
                    Button { panel.gehe(zu: s.pfad) } label: {
                        Text(verbatim: s.name).font(AppFont.mono(12, medium: i == segmente.count - 1))
                            .foregroundStyle(i == segmente.count - 1 ? Theme.ink : Theme.muted)
                    }.buttonStyle(.plain)
                }
            }
            .padding(.vertical, 2)
        }
        .defaultScrollAnchor(.trailing)
        .frame(maxWidth: .infinity, alignment: .leading)
        .help(Text(verbatim: panel.pfad))
        .accessibilityLabel(Text(verbatim: panel.pfad))
    }

    // MARK: Spaltenkopf

    private var spaltenkopf: some View {
        let m = CommanderMasse.self
        return HStack(spacing: 0) {
            Spacer().frame(width: m.nameX)
            kopfSpalte("cmd.col.name", .name).frame(maxWidth: .infinity, alignment: .leading)
            Spacer().frame(width: 8)
            kopfSpalte("cmd.col.size", .groesse).frame(width: m.groesseBreite, alignment: .trailing)
            if m.zeigtDatum(breite: breite) {
                kopfSpalte("cmd.col.date", .datum).padding(.leading, 8).frame(width: m.datumBreite, alignment: .leading)
            }
            Spacer().frame(width: m.rand)
        }
        .frame(height: 24)
        .background(Theme.bg.opacity(0.5))
    }

    private func kopfSpalte(_ titel: LocalizedStringKey, _ spalte: Commander.Spalte) -> some View {
        let aktivSpalte = panel.sortierung.spalte == spalte
        return Button { panel.sortiere(nach: spalte) } label: {
            HStack(spacing: 3) {
                Text(titel).font(AppFont.label(11, weight: .semibold)).textCase(.uppercase).tracking(0.8)
                    .foregroundStyle(aktivSpalte ? Theme.ink : Theme.muted)
                if aktivSpalte {
                    Image(systemName: panel.sortierung.aufsteigend ? "chevron.up" : "chevron.down")
                        .font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.accent)
                }
            }
        }.buttonStyle(.plain)
    }

    // MARK: Inhalt

    @ViewBuilder private var inhalt: some View {
        switch panel.zustand {
        case .keinZugriff: zugriffKarte
        case .fehler(let text): hinweisKarte(titel: "cmd.fehler.titel", text: Text(verbatim: text))
        default:
            CommanderPanelTabelle(panel: panel, steuerung: steuerung)
                .overlay(alignment: .top) { listenHinweis }
        }
    }

    @ViewBuilder private var listenHinweis: some View {
        if panel.zustand == .liest {
            HStack(spacing: 8) { ProgressView().controlSize(.small); Text("cmd.status.liest").font(AppFont.mono(11)).foregroundStyle(Theme.muted) }
                .padding(.top, 36)
        } else if let m = panel.meldung {
            Text(m == .nichtGefunden ? "cmd.fehler.nichtgefunden" : "cmd.fehler.keinordner")
                .font(AppFont.text(12)).foregroundStyle(Theme.accentStrong).padding(.top, 36)
        } else if panel.zustand == .fertig && panel.eintragsAnzahl == 0 {
            Text("cmd.leer").font(AppFont.text(12)).foregroundStyle(Theme.muted).padding(.top, 36)
        }
    }

    private var zugriffKarte: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: "lock").font(.system(size: 20)).foregroundStyle(Theme.accent)
            Text("cmd.zugriff.titel").font(AppFont.serif(24)).foregroundStyle(Theme.ink)
            Text("cmd.zugriff.text").font(AppFont.text(13)).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            Button("cmd.zugriff.knopf") {
                if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") { NSWorkspace.shared.open(u) }
            }.buttonStyle(LuroKnopfStil(primaer: true))
            Button("cmd.zugriff.hoch") { panel.hoch() }.buttonStyle(LuroKnopfStil())
            Spacer()
        }
        .padding(20).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // Nach der Freigabe in macOS (oder in den Einstellungen) liest das Panel von selbst neu, ohne zweite Auswahl.
        .task(id: panel.pfad) {
            while panel.zustand == .keinZugriff, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(1000))
                if Zugriff.lesbar(panel.pfad) { panel.neuLesen(); break }
            }
        }
    }

    private func hinweisKarte(titel: LocalizedStringKey, text: Text) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(titel).font(AppFont.serif(24)).foregroundStyle(Theme.ink)
            text.font(AppFont.text(13)).foregroundStyle(Theme.muted)
            Button("cmd.zugriff.hoch") { panel.hoch() }.buttonStyle(LuroKnopfStil())
            Spacer()
        }
        .padding(20).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: Fuß

    private var fuss: some View {
        VStack(spacing: 0) {
            if let h = hinweis {
                HStack(spacing: 6) {
                    Image(systemName: h.symbol).font(.system(size: 10)).foregroundStyle(Theme.accent)
                    Text(h.text).font(AppFont.text(11)).foregroundStyle(Theme.muted).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10).padding(.vertical, 4)
                Rectangle().fill(Theme.line).frame(height: 1)
            }
            HStack(spacing: 8) {
                if panel.markAnzahl > 0 {
                    Text("cmd.info.marked \(panel.markAnzahl) \(panel.eintragsAnzahl) \(Anzeige.bytes(panel.markBytes))")
                        .foregroundStyle(Theme.accentStrong)
                } else {
                    Text("cmd.info.count \(panel.eintragsAnzahl)")
                }
                Spacer(minLength: 8)
                if let f = panel.freierPlatz { Text("cmd.info.free \(Anzeige.bytes(f))") }
            }
            .font(AppFont.mono(11)).foregroundStyle(Theme.muted).lineLimit(1)
            .padding(.horizontal, 10).frame(height: 24)
        }
    }

    private var hinweis: (symbol: String, text: LocalizedStringKey)? {
        switch panel.einstufung?.grund {
        case .paket: ("shippingbox", "cmd.hint.paket")
        case .papierkorb: ("trash", "cmd.hint.papierkorb")
        case .systembereich: ("lock", "cmd.hint.system")
        case .geschuetzt: ("lock", "cmd.hint.geschuetzt")
        case .warnung: ("exclamationmark.triangle", "cmd.hint.warnung")
        case nil: panel.volume?.nurLesen == true ? ("lock", "cmd.hint.readonly") : nil
        }
    }
}
