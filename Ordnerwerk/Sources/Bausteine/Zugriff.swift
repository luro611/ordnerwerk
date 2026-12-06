import Foundation

/// Zugriff auf geschützte Ordner (Dokumente, Schreibtisch, externe Laufwerke): macOS fragt beim ersten Lesen nach.
/// Solange die Frage offen ist, scheitert das Lesen mit „keine Berechtigung“. Danach darf nichts liegen bleiben:
/// Die Aktion läuft nach der Freigabe von selbst weiter, ohne dass man den Ordner noch einmal wählen muss.
enum Zugriff {
    /// Lässt sich der Ordner jetzt lesen? Das löst bei einem ungefragten Ordner die Abfrage von macOS aus.
    nonisolated static func lesbar(_ pfad: String) -> Bool {
        guard let d = opendir(pfad) else { return false }
        closedir(d)
        return true
    }

    /// Fehlt nur die Berechtigung (nicht der Ordner selbst)?
    nonisolated static func berechtigungFehlt(_ pfad: String) -> Bool {
        guard let d = opendir(pfad) else { return errno == EPERM || errno == EACCES }
        closedir(d)
        return false
    }

    /// Wartet, bis der Ordner lesbar ist (die Abfrage von macOS beantwortet wurde), höchstens `sekunden`.
    /// Gibt `true` zurück, wenn gelesen werden kann oder der Fehler nichts mit der Berechtigung zu tun hat
    /// (dann meldet die eigentliche Aktion ihn), `false` bei Verweigerung oder Zeitablauf.
    nonisolated static func bereitMachen(_ pfad: String, sekunden: Int = 90) async -> Bool {
        var versuche = 0
        while versuche < sekunden * 2 {
            if lesbar(pfad) { return true }
            if !berechtigungFehlt(pfad) { return true }
            versuche += 1
            try? await Task.sleep(for: .milliseconds(500))
            if Task.isCancelled { return false }
        }
        return false
    }
}
