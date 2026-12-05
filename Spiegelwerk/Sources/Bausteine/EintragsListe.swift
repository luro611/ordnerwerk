import Foundation

/// Filtert und sortiert die Vergleichsliste. Bei 100.000 Einträgen darf das nur einmal pro Änderung passieren:
/// Schlüssel (Kleinschrift) werden einmal berechnet, nicht bei jedem Vergleich im Sortieren.
enum EintragsListe {
    static func aufbereiten(_ alle: [VergleichsEintrag], zustand: VergleichsEintrag.Zustand,
                            suche: String, nachGroesse: Bool) -> [VergleichsEintrag] {
        var l = alle.filter { $0.zustand == zustand }
        if !suche.isEmpty {
            let s = suche.lowercased()
            l = l.filter { $0.pfad.lowercased().contains(s) }
        }
        if nachGroesse {
            l.sort { ($0.groesse ?? 0) > ($1.groesse ?? 0) }
            return l
        }
        var mitSchluessel = l.map { (schluessel: $0.pfad.lowercased(), eintrag: $0) }
        mitSchluessel.sort { $0.schluessel != $1.schluessel ? $0.schluessel < $1.schluessel : $0.eintrag.id < $1.eintrag.id }
        return mitSchluessel.map(\.eintrag)
    }
}

/// Merkt sich das letzte Ergebnis, solange sich nichts geändert hat (Stand des Laufs, Reiter, Suche, Sortierung).
@MainActor
final class ListenZwischenspeicher {
    struct Schluessel: Equatable {
        var stand: Int
        var zustand: VergleichsEintrag.Zustand
        var suche: String
        var nachGroesse: Bool
    }
    private var schluessel: Schluessel?
    private var wert: [VergleichsEintrag] = []

    func liste(_ k: Schluessel, alle: () -> [VergleichsEintrag]) -> [VergleichsEintrag] {
        if schluessel == k { return wert }
        wert = EintragsListe.aufbereiten(alle(), zustand: k.zustand, suche: k.suche, nachGroesse: k.nachGroesse)
        schluessel = k
        return wert
    }
}
