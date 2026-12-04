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

    static let stempelFormat = "yyyy-MM-dd_HHmmss"

    private static func formatter() -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = stempelFormat
        return f
    }

    /// Name des Stands für einen Lauf, z. B. „2026-12-03_235000“.
    static func stempel(_ datum: Date = Date()) -> String { formatter().string(from: datum) }

    /// Datum aus dem Ordnernamen; `nil`, wenn der Name kein Stempel ist.
    static func datum(vonName name: String) -> Date? {
        guard name.count == 17,
              name.range(of: #"^\d{4}-\d{2}-\d{2}_\d{6}$"#, options: .regularExpression) != nil else { return nil }
        return formatter().date(from: name)
    }

    private static func istEchterOrdner(_ pfad: String, fm: FileManager) -> Bool {
        // attributesOfItem folgt Symlinks nicht: ein Link zeigt hier .typeSymbolicLink.
        (try? fm.attributesOfItem(atPath: pfad))?[.type] as? FileAttributeType == .typeDirectory
    }

    private static func ordnerPfad(_ ziel: String) -> String {
        RsyncArguments.ohneSchraegstrich(ziel) + "/" + Ausnahmen.papierkorb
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
    static func aufraeumen(
        ziel: String, auftragsID: UUID, aelterAlsTage: Int?,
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
                if w?.isDirectory == true { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path) }
            }
        }
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: pfad)
        try fm.removeItem(atPath: pfad)   // löscht Links selbst, folgt ihnen nicht
    }
}
