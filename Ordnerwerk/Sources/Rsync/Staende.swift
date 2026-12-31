import Foundation

/// Mehrere Stände (`rsync --link-dest`): Im Ziel liegt je Lauf ein Ordner `Staende/<Stempel>`.
/// Unveränderte Dateien sind Hardlinks auf den vorigen Stand und kosten keinen Platz.
/// Ein Lauf schreibt zuerst in `Staende/laufend.unfertig` und benennt den Ordner erst nach Erfolg um;
/// so sieht ein abgebrochener Lauf nie wie ein guter Stand aus, und der nächste Lauf macht dort weiter.
enum Staende {
    static let ordnerName = "Staende"
    static let unfertigName = "laufend.unfertig"
    /// Dieser Teil der Stände wird nie von „Entfernen“ angefasst: die neuesten (inklusive des neuesten).
    static let geschuetzteAnzahl = 3

    struct Stand: Identifiable, Equatable, Sendable {
        var name: String
        var url: URL
        var datum: Date?
        var id: String { name }
    }

    /// Wie ein Auftrag sichert.
    enum Modus: String, Codable, CaseIterable, Sendable { case spiegel, staende }

    static func staendeOrdner(ziel: String) -> URL { URL(fileURLWithPath: ziel).appendingPathComponent(ordnerName, isDirectory: true) }
    static func unfertigURL(ziel: String) -> URL { staendeOrdner(ziel: ziel).appendingPathComponent(unfertigName, isDirectory: true) }

    /// Fertige Stände, neueste zuerst. Nur echte Ordner (keine Links) mit Namen in der Form eines Stempels.
    static func liste(ziel: String, fm: FileManager = .default) -> [Stand] {
        let basis = staendeOrdner(ziel: ziel)
        let namen = (try? fm.contentsOfDirectory(atPath: basis.path)) ?? []
        return namen.compactMap { n -> Stand? in
            guard let d = Papierkorb.datum(vonName: n) else { return nil }
            let u = basis.appendingPathComponent(n, isDirectory: true)
            var st = stat()
            guard lstat(u.path, &st) == 0, (st.st_mode & S_IFMT) == S_IFDIR else { return nil }
            return Stand(name: n, url: u, datum: d)
        }.sorted { ($0.datum ?? .distantPast) > ($1.datum ?? .distantPast) }
    }

    static func neuester(ziel: String) -> Stand? { liste(ziel: ziel).first }

    /// Kann das Ziel Hardlinks? Probiert es mit einer Testdatei im Ziel (wird danach entfernt).
    /// Existiert das Ziel noch nicht, wird der nächste vorhandene Ordner darüber geprüft (selbes Laufwerk).
    static func hardlinksMoeglich(ziel: String, fm: FileManager = .default) -> Bool {
        var ordner = URL(fileURLWithPath: ziel)
        var istOrdner: ObjCBool = false
        while !(fm.fileExists(atPath: ordner.path, isDirectory: &istOrdner) && istOrdner.boolValue) {
            let eltern = ordner.deletingLastPathComponent()
            if eltern.path == ordner.path { return false }
            ordner = eltern
        }
        let kennung = UUID().uuidString.prefix(8)
        let a = ordner.appendingPathComponent(".rbm-linktest-\(kennung)-a")
        let b = ordner.appendingPathComponent(".rbm-linktest-\(kennung)-b")
        defer { unlink(a.path); unlink(b.path) }
        guard fm.createFile(atPath: a.path, contents: Data("x".utf8)) else { return false }
        guard link(a.path, b.path) == 0 else { return false }
        var sa = stat(), sb = stat()
        return lstat(a.path, &sa) == 0 && lstat(b.path, &sb) == 0 && sa.st_ino == sb.st_ino && sa.st_nlink >= 2
    }

    /// Fehlende Ordner anlegen (`Staende/`). Das Ziel selbst legt `Notbremse.markiere` an.
    static func vorbereiten(ziel: String, fm: FileManager = .default) throws {
        try fm.createDirectory(at: staendeOrdner(ziel: ziel), withIntermediateDirectories: true)
    }

    /// Benennt `laufend.unfertig` in den Stempel des Abschlusses um. Gibt den Namen des neuen Stands zurück.
    /// Nie überschreiben: `rename` wird nur ausgeführt, wenn der Name frei ist (sonst `-2`, `-3` …).
    /// Netzlaufwerke (SMB) kennen `RENAME_EXCL` nicht; `Archive.umbenennen` weicht dort sicher aus.
    static func abschliessen(ziel: String, jetzt: Date = Date(), fm: FileManager = .default,
                             exklusiv: (String, String) -> Int32 = { renamex_np($0, $1, UInt32(RENAME_EXCL)) }) -> String? {
        let von = unfertigURL(ziel: ziel)
        guard fm.fileExists(atPath: von.path) else { return nil }
        // Name frei? Sonst die nächste Sekunde nehmen (Namen bleiben reine Stempel, die `liste` lesen kann).
        for i in 0..<50 {
            let name = Papierkorb.stempel(jetzt.addingTimeInterval(Double(i)))
            let nach = staendeOrdner(ziel: ziel).appendingPathComponent(name, isDirectory: true)
            if Archive.umbenennen(von.path, nach: nach.path, exklusiv: exklusiv) { return name }
            if errno != EEXIST { return nil }
        }
        return nil
    }

    /// Wo wird verglichen? Gegen den neuesten Stand; ohne Stand gegen einen leeren Ordner (alles ist neu).
    static func vergleichsZiel(ziel: String) -> (pfad: String, leer: URL?) {
        if let n = neuester(ziel: ziel) { return (n.url.path, nil) }
        let leer = FileManager.default.temporaryDirectory.appendingPathComponent("ordnerwerk-leer-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: leer, withIntermediateDirectories: true)
        return (leer.path, leer)
    }

    // MARK: Entfernen

    /// Stände, die entfernt werden dürfen: alle außer den `geschuetzteAnzahl` neuesten.
    static func entfernbar(_ alle: [Stand]) -> [Stand] { Array(alle.dropFirst(geschuetzteAnzahl)) }

    /// Bytes, die beim Entfernen dieses Standes **mindestens** frei werden: Dateien, die nur hier vorkommen (ein Name).
    static func eigeneBytes(_ stand: Stand, abbruch: () -> Bool = { false }, fm: FileManager = .default) -> Int64 {
        guard let e = fm.enumerator(at: stand.url, includingPropertiesForKeys: nil, options: []) else { return 0 }
        var summe: Int64 = 0
        for case let u as URL in e {
            if abbruch() { break }
            var st = stat()
            guard lstat(u.path, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG, st.st_nlink == 1 else { continue }
            summe += Int64(st.st_blocks) * 512
        }
        return summe
    }

    /// Entfernt einen Stand endgültig. Sicherungen: nur Ordner direkt in `Staende/` mit Stempelnamen, nie ein Link,
    /// nie einer der neuesten `geschuetzteAnzahl`. Gibt `false` zurück, wenn etwas nicht stimmt oder das Löschen scheitert.
    static func entferne(_ stand: Stand, ziel: String, fm: FileManager = .default) -> Bool {
        let alle = liste(ziel: ziel)
        guard let i = alle.firstIndex(where: { $0.name == stand.name }), i >= geschuetzteAnzahl else { return false }
        // Gelöscht wird nur, was die frische Liste für diesen Namen kennt; stimmt die mitgegebene URL nicht damit überein, passiert nichts.
        let echt = alle[i].url
        guard echt.deletingLastPathComponent().standardizedFileURL.path == staendeOrdner(ziel: ziel).standardizedFileURL.path,
              echt.lastPathComponent == stand.name,
              stand.url.standardizedFileURL.path == echt.standardizedFileURL.path else { return false }
        // Schreibschutz (z. B. 0555 am Stand selbst oder an Unterordnern) verhindert sonst das Löschen.
        var wurzel = stat()
        if lstat(echt.path, &wurzel) == 0, (wurzel.st_mode & S_IFMT) == S_IFDIR, wurzel.st_mode & 0o200 == 0 { chmod(echt.path, wurzel.st_mode | 0o700) }
        if let e = fm.enumerator(at: echt, includingPropertiesForKeys: nil, options: []) {
            for case let u as URL in e {
                var st = stat()
                if lstat(u.path, &st) == 0, (st.st_mode & S_IFMT) == S_IFDIR, st.st_mode & 0o200 == 0 { chmod(u.path, st.st_mode | 0o700) }
            }
        }
        do { try fm.removeItem(at: echt); return true } catch { return false }
    }
}

extension Staende {
    enum Fehler: Error, Equatable { case rsyncZuAlt, keineHardlinks, vorbereiten }

    /// Argumente für einen Kopierlauf des Auftrags in beiden Modi. Bei Ständen wird `Staende/` angelegt und gegen den
    /// neuesten fertigen Stand verlinkt. Geprüft wird hier nur, was zum Modus gehört (Notbremse und Sperre macht der Aufrufer).
    static func kopierArgumente(_ a: Auftrag, rsync: RsyncInfo, ausnahmen: [String], fortschritt: Bool = true, jetzt: Date = Date()) throws -> [String] {
        let stempel = Papierkorb.stempel(jetzt)
        if a.ssh != nil && a.modus == .staende { throw Fehler.vorbereiten }
        if a.modus == .spiegel {
            var verbindung: RsyncArguments.SSHVerbindung?
            if a.ssh != nil { verbindung = try SSHDateien.vorbereiten(a) }
            return try RsyncArguments.bauen(.kopie, RsyncArguments.Eingabe(
                quelle: a.quelle, ziel: a.ziel, ausnahmen: ausnahmen, gesamtfortschritt: fortschritt && rsync.kannGesamtfortschritt,
                art: rsync.art, papierkorbStempel: stempel, pruefsumme: a.pruefsumme, zeittoleranz: a.zeittoleranz, ssh: verbindung))
        }
        guard rsync.art == .rsync else { throw Fehler.rsyncZuAlt }
        guard hardlinksMoeglich(ziel: a.ziel) else { throw Fehler.keineHardlinks }
        do { try vorbereiten(ziel: a.ziel) } catch { throw Fehler.vorbereiten }
        return try RsyncArguments.bauen(.kopie, RsyncArguments.Eingabe(
            quelle: a.quelle, ziel: unfertigURL(ziel: a.ziel).path, ausnahmen: ausnahmen,
            gesamtfortschritt: fortschritt && rsync.kannGesamtfortschritt, art: rsync.art, papierkorbStempel: stempel,
            staende: true, linkDest: neuester(ziel: a.ziel)?.url.path, pruefsumme: a.pruefsumme, zeittoleranz: a.zeittoleranz))
    }
}
