import Foundation
import Observation
import UserNotifications

/// „Backup überfällig“: Ein Auftrag mit eingeschaltetem Zeitplan, dessen letzter erfolgreicher Lauf zu lange her ist.
/// Reine Regel (testbar), nur Lesen: es wird nie etwas kopiert oder gelöscht.
enum Ueberfaellig {
    /// Zwei Planabstände, mindestens 24 Stunden (Entscheidung von Lutz, 11.12.2026).
    static func schwelle(_ art: Zeitplan.Art) -> TimeInterval {
        switch art {
        case .stuendlich: 24 * 3600          // 2 Stunden, aber mindestens 24 Stunden
        case .taeglich: 2 * 86400
        case .woechentlich: 14 * 86400
        }
    }

    /// Letzter erfolgreicher Lauf (Kopie oder Exakte Kopie); ein Wiederherstellen zählt nicht.
    static func letzterErfolg(auftragID: UUID, eintraege: [LaufEintrag]) -> Date? {
        eintraege.filter { $0.auftragID == auftragID && $0.ergebnis == .ok && $0.art != .wiederherstellen }.map(\.ende).max()
    }

    /// Seit wann „nichts mehr geklappt“ gilt: der spätere von letztem Erfolg und Einschalten des Plans. `nil`: unbekannt (Plan aus älterer Version ohne Lauf), dann keine Warnung.
    static func bezug(plan: Zeitplan, letzterErfolg: Date?) -> Date? {
        [letzterErfolg, plan.aktivSeit].compactMap { $0 }.max()
    }

    static func istUeberfaellig(plan: Zeitplan, letzterErfolg: Date?, jetzt: Date) -> Bool {
        guard plan.aktiv, plan.gueltig, plan.warnenUeberfaellig, let b = bezug(plan: plan, letzterErfolg: letzterErfolg) else { return false }
        return jetzt.timeIntervalSince(b) > schwelle(plan.art)
    }

    struct Eintrag: Equatable, Identifiable {
        var id: UUID
        var name: String
        var letzterErfolg: Date?
    }

    static func ueberfaellige(auftraege: [Auftrag], eintraege: [LaufEintrag], jetzt: Date = Date()) -> [Eintrag] {
        auftraege.compactMap { a in
            let e = letzterErfolg(auftragID: a.id, eintraege: eintraege)
            return istUeberfaellig(plan: a.zeitplan, letzterErfolg: e, jetzt: jetzt) ? Eintrag(id: a.id, name: a.name, letzterErfolg: e) : nil
        }
    }

    /// Darf heute noch gemeldet werden? Höchstens einmal je Tag und Auftrag.
    static func darfMelden(zuletzt: Date?, jetzt: Date, kalender: Calendar = .current) -> Bool {
        guard let z = zuletzt else { return true }
        return !kalender.isDate(z, inSameDayAs: jetzt)
    }

    // MARK: Mitteilung

    private static let merkSchluessel = "ueberfaellig.gemeldet"

    /// Meldet die überfälligen Aufträge (höchstens einmal am Tag je Auftrag) in der Mitteilungszentrale.
    static func melden(auftraege: [Auftrag], eintraege: [LaufEintrag], vorgaben: UserDefaults = .standard, jetzt: Date = Date()) async {
        let faellig = ueberfaellige(auftraege: auftraege, eintraege: eintraege, jetzt: jetzt)
        guard !faellig.isEmpty else { return }
        var gemeldet = (vorgaben.dictionary(forKey: merkSchluessel) as? [String: Date]) ?? [:]
        let c = UNUserNotificationCenter.current()
        let s = await c.notificationSettings()
        guard s.authorizationStatus == .authorized || s.authorizationStatus == .provisional else { return }
        for e in faellig where darfMelden(zuletzt: gemeldet[e.id.uuidString], jetzt: jetzt) {
            let inhalt = UNMutableNotificationContent()
            inhalt.title = tr("ueb.notify \(e.name)")
            inhalt.body = e.letzterErfolg.map { tr("ueb.notify.letzter \($0.formatted(date: .abbreviated, time: .shortened))") } ?? tr("ueb.notify.keiner")
            try? await c.add(UNNotificationRequest(identifier: "ueberfaellig-" + e.id.uuidString, content: inhalt, trigger: nil))
            gemeldet[e.id.uuidString] = jetzt
        }
        // Alte Merker (gelöschte Aufträge) räumen.
        let ids = Set(auftraege.map { $0.id.uuidString })
        gemeldet = gemeldet.filter { ids.contains($0.key) }
        vorgaben.set(gemeldet, forKey: merkSchluessel)
        // Der fensterlose Lauf beendet den Prozess gleich danach: den Merker sofort sichern, sonst kommt die Mitteilung bei jedem 30-Minuten-Start wieder.
        vorgaben.synchronize()
    }
}

/// Zustand für die Oberfläche (Zahl an der Seitenleiste, Menüleistensymbol).
@MainActor @Observable
final class UeberfaelligStatus {
    static let shared = UeberfaelligStatus()
    private(set) var liste: [Ueberfaellig.Eintrag] = []
    /// Letzter Lauf je Auftrag mit Zeitplan fehlgeschlagen (für das Menüleistensymbol).
    private(set) var letzteFehler: Set<UUID> = []
    /// Zeilen für das Menüleisten-Menü (hier berechnet, damit das Menü sie beobachten kann).
    private(set) var zeilen: [MenueLeiste.Zeile] = []

    var anzahl: Int { liste.count }
    var warnt: Bool { !liste.isEmpty || !letzteFehler.isEmpty }

    func aktualisieren(auftraege: [Auftrag], eintraege: [LaufEintrag] = VerlaufSpeicher().lade(), jetzt: Date = Date()) {
        liste = Ueberfaellig.ueberfaellige(auftraege: auftraege, eintraege: eintraege, jetzt: jetzt)
        zeilen = MenueLeiste.zeilen(auftraege: auftraege, eintraege: eintraege, jetzt: jetzt)
        var letzte: [UUID: LaufEintrag] = [:]
        for e in eintraege.sorted(by: { $0.start > $1.start }) where letzte[e.auftragID] == nil { letzte[e.auftragID] = e }
        letzteFehler = Set(auftraege.filter { $0.zeitplan.aktiv }.compactMap { a in
            guard let e = letzte[a.id], e.ergebnis == .fehler || e.ergebnis == .abgebrochen else { return nil }
            return a.id
        })
    }
}
