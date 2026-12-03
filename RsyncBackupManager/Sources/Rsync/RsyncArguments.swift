import Foundation

/// Baut die rsync-Argumente als Liste (nie als zusammengesetzter Text),
/// damit Pfade mit Leerzeichen oder Sonderzeichen sicher bleiben.
enum RsyncArguments {
    /// Probelauf: `--dry-run` ändert nichts. Kein `--delete`, kein `--inplace`.
    static func probelauf(quelle: String, ziel: String) -> [String] {
        [
            "-a",
            "--dry-run",
            "--partial",
            "--stats",
            "--itemize-changes",
            "--",
            mitSchrägstrich(quelle),
            mitSchrägstrich(ziel),
        ]
    }

    /// Inhalt der Quelle in das Ziel (nicht der Ordner selbst), wie in der alten Version.
    static func mitSchrägstrich(_ pfad: String) -> String {
        pfad.hasSuffix("/") ? pfad : pfad + "/"
    }

    /// Zählt Zeilen der `--itemize-changes`-Ausgabe, die einen Eintrag meinen (z. B. `>f+++++++++ datei`).
    static func istEintragsZeile(_ zeile: String) -> Bool {
        // rsync 3.x: 11 Zeichen vor dem Leerzeichen, openrsync: 9.
        let zeichen = Array(zeile)
        guard zeichen.count > 10, "<>ch.*".contains(zeichen[0]), "fdLDS".contains(zeichen[1]) else { return false }
        return zeichen[9] == " " || zeichen[11] == " "
    }

    /// Befehlszeile für das Protokoll (nur zur Anzeige).
    static func anzeige(rsync: String, argumente: [String]) -> String {
        ([rsync] + argumente).map { $0.contains(" ") ? "\"\($0)\"" : $0 }.joined(separator: " ")
    }
}
