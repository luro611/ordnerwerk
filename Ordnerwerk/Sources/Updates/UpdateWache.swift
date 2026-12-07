import Foundation
import Observation

/// Ein Update darf keinen Lauf abbrechen (ENTWURF-Updates.md 4.10).
///
/// Jeder verändernde Lauf hält die app-weite Aktionssperre. Die Wache nimmt sie vor dem Neustart selbst:
/// Ist sie vergeben, wartet das Update. Hat die Wache sie, kann bis zum Beenden kein neuer Lauf mehr beginnen.
@MainActor
@Observable
final class UpdateWache {
    /// `true`, solange ein Update auf das Ende eines Laufs wartet.
    private(set) var wartet = false

    @ObservationIgnored private let ordner: URL
    @ObservationIgnored private let takt: Duration
    @ObservationIgnored private let hoechstensGehalten: Duration
    @ObservationIgnored private var sperre: CommanderSperre?
    @ObservationIgnored private var warten: Task<Void, Never>?
    @ObservationIgnored private var freigabe: Task<Void, Never>?

    init(ordner: URL = Commander.Journal.standardOrdner,
         takt: Duration = .seconds(2),
         hoechstensGehalten: Duration = .seconds(60)) {
        self.ordner = ordner
        self.takt = takt
        self.hoechstensGehalten = hoechstensGehalten
    }

    /// Für Sparkles Frage „Neustart aufschieben?“. `true` heißt: die Wache ruft `installieren` später selbst auf.
    func aufschieben(_ installieren: @escaping @MainActor () -> Void) -> Bool {
        zuruecksetzen()
        guard !versucheSperre() else { return false }
        wartet = true
        warten = Task { [weak self, takt] in
            while !Task.isCancelled {
                try? await Task.sleep(for: takt)
                guard !Task.isCancelled, let self else { return }
                if self.versucheSperre() {
                    self.wartet = false
                    installieren()
                    return
                }
            }
        }
        return true
    }

    /// Nach einem abgebrochenen oder fehlgeschlagenen Update.
    func zuruecksetzen() {
        warten?.cancel(); warten = nil
        freigabe?.cancel(); freigabe = nil
        sperre?.freigeben(); sperre = nil
        wartet = false
    }

    /// `false` nur, wenn gerade ein Lauf die Sperre hält. Andere Fehler halten das Update nicht auf
    /// (ohne Sperre startet ohnehin kein Lauf).
    private func versucheSperre() -> Bool {
        do {
            sperre = try CommanderSperre.nehmen(in: ordner)
        } catch CommanderSperre.Fehler.laeuftSchon {
            return false
        } catch {
            return true
        }
        // Lebt die App danach noch (Neustart kam nicht zustande), darf die Sperre nicht hängen bleiben.
        freigabe = Task { [weak self, hoechstensGehalten] in
            try? await Task.sleep(for: hoechstensGehalten)
            guard !Task.isCancelled else { return }
            self?.sperre?.freigeben()
            self?.sperre = nil
        }
        return true
    }
}
