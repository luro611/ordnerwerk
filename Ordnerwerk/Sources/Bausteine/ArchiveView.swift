import SwiftUI
import AppKit

/// Baustein „Archive“: ZIP/TAR wie einen Ordner ansehen (nur lesen) und in einen neuen Ordner entpacken.
struct ArchiveView: View {
    @State private var s = ArchiveSteuerung()
    @State private var undoFrage = false
    @State private var passwort = ""

    @ViewBuilder private var inhaltOderLeer: some View {
        if s.archiv == nil && !s.liest {
            Leerzustand(symbol: Baustein.archive.symbol, lead: "arc.lead", accent: "arc.accent", intro: "arc.intro") {
                Button("arc.choose") { waehlen() }.knopf(true).keyboardShortcut("o", modifiers: .command)
                if let p = s.letztes {
                    Text("arc.last \(p.anzahl) \(p.datum.formatted(date: .abbreviated, time: .shortened))")
                        .font(.callout).foregroundStyle(.secondary)
                    Button("arc.undo") { undoFrage = true }.knopf().disabled(s.arbeitet)
                }
            }
        } else { seite }
    }

    var body: some View {
        inhaltOderLeer
        .alert(Text("arc.open.password.title"), isPresented: Binding(get: { s.fragtLesePasswort }, set: { if !$0 { s.fragtLesePasswort = false } })) {
            SecureField("arc.password", text: $passwort)
            Button("arc.open.password.go") { let pw = passwort; passwort = ""; s.oeffnen(passwort: pw) }
            Button("run.cancel", role: .cancel) { passwort = ""; s.lesePasswortVerwerfen() }
        } message: {
            Text("arc.open.password.text")
        }
        .alert(Text("arc.undo.title"), isPresented: $undoFrage) {
            Button("arc.undo.go") { s.rueckgaengig() }
            Button("run.cancel", role: .cancel) {}
        } message: {
            if let p = s.letztes { Text("arc.undo.text \(p.ziel)") }
        }
    }

    private func waehlen() { if let u = archivWaehlen() { s.waehleArchiv(u) } }

    private var seite: some View {
        VStack(alignment: .leading, spacing: 0) {
            kopf
            Divider()
            inhalt
            if s.vorschau != nil {
                Divider()
                fuss
            }
        }
        .alert(Text("arc.confirm.title"), isPresented: Binding(get: { s.fragtNach }, set: { if !$0 { s.nachfrageVerwerfen() } })) {
            if s.vorschau?.verschluesselt == true && s.lesePasswort == nil { SecureField("arc.password", text: $passwort) }
            Button("arc.confirm.go") { let pw = passwort; passwort = ""; s.bestaetigen(passwort: pw) }
            Button("run.cancel", role: .cancel) { passwort = ""; s.nachfrageVerwerfen() }
        } message: {
            if let v = s.vorschau {
                if v.verschluesselt && s.lesePasswort == nil { Text("arc.confirm.password \(v.anzahl) \(v.zielPfad)") }
                else { Text("arc.confirm.text \(v.anzahl) \(v.zielPfad)") }
            }
        }
    }

    private var kopf: some View {
        VStack(alignment: .leading, spacing: 0) {
            SeitenTitel(symbol: Baustein.archive.symbol, lead: "arc.lead", accent: "arc.accent", intro: "arc.intro") {
                if s.liest { ProgressView().controlSize(.small) }
                Button("arc.choose") { waehlen() }.knopf(true).disabled(s.arbeitet).keyboardShortcut("o", modifiers: .command)
            }
            VStack(alignment: .leading, spacing: 10) {
                PfadAnzeige(pfad: s.archiv?.path, symbol: "archivebox")
                if s.inhalt != nil {
                    HStack(spacing: 8) {
                        Button { s.geheZu(teile: 0) } label: { Image(systemName: "archivebox") }.buttonStyle(.borderless)
                        ForEach(Array(s.pfadTeile.enumerated()), id: \.offset) { i, t in
                            Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                            Button(t) { s.geheZu(teile: i + 1) }.buttonStyle(.borderless)
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
            .padding(.horizontal, 24).padding(.bottom, 14)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .disabled(s.arbeitet)
    }

    @ViewBuilder private var inhalt: some View {
        if let m = s.meldung { zeile(Text(verbatim: m), Theme.muted) }
        if let b = s.bericht { berichtZeile(b) }
        if let m = s.rueckgaengigMeldung { zeile(Text(verbatim: m), Theme.ink) }
        if let p = s.letztes {
            HStack(spacing: 10) {
                Text("arc.last \(p.anzahl) \(p.datum.formatted(date: .abbreviated, time: .shortened))").font(.system(size: 12)).foregroundStyle(Theme.muted)
                Button("arc.undo") { undoFrage = true }.knopf().disabled(s.arbeitet)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 28).padding(.top, 14)
        }
        if let i = s.inhalt, !i.eintraege.isEmpty { liste(i) } else { Spacer() }
    }

    private func berichtZeile(_ b: Archive.Bericht) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            switch b.ausgang {
            case .fertig: Text("arc.report \(b.protokoll?.anzahl ?? 0)").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
            case .abgebrochen: Text("arc.report.cancel").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.warnung)
            case .fehler: Text("arc.report.error").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.warnung)
            }
            ForEach(b.hinweise, id: \.self) { Text(verbatim: $0).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.muted) }
            if b.ausgang == .fertig {
                Button("plz.finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: b.zielPfad)]) }
                    .buttonStyle(.borderless).font(.system(size: 12))
            }
        }
        .padding(.horizontal, 28).padding(.top, 14).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func zeile(_ t: Text, _ farbe: Color) -> some View {
        t.font(.system(size: 13)).foregroundStyle(farbe)
            .padding(.horizontal, 28).padding(.top, 14).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func liste(_ i: Archive.Inhalt) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(i.abgeschnitten ? "arc.count.cut \(Archive.maxEintraege)" : "arc.count \(i.eintraege.count) \(Anzeige.bytes(i.gesamtGroesse))")
                .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink).padding(.horizontal, 28).padding(.vertical, 12)
            Divider()
            List(selection: Bindable(s).auswahl) {
                if !s.pfad.isEmpty {
                    Button { s.hoch() } label: { Label("arc.up", systemImage: "arrow.turn.left.up") }.buttonStyle(.borderless)
                }
                ForEach(s.ebene) { k in
                    HStack(spacing: 8) {
                        Image(systemName: k.istOrdner ? "folder" : (k.istLink ? "link" : "doc")).foregroundStyle(k.istOrdner ? Theme.accent : Theme.muted).frame(width: 16)
                        Text(verbatim: k.name).font(.system(size: 12)).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 8)
                        if k.istOrdner { Text("arc.items \(k.anzahl)").font(.system(size: 11)).foregroundStyle(Theme.muted) }
                        Text(verbatim: Anzeige.bytes(k.groesse)).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.muted)
                        Text(verbatim: k.datum).font(.system(size: 11)).foregroundStyle(Theme.muted).frame(width: 90, alignment: .trailing)
                    }
                    .tag(k.pfad)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { s.betrete(k) }
                }
            }
            .listStyle(.plain)
            Divider()
            HStack(spacing: 10) {
                Button("arc.extract.sel") { if let z = zielWaehlen() { s.vorbereiten(alles: false, zielBasis: z) } }
                    .knopf().disabled(s.auswahl.isEmpty || s.arbeitet)
                Button("arc.extract.all") { if let z = zielWaehlen() { s.vorbereiten(alles: true, zielBasis: z) } }
                    .knopf(true).disabled(s.arbeitet)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 28).padding(.vertical, 10)
        }
    }

    private var fuss: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let v = s.vorschau {
                Text("arc.preview \(v.anzahl) \(Anzeige.bytes(v.groesse))").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
                Text(verbatim: v.zielPfad).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.muted).lineLimit(1).truncationMode(.middle)
                if let k = v.konflikt { Text(LocalizedStringKey("arc.conflict." + k.rawValue)).font(.system(size: 12)).foregroundStyle(Theme.warnung) }
                if v.netzlaufwerk { Text("arc.network").font(.system(size: 11)).foregroundStyle(Theme.muted) }
                if s.arbeitet { fortschritt }
                HStack(spacing: 10) {
                    if s.arbeitet { Button("run.cancel") { s.abbrechen() }.knopf() }
                    Spacer(minLength: 8)
                    Button("arc.go") { s.nachfragen() }.knopf(true).disabled(!s.kannStarten)
                }
            }
        }
        .padding(.horizontal, 28).padding(.vertical, 12).background(Theme.surface)
    }

    @ViewBuilder private var fortschritt: some View {
        VStack(alignment: .leading, spacing: 4) {
            switch s.phase {
            case .entpacken(let n?):
                Text("arc.step.extract.percent \(n)").font(.system(size: 12))
                ProgressView(value: Double(n), total: 100)
            case .pruefen:
                Text("arc.step.check").font(.system(size: 12))
                ProgressView().progressViewStyle(.linear)
            default:
                Text("arc.step.extract").font(.system(size: 12))
                ProgressView().progressViewStyle(.linear)
            }
        }
    }

    private func archivWaehlen() -> URL? {
        let p = NSOpenPanel()
        p.canChooseFiles = true; p.canChooseDirectories = false; p.allowsMultipleSelection = false
        return p.runModal() == .OK ? p.url : nil
    }
    private func zielWaehlen() -> URL? {
        let p = NSOpenPanel()
        p.canChooseFiles = false; p.canChooseDirectories = true; p.canCreateDirectories = true; p.allowsMultipleSelection = false
        p.prompt = String(localized: "arc.target.prompt")
        return p.runModal() == .OK ? p.url : nil
    }
}
