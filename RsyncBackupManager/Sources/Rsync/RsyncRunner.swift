import Foundation
import Observation

/// Zustand eines Laufs.
enum LaufZustand: Equatable {
    case bereit
    case laeuft
    case fertig
    case fehler(Int32)
    case abgebrochen
    case nichtGestartet(String)
}

/// Prozess in einer Hülle, damit er sicher zwischen Aufgaben wandern darf.
final class ProzessHuelle: @unchecked Sendable {
    let prozess = Process()
    let pipe = Pipe()
}

/// Startet rsync, liest die Ausgabe live und kann den Lauf abbrechen.
@MainActor
@Observable
final class RsyncRunner {
    private(set) var zustand: LaufZustand = .bereit
    private(set) var protokoll: String = ""
    private(set) var eintraege: Int = 0

    private var huelle: ProzessHuelle?
    private var wurdeAbgebrochen = false
    private static let maxZeichen = 500_000

    var laeuft: Bool { zustand == .laeuft }

    func starte(rsync: String, argumente: [String]) {
        guard !laeuft else { return }
        protokoll = RsyncArguments.anzeige(rsync: rsync, argumente: argumente) + "\n\n"
        eintraege = 0
        wurdeAbgebrochen = false

        let h = ProzessHuelle()
        h.prozess.executableURL = URL(fileURLWithPath: rsync)
        h.prozess.arguments = argumente
        h.prozess.standardOutput = h.pipe
        h.prozess.standardError = h.pipe
        do {
            try h.prozess.run()
        } catch {
            zustand = .nichtGestartet(error.localizedDescription)
            return
        }
        huelle = h
        zustand = .laeuft

        Task { [weak self] in
            do {
                for try await zeile in h.pipe.fileHandleForReading.bytes.lines {
                    self?.hinzufuegen(zeile)
                }
            } catch {}
            let code = await Task.detached { () -> Int32 in
                h.prozess.waitUntilExit()
                return h.prozess.terminationStatus
            }.value
            self?.beende(code: code)
        }
    }

    func abbrechen() {
        guard laeuft, let h = huelle else { return }
        wurdeAbgebrochen = true
        h.prozess.terminate()
    }

    private func hinzufuegen(_ zeile: String) {
        if RsyncArguments.istEintragsZeile(zeile) { eintraege += 1 }
        protokoll += zeile + "\n"
        if protokoll.count > Self.maxZeichen {
            protokoll = "…\n" + String(protokoll.suffix(Self.maxZeichen / 2))
        }
    }

    private func beende(code: Int32) {
        huelle = nil
        if wurdeAbgebrochen { zustand = .abgebrochen }
        else if code == 0 { zustand = .fertig }
        else { zustand = .fehler(code) }
    }
}
