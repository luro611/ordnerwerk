import Foundation
import Darwin

/// Schutzliste des Commanders (10.5): ordnet einen Pfad ein, **ändert aber nichts** (nur Klassifizieren, reine Logik
/// plus Lesen von Pfad-Identitäten). Kein schreibender Aufruf.
///
/// Auflösung: Pfade werden über den Kernel kanonisiert (`F_GETPATH`: echte Groß-/Kleinschreibung, Symlinks, Firmlinks,
/// `..`), dazu zählt die Identität `(st_dev, st_ino)` der geschützten Orte. Für den **Eintrag selbst** (Quelle, Umbenennen,
/// Papierkorb) zählt sein Ort (Elternordner kanonisch + Name, ein Link wird **nicht** aufgelöst), für **Zielordner**
/// wird vollständig aufgelöst.
enum CommanderSchutz {
    /// Orte, die der Schutz kennt; in Tests mit eigenem Benutzerordner und Mountpunkten ersetzbar.
    struct Umgebung: Sendable {
        var home: String
        var datenordner: String
        var mountpunkte: Set<String>

        static func system(volumes: VolumeAuskunft = SystemVolumeAuskunft()) -> Umgebung {
            Umgebung(home: NSHomeDirectory(), datenordner: AppOrdner.basis.path, mountpunkte: volumes.mountpunkte())
        }
    }

    enum Grund: String, Sendable, Equatable {
        case geschuetzt, systembereich, paket, papierkorb, warnung
    }

    /// Was mit dem Eintrag selbst geschehen darf.
    enum Vorhaben: Sendable { case kopierenAus, verschiebenAus, umbenennen, papierkorb, ersetzen }

    struct Einstufung: Sendable, Equatable {
        /// Kanonischer Ort (beim Eintrag: ohne Auflösung des letzten Teils).
        var kanonisch: String
        /// Stufe A1: der Eintrag selbst ist unantastbar.
        var unantastbar = false
        /// Stufe A2: als Zielordner gesperrt (Wurzeln, Systembereiche, geschützte Orte).
        var zielGesperrt = false
        /// Stufe B: Systembereich, nur lesen.
        var systembereich = false
        /// Stufe C: erlaubt, aber mit Zusatzwarnung (Enter = Abbrechen).
        var warnung = false
        /// Liegt im Inneren eines Pakets: nur Ansehen und Herauskopieren.
        var imPaket = false
        /// Liegt im Papierkorb: Herausholen ja, F8 und Hineinkopieren nein.
        var imPapierkorb = false

        /// Darf der **Eintrag** so behandelt werden?
        func erlaubt(_ v: Vorhaben) -> Bool {
            switch v {
            case .kopierenAus: return true
            case .verschiebenAus: return !unantastbar && !systembereich && !imPaket
            case .umbenennen, .papierkorb, .ersetzen: return !unantastbar && !systembereich && !imPaket && !imPapierkorb
            }
        }
        /// Darf in diesen **Zielordner** kopiert, verschoben, angelegt werden?
        var alsZielErlaubt: Bool { !zielGesperrt && !systembereich && !imPaket && !imPapierkorb }

        /// Wichtigster Hinweis für die Oberfläche (oder `nil`).
        var grund: Grund? {
            if imPaket { return .paket }
            if imPapierkorb { return .papierkorb }
            if systembereich { return .systembereich }
            if zielGesperrt { return .geschuetzt }
            if warnung { return .warnung }
            return nil
        }
    }

    // MARK: Öffentliche Einstufung

    /// Der **Eintrag selbst** (Quelle von Kopieren/Verschieben, Umbenennen, Papierkorb): Ort ohne Auflösung des Links.
    static func einstufenEintrag(_ pfad: String, umgebung u: Umgebung) -> Einstufung {
        let (eltern, name) = teilen(pfad)
        let kanonisch: String
        if let name, name != "." && name != ".." {
            let k = kanonisieren(eltern)
            kanonisch = k == "/" ? "/" + name : k + "/" + name
        } else {
            kanonisch = kanonisieren(pfad)
        }
        return einstufen(kanonisch: kanonisch, eintrag: true, identitaet: identitaet(kanonisch, folgen: false), umgebung: u)
    }

    /// Ein **Zielordner** (Kopieren/Verschieben nach, Anlegen): vollständig aufgelöst.
    static func einstufenZielordner(_ pfad: String, umgebung u: Umgebung) -> Einstufung {
        let k = kanonisieren(pfad)
        return einstufen(kanonisch: k, eintrag: false, identitaet: identitaet(k, folgen: true), umgebung: u)
    }

    // MARK: Regeln

    private struct Tabelle {
        /// Unantastbar als Eintrag; `teilbaum` heißt: alles darunter ebenso.
        var a1: [(pfad: String, teilbaum: Bool)] = []
        /// Als Ziel gesperrt (nur der Ordner selbst, oder mit allem darunter).
        var a2: [(pfad: String, teilbaum: Bool)] = []
        /// Nur lesen (Teilbaum) mit Ausnahmen (Teilbäume, die davon ausgenommen sind).
        var b: [(pfad: String, ausnahmen: [String])] = []
        var c: [String] = []
        var cloudKinder: String
        /// Identitäten der A1-Orte (Eintrag unantastbar) und der A2-Orte (als Ziel gesperrt).
        var identitaetenA1: Set<Identitaet> = []
        var identitaetenA2: Set<Identitaet> = []
    }

    struct Identitaet: Hashable, Sendable { var dev: Int32; var ino: UInt64 }

    private static func tabelle(_ u: Umgebung) -> Tabelle {
        let home = kanonisieren(u.home)
        let daten = kanonisieren(u.datenordner)
        var t = Tabelle(cloudKinder: home + "/Library/CloudStorage")

        // A1 (Eintrag selbst unantastbar). Exakt = nur der Ordner, Teilbaum = alles darunter.
        // Ordner im Home werden NICHT mit open() kanonisiert: Das Öffnen von ~/Desktop, ~/Documents, ~/Downloads usw. löst
        // die Datenschutzabfrage (TCC) aus und blockiert, bis der Benutzer antwortet. Home selbst ist bereits kanonisch.
        let systemExakt = ["/", "/System", "/Library", "/Applications", "/Users", "/Volumes", "/usr", "/bin", "/sbin", "/etc", "/var",
                           "/private", "/opt", "/cores", "/dev", "/tmp", "/System/Volumes", "/Users/Shared",
                           "/Library/Application Support", "/Library/Preferences"]
        let homeExakt = ["", "/Library", "/Applications", "/Desktop", "/Documents", "/Downloads", "/Movies", "/Music",
                         "/Pictures", "/Public"].map { home + $0 }
        let homeTeilbaeume = ["/Library/Mobile Documents", "/Library/Keychains", "/.ssh"].map { home + $0 }
        // Auch die Namen der Systemlinks selbst (/etc, /var, /tmp zeigen nach /private).
        t.a1 = systemExakt.flatMap { [($0, false), (kanonisieren($0), false)] } + homeExakt.map { ($0, false) }
            + homeTeilbaeume.map { ($0, true) } + [(kanonisieren("/Volumes/.timemachine"), true), (daten, true)]
        // Mountpunkte (Volume-Wurzeln) als Eintrag unantastbar.
        for m in u.mountpunkte where m != "/" { t.a1.append((m, false)) }

        // A2 (als Zielordner gesperrt): Wurzeln und Systembereiche.
        // (Systembereiche wie /System, /usr, /etc, /var stehen in B und sperren dort auch als Ziel, mit Ausnahmen.)
        t.a2 = [("/", false), ("/Users", false), ("/Volumes", false), ("/dev", true), ("/opt", false),
                (home + "/Library/Mobile Documents", true), (home + "/Library/Keychains", true), (home + "/.ssh", true),
                ("/Volumes/.timemachine", true), (daten, true),
                ("/Library/Application Support", false), ("/Library/Preferences", false),
                ("/Users/Shared", false), (home + "/Library/CloudStorage", false)]
            .map { (kanonischImHome($0.0, home: home), $0.1) }

        // B (nur lesen) mit Ausnahmen.
        t.b = [("/System", []), ("/usr", ["/usr/local"]), ("/bin", []), ("/sbin", []), ("/cores", []),
               ("/Library/Apple", []), ("/private", ["/private/tmp", "/private/var/folders"]),
               (kanonisieren("/etc"), []), (kanonisieren("/var"), ["/private/var/folders"])]
            .map { (kanonisieren($0.0), $0.1.map(kanonisieren)) }

        t.c = ["/Applications", "/Library"].map(kanonisieren) + [home + "/Library"]

        // Identitäten der geschützten Orte (nur vorhandene).
        for (p, _) in t.a1 { if let i = identitaet(p, folgen: true) { t.identitaetenA1.insert(i) } }
        for (p, _) in t.a2 { if let i = identitaet(p, folgen: true) { t.identitaetenA2.insert(i) } }
        return t
    }

    /// Namen, die auf jedem Volume Systemordner sind: als Eintrag unantastbar, als Ziel samt Inhalt gesperrt.
    private static let systemOrdnerNamen: Set<String> = [
        ".Trashes", ".Trash", ".Spotlight-V100", ".fseventsd", ".DocumentRevisions-V100", ".TemporaryItems",
        ".MobileBackups", ".vol", "Backups.backupdb"
    ]

    private static func unter(_ p: String, _ wurzel: String) -> Bool {
        if wurzel == "/" { return true }
        return p == wurzel || p.hasPrefix(wurzel + "/")
    }

    private static func einstufen(kanonisch k: String, eintrag: Bool, identitaet: Identitaet?, umgebung u: Umgebung) -> Einstufung {
        let t = tabelle(u)
        var e = Einstufung(kanonisch: k)
        let teile = k.split(separator: "/").map(String.init)

        // Namensbasierte Systemordner (.Trashes, .Spotlight-V100 …) an beliebiger Stelle.
        let systemTeil = teile.firstIndex { systemOrdnerNamen.contains($0) }
        if let i = systemTeil {
            let istSelbst = i == teile.count - 1
            if istSelbst { e.unantastbar = true }
            e.zielGesperrt = true
            if teile[i] == ".Trash" || teile[i] == ".Trashes" { e.imPapierkorb = true }
        }

        // A1: Eintrag selbst; auch Vorfahren geschützter Orte sind unantastbar.
        for (p, teilbaum) in t.a1 {
            if p == k || (teilbaum && unter(k, p)) { e.unantastbar = true }
            if p != "/" && p.hasPrefix(k == "/" ? "/" : k + "/") { e.unantastbar = true }   // Vorfahre eines geschützten Ortes
        }
        if k == "/" { e.unantastbar = true }
        // CloudStorage: auch die Unterordner erster Ebene.
        if k.hasPrefix(t.cloudKinder + "/"), k.dropFirst(t.cloudKinder.count + 1).split(separator: "/").count == 1 {
            e.unantastbar = true
        }
        // Identität: derselbe Ordner unter anderem Namen (harter Link, Firmlink-Variante).
        if let id = identitaet, t.identitaetenA1.contains(id) { e.unantastbar = true }

        // A2: als Ziel gesperrt.
        for (p, teilbaum) in t.a2 where p == k || (teilbaum && p != "/" && unter(k, p)) { e.zielGesperrt = true }
        if k == "/" { e.zielGesperrt = true }
        if let id = identitaet, t.identitaetenA2.contains(id) { e.zielGesperrt = true }

        // B: Systembereich nur lesen (außer in den Ausnahmen).
        for (p, ausnahmen) in t.b where unter(k, p) && !ausnahmen.contains(where: { unter(k, $0) }) {
            // „/private“ selbst und alles darunter, außer /private/tmp und /private/var/folders.
            e.systembereich = true
        }
        if e.systembereich { e.zielGesperrt = true }

        // C: Warnung im ganzen Teilbaum.
        if t.c.contains(where: { unter(k, $0) }) { e.warnung = true }

        // Paketinneres: ein Vorfahr (beim Zielordner auch der Ordner selbst) ist ein Paket.
        let bis = eintrag ? teile.count - 1 : teile.count
        if bis > 0, teile[0..<bis].contains(where: { CommanderVerzeichnis.istPaketName($0) }) { e.imPaket = true }

        // Papierkorb: Eintrag im Papierkorb des Benutzers.
        if unter(k, (kanonisieren(u.home) + "/.Trash")) { e.imPapierkorb = true }
        if e.imPapierkorb { e.zielGesperrt = true }
        return e
    }

    // MARK: Pfade

    /// Zerlegt in Elternpfad und letzten Namen (rein lexikalisch, ohne Auflösung).
    static func teilen(_ pfad: String) -> (eltern: String, name: String?) {
        var p = pfad
        while p.count > 1 && p.hasSuffix("/") { p.removeLast() }
        guard let i = p.lastIndex(of: "/") else { return (".", p) }
        let name = String(p[p.index(after: i)...])
        let eltern = i == p.startIndex ? "/" : String(p[..<i])
        return (eltern, name.isEmpty ? nil : name)
    }

    /// Wie `kanonisieren`, öffnet aber nichts unterhalb des (bereits kanonischen) Home-Ordners, damit keine Datenschutzabfrage
    /// (TCC) für Desktop, Dokumente, Papierkorb usw. ausgelöst wird.
    static func kanonischImHome(_ pfad: String, home: String) -> String {
        pfad == home || pfad.hasPrefix(home + "/") ? pfad : kanonisieren(pfad)
    }

    /// Kanonischer Pfad über den Kernel (`F_GETPATH`). Existiert nur ein Teil, wird der vorhandene Anfang kanonisiert
    /// und der Rest unverändert angehängt (nur `.` und `..` im Rest werden lexikalisch bereinigt).
    static func kanonisieren(_ pfad: String) -> String {
        var absolut = pfad
        if !absolut.hasPrefix("/") { absolut = FileManager.default.currentDirectoryPath + "/" + absolut }
        var rest: [String] = []
        // Rückwärts gelesen hebt „..“ den **davorstehenden** Teil auf, nicht den schon gesammelten dahinter.
        var ueberspringen = 0
        var aktuell = absolut
        while true {
            if ueberspringen == 0, let k = kernelPfad(aktuell) {
                var ergebnis = k
                for r in rest.reversed() { ergebnis += (ergebnis == "/" ? "" : "/") + r }
                return ergebnis
            }
            let (eltern, name) = teilen(aktuell)
            guard let name, eltern != aktuell else { return "/" + rest.reversed().joined(separator: "/") }
            if name == ".." { ueberspringen += 1 }
            else if name == "." || name.isEmpty {}
            else if ueberspringen > 0 { ueberspringen -= 1 }
            else { rest.append(name) }
            aktuell = eltern
            if aktuell == "/" && kernelPfad("/") == nil { return "/" + rest.reversed().joined(separator: "/") }
        }
    }

    /// `F_GETPATH` auf einem nur zur Ereignisbeobachtung geöffneten Deskriptor (liest keine Daten, braucht keine Leserechte).
    private static func kernelPfad(_ pfad: String) -> String? {
        let fd = open(pfad, O_EVTONLY | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var puffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard fcntl(fd, F_GETPATH, &puffer) == 0 else { return nil }
        return String(cString: puffer)
    }

    private static func identitaet(_ pfad: String, folgen: Bool) -> Identitaet? {
        var s = stat()
        let r = folgen ? stat(pfad, &s) : lstat(pfad, &s)
        guard r == 0 else { return nil }
        return Identitaet(dev: Int32(s.st_dev), ino: UInt64(s.st_ino))
    }
}
