import SwiftUI
import AppKit

/// Bestätigung → Fortschritt → Bericht → Rückgängig (Block 5f, Entwurf 11). Finder-Stil: Systemschrift, Systemfarben, Standardknöpfe.
/// Erscheint im Blatt „Metadaten bearbeiten“ anstelle der Vorschau, sobald Lutz nach der Vorschau „Schreiben …“ wählt.
struct MetadatenSchreibPhasen: View {
    @Bindable var steuerung: MetadatenSchreibSteuerung
    /// Zurück zur Vorschau (Abbrechen im Bestätigungsblatt).
    let zurueck: () -> Void
    /// Das Blatt schließen (Fertig im Bericht).
    let fertig: () -> Void

    var body: some View {
        Group {
            switch steuerung.phase {
            case .bestaetigung: MetadatenBestaetigungsBlatt(steuerung: steuerung, abbrechen: zurueck)
            case .laeuft: MetadatenFortschrittsBlatt(steuerung: steuerung)
            case .bericht:
                if case .aus = steuerung.rueck { MetadatenBerichtBlatt(steuerung: steuerung, fertig: fertig) }
                else { MetadatenRueckgaengigBlatt(steuerung: steuerung) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: Bestätigung

struct MetadatenBestaetigungsBlatt: View {
    @Bindable var steuerung: MetadatenSchreibSteuerung
    let abbrechen: () -> Void
    @State private var falle: Any?

    var body: some View {
        let s = steuerung.summe
        let enter = MetadatenBestaetigungsRegeln.enterWaehlt(hatWarnungen: s.hatWarnungen)
        VStack(alignment: .leading, spacing: 14) {
            Text("mbs.b.titel").font(.title2.weight(.semibold))
            Text("mbs.b.summe \(s.dateien) \(Self.bytes(s.groesse))").font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                GridRow {
                    Text("mbs.b.laufwerk").foregroundStyle(.secondary)
                    Text(s.netz ? "mbs.b.netz" : "mbs.b.lokal")
                }
                GridRow {
                    Text("mbs.b.begleit").foregroundStyle(.secondary)
                    Text(verbatim: "\(s.begleitdateien)")
                }
                GridRow {
                    Text("mbs.b.warnungen").foregroundStyle(.secondary)
                    Text(verbatim: "\(s.warnungen)").foregroundStyle(s.hatWarnungen ? Color.orange : Color.primary)
                }
            }
            .font(.callout)
            Text("mbs.b.sicherung \(Self.bytes(s.sicherungBelegt))").fixedSize(horizontal: false, vertical: true)
            if s.uebersprungenBegleit > 0 {
                Label("mbs.b.begleitUebersprungen \(s.uebersprungenBegleit)", systemImage: "info.circle")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if s.uebersprungen > 0 {
                Text("mbs.b.uebersprungen \(s.uebersprungen)").font(.callout).foregroundStyle(.secondary)
            }
            if s.beibehalten {
                Label("mbs.b.beibehalten", systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if s.hatWarnungen {
                Label("mbs.b.warnEnter", systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let h = steuerung.hinweis {
                Label { Text(verbatim: MetadatenSchreibTexte.hinweis(h)) } icon: { Image(systemName: "info.circle") }
                    .font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            HStack {
                Spacer()
                if enter == .abbrechen {
                    // Enter wählt „Abbrechen“, sobald die Vorschau Warnungen hat (Entwurf 11 Nr. 2).
                    Button("mbs.abbrechen") { abbrechen() }.keyboardShortcut(.defaultAction).knopf(true)
                    Button("mbs.schreiben") { steuerung.schreiben() }.knopf().disabled(!steuerung.kannSchreiben)
                } else {
                    Button("mbs.abbrechen") { abbrechen() }.knopf()
                    Button("mbs.schreiben") { steuerung.schreiben() }.keyboardShortcut(.defaultAction).knopf(true)
                        .disabled(!steuerung.kannSchreiben)
                }
            }
        }
        .padding(20)
        .onExitCommand { abbrechen() }
        .onAppear {
            falle = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
                MetadatenBestaetigungsRegeln.tasteVerschluckt(keyCode: e.keyCode, wiederholung: e.isARepeat, seit: steuerung.seitSekunden()) ? nil : e
            }
        }
        .onDisappear { if let f = falle { NSEvent.removeMonitor(f); falle = nil } }
    }

    static func bytes(_ b: Int64) -> String { ByteCountFormatter.string(fromByteCount: b, countStyle: .file) }
}

// MARK: Fortschritt

struct MetadatenFortschrittsBlatt: View {
    @Bindable var steuerung: MetadatenSchreibSteuerung

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("mbs.p.titel").font(.title2.weight(.semibold))
            ProgressView(value: Double(steuerung.aktuelleDatei), total: Double(max(1, steuerung.gesamtZuSchreiben)))
            Text("mbs.p.datei \(max(1, steuerung.aktuelleDatei)) \(steuerung.gesamtZuSchreiben)").font(.callout.monospacedDigit())
            Text(verbatim: steuerung.aktuellerName).font(.callout.monospaced()).foregroundStyle(.secondary)
                .lineLimit(1).truncationMode(.middle)
            Text("mbs.p.sicher").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if steuerung.abbrechend {
                Label("mbs.p.abbruchWirkt", systemImage: "hourglass").font(.callout).foregroundStyle(.orange)
            }
            Spacer(minLength: 0)
            HStack {
                Spacer()
                Button(steuerung.abbrechend ? "mbs.p.abbruchWirkt.knopf" : "mbs.abbrechen") { steuerung.abbrechenLauf() }
                    .knopf().disabled(steuerung.abbrechend).keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .interactiveDismissDisabled()
    }
}

// MARK: Bericht

struct MetadatenBerichtBlatt: View {
    @Bindable var steuerung: MetadatenSchreibSteuerung
    let fertig: () -> Void

    var body: some View {
        let b = steuerung.bericht ?? MetadatenBericht()
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Text("mbs.r.titel").font(.title2.weight(.semibold))
                HStack(spacing: 16) {
                    zaehler("mbs.r.geaendert", b.geaendert, .primary)
                    zaehler("mbs.r.unveraendert", b.unveraendert, .secondary)
                    zaehler("mbs.r.uebersprungen", b.uebersprungen, b.uebersprungen > 0 ? .orange : .secondary)
                    zaehler("mbs.r.fehlgeschlagen", b.fehlgeschlagen, b.fehlgeschlagen > 0 ? .red : .secondary)
                    if b.offen > 0 { zaehler("mbs.r.offen", b.offen, .orange) }
                }
                hinweise(b)
                if let h = steuerung.rueckHinweis {
                    Label { Text(verbatim: MetadatenSchreibTexte.hinweis(h)) } icon: { Image(systemName: "info.circle") }
                        .font(.callout).foregroundStyle(.orange)
                }
            }
            .padding(20)
            Divider()
            List(Array(b.eintraege.enumerated()), id: \.offset) { item in zeile(item.element) }
            Divider()
            HStack {
                if steuerung.rueckgaengigMoeglich { Button("mbs.r.rueckgaengig") { steuerung.rueckgaengigVorschau() }.knopf() }
                if !sicherungsPfade(b).isEmpty { Button("mbs.r.finder") { zeigen(b) }.knopf() }
                Spacer()
                Button("mbs.r.fertig") { fertig() }.keyboardShortcut(.defaultAction).knopf(true)
            }
            .padding(12)
        }
    }

    private func zaehler(_ titel: LocalizedStringKey, _ n: Int, _ farbe: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: "\(n)").font(.title3.monospacedDigit()).foregroundStyle(farbe)
            Text(titel).font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private func hinweise(_ b: MetadatenBericht) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let n = b.notbremse { Label { Text(verbatim: MetadatenSchreibTexte.notbremse(n)) } icon: { Image(systemName: "exclamationmark.octagon") }.foregroundStyle(.red) }
            if let g = b.gestoppt {
                Label { Text(verbatim: tr("mbs.r.gestoppt.text \(g.hinweis)")) } icon: { Image(systemName: "exclamationmark.octagon") }.foregroundStyle(.red)
            }
            if b.abgebrochen { Label("mbs.r.abgebrochen \(b.offen)", systemImage: "stop.circle").foregroundStyle(.orange) }
            if b.quarantaeneErneuert > 0 { Label("mbs.r.quarantaene \(b.quarantaeneErneuert)", systemImage: "info.circle") }
            if b.attributeNichtGesetzt > 0 { Label("mbs.r.attribute \(b.attributeNichtGesetzt)", systemImage: "info.circle") }
            if steuerung.plan.hatBegleitdateien { Label("mbs.r.fotos", systemImage: "info.circle") }
            if b.geaendert > 0 { Label("mbs.r.sicherungText", systemImage: "archivebox") }
        }
        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func zeile(_ e: MetadatenBericht.Eintrag) -> some View {
        let r = MetadatenSchreibTexte.ergebnis(e.ausgang)
        return VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: String(decoding: e.pfad.name, as: UTF8.self)).lineLimit(1).truncationMode(.middle)
                Spacer()
                Text(verbatim: r.text).foregroundStyle(farbe(r.art))
            }
            ForEach(r.zusatz, id: \.self) { z in Text(verbatim: z).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            if let m = r.exifTool {
                // Englisch, wie von ExifTool gemeldet (Entwurf 11 Nr. 6).
                Text(verbatim: tr("mbs.r.exiftool \(m)")).font(.caption.monospaced()).foregroundStyle(.secondary)
                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func farbe(_ a: MetadatenSchreibTexte.Ergebnis.Art) -> Color {
        switch a { case .geaendert: .primary; case .unveraendert: .secondary; case .uebersprungen, .offen: .orange; case .fehlgeschlagen: .red }
    }

    /// Nur aus dem Bericht, ohne Dateisystem (auf einem getrennten NAS würde jede Abfrage das Fenster einfrieren).
    private func sicherungsPfade(_ b: MetadatenBericht) -> [String] {
        b.eintraege.compactMap { e -> String? in
            guard case .geaendert(let i) = e.ausgang, let s = i.sicherung else { return nil }
            return s.text
        }
    }

    private func zeigen(_ b: MetadatenBericht) {
        let pfade = sicherungsPfade(b)
        Task {
            let da = await Task.detached(priority: .userInitiated) { pfade.filter { FileManager.default.fileExists(atPath: $0) } }.value
            NSWorkspace.shared.activateFileViewerSelecting(da.map { URL(fileURLWithPath: $0) })
        }
    }
}

// MARK: Rückgängig

struct MetadatenRueckgaengigBlatt: View {
    @Bindable var steuerung: MetadatenSchreibSteuerung

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch steuerung.rueck {
            case .aus: EmptyView()
            case .liest:
                ProgressView("mbs.rv.liest").frame(maxWidth: .infinity, maxHeight: .infinity)
            case .vorschau(let e): vorschau(e)
            case .laeuft:
                VStack(alignment: .leading, spacing: 14) {
                    Text("mbs.rv.laeuft").font(.title2.weight(.semibold))
                    ProgressView()
                    Spacer()
                    HStack { Spacer(); Button("mbs.abbrechen") { steuerung.rueckgaengigAbbrechen() }.knopf() }
                }.padding(20)
            case .bericht(let b): bericht(b)
            }
        }
    }

    private func name(_ p: Commander.Pfad) -> String { String(decoding: p.name, as: UTF8.self) }

    private func vorschau(_ e: [MetadatenRueckgaengig.Eintrag]) -> some View {
        let moeglich = e.filter { MetadatenSchreibTexte.rueckVorschau($0).moeglich }.count
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Text("mbs.rv.titel").font(.title2.weight(.semibold))
                Text("mbs.rv.summe \(moeglich) \(e.count - moeglich)").font(.headline)
                Text("mbs.rv.erklaerung").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }.padding(20)
            Divider()
            List(e, id: \.nr) { x in
                let t = MetadatenSchreibTexte.rueckVorschau(x)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: name(x.ziel)).lineLimit(1).truncationMode(.middle)
                    Text(verbatim: t.text).font(.caption).foregroundStyle(t.moeglich ? Color.secondary : Color.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Divider()
            HStack {
                Spacer()
                // Beim Rückgängig bleibt „Abbrechen“ die Standardwahl: Enter nimmt nichts zurück.
                Button("mbs.abbrechen") { steuerung.rueckgaengigVerwerfen() }.keyboardShortcut(.defaultAction).knopf(true)
                Button("mbs.rv.starten") { steuerung.rueckgaengigAusfuehren() }.knopf().disabled(steuerung.rueckAuftraege.isEmpty)
            }.padding(12)
        }
    }

    private func bericht(_ b: MetadatenRueckgaengig.Bericht) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Text("mbs.rb.titel").font(.title2.weight(.semibold))
                Text("mbs.rb.summe \(b.zurueckgenommen) \(b.uebersprungen) \(b.fehlgeschlagen)").font(.headline)
                if b.schwaechererPruefung > 0 { Label("mbs.rb.schwaecher \(b.schwaechererPruefung)", systemImage: "info.circle").font(.callout).foregroundStyle(.secondary) }
                if let g = b.gestoppt { Label { Text(verbatim: g.hinweis) } icon: { Image(systemName: "exclamationmark.octagon") }.font(.callout).foregroundStyle(.red) }
            }.padding(20)
            Divider()
            List(b.zeilen, id: \.nr) { z in
                let r = MetadatenSchreibTexte.rueckErgebnis(z.ausgang)
                VStack(alignment: .leading, spacing: 2) {
                    HStack { Text(verbatim: name(z.ziel)).lineLimit(1).truncationMode(.middle); Spacer(); Text(verbatim: r.text).foregroundStyle(.secondary) }
                    ForEach(r.zusatz, id: \.self) { Text(verbatim: $0).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                }
            }
            Divider()
            HStack { Spacer(); Button("mbs.r.fertig") { steuerung.rueckgaengigVerwerfen() }.keyboardShortcut(.defaultAction).knopf(true) }
                .padding(12)
        }
    }
}
