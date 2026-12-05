import Foundation

/// Die Sprache der Oberfläche. „System“ ist der Standard: dann folgt die App der Systemsprache.
/// Die Wahl steht in `AppleLanguages` im Einstellungsbereich dieser App (nicht im System) und wirkt erst nach einem Neustart.
enum Sprachwahl: String, CaseIterable, Identifiable {
    case system, de, en, fr, es, it

    var id: String { rawValue }
    static let schluessel = "AppleLanguages"

    /// Jede Sprache heißt in der eigenen Sprache; nur „Systemsprache“ wird übersetzt (Schlüssel `einstellungen.sprache.system`).
    var eigenerName: String? {
        switch self {
        case .system: nil
        case .de: "Deutsch"
        case .en: "English"
        case .fr: "Français"
        case .es: "Español"
        case .it: "Italiano"
        }
    }

    /// Schreibt die Wahl in `defaults`, bei „Systemsprache“ wird der Eintrag entfernt.
    func speichern(in defaults: UserDefaults = .standard) {
        if self == .system {
            defaults.removeObject(forKey: Self.schluessel)
        } else {
            defaults.set([rawValue], forKey: Self.schluessel)
        }
    }

    /// Liest die gewählte Sprache. `domain` ist der Einstellungsbereich der App (bei der echten App die Bundle-ID),
    /// damit nicht die Systemsprache aus dem globalen Bereich als Wahl gilt.
    static func gespeichert(in defaults: UserDefaults = .standard, domain: String? = Bundle.main.bundleIdentifier) -> Sprachwahl {
        guard let domain,
              let liste = defaults.persistentDomain(forName: domain)?[schluessel] as? [String],
              let erste = liste.first else { return .system }
        let code = String(erste.split(separator: "-").first ?? "")
        return Sprachwahl(rawValue: code) ?? .system
    }

    /// Stand beim Programmstart; verglichen damit zeigt das Fenster den Neustart-Hinweis.
    static let beimStart: Sprachwahl = gespeichert()
}
