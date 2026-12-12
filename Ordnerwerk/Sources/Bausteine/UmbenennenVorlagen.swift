import Foundation

extension Umbenennen {
    /// Ein gespeichertes Muster. Ordner und Auswahl gehören bewusst nicht dazu.
    struct Vorlage: Codable, Sendable, Equatable, Identifiable {
        var id: String { name }
        var name: String
        var regeln: [Regel]
        var mitEndung = false
        var unterordner = false
        var nurEndungen = ""
    }

    struct VorlagenSpeicher: Sendable {
        let datei: URL
        static var standard: VorlagenSpeicher {
            VorlagenSpeicher(datei: AppOrdner.basis.appendingPathComponent("Umbenennen-Vorlagen.json"))
        }
        func alle() -> [Vorlage] {
            (try? JSONDecoder().decode([Vorlage].self, from: Data(contentsOf: datei))) ?? []
        }
        func speichern(_ v: [Vorlage]) throws {
            try FileManager.default.createDirectory(at: datei.deletingLastPathComponent(), withIntermediateDirectories: true)
            // Eine unlesbare Datei (neuere Fassung, beschädigt) nicht überschreiben, sondern beiseitelegen.
            if let d = try? Data(contentsOf: datei), (try? JSONDecoder().decode([Vorlage].self, from: d)) == nil {
                let alt = datei.appendingPathExtension("alt")
                try? FileManager.default.removeItem(at: alt)
                try FileManager.default.moveItem(at: datei, to: alt)
            }
            try JSONEncoder().encode(v).write(to: datei, options: .atomic)
        }
    }
}
