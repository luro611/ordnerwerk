import Foundation

/// Schutz, wenn das Ziel mitten im Lauf verschwindet (USB-Platte abgezogen, Netzlaufwerk getrennt):
/// Alle paar Sekunden wird geprüft, ob Zielordner und Markierung noch da sind. Wenn nicht, wird rsync sauber beendet,
/// statt minutenlang Fehler zu melden oder in einen Ordner auf der Systemplatte zu schreiben.
@MainActor
final class ZielWaechter {
    private var aufgabe: Task<Void, Never>?
    /// Das Ziel ist während des Laufs verschwunden.
    private(set) var verloren = false

    /// Ist der Zielordner noch da und trägt er noch die Markierung dieses Programms?
    nonisolated static func zielNochDa(_ ziel: String, fm: FileManager = .default) -> Bool {
        var istOrdner: ObjCBool = false
        guard fm.fileExists(atPath: ziel, isDirectory: &istOrdner), istOrdner.boolValue else { return false }
        return fm.fileExists(atPath: ziel + "/" + Ausnahmen.markierung)
    }

    /// Beobachtet `runner`, solange er läuft. `takt` ist die Zeit zwischen zwei Prüfungen.
    func starte(ziel: String, runner: RsyncRunner, takt: Duration = .seconds(2)) {
        verloren = false
        aufgabe?.cancel()
        aufgabe = Task { [weak self, weak runner] in
            while !Task.isCancelled {
                try? await Task.sleep(for: takt)
                guard let r = runner, r.laeuft, !Task.isCancelled else { return }
                let da = await Task.detached { Self.zielNochDa(ziel) }.value
                guard !Task.isCancelled, r.laeuft else { return }
                if !da {
                    self?.verloren = true
                    r.abbrechen()
                    return
                }
            }
        }
    }

    func beende() { aufgabe?.cancel(); aufgabe = nil }
}
