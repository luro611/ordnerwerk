import SwiftUI

/// Reiter „Metadaten schreiben“ in den Einstellungen (Entwurf 11 Nr. 5): Änderungsdatum, Prüfstufe, „Immer nur Begleitdatei“, Sicherungen.
struct MetadatenSchreibEinstellungenView: View {
    @State private var e = MetadatenSchreibEinstellungen.shared
    @State private var stand: MetadatenSicherungen.Stand?
    @State private var frage = false
    @State private var meldung: String?
    @State private var arbeitet = false

    var body: some View {
        Form {
            Section("mse.datum") {
                Picker("mse.datum", selection: $e.aenderungsdatumBeibehalten) {
                    Text("mse.datum.aktualisieren").tag(false)
                    Text("mse.datum.beibehalten").tag(true)
                }
                .pickerStyle(.radioGroup).labelsHidden()
                Hinweistext("mse.datum.hinweis")
                if e.aenderungsdatumBeibehalten {
                    Label("mse.datum.warnung", systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Section("mse.pruef") {
                Picker("mse.pruef.lokal", selection: $e.pruefstufeLokal) { stufen }
                Picker("mse.pruef.netz", selection: $e.pruefstufeNetz) { stufen }
                Hinweistext("mse.pruef.hinweis")
            }
            Section("mse.begleit") {
                Toggle("mse.begleit.immer", isOn: $e.immerNurBegleitdatei)
                Hinweistext("mse.begleit.hinweis")
            }
            Section("mse.sicherung") { sicherungen }
        }
        .formStyle(.grouped)
        .frame(width: 640, height: 640)
        .task { neuLesen() }
        .confirmationDialog(Text("mse.sicherung.frage"), isPresented: $frage, titleVisibility: .visible) {
            Button("mse.sicherung.loeschen.ja", role: .destructive) { loeschen() }
            Button("run.cancel", role: .cancel) {}
        } message: {
            Text("mse.sicherung.frage.text \(stand?.loeschbar.count ?? 0)")
        }
    }

    @ViewBuilder private var stufen: some View {
        Text("mse.pruef.gruendlich").tag(MetadatenPruefstufe.gruendlich)
        Text("mse.pruef.schnell").tag(MetadatenPruefstufe.schnell)
    }

    @ViewBuilder private var sicherungen: some View {
        if let s = stand {
            if s.eintraege.isEmpty {
                Text("mse.sicherung.keine")
            } else {
                Text("mse.sicherung.summe \(s.eintraege.count) \(ByteCountFormatter.string(fromByteCount: s.summe, countStyle: .file))")
                if s.grosseSumme {
                    Label("mse.sicherung.gross", systemImage: "exclamationmark.triangle").foregroundStyle(.orange).font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Hinweistext("mse.sicherung.hinweis")
            HStack {
                Button("mse.sicherung.loeschen") { frage = true }
                    .disabled(arbeitet || s.loeschbar.isEmpty)
                Button("mse.sicherung.neu") { neuLesen() }.disabled(arbeitet)
                if arbeitet { ProgressView().controlSize(.small) }
            }
            if !s.eintraege.isEmpty && s.ohnePapierkorb > 0 {
                Label("mse.sicherung.ohnePapierkorb \(s.ohnePapierkorb)", systemImage: "info.circle").font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let m = meldung { Text(verbatim: m).font(.callout).foregroundStyle(.secondary) }
        } else {
            ProgressView().controlSize(.small)
        }
    }

    private func neuLesen() {
        Task {
            let s = await Task.detached(priority: .utility) { MetadatenSicherungen.suchen() }.value
            stand = s
        }
    }

    /// Nach dem ausdrücklichen Ja: die Sicherungen **in den Papierkorb** (nie endgültig löschen).
    private func loeschen() {
        guard let liste = stand?.loeschbar, !liste.isEmpty else { return }
        arbeitet = true; meldung = nil
        Task {
            let r = await Task.detached(priority: .userInitiated) { Result { try MetadatenSicherungen.inPapierkorb(liste) } }.value
            arbeitet = false
            switch r {
            case .success(let x): meldung = tr("mse.sicherung.ergebnis \(x.inPapierkorb) \(x.fehlgeschlagen + x.uebersprungen)")
            case .failure: meldung = tr("mbs.h.laeuftSchon")
            }
            neuLesen()
        }
    }
}
