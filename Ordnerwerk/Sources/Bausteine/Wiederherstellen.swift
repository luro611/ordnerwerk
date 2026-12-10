import Foundation

/// Wiederherstellen aus einem Backup: Stand ansehen, Dateien und Ordner auswählen, in einen neuen Ordner oder an den
/// alten Ort zurückholen. Es wird nur aus dem Backup gelesen und nie etwas gelöscht (kein `--delete`).
enum Wiederherstellen {
    struct Eintrag: Identifiable, Equatable, Sendable {
        /// Pfad relativ zum Stand, z. B. „Fotos/2026/a.jpg“.
        var rel: String
        var name: String
        var istOrdner: Bool
        var istLink: Bool
        var groesse: Int64
        var id: String { rel }
    }

    enum Ziel: Equatable {
        /// Basisordner; darin entsteht „Wiederhergestellt <Stempel>“.
        case neuerOrdner(URL)
        /// Zurück an den Ort der Quelle des Auftrags; Überschriebenes landet vorher in `Ausnahmen.ueberschrieben`.
        case altOrt(URL)
    }

    enum Fehler: Error, Equatable {
        case nichtsGewaehlt
        case unsicherePfade
        case zielImStand
        case rsyncZuAlt
    }

    /// Namen der obersten Ebene, die die App selbst im Ziel anlegt und die nie wiederhergestellt werden.
    static let intern: Set<String> = [Ausnahmen.markierung, Ausnahmen.papierkorb, Staende.ordnerName, Ausnahmen.ueberschrieben]

    /// Ein relativer Pfad darf nie aus dem Stand herausführen.
    static func sicherRelativ(_ rel: String) -> Bool {
        guard !rel.isEmpty, !rel.hasPrefix("/"), !rel.contains("\0") else { return false }
        return !rel.split(separator: "/", omittingEmptySubsequences: false).contains { $0 == ".." || $0.isEmpty || $0 == "." }
    }

    /// Inhalt eines Ordners im Stand (ohne Verfolgen von Links). Ordner zuerst, dann nach Name.
    static func inhalt(stand: URL, unterordner rel: String, fm: FileManager = .default) -> [Eintrag] {
        guard rel.isEmpty || sicherRelativ(rel) else { return [] }
        let ordner = rel.isEmpty ? stand : stand.appendingPathComponent(rel, isDirectory: true)
        let namen = (try? fm.contentsOfDirectory(atPath: ordner.path)) ?? []
        let liste: [Eintrag] = namen.compactMap { n in
            if rel.isEmpty, intern.contains(n) { return nil }
            var st = stat()
            guard lstat(ordner.appendingPathComponent(n).path, &st) == 0 else { return nil }
            let art = st.st_mode & S_IFMT
            return Eintrag(rel: rel.isEmpty ? n : rel + "/" + n, name: n, istOrdner: art == S_IFDIR, istLink: art == S_IFLNK,
                           groesse: art == S_IFREG ? Int64(st.st_size) : 0)
        }
        return liste.sorted {
            if $0.istOrdner != $1.istOrdner { return $0.istOrdner }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    /// Der Ordner, in den wiederhergestellt wird.
    static func zielPfad(_ z: Ziel, stempel: String) -> URL {
        switch z {
        case .neuerOrdner(let basis): basis.appendingPathComponent("Wiederhergestellt " + stempel, isDirectory: true)
        case .altOrt(let ort): ort
        }
    }

    /// Schreibt die Liste (Namen durch NUL getrennt) für `--files-from`. Kein Muster, kein Wildcard: Namen mit `*`, `[` oder `?` bleiben, was sie sind.
    static func listeSchreiben(_ pfade: [String], fm: FileManager = .default) throws -> URL {
        let u = fm.temporaryDirectory.appendingPathComponent("ordnerwerk-liste-\(UUID().uuidString)")
        var d = Data()
        for p in pfade { d.append(Data(p.utf8)); d.append(0) }
        try d.write(to: u, options: .atomic)
        return u
    }

    /// Argumente für rsync. Prüft alles, was schiefgehen kann, bevor etwas startet.
    static func argumente(stand: URL, pfade: [String], ziel: Ziel, liste: URL, trocken: Bool, art: RsyncInfo.Art, stempel: String) throws -> [String] {
        guard art == .rsync else { throw Fehler.rsyncZuAlt }
        guard !pfade.isEmpty else { throw Fehler.nichtsGewaehlt }
        guard pfade.allSatisfy(sicherRelativ) else { throw Fehler.unsicherePfade }
        let z = zielPfad(ziel, stempel: stempel)
        let s = Notbremse.normalisiere(stand.path), zn = Notbremse.normalisiere(z.path)
        // Nicht in den Stand hinein und nicht über ihn: Das Backup selbst bleibt unangetastet.
        guard zn != s, !zn.hasPrefix(s + "/"), !s.hasPrefix(zn + "/") else { throw Fehler.zielImStand }
        var a = ["-a", "-r", "--stats", ItemizeParser.outFormat, "--files-from=" + liste.path, "--from0"]
        if trocken { a.append("--dry-run") }
        if case .altOrt(let ort) = ziel {
            let sicher = ort.appendingPathComponent(Ausnahmen.ueberschrieben, isDirectory: true).appendingPathComponent(stempel, isDirectory: true)
            a += ["--backup", "--backup-dir=" + sicher.path]
        }
        a += ["--", RsyncArguments.mitSchraegstrich(stand.path), RsyncArguments.mitSchraegstrich(z.path)]
        return a
    }
}
