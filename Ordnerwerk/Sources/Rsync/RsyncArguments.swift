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
    }

    enum Fehler: Error, Equatable {
        case leererPfad
        case nichtAbsolut(String)
        /// openrsync ignoriert `--delete` zusammen mit `--backup`; Exakte Kopie braucht rsync 3.x.
        case exakteKopieBrauchtRsync3
    }

    static func bauen(_ modus: Modus, _ e: Eingabe) throws -> [String] {
        try pruefePfad(e.quelle)
        try pruefePfad(e.ziel)
        let zielBasis = ohneSchraegstrich(e.ziel)
        if e.art == .openrsync, case .exakteKopie = modus { throw Fehler.exakteKopieBrauchtRsync3 }

        // Kein --partial: ein Abbruch darf keine halbe Datei als „gute“ Datei im Ziel zurücklassen.
        var a = ["-a", "--stats", ItemizeParser.outFormat]
        switch modus {
        case .vergleich:
            a += ["--dry-run", "--delete", "--delete-delay"]
        case .kopie:
            break
        case .exakteKopie(let max):
            if max > 0 { a += ["--delete", "--delete-delay", "--max-delete=\(max)"] }
        }
        if modus != .vergleich, e.gesamtfortschritt { a.append("--info=progress2") }

        // Überschriebenes und Gelöschtes wandert in den Papierkorb im Ziel.
        // openrsync: nur bei „Kopieren“; mit --delete zusammen würde es das Löschen (und die Anzeige) verschlucken.
        if e.art == .rsync || modus == .kopie {
            a += ["--backup", "--backup-dir=\(zielBasis)/\(Ausnahmen.papierkorb)/\(e.papierkorbStempel)"]
        }

        // Interne Namen und Ausnahmen; nie `--delete-excluded`.
        a += ["--exclude=/\(Ausnahmen.markierung)", "--exclude=/\(Ausnahmen.papierkorb)/"]
        a += e.ausnahmen.map { "--exclude=\($0)" }

        a += ["--", mitSchraegstrich(e.quelle), mitSchraegstrich(e.ziel)]
        return a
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
