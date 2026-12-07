import Foundation

/// Reine Regeln rund um Updates (ENTWURF-Updates.md), ohne Sparkle, damit sie prüfbar sind.
enum UpdateKonfig {
    /// Steht in `project.yml` als `SUPublicEDKey`, bis Lutz den öffentlichen Schlüssel eingetragen hat
    /// (`Tools/updates-schluessel.sh`). Derselbe Text steht in `Tools/update-gemeinsam.sh`.
    static let platzhalter = "HIER-OEFFENTLICHEN-UPDATE-SCHLUESSEL-EINTRAGEN"

    /// Ein ed25519-Schlüssel ist 32 Byte, als Base64 44 Zeichen.
    static func schluesselGueltig(_ schluessel: String?) -> Bool {
        guard let schluessel, schluessel.count == 44, let daten = Data(base64Encoded: schluessel) else { return false }
        return daten.count == 32
    }

    /// Gesucht wird nur mit gültigem Schlüssel und einer Liste, die über HTTPS kommt.
    static func eingerichtet(_ info: [String: Any]) -> Bool {
        guard schluesselGueltig(info["SUPublicEDKey"] as? String),
              let adresse = info["SUFeedURL"] as? String,
              let url = URL(string: adresse) else { return false }
        return url.scheme == "https" && url.host != nil
    }

    /// Die Build-Nummer (`CFBundleVersion`), die Sparkle vergleicht: Haupt×1.000.000 + Neben×10.000 + Fehler×100.
    /// `nil` bei allem, was nicht genau `a.b.c` mit b und c unter 100 ist (sonst könnten Nummern zusammenfallen).
    static func buildNummer(_ version: String) -> Int? {
        let teile = version.split(separator: ".", omittingEmptySubsequences: false)
        guard teile.count == 3,
              teile.allSatisfy({ !$0.isEmpty && $0.count <= 3 && $0.allSatisfy { "0123456789".contains($0) } })
        else { return nil }
        let z = teile.map { Int($0)! }
        guard z[1] < 100, z[2] < 100 else { return nil }
        return z[0] * 1_000_000 + z[1] * 10_000 + z[2] * 100
    }

    /// Nur in „Programme“ (des Macs oder des Benutzers) kann sich die App sicher selbst ersetzen.
    static func liegtInProgramme(_ app: URL, benutzerordner: String = NSHomeDirectory()) -> Bool {
        let pfad = app.standardizedFileURL.path
        guard !pfad.contains("/AppTranslocation/") else { return false }
        return pfad.hasPrefix("/Applications/") || pfad.hasPrefix(benutzerordner + "/Applications/")
    }
}
