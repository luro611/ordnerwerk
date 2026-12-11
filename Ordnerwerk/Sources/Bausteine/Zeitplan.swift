import Foundation

/// Zeitplan eines Auftrags. Geplant wird nur kopiert, nie gelöscht (Entscheidung von Lutz, 10.12.2026).
struct Zeitplan: Codable, Equatable, Sendable {
    enum Art: String, Codable, CaseIterable, Sendable { case stuendlich, taeglich, woechentlich }
    enum Mitteilung: String, Codable, CaseIterable, Sendable { case nie, fehler, immer }

    var aktiv = false
    var art: Art = .taeglich
    var stunde = 3
    var minute = 0
    /// 1 = Montag … 7 = Sonntag (wie `Weekday` bei launchd).
    var wochentage: Set<Int> = [1, 2, 3, 4, 5, 6, 7]
    var mitteilung: Mitteilung = .fehler
    /// Verpasste Termine nachholen (Mac war aus, Ziel fehlte): zusätzliche Starts beim Anmelden und alle 30 Minuten (siehe `Nachholen`).
    var nachholen = true
    /// Seit wann der Plan eingeschaltet ist; davor liegende Termine werden nie nachgeholt. `nil` bei Plänen aus älteren Versionen.
    var aktivSeit: Date?
    /// Warnen, wenn der letzte erfolgreiche Lauf zu lange her ist (siehe `Ueberfaellig`).
    var warnenUeberfaellig = true

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        aktiv = try c.decodeIfPresent(Bool.self, forKey: .aktiv) ?? false
        art = try c.decodeIfPresent(Art.self, forKey: .art) ?? .taeglich
        stunde = try c.decodeIfPresent(Int.self, forKey: .stunde) ?? 3
        minute = try c.decodeIfPresent(Int.self, forKey: .minute) ?? 0
        wochentage = try c.decodeIfPresent(Set<Int>.self, forKey: .wochentage) ?? [1, 2, 3, 4, 5, 6, 7]
        mitteilung = try c.decodeIfPresent(Mitteilung.self, forKey: .mitteilung) ?? .fehler
        nachholen = try c.decodeIfPresent(Bool.self, forKey: .nachholen) ?? true
        aktivSeit = try c.decodeIfPresent(Date.self, forKey: .aktivSeit)
        warnenUeberfaellig = try c.decodeIfPresent(Bool.self, forKey: .warnenUeberfaellig) ?? true
    }

    /// Ändert sich, wenn sich die Termine ändern; dann wird `aktivSeit` neu gesetzt (sonst startet eine Änderung sofort einen Lauf).
    var terminKennung: String { "\(art.rawValue)|\(stunde)|\(minute)|\(wochentage.sorted())" }

    private var h: Int { min(max(stunde, 0), 23) }
    private var m: Int { min(max(minute, 0), 59) }

    /// Gibt es überhaupt Startzeiten? Wöchentlich ohne Tag ist ungültig.
    var gueltig: Bool { art != .woechentlich || !wochentage.filter { (1...7).contains($0) }.isEmpty }

    /// `StartCalendarInterval` für launchd.
    func intervalle() -> [[String: Int]] {
        switch art {
        case .stuendlich: return [["Minute": m]]
        case .taeglich: return [["Hour": h, "Minute": m]]
        case .woechentlich:
            return wochentage.filter { (1...7).contains($0) }.sorted().map { ["Weekday": $0, "Hour": h, "Minute": m] }
        }
    }

    /// Nächster geplanter Start nach `datum` (nur zur Anzeige).
    func naechsterStart(nach datum: Date, kalender: Calendar = .current) -> Date? {
        guard aktiv, gueltig else { return nil }
        let kandidaten = intervalle().compactMap { iv -> Date? in
            var c = DateComponents()
            if let x = iv["Hour"] { c.hour = x }
            c.minute = iv["Minute"]
            // launchd: 1 = Montag … 7 = Sonntag. Calendar: 1 = Sonntag … 7 = Samstag.
            if let w = iv["Weekday"] { c.weekday = w % 7 + 1 }
            return kalender.nextDate(after: datum, matching: c, matchingPolicy: .nextTime)
        }
        return kandidaten.min()
    }
}

/// Schreibt und entfernt die LaunchAgents, die macOS die Aufträge zur geplanten Zeit starten lassen.
/// Ein Agent startet die App-Datei mit `--auftrag <ID>` ohne Fenster (siehe `GeplanterLauf`).
enum LaunchAgents {
    static let praefix = "de.lurohome.ordnerwerk.auftrag."

    static func label(_ id: UUID) -> String { praefix + id.uuidString }

    static var standardOrdner: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents")
    }

    /// Abstand der zusätzlichen Prüfstarts beim Nachholen (Täglich und Wöchentlich), in Sekunden.
    static let nachholAbstand = 1800

    static func plist(programm: String, auftragID: UUID, plan: Zeitplan, fehlerLog: String?) -> Data? {
        var argumente = [programm, "--auftrag", auftragID.uuidString]
        if plan.nachholen { argumente.append("--nachholen") }
        var d: [String: Any] = [
            "Label": label(auftragID),
            "ProgramArguments": argumente,
            "StartCalendarInterval": plan.intervalle(),
            // Beim Nachholen startet der Agent auch beim Anmelden; die App entscheidet dann selbst, ob etwas fehlt.
            "RunAtLoad": plan.nachholen,
        ]
        if plan.nachholen && plan.art != .stuendlich { d["StartInterval"] = nachholAbstand }
        if let fehlerLog { d["StandardErrorPath"] = fehlerLog; d["StandardOutPath"] = fehlerLog }
        return try? PropertyListSerialization.data(fromPropertyList: d, format: .xml, options: 0)
    }

    private static let sperre = NSLock()

    /// Bringt die Agents in Übereinstimmung mit den Aufträgen: aktive Pläne bekommen eine Datei (neu geladen, wenn
    /// sich etwas geändert hat), alle anderen Agents dieser App werden entladen und gelöscht. Fremde Dateien bleiben
    /// unberührt (nur der Präfix `de.lurohome.ordnerwerk.auftrag.` gehört uns).
    /// `launchctl` steht als Funktion bereit, damit Tests nichts ins echte System laden.
    static func abgleichen(
        auftraege: [Auftrag], programm: String, ordner: URL = standardOrdner, fehlerLog: String? = nil,
        launchctl: ([String]) -> Void = LaunchAgents.fuehreLaunchctlAus
    ) {
        sperre.lock(); defer { sperre.unlock() }
        let fm = FileManager.default
        try? fm.createDirectory(at: ordner, withIntermediateDirectories: true)
        let uid = getuid()
        var gewollt: Set<String> = []

        for a in auftraege where a.zeitplan.aktiv && a.zeitplan.gueltig && !a.quelle.isEmpty && a.hatZiel {
            let name = label(a.id) + ".plist"
            gewollt.insert(name)
            let url = ordner.appendingPathComponent(name)
            guard let neu = plist(programm: programm, auftragID: a.id, plan: a.zeitplan, fehlerLog: fehlerLog) else { continue }
            if (try? Data(contentsOf: url)) == neu { continue }
            launchctl(["bootout", "gui/\(uid)/\(label(a.id))"])
            do { try neu.write(to: url, options: .atomic) } catch { continue }
            launchctl(["bootstrap", "gui/\(uid)", url.path])
        }

        for name in (try? fm.contentsOfDirectory(atPath: ordner.path)) ?? [] where name.hasPrefix(praefix) && name.hasSuffix(".plist") && !gewollt.contains(name) {
            let l = String(name.dropLast(".plist".count))
            launchctl(["bootout", "gui/\(uid)/\(l)"])
            try? fm.removeItem(at: ordner.appendingPathComponent(name))
        }
    }

    static func fuehreLaunchctlAus(_ argumente: [String]) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        p.arguments = argumente
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
        p.waitUntilExit()
    }
}
