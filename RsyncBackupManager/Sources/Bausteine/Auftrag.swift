import Foundation
import Observation

struct Auftrag: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var name: String
    var quelle: String = ""
    var ziel: String = ""
}

/// Speichert die Aufträge lokal als JSON (Application Support).
@MainActor
@Observable
final class AuftragsSpeicher {
    var auftraege: [Auftrag] = [] {
        didSet { if auftraege != oldValue { speichern() } }
    }

    private let datei: URL

    init(datei: URL = AuftragsSpeicher.standardDatei) {
        self.datei = datei
        laden()
    }

    static var standardDatei: URL {
        let basis = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return basis.appendingPathComponent("RsyncBackupManager/auftraege.json")
    }

    func neuerAuftrag(name: String) -> Auftrag {
        let a = Auftrag(name: name)
        auftraege.append(a)
        return a
    }

    func loeschen(_ id: Auftrag.ID) {
        auftraege.removeAll { $0.id == id }
    }

    private func laden() {
        guard let daten = try? Data(contentsOf: datei),
              let gelesen = try? JSONDecoder().decode([Auftrag].self, from: daten) else { return }
        auftraege = gelesen
    }

    private func speichern() {
        do {
            try FileManager.default.createDirectory(at: datei.deletingLastPathComponent(), withIntermediateDirectories: true)
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            try enc.encode(auftraege).write(to: datei, options: .atomic)
        } catch {
            NSLog("Aufträge konnten nicht gespeichert werden: \(error)")
        }
    }
}
