import Foundation

/// Verlauf des Commanders (ENTWURF 10.1 „Aufbewahrung“, 10.9, E5): die Journale **beendeter** Aktionen, neueste zuerst.
/// Aufbewahrt werden die letzten 50 Journale der letzten 30 Tage. Ein Journal ohne `ende` (unterbrochene Aktion) wird
/// **nie** gelöscht und taucht hier nicht auf: es gehört in die Wiederanlauf-Oberfläche. Reine Logik, ohne Oberfläche.
enum CommanderVerlauf {
    static let maxAnzahl = 50
    static let maxTage = 30

    struct Eintrag: Identifiable, Sendable, Equatable {
        var url: URL
        var id: URL { url }
        /// `Commander.Aktion.rawValue` aus dem Kopf, sonst leer.
        var aktion: String
        var start: Date
        /// Ergebnis der Zeile `ende`: `fertig`, `abgebrochen`, `fehler`, `unterbrochen`.
        var ende: String
        /// Wie viele erledigte Schritte Rückgängig heute noch zurücknehmen könnte.
        var schritte: Int
        /// Rückgängig lief schon (es gibt `zurueckFertig`-Zeilen) und es bleibt nichts mehr übrig.
        var zurueckgenommen: Bool
        var kannZurueck: Bool { schritte > 0 }
    }

    /// Liest den Kopf und das Ende; `nil`, wenn die Datei nicht lesbar ist oder (noch) kein `ende` hat.
    static func eintrag(_ url: URL) -> Eintrag? {
        guard let j = try? Commander.Journal.lesen(url: url), j.hatEnde else { return nil }
        let start = j.kopf?.start.flatMap { ISO8601DateFormatter().date(from: $0) }
            ?? ((try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast)
        let ende = j.zeilen.last { $0.t == "ende" }?.ergebnis ?? "fertig"
        let schritte = CommanderRueckgaengig.schritte(aus: j).count
        let zurueck = j.zeilen.contains { $0.t == "zurueckFertig" } && schritte == 0
        return Eintrag(url: url, aktion: j.kopf?.aktion ?? "", start: start, ende: ende, schritte: schritte, zurueckgenommen: zurueck)
    }

    /// Alle beendeten Aktionen im Ordner, neueste zuerst. `nil` bei `nur` heißt: alle.
    static func eintraege(in ordner: URL) -> [Eintrag] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: ordner, includingPropertiesForKeys: nil)) ?? []
        return urls.filter { $0.pathExtension == "jsonl" }.compactMap(eintrag).sorted { $0.start > $1.start }
    }

    /// Wie `aufraeumen`, aber unter der app-weiten Aktionssperre (Befund c): ein Journal einer laufenden Aktion darf nie als
    /// „beendet und alt“ entfernt werden. Hält ein anderer Lauf die Sperre, geschieht nichts (`nil`); beim nächsten Start wird nachgeholt.
    @discardableResult
    static func aufraeumenUnterSperre(in ordner: URL, jetzt: Date = Date()) -> [URL]? {
        guard let sperre = try? CommanderSperre.nehmen(in: ordner) else { return nil }
        defer { withExtendedLifetime(sperre) {} }
        return aufraeumen(in: ordner, jetzt: jetzt)
    }

    /// Räumt auf: Journale **mit** `ende`, die älter als 30 Tage sind oder jenseits der neuesten 50 liegen, werden entfernt.
    /// Das sind Protokolldateien der App, keine Nutzerdateien. Ein Journal ohne `ende` bleibt immer. Gibt die entfernten zurück.
    @discardableResult
    static func aufraeumen(in ordner: URL, jetzt: Date = Date(), maxAnzahl: Int = maxAnzahl, maxTage: Int = maxTage) -> [URL] {
        let grenze = jetzt.addingTimeInterval(-Double(maxTage) * 86_400)
        var weg: [URL] = []
        var behalten: [Eintrag] = []
        for e in eintraege(in: ordner) {            // neueste zuerst
            if e.start < grenze || behalten.count >= maxAnzahl { weg.append(e.url) } else { behalten.append(e) }
        }
        var entfernt: [URL] = []
        for u in weg where Commander.Journal.entfernen(u) { entfernt.append(u) }
        return entfernt
    }
}
