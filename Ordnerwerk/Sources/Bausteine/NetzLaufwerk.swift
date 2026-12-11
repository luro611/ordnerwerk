import Foundation
import NetFS

/// Verbindet ein Netzlaufwerk (SMB) vor einem Lauf. Ordnerwerk kennt und speichert kein Passwort:
/// Der Mac nimmt den Eintrag aus dem Schlüsselbund (im Finder einmal „Passwort im Schlüsselbund sichern“).
/// Gibt es keinen, bleibt es beim Fehler; es erscheint nie ein Fenster.
enum NetzLaufwerk {
    enum Ergebnis: Equatable, Sendable {
        case verbunden
        case ungueltig
        case zeitueberschreitung
        case fehler(Int32)
    }

    /// Entfernt Benutzer und Passwort aus einer eingegebenen Adresse (`smb://user:pw@host/x` wird `smb://host/x`), damit nie ein Geheimnis im Auftrag landet.
    static func ohneZugangsdaten(_ text: String) -> String {
        guard text.lowercased().hasPrefix("smb://") else { return text }
        let rest = text.dropFirst(6)
        let ende = rest.firstIndex(of: "/") ?? rest.endIndex
        guard let at = rest[..<ende].lastIndex(of: "@") else { return text }
        return String(text.prefix(6)) + String(rest[rest.index(after: at)...])
    }

    /// Prüft die Adresse: nur `smb://Server/Freigabe`, ohne Benutzer und Passwort, ohne Leerzeichen.
    static func pruefe(_ text: String) -> URL? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.lowercased().hasPrefix("smb://"), t.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              let u = URL(string: t), u.scheme?.lowercased() == "smb",
              let host = u.host, !host.isEmpty,
              u.user == nil, u.password == nil,
              u.pathComponents.filter({ $0 != "/" }).count >= 1
        else { return nil }
        return u
    }

    /// Verbindet höchstens `zeitgrenze` Sekunden lang. Bereits verbunden zählt als Erfolg.
    static func verbinden(_ adresse: String, zeitgrenze: TimeInterval = 20) async -> Ergebnis {
        guard let url = pruefe(adresse) else { return .ungueltig }
        return await withCheckedContinuation { (c: CheckedContinuation<Ergebnis, Never>) in
            let einmal = Einmal<Ergebnis>(c)
            DispatchQueue.global(qos: .userInitiated).async {
                // Keine Fenster: Die Anmeldung kommt nur aus dem Schlüsselbund.
                let optionen = ["UIOption": "NoUI"] as NSDictionary as CFDictionary
                var punkte: Unmanaged<CFArray>?
                let r = NetFSMountURLSync(url as CFURL, nil, nil, nil, (optionen as NSDictionary).mutableCopy() as! CFMutableDictionary, nil, &punkte)
                punkte?.release()
                einmal.antworte(r == 0 || r == EEXIST ? .verbunden : .fehler(r))
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + zeitgrenze) { einmal.antworte(.zeitueberschreitung) }
        }
    }

    /// Setzt die Fortsetzung genau einmal, egal wer zuerst kommt (Ergebnis oder Zeitgrenze).
    private final class Einmal<T: Sendable>: @unchecked Sendable {
        private let sperre = NSLock()
        private var fortsetzung: CheckedContinuation<T, Never>?
        init(_ c: CheckedContinuation<T, Never>) { fortsetzung = c }
        func antworte(_ wert: T) {
            sperre.lock(); let c = fortsetzung; fortsetzung = nil; sperre.unlock()
            c?.resume(returning: wert)
        }
    }
}
