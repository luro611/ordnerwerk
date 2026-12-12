import Foundation

/// Reste von „Packen und Originale löschen“ (nur in 1.7.0, danach entfernt: Ordnerwerk löscht nie selbst Originale).
/// Ein dort unterbrochener Löschlauf wird beim Start noch gemeldet; neu angelegt wird hier nichts.
enum AlterLoeschlauf {
    /// Format wie in 1.7.0 gespeichert.
    struct Laufliste: Codable, Sendable, Equatable, Identifiable {
        var id: UUID
        var datum: Date
        var basis: String
        var zip: String
        var zipSumme: String
        /// Alles, was gelöscht werden sollte (Dateien und Links).
        var dateien: [String]
        var fertig: Bool
        var gesehen: Bool
    }

    struct JournalSpeicher: Sendable {
        let ordner: URL
        static var standard: JournalSpeicher { .init(ordner: AppOrdner.basis.appendingPathComponent("Komprimieren/Loeschen", isDirectory: true)) }
        private func datei(_ id: UUID) -> URL { ordner.appendingPathComponent("\(id.uuidString).json") }
        func verlauf(_ id: UUID) -> URL { ordner.appendingPathComponent("\(id.uuidString).log") }
        /// Läufe, deren Ergebnis noch niemand gesehen hat (Absturz, ⌘Q, Stromausfall).
        func offene() -> [Laufliste] {
            let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
            let urls = (try? FileManager.default.contentsOfDirectory(at: ordner, includingPropertiesForKeys: nil)) ?? []
            return urls.filter { $0.pathExtension == "json" }.compactMap { try? d.decode(Laufliste.self, from: Data(contentsOf: $0)) }
                .filter { !$0.gesehen }.sorted { $0.datum > $1.datum }
        }
        func geloescht(_ id: UUID) -> Int {
            ((try? String(contentsOf: verlauf(id), encoding: .utf8)) ?? "").split(separator: "\n").count
        }
        func alsGesehen(_ l: Laufliste) {
            var n = l; n.gesehen = true
            let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601
            try? e.encode(n).write(to: datei(n.id), options: .atomic)
        }
    }

    /// Nach einem Absturz kann noch eine entpackte Prüfkopie im Cache liegen. Nur unter der Aktionssperre aufrufen.
    static func raeumePruefOrdner() {
        let fm = FileManager.default
        let ordner = fm.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("de.lurohome.Ordnerwerk/Pruefkopie", isDirectory: true)
        // Entpackte Ordner können ohne Schreibrecht sein. Der Aufzähler folgt keinen Links.
        for case let u as URL in fm.enumerator(at: ordner, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey]) ?? .init() {
            let w = try? u.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            if w?.isDirectory == true && w?.isSymbolicLink != true { _ = chmod(u.path, 0o700) }
        }
        try? fm.removeItem(at: ordner)
    }
}
