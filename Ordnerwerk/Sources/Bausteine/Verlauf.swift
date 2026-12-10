import Foundation

/// Ein Eintrag im Verlauf: ein echter Lauf (Kopie oder Exakte Kopie), von Hand oder nach Zeitplan.
struct LaufEintrag: Identifiable, Codable, Equatable, Sendable {
    enum Art: String, Codable, Sendable { case kopie, exakteKopie, wiederherstellen }
    enum Ausloeser: String, Codable, Sendable { case hand, zeitplan }
    /// `zielFehlt`: Ziel nicht erreichbar, es wurde nichts kopiert. `uebersprungen`: Es lief schon eine andere Aktion.
    enum Ergebnis: String, Codable, Sendable { case ok, fehler, abgebrochen, zielFehlt, uebersprungen }

    var id = UUID()
    var auftragID: UUID
    var auftragName: String
    var art: Art
    var ausloeser: Ausloeser
    var start: Date
    var ende: Date
    var exitCode: Int32?
    var ergebnis: Ergebnis
    var neu = 0
    var geaendert = 0
    var geloescht = 0
    var bytes: Int64 = 0
    /// Dateiname in `Protokolle/` (nicht der ganze Pfad).
    var protokoll: String?
    /// Name des Standes (Modus „Mit Ständen“: der neu angelegte; Wiederherstellen: der gelesene).
    var stand: String?

    var dauer: TimeInterval { max(0, ende.timeIntervalSince(start)) }
}

/// Speichert den Verlauf als eine JSON-Datei je Lauf in `Verlauf/` (Application Support).
/// Eine Datei je Lauf: Ein Absturz kann nie den ganzen Verlauf beschädigen, und der Zeitplan (eigener Prozess)
/// und die Oberfläche schreiben nie in dieselbe Datei.
struct VerlaufSpeicher: Sendable {
    let ordner: URL
    let protokollOrdner: URL

    /// Wie lange Einträge bleiben, in Tagen; 0 = unbegrenzt. Einstellung `verlaufTage`, Standard 90.
    static let tageStandard = 90
    static let schluesselTage = "verlaufTage"
    /// Obergrenze, damit ein stündlicher Plan den Ordner nicht unbegrenzt füllt.
    static let hoechstzahl = 2000

    init(basis: URL = AppOrdner.basis) {
        ordner = basis.appendingPathComponent("Verlauf")
        protokollOrdner = basis.appendingPathComponent("Protokolle")
    }

    static var gewaehlteTage: Int {
        let d = UserDefaults.standard
        return d.object(forKey: schluesselTage) == nil ? tageStandard : d.integer(forKey: schluesselTage)
    }

    private static func kodierer() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }

    private static func dekodierer() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    private func dateiname(_ e: LaufEintrag) -> String {
        "\(Int(e.start.timeIntervalSince1970))_\(e.id.uuidString).json"
    }

    func schreibe(_ e: LaufEintrag) throws {
        try FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
        try Self.kodierer().encode(e).write(to: ordner.appendingPathComponent(dateiname(e)), options: .atomic)
    }

    /// Alle lesbaren Einträge, neueste zuerst. Kaputte Dateien werden übersprungen, nie gelöscht.
    func lade() -> [LaufEintrag] {
        let fm = FileManager.default
        let namen = (try? fm.contentsOfDirectory(atPath: ordner.path)) ?? []
        let dec = Self.dekodierer()
        return namen.filter { $0.hasSuffix(".json") }.compactMap { name -> LaufEintrag? in
            guard let d = try? Data(contentsOf: ordner.appendingPathComponent(name)) else { return nil }
            return try? dec.decode(LaufEintrag.self, from: d)
        }.sorted { $0.start > $1.start }
    }

    /// Schreibt das Protokoll eines Laufs in `Protokolle/` und gibt den Dateinamen zurück.
    func schreibeProtokoll(_ text: String, auftragID: UUID, stempel: String) -> String? {
        let name = "\(stempel)_\(auftragID.uuidString.prefix(8)).log"
        do {
            try FileManager.default.createDirectory(at: protokollOrdner, withIntermediateDirectories: true)
            try text.write(to: protokollOrdner.appendingPathComponent(name), atomically: true, encoding: .utf8)
            return name
        } catch { return nil }
    }

    /// Nur ein einfacher Dateiname auf `.log` zählt (kein `/`, kein `..`): Die JSON-Datei könnte von Hand verändert sein.
    static func istProtokollName(_ p: String) -> Bool {
        !p.contains("/") && !p.contains("\0") && p.hasSuffix(".log") && p != ".log"
    }

    /// Löscht einen einzelnen Eintrag samt seinem Protokoll (nur eigene Dateien).
    func entferne(_ e: LaufEintrag) {
        if let p = e.protokoll, Self.istProtokollName(p) { try? FileManager.default.removeItem(at: protokollOrdner.appendingPathComponent(p)) }
        try? FileManager.default.removeItem(at: ordner.appendingPathComponent(dateiname(e)))
    }

    func protokollURL(_ e: LaufEintrag) -> URL? {
        guard let p = e.protokoll, Self.istProtokollName(p) else { return nil }
        let u = protokollOrdner.appendingPathComponent(p)
        return FileManager.default.fileExists(atPath: u.path) ? u : nil
    }

    /// Entfernt Einträge, die älter als `tage` sind (0 = nie), und alles über `hoechstzahl`. Gelöscht werden
    /// nur eigene Dateien: die Eintragsdatei und das Protokoll, das in ihr steht.
    @discardableResult
    func bereinige(tage: Int, hoechstzahl: Int = VerlaufSpeicher.hoechstzahl, jetzt: Date = Date()) -> Int {
        let alle = lade()
        let grenze = tage > 0 ? jetzt.addingTimeInterval(-Double(tage) * 86_400) : nil
        var entfernt = 0
        for (i, e) in alle.enumerated() {
            let zuAlt = grenze.map { e.start < $0 } ?? false
            guard zuAlt || i >= hoechstzahl else { continue }
            if let p = e.protokoll, Self.istProtokollName(p) {
                try? FileManager.default.removeItem(at: protokollOrdner.appendingPathComponent(p))
            }
            if (try? FileManager.default.removeItem(at: ordner.appendingPathComponent(dateiname(e)))) != nil { entfernt += 1 }
        }
        return entfernt
    }
}
