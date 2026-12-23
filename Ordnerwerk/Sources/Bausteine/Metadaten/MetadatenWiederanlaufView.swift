import SwiftUI
import Observation

/// Zustand des Hinweises „Unterbrochener Metadaten-Lauf“ (Block 5c). Sucht beim Start, verändert nichts von selbst; jeder Schritt braucht
/// einen Klick und eine Bestätigung. Die große Oberfläche (Bericht, Rückgängig) kommt mit 5f.
@MainActor @Observable
final class MetadatenWiederanlaufSteuerung {
    var befunde: [MetadatenWiederanlauf.Befund] = []
    var blattOffen = false
    var meldung: String?
    var arbeitet = false

    @ObservationIgnored let fs: CommanderDateisystem
    @ObservationIgnored let volumen: VolumeAuskunft
    @ObservationIgnored let journalOrdner: URL
    @ObservationIgnored let sperreOrdner: URL

    init(fs: CommanderDateisystem = SystemDateisystem(), volumen: VolumeAuskunft = SystemVolumeAuskunft(),
         journalOrdner: URL = MetadatenLauf.standardJournalOrdner, sperreOrdner: URL = Commander.Journal.standardOrdner) {
        self.fs = fs; self.volumen = volumen; self.journalOrdner = journalOrdner; self.sperreOrdner = sperreOrdner
    }

    /// Beim Start: Journale ohne `ende` einordnen. Verändert nichts. Läuft gerade eine Aktion (Sperre gehalten), wird nicht gesucht.
    func suche() {
        let fs = self.fs, vol = volumen, jo = journalOrdner, so = sperreOrdner
        Task { [weak self] in
            let b = await Task.detached(priority: .userInitiated) { () -> [MetadatenWiederanlauf.Befund] in
                var halter: CommanderSperre?
                for _ in 0..<20 { halter = try? CommanderSperre.nehmen(in: so); if halter != nil { break }; usleep(100_000) }
                guard let sperre = halter else { return [] }
                defer { sperre.freigeben() }
                return MetadatenWiederanlauf.offeneLaeufe(in: jo, fs: fs, volumes: vol)
            }.value
            guard let self else { return }
            self.befunde = b
            if !b.isEmpty { self.blattOffen = true }
        }
    }

    func ausfuehren(_ schritt: MetadatenWiederanlauf.Schritt, fuer url: URL) {
        guard !arbeitet else { return }
        arbeitet = true; meldung = nil
        let fs = self.fs, vol = volumen, so = sperreOrdner
        Task { [weak self] in
            let r = await Task.detached(priority: .userInitiated) { () -> Result<MetadatenWiederanlauf.Befund?, Error> in
                let aktiv = CommanderAktivitaet("Ordnerwerk Metadaten Wiederanlauf")
                defer { withExtendedLifetime(aktiv) {} }
                return Result { try MetadatenWiederanlauf.fuehreAus(schritt, journal: url, fs: fs, volumes: vol, sperreOrdner: so) }
            }.value
            guard let self else { return }
            self.arbeitet = false
            switch r {
            case .success(let neu):
                if let neu, let i = self.befunde.firstIndex(where: { $0.url == url }) { self.befunde[i] = neu }
                else { self.befunde.removeAll { $0.url == url } }
                self.meldung = tr("mwa.ok")
                if self.befunde.isEmpty { self.blattOffen = false }
            case .failure(let e):
                if case MetadatenWiederanlauf.Fehler.nichtMoeglich(let t) = e { self.meldung = tr("mwa.nein \(t)") }
                else { self.meldung = tr("mwa.nein \(String(describing: e))") }
                self.suche()
            }
        }
    }
}

enum MetadatenWiederanlaufTexte {
    static func status(_ s: MetadatenWiederanlauf.Status) -> String {
        switch s {
        case .nichtBegonnen: tr("mwa.st.nichtBegonnen")
        case .nichtGetauscht: tr("mwa.st.nichtGetauscht")
        case .getauscht: tr("mwa.st.getauscht")
        case .zurueckgetauscht: tr("mwa.st.zurueckgetauscht")
        case .fertig: tr("mwa.st.fertig")
        case .unklar: tr("mwa.st.unklar")
        case .nichtAngeschlossen: tr("mwa.st.nichtAngeschlossen")
        }
    }

    static func hinweis(_ h: MetadatenWiederanlauf.Hinweis) -> String? {
        switch h {
        case .keiner: nil
        case .dritteKennung: tr("mwa.h.dritte")
        case .zielFehlt: tr("mwa.h.zielFehlt")
        case .mehrdeutig: tr("mwa.h.mehrdeutig")
        case .originalNichtGefunden: tr("mwa.h.original")
        case .laufwerkUnklar: tr("mwa.h.laufwerk")
        }
    }

    static func aktion(_ a: MetadatenWiederanlauf.Aktion, reste: Int) -> String {
        switch a {
        case .resteInPapierkorb: tr("mwa.a.reste \(reste)")
        case .eintragNachtragen: tr("mwa.a.nachtragen")
        case .originalInSicherung: tr("mwa.a.sicherung")
        case .zurueckTauschen: tr("mwa.a.zurueck")
        case .rueckNachtragen: tr("mwa.a.rueckNachtragen")
        case .rueckSchliessen: tr("mwa.a.rueckSchliessen")
        case .rueckDateiInPapierkorb: tr("mwa.a.rueckDatei")
        case .rueckResteInPapierkorb: tr("mwa.a.rueckReste")
        case .rueckEinsetzen: tr("mwa.a.rueckEinsetzen")
        case .rueckAusPapierkorbHolen: tr("mwa.a.rueckHolen")
        }
    }

    static func rueck(_ r: MetadatenWiederanlauf.RueckStatus) -> String {
        switch r {
        case .zurueckgenommen: tr("mwa.r.zurueckgenommen")
        case .nichtBegonnen: tr("mwa.r.nichtBegonnen")
        case .fenster: tr("mwa.r.fenster")
        case .unklar: tr("mwa.r.unklar")
        }
    }
}

/// Einfaches Blatt im Stil des Systems: Systemschrift, Systemfarben, Standardknöpfe.
struct MetadatenWiederanlaufBlatt: View {
    @Bindable var steuerung: MetadatenWiederanlaufSteuerung
    @State private var frage: Frage?

    struct Frage: Identifiable {
        let id = UUID()
        var url: URL
        var schritt: MetadatenWiederanlauf.Schritt
        var titel: String
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("mwa.titel").font(.title2.weight(.semibold))
            Text("mwa.hinweis").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(steuerung.befunde, id: \.url) { karte($0) }
                }
            }
            .frame(minHeight: 120, maxHeight: 360)
            if let m = steuerung.meldung { Text(verbatim: m).font(.callout).foregroundStyle(.orange) }
            HStack {
                if steuerung.arbeitet { ProgressView().controlSize(.small) }
                Spacer()
                Button("mwa.schliessen") { steuerung.blattOffen = false }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20).frame(width: 640)
        .confirmationDialog(Text("mwa.frage"), isPresented: Binding(get: { frage != nil }, set: { if !$0 { frage = nil } }),
                            titleVisibility: .visible, presenting: frage) { f in
            Button(f.titel) { steuerung.ausfuehren(f.schritt, fuer: f.url) }
            Button("run.cancel", role: .cancel) {}
        }
    }

    private func karte(_ b: MetadatenWiederanlauf.Befund) -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                let wann = b.start.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "–"
                Text(verbatim: tr("mwa.vom \(wann)")).font(.headline)
                if b.unlesbar { Text("mwa.unlesbar").font(.callout).foregroundStyle(.orange) }
                else if b.beschaedigt { Text("mwa.beschaedigt").font(.callout).foregroundStyle(.orange) }
                if b.offene.isEmpty, !b.unlesbar { Text("mwa.nichts").font(.callout).foregroundStyle(.secondary) }
                ForEach(b.dateien.filter(\.offen), id: \.nr) { d in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: d.ziel.text).font(.system(.callout, design: .monospaced)).lineLimit(1).truncationMode(.middle)
                        Text(verbatim: d.rueck.map(MetadatenWiederanlaufTexte.rueck) ?? MetadatenWiederanlaufTexte.status(d.status)).font(.callout)
                        if let h = MetadatenWiederanlaufTexte.hinweis(d.hinweis) { Text(verbatim: h).font(.callout).foregroundStyle(.secondary) }
                        if let r = d.rueckPapierkorb {
                            // Wo die geschriebene Fassung liegt (Papierkorb oder Ablage).
                            Text(verbatim: r.pfad.text).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                        }
                        if let n = d.nichtLesbar, d.originalFehlt || d.arbeitNichtLesbar {
                            Text(verbatim: tr("mwa.h.unlesbar \(n.text)")).font(.callout).foregroundStyle(.orange).textSelection(.enabled)
                        }
                        if let f = d.bearbeiteteFassung {
                            Text(verbatim: tr("mwa.h.ersetzt \(f.text)")).font(.callout).foregroundStyle(.orange).textSelection(.enabled)
                        } else if let f = d.einzigeFassung {
                            Text(verbatim: tr("mwa.h.einzige \(f.text)")).font(.callout).foregroundStyle(.orange).textSelection(.enabled)
                        } else if d.originalFehlt, d.nichtLesbar == nil, d.hinweis != .originalNichtGefunden {
                            Text("mwa.h.original").font(.callout).foregroundStyle(.orange)
                        }
                        if d.originalFehlt || d.hinweis == .originalNichtGefunden || d.hinweis == .laufwerkUnklar || (d.hinweis == .zielFehlt && d.originalLiegtUnter == nil && d.gesichert == nil) {
                            // Opus 5b/5c: sagen, wo Lutz suchen soll (Sicherungsordner und Arbeitsordner laut Protokoll).
                            let orte = [d.sicherungSoll?.eltern, d.arbeitsordner].compactMap { $0?.text }.joined(separator: "\n")
                            if !orte.isEmpty { Text(verbatim: tr("mwa.h.originalWo \(orte)")).font(.callout).foregroundStyle(.secondary).textSelection(.enabled) }
                        }
                        if !d.fremde.isEmpty {
                            Text(verbatim: tr("mwa.fremde \(d.fremde.map(\.text).joined(separator: "\n"))")).font(.callout)
                                .foregroundStyle(.orange).textSelection(.enabled)
                        }
                        if let u = d.originalLiegtUnter ?? d.gesichert {
                            Text(verbatim: tr("mwa.originalUnter \(u.text)")).font(.callout).foregroundStyle(.orange)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(b.dateien, id: \.nr) { d in
                        ForEach(d.angebote, id: \.self) { a in
                            let t = MetadatenWiederanlaufTexte.aktion(a, reste: d.reste.count)
                            Button(t) { frage = Frage(url: b.url, schritt: .aktion(a), titel: t) }.disabled(steuerung.arbeitet)
                        }
                    }
                    if b.kannMitBestaetigungAbschliessen {
                        // Fremde Dateien im Arbeitsordner: nur nach ausdrücklicher Bestätigung (die Karte nennt, wo sie liegen).
                        Button("mwa.abschliessenFremde") { frage = Frage(url: b.url, schritt: .abschliessenMitFremden, titel: tr("mwa.abschliessenFremde")) }
                            .disabled(steuerung.arbeitet)
                    } else {
                        Button("mwa.abschliessen") { frage = Frage(url: b.url, schritt: .abschliessen, titel: tr("mwa.abschliessen")) }
                            .disabled(steuerung.arbeitet || !b.kannAbschliessen)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(4)
        }
    }
}
