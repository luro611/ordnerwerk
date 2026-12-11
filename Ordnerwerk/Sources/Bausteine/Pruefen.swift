import Foundation

/// Baustein „Backup prüfen“: Dateien der Quelle mit den Dateien im Backup nach Inhalt (SHA-256) vergleichen.
/// Liest nur, verändert nie etwas. Die Dateiliste kommt von rsync (`--list-only`), damit dieselben Ausnahmen gelten wie beim Kopieren.
enum Pruefen {
    struct Datei: Equatable, Sendable {
        var rel: String
        var groesse: Int64
    }

    enum Befund: String, Equatable, Sendable {
        /// Im Backup nicht vorhanden.
        case fehlt
        /// Die Quelle ist inzwischen verschwunden oder nicht lesbar.
        case quelleWeg
        /// Eine der beiden Dateien lässt sich nicht lesen.
        case nichtLesbar
        /// Inhalt verschieden, die Quelle ist aber neuer: Das Backup ist nur noch nicht aktuell.
        case geaendertSeither
        /// Inhalt verschieden, obwohl Größe und Zeit gleich oder das Backup neuer ist: Verdacht auf Schaden.
        case verdacht
    }

    struct Problem: Equatable, Sendable, Identifiable {
        var rel: String
        var befund: Befund
        var id: String { rel }
    }

    struct Ergebnis: Equatable, Sendable {
        var geprueft = 0
        var gleich = 0
        var bytes: Int64 = 0
        var problemeGesamt = 0
        /// Höchstens `maxProbleme` Einträge, die schlimmsten zuerst (Verdacht, fehlt, …).
        var probleme: [Problem] = []
        var abgebrochen = false
        var zaehler: [Befund: Int] = [:]
    }

    static let maxProbleme = 500
    /// Zeiten gelten als gleich, wenn sie höchstens so weit auseinanderliegen (FAT/exFAT speichern auf 2 s genau).
    static let zeitToleranz: TimeInterval = 2

    // MARK: Dateiliste von rsync

    /// Liest die Ausgabe von `rsync -r --list-only`: nur normale Dateien (Zeilen mit `-` am Anfang).
    static func parseListe(_ ausgabe: String) -> [Datei] {
        var r: [Datei] = []
        for zeile in ausgabe.split(separator: "\n", omittingEmptySubsequences: true) {
            guard zeile.first == "-" else { continue }
            // Rechte, Größe, Datum, Uhrzeit, dann der Pfad (darf Leerzeichen enthalten).
            var rest = Substring(zeile)
            var felder: [Substring] = []
            while felder.count < 4 {
                rest = rest.drop(while: { $0 == " " })
                guard let ende = rest.firstIndex(of: " ") else { break }
                felder.append(rest[rest.startIndex..<ende])
                rest = rest[ende...]
            }
            guard felder.count == 4 else { continue }
            let pfad = rest.dropFirst()
            guard !pfad.isEmpty, let g = Int64(felder[1].replacingOccurrences(of: ",", with: "").replacingOccurrences(of: ".", with: "")) else { continue }
            r.append(Datei(rel: String(pfad), groesse: g))
        }
        return r
    }

    enum ListenFehler: Error { case rsync(Int32), start }

    /// Dateiliste der Quelle mit denselben Ausnahmen wie ein Lauf des Auftrags.
    static func liste(quelle: String, ausnahmen: [String], rsync: RsyncInfo, abbruch: () -> Bool = { false }) throws -> [Datei] {
        var args = ["-r", "-8", "--list-only", "--exclude=/\(Ausnahmen.markierung)", "--exclude=/\(Ausnahmen.papierkorb)/",
                    "--exclude=/\(Ausnahmen.ueberschrieben)/", "--exclude=/\(Staende.ordnerName)/"]
        args += ausnahmen.map { "--exclude=\($0)" }
        args += ["--", RsyncArguments.mitSchraegstrich(quelle)]
        let p = Process()
        p.executableURL = URL(fileURLWithPath: rsync.pfad)
        p.arguments = args
        var env = ProcessInfo.processInfo.environment
        env["LC_ALL"] = "en_US.UTF-8"
        p.environment = env
        // Ausgabe in eine Hilfsdatei statt in eine Pipe: Es muss nichts gelesen werden, solange rsync läuft, und Abbrechen wirkt sofort.
        let hilfe = FileManager.default.temporaryDirectory.appendingPathComponent("ordnerwerk-liste-" + UUID().uuidString)
        guard FileManager.default.createFile(atPath: hilfe.path, contents: nil, attributes: [.posixPermissions: 0o600]),
              let aus = try? FileHandle(forWritingTo: hilfe) else { throw ListenFehler.start }
        defer { try? FileManager.default.removeItem(at: hilfe) }
        p.standardOutput = aus
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { try? aus.close(); throw ListenFehler.start }
        while p.isRunning {
            if abbruch() { p.terminate(); p.waitUntilExit(); try? aus.close(); throw CancellationError() }
            Thread.sleep(forTimeInterval: 0.1)
        }
        try? aus.close()
        let daten = (try? Data(contentsOf: hilfe)) ?? Data()
        guard p.terminationStatus == 0 || p.terminationStatus == 23 || p.terminationStatus == 24 else { throw ListenFehler.rsync(p.terminationStatus) }
        return parseListe(String(decoding: daten, as: UTF8.self))
    }

    // MARK: Auswahl

    /// Zufällige Stichprobe (oder alles, wenn `anzahl` nil ist oder die Liste kürzer ist).
    static func stichprobe<G: RandomNumberGenerator>(_ alle: [Datei], anzahl: Int?, mit g: inout G) -> [Datei] {
        guard let n = anzahl, n < alle.count else { return alle }
        return Array(alle.shuffled(using: &g).prefix(n))
    }

    // MARK: Prüfen

    /// Vergleicht jede Datei der Liste in `quelle` mit der in `backup`. Das Backup wird nie verändert.
    static func pruefe(
        dateien: [Datei], quelle: String, backup: String,
        abbruch: () -> Bool = { Task.isCancelled }, fortschritt: (Int, Int64) -> Void = { _, _ in }
    ) -> Ergebnis {
        var e = Ergebnis()
        var alle: [Problem] = []
        for d in dateien {
            if abbruch() { e.abgebrochen = true; break }
            let q = RsyncArguments.ohneSchraegstrich(quelle) + "/" + d.rel
            let b = RsyncArguments.ohneSchraegstrich(backup) + "/" + d.rel
            e.geprueft += 1
            let befund = vergleiche(q, b, abbruch: abbruch, gelesen: { e.bytes += Int64($0) })
            if befund == nil && !abbruch() { e.gleich += 1 }
            if let befund {
                e.problemeGesamt += 1
                e.zaehler[befund, default: 0] += 1
                alle.append(Problem(rel: d.rel, befund: befund))
            }
            fortschritt(e.geprueft, e.bytes)
        }
        // Verdacht zuerst, dann fehlt, dann der Rest; innerhalb gleich nach Pfad.
        let rang: [Befund: Int] = [.verdacht: 0, .fehlt: 1, .nichtLesbar: 2, .quelleWeg: 3, .geaendertSeither: 4]
        alle.sort { (rang[$0.befund] ?? 9, $0.rel) < (rang[$1.befund] ?? 9, $1.rel) }
        e.probleme = Array(alle.prefix(maxProbleme))
        return e
    }

    /// `nil` = gleicher Inhalt.
    static func vergleiche(_ q: String, _ b: String, abbruch: () -> Bool, gelesen: (Int) -> Void) -> Befund? {
        var sq = stat(), sb = stat()
        guard lstat(q, &sq) == 0, (sq.st_mode & S_IFMT) == S_IFREG else { return .quelleWeg }
        guard lstat(b, &sb) == 0, (sb.st_mode & S_IFMT) == S_IFREG else { return .fehlt }
        let zq = Double(sq.st_mtimespec.tv_sec) + Double(sq.st_mtimespec.tv_nsec) / 1e9
        let zb = Double(sb.st_mtimespec.tv_sec) + Double(sb.st_mtimespec.tv_nsec) / 1e9
        func anders() -> Befund { (zq > zb + zeitToleranz) ? .geaendertSeither : .verdacht }
        if sq.st_size != sb.st_size { return anders() }
        do {
            guard let hq = try Pruefsumme.sha256(pfad: q, abbruch: abbruch, gelesen: gelesen) else { return .nichtLesbar }
            guard let hb = try Pruefsumme.sha256(pfad: b, abbruch: abbruch, gelesen: gelesen) else { return .nichtLesbar }
            return hq == hb ? nil : anders()
        } catch { return nil }   // Abbruch: nicht als Problem zählen
    }

    /// Ordner, in dem das Backup liegt: das Ziel (Spiegel) oder der neueste fertige Stand.
    static func backupOrdner(_ a: Auftrag) -> String? {
        if a.modus == .staende { return Staende.neuester(ziel: a.ziel)?.url.path }
        return a.ziel.isEmpty ? nil : a.ziel
    }
}
