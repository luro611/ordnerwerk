import Foundation

/// Entscheidet bei einem Nachhol-Start (`--nachholen`), ob ein geplanter Lauf fehlt. Rein, ohne Dateien und Uhr (testbar).
enum Nachholen {
    /// Ein verpasster Termin wird höchstens so lange nachgeholt (Täglich, Wöchentlich). Stündlich zählt immer nur der letzte Termin.
    static let fenster: TimeInterval = 36 * 3600

    enum Entscheidung: Equatable {
        case nichtsTun
        /// `bekannt`: Diese Fehlschläge („Ziel fehlt“, „übersprungen“) stehen seit dem Termin schon im Verlauf; derselbe noch einmal wird nicht eingetragen.
        case laufen(termin: Date, bekannt: Set<LaufEintrag.Ergebnis>)
    }

    /// Letzter Plantermin, der nicht nach `jetzt` liegt.
    static func letzterTermin(plan: Zeitplan, jetzt: Date, kalender: Calendar = .current) -> Date? {
        guard plan.gueltig else { return nil }
        let grenze = jetzt.addingTimeInterval(1)
        let kandidaten = plan.intervalle().compactMap { iv -> Date? in
            var c = DateComponents()
            if let x = iv["Hour"] { c.hour = x }
            c.minute = iv["Minute"]
            if let w = iv["Weekday"] { c.weekday = w % 7 + 1 }
            c.second = 0
            return kalender.nextDate(after: grenze, matching: c, matchingPolicy: .previousTimePreservingSmallerComponents, direction: .backward)
        }
        return kandidaten.max()
    }

    static func entscheide(plan: Zeitplan, jetzt: Date, eintraege: [LaufEintrag], kalender: Calendar = .current) -> Entscheidung {
        guard plan.aktiv, plan.nachholen, let termin = letzterTermin(plan: plan, jetzt: jetzt, kalender: kalender) else { return .nichtsTun }
        if let seit = plan.aktivSeit, termin <= seit { return .nichtsTun }
        if jetzt.timeIntervalSince(termin) > fenster { return .nichtsTun }
        // Eine Sekunde Toleranz: launchd startet manchmal einen Sekundenbruchteil vor dem Termin. Wiederherstellen zählt nicht.
        let seitTermin = eintraege.filter { $0.start >= termin.addingTimeInterval(-2) && $0.art != .wiederherstellen }
        // Gelaufen (auch von Hand), echter Fehler oder Abbruch: nichts wiederholen (keine Endlosschleife bei echten Fehlern).
        if seitTermin.contains(where: { [.ok, .fehler, .abgebrochen].contains($0.ergebnis) }) { return .nichtsTun }
        let bekannt = Set(seitTermin.map(\.ergebnis).filter { $0 == .zielFehlt || $0 == .uebersprungen })
        return .laufen(termin: termin, bekannt: bekannt)
    }
}
