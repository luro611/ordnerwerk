import SwiftUI
import Observation

/// Mehrere Aufträge nacheinander kopieren („Folge“). Jeder Lauf ist ein normaler Kopierlauf ohne Löschen,
/// wie „Jetzt ausführen“ im Zeitplan: mit Verlaufseintrag, Aktionssperre und allen Schutzregeln.
@MainActor
@Observable
final class FolgeSteuerung {
    enum Status: Equatable { case wartet, laeuft, fertig, problem, uebersprungen }

    struct Zeile: Identifiable, Equatable {
        var id: UUID
        var name: String
        var dabei: Bool
        var status: Status = .wartet
    }

    var zeilen: [Zeile]
    private(set) var laeuft = false
    private(set) var stopAngefordert = false
    private(set) var fertig = false

    init(auftraege: [Auftrag]) {
        zeilen = auftraege.map { Zeile(id: $0.id, name: $0.name, dabei: !$0.quelle.isEmpty && $0.hatZiel) }
    }

    var anzahlDabei: Int { zeilen.filter(\.dabei).count }

    func stoppeNachAktuellem() { stopAngefordert = true }

    /// `lauf` führt einen Auftrag aus und gibt 0 bei Erfolg zurück (Standard: der Lauf ohne Fenster des Zeitplans).
    func starte(lauf: @escaping (UUID) async -> Int32 = { id in
        // Nur ein echter Erfolg zählt als „fertig“; „übersprungen“ (andere Aktion läuft) ist ein Problem.
        let r = await GeplanterLauf.ausfuehrenMitErgebnis(auftragID: id, ausloeser: .hand, meldungen: false)
        return r.code == 0 && r.ergebnis == .ok ? 0 : 1
    }) async {
        guard !laeuft else { return }
        laeuft = true; stopAngefordert = false; fertig = false
        for i in zeilen.indices {
            zeilen[i].status = zeilen[i].dabei ? .wartet : .uebersprungen
        }
        for i in zeilen.indices where zeilen[i].dabei {
            if stopAngefordert { zeilen[i].status = .uebersprungen; continue }
            zeilen[i].status = .laeuft
            let code = await lauf(zeilen[i].id)
            zeilen[i].status = code == 0 ? .fertig : .problem
        }
        laeuft = false; fertig = true
    }
}

struct FolgeView: View {
    @State private var s: FolgeSteuerung
    let schliessen: () -> Void

    init(auftraege: [Auftrag], schliessen: @escaping () -> Void) {
        _s = State(initialValue: FolgeSteuerung(auftraege: auftraege))
        self.schliessen = schliessen
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            AkzentTitel(lead: "folge.lead", accent: "folge.accent", size: 30)
            Text("folge.hint").font(.system(size: 12)).foregroundStyle(Theme.muted)
            List {
                ForEach($s.zeilen) { $z in
                    HStack(spacing: 10) {
                        Toggle("", isOn: $z.dabei).labelsHidden().disabled(s.laeuft)
                        Text(verbatim: z.name.isEmpty ? tr("job.untitled") : z.name).lineLimit(1)
                        Spacer(minLength: 0)
                        symbol(z.status)
                    }
                }
            }
            .listStyle(.inset).frame(minHeight: 160, maxHeight: 300)
            if s.fertig {
                Text(s.zeilen.contains { $0.status == .problem } ? "folge.done.problem" : "folge.done.ok")
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.ink)
            }
            HStack {
                Spacer()
                Button("trash.close", action: schliessen).knopf().disabled(s.laeuft)
                if s.laeuft {
                    Button("folge.stop") { s.stoppeNachAktuellem() }.knopf().disabled(s.stopAngefordert)
                } else {
                    Button("folge.start") { Task { await s.starte() } }.knopf(true).disabled(s.anzahlDabei == 0)
                }
            }
        }
        .padding(28).frame(width: 520).background(Theme.bg)
        .interactiveDismissDisabled(s.laeuft)
    }

    @ViewBuilder private func symbol(_ st: FolgeSteuerung.Status) -> some View {
        switch st {
        case .wartet: Image(systemName: "circle").foregroundStyle(Theme.muted)
        case .laeuft: ProgressView().controlSize(.small)
        case .fertig: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .problem: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.warnung)
        case .uebersprungen: Image(systemName: "minus.circle").foregroundStyle(Theme.muted)
        }
    }
}
