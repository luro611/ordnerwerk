import Foundation

/// Baut die rsync-Argumente als Liste (nie als zusammengesetzter Text),
/// damit Pfade mit Leerzeichen oder Sonderzeichen sicher bleiben.
/// Vergleich und echter Lauf kommen aus derselben Funktion und unterscheiden sich
/// nur in `--dry-run`, `--delete` und `--max-delete`.
enum RsyncArguments {
    enum Modus: Equatable {
        case vergleich
        case kopie
        /// `maxLoeschungen` kommt aus dem Vergleich; 0 heißt: nichts zu löschen, kein `--delete`.
        case exakteKopie(maxLoeschungen: Int)
    }

    struct Eingabe: Equatable {
        var quelle: String
        var ziel: String
        var ausnahmen: [String]
        var gesamtfortschritt = false
        var art: RsyncInfo.Art = .rsync
        /// Ordnername im Papierkorb, z. B. „2026-12-03_2350“.
        var papierkorbStempel: String
        /// Modus „Mit Ständen“: Das Ziel ist der Ordner des neuen Standes, es wird nie gelöscht und nichts „gesichert“.
        var staende = false
        /// Absoluter Pfad des vorigen Standes für `--link-dest`.
        var linkDest: String?
        var pruefsumme = false
        var zeittoleranz = false
        /// Pfade (relativ zur Quelle), die Lutz in der Vorschau abgewählt hat. Gilt nur beim Kopieren im Spiegel-Modus.
        var abgewaehlt: [String] = []
    }

    enum Fehler: Error, Equatable {
        case leererPfad
        case nichtAbsolut(String)
        /// openrsync ignoriert `--delete` zusammen mit `--backup`; Exakte Kopie braucht rsync 3.x.
        case exakteKopieBrauchtRsync3
        /// Im Modus „Mit Ständen“ löscht nichts; die Exakte Kopie gibt es dort nicht.
        case exakteKopieNichtMitStaenden
    }

    static func bauen(_ modus: Modus, _ e: Eingabe) throws -> [String] {
        try pruefePfad(e.quelle)
        try pruefePfad(e.ziel)
        let zielBasis = ohneSchraegstrich(e.ziel)
        if e.art == .openrsync, case .exakteKopie = modus { throw Fehler.exakteKopieBrauchtRsync3 }
        if e.staende, case .exakteKopie = modus { throw Fehler.exakteKopieNichtMitStaenden }

        // Kein --partial: ein Abbruch darf keine halbe Datei als „gute“ Datei im Ziel zurücklassen.
        var a = ["-a", "--stats", ItemizeParser.outFormat]
        switch modus {
        case .vergleich:
            a += e.staende ? ["--dry-run"] : ["--dry-run", "--delete", "--delete-delay"]
        case .kopie:
            break
        case .exakteKopie(let max):
            if max > 0 { a += ["--delete", "--delete-delay", "--max-delete=\(max)"] }
        }
        if e.pruefsumme { a.append("--checksum") }
        if e.zeittoleranz { a.append("--modify-window=2") }
        if modus != .vergleich, e.gesamtfortschritt { a.append("--info=progress2") }

        if e.staende, let l = e.linkDest, !l.isEmpty { a.append("--link-dest=\(l)") }

        // Stände (und der Ordner dafür) sind im Spiegel-Modus tabu fürs Löschen (nur Löschschutz, kein Ausschluss).
        if !e.staende, e.art == .rsync, modus != .kopie { a.append("--filter=P /\(Staende.ordnerName)/") }

        // Überschriebenes und Gelöschtes wandert in den Papierkorb im Ziel.
        // openrsync: nur bei „Kopieren“; mit --delete zusammen würde es das Löschen (und die Anzeige) verschlucken.
        // Im Modus „Mit Ständen“ gibt es nichts zu sichern: Jeder Stand ist neu.
        if !e.staende, e.art == .rsync || modus == .kopie {
            a += ["--backup", "--backup-dir=\(zielBasis)/\(Ausnahmen.papierkorb)/\(e.papierkorbStempel)"]
        }

        // Abgewählte Einträge: fest verankert und maskiert, damit nur genau diese Pfade getroffen werden.
        if modus == .kopie, !e.staende { a += e.abgewaehlt.sorted().map { "--exclude=" + musterFuerPfad($0) } }

        // Interne Namen und Ausnahmen; nie `--delete-excluded`.
        a += ["--exclude=/\(Ausnahmen.markierung)", "--exclude=/\(Ausnahmen.papierkorb)/", "--exclude=/\(Ausnahmen.ueberschrieben)/"]
        a += e.ausnahmen.map { "--exclude=\($0)" }

        a += ["--", mitSchraegstrich(e.quelle), mitSchraegstrich(e.ziel)]
        return a
    }

    /// rsync-Muster für genau einen Pfad: führender `/` (verankert an der Quelle), Sonderzeichen `\ * ? [` maskiert.
    static func musterFuerPfad(_ rel: String) -> String {
        var r = rel
        while r.hasPrefix("/") { r.removeFirst() }
        while r.hasSuffix("/") { r.removeLast() }
        var m = "/"
        for z in r { if "\\*?[".contains(z) { m.append("\\") }; m.append(z) }
        return m
    }

    static func pruefePfad(_ pfad: String) throws {
        if pfad.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { throw Fehler.leererPfad }
        if !pfad.hasPrefix("/") { throw Fehler.nichtAbsolut(pfad) }
    }

    static func mitSchraegstrich(_ pfad: String) -> String {
        pfad.hasSuffix("/") ? pfad : pfad + "/"
    }

    static func ohneSchraegstrich(_ pfad: String) -> String {
        var p = pfad
        while p.count > 1, p.hasSuffix("/") { p.removeLast() }
        return p
    }

    /// Befehlszeile für das Protokoll (nur zur Anzeige).
    static func anzeige(rsync: String, argumente: [String]) -> String {
        ([rsync] + argumente).map { $0.contains(" ") ? "\"\($0)\"" : $0 }.joined(separator: " ")
    }
}
