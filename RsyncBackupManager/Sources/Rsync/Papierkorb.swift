import Foundation

/// Der Papierkorb im Ziel (`.rbm-papierkorb/<Stempel>/`): Überschriebenes und Gelöschtes aus
/// „Kopieren“ und „Exakte Kopie“. Hier wird er aufgelistet und aufgeräumt.
/// Gelöscht wird nur, was die App selbst angelegt hat: echte Ordner direkt im Papierkorb,
/// deren Name ein Stempel ist, und nur in einem Ziel mit passender Markierung.
enum Papierkorb {
    struct Stand: Equatable, Identifiable, Sendable {
        var id: String { name }
        let name: String
        let datum: Date
        let bytes: Int64
        let eintraege: Int
    }

    struct Ergebnis: Equatable, Sendable {
        var geloescht = 0
        var bytes: Int64 = 0
        var fehler: [String] = []
    }

    enum Fehler: Error, Equatable {
        case pfadUngueltig
        case zielGesperrt
        case markierungFehlt
        case keinOrdner
    }

    /// Neue Stempel: UTC mit angehängtem „Z“ (unabhängig von Zeitzone und Sommerzeit).
    static let stempelFormat = "yyyy-MM-dd_HHmmss"
    /// Ältere Stempel ohne „Z“ sind lokale Zeit und werden weiter gelesen.
    private static func neuerFormatter(utc: Bool) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.isLenient = false
        f.dateFormat = stempelFormat
        if utc { f.timeZone = TimeZone(identifier: "UTC") }
        return f
    }
    // DateFormatter ist seit macOS 10.9 thread-sicher; einmal anlegen statt je Aufruf.
    nonisolated(unsafe) private static let utcFormatter = neuerFormatter(utc: true)
    nonisolated(unsafe) private static let lokalFormatter = neuerFormatter(utc: false)

    /// Name des Stands für einen Lauf, z. B. „2026-12-03_235000Z“.
    static func stempel(_ datum: Date = Date()) -> String { utcFormatter.string(from: datum) + "Z" }

    /// Datum aus dem Ordnernamen; `nil`, wenn der Name kein Stempel ist oder kein echtes Datum.
    static func datum(vonName name: String) -> Date? {
        let utc = name.hasSuffix("Z")
        let kern = utc ? String(name.dropLast()) : name
        guard kern.count == 17,
              kern.range(of: #"^[0-9]{4}-[0-9]{2}-[0-9]{2}_[0-9]{6}$"#, options: .regularExpression) != nil else { return nil }
        let f = utc ? utcFormatter : lokalFormatter
        guard let d = f.date(from: kern) else {
            // Lokale Zeit in einer Sommerzeit-Lücke: als UTC lesen, damit der Stand nicht unsichtbar bleibt.
            return utc ? nil : utcFormatter.date(from: kern)
        }
        // Ungültige Daten (Monat 13 …) lehnen, auch wenn der Formatter großzügig rechnet.
        return f.string(from: d) == kern ? d : nil
    }

    private static func istEchterOrdner(_ pfad: String, fm: FileManager) -> Bool {
        // attributesOfItem folgt Symlinks nicht: ein Link zeigt hier .typeSymbolicLink.
        (try? fm.attributesOfItem(atPath: pfad))?[.type] as? FileAttributeType == .typeDirectory
    }

    private static func ordnerPfad(_ ziel: String) -> String {
        RsyncArguments.ohneSchraegstrich(ziel) + "/" + Ausnahmen.papierkorb
    }

    /// Ziel ist ein vorhandener Ordner (sonst: nicht eingehängt oder falscher Pfad).
    static func zielErreichbar(_ ziel: String, fm: FileManager = .default) -> Bool {
        var d: ObjCBool = false
        return ziel.hasPrefix("/") && fm.fileExists(atPath: ziel, isDirectory: &d) && d.boolValue
    }

    /// Alle Stände im Papierkorb, neueste zuerst. Kein Papierkorb oder Symlink statt Ordner: leere Liste.
    static func auflisten(ziel: String, fm: FileManager = .default) -> [Stand] {
        let basis = ordnerPfad(ziel)
        guard istEchterOrdner(basis, fm: fm), let namen = try? fm.contentsOfDirectory(atPath: basis) else { return [] }
        var liste: [Stand] = []
        for name in namen {
            guard let d = datum(vonName: name), istEchterOrdner(basis + "/" + name, fm: fm) else { continue }
            let (b, n) = groesse(basis + "/" + name, fm: fm)
            liste.append(Stand(name: name, datum: d, bytes: b, eintraege: n))
        }
        return liste.sorted { $0.datum > $1.datum }
    }

    /// Größe (belegter Platz) und Zahl der Einträge; Symlinks zählen als Eintrag und werden nie verfolgt.
    static func groesse(_ pfad: String, fm: FileManager = .default) -> (Int64, Int) {
        guard let e = fm.enumerator(at: URL(fileURLWithPath: pfad),
                                    includingPropertiesForKeys: [.totalFileAllocatedSizeKey, .isSymbolicLinkKey],
                                    options: []) else { return (0, 0) }
        var bytes: Int64 = 0, n = 0
        for case let url as URL in e {
            n += 1
            let w = try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .isSymbolicLinkKey])
            if w?.isSymbolicLink == true { e.skipDescendants() }
            bytes += Int64(w?.totalFileAllocatedSize ?? 0)
        }
        return (bytes, n)
    }

    /// Räumt auf. `aelterAlsTage == nil` heißt: alle Stände. Sonst nur Stände, deren Stempel älter ist.
    /// `nurNamen`: nur diese Stände (was der Nutzer bestätigt hat); später entstandene bleiben.
    static func aufraeumen(
        ziel: String, auftragsID: UUID, aelterAlsTage: Int?, nurNamen: Set<String>? = nil,
        jetzt: Date = Date(), home: String = NSHomeDirectory(), fm: FileManager = .default
    ) throws -> Ergebnis {
        do { try RsyncArguments.pruefePfad(ziel) } catch { throw Fehler.pfadUngueltig }
        if Notbremse.istZielGesperrt(ziel, home: home) { throw Fehler.zielGesperrt }
        let marke = (try? String(contentsOfFile: ziel + "/" + Ausnahmen.markierung, encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard marke == auftragsID.uuidString else { throw Fehler.markierungFehlt }
        let basis = ordnerPfad(ziel)
        guard istEchterOrdner(basis, fm: fm) else { throw Fehler.keinOrdner }

        var ergebnis = Ergebnis()
        for stand in auflisten(ziel: ziel, fm: fm) {
            if let n = nurNamen, !n.contains(stand.name) { continue }
            if let tage = aelterAlsTage {
                let grenze = jetzt.addingTimeInterval(-Double(tage) * 86_400)
                guard stand.datum < grenze else { continue }
            }
            let pfad = basis + "/" + stand.name
            // Direkt vor dem Löschen noch einmal: echter Ordner, nicht inzwischen ein Link.
            guard istEchterOrdner(pfad, fm: fm) else { continue }
            do {
                try entfernen(pfad, fm: fm)
                ergebnis.geloescht += 1
                ergebnis.bytes += stand.bytes
            } catch {
                ergebnis.fehler.append("\(stand.name): \(error.localizedDescription)")
            }
        }
        return ergebnis
    }

    /// Löscht einen Stand. Schreibgeschützte Ordner (rsync behält Rechte) werden zuerst freigegeben.
    private static func entfernen(_ pfad: String, fm: FileManager) throws {
        if let e = fm.enumerator(at: URL(fileURLWithPath: pfad), includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: []) {
            for case let url as URL in e {
                let w = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                if w?.isSymbolicLink == true { e.skipDescendants(); continue }
                if w?.isDirectory == true { _ = lchmod(url.path, 0o755) }
            }
        }
        _ = lchmod(pfad, 0o755)   // folgt keinem Link, auch wenn der Pfad inzwischen einer wäre
        try fm.removeItem(atPath: pfad)   // löscht Links selbst, folgt ihnen nicht
    }
}
