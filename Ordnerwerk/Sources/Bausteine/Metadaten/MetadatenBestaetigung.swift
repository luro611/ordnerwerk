import Foundation

/// Reine Regeln des Bestätigungsblatts (Entwurf 11 Nr. 2, wie Commander 10.9): getrennt von der Oberfläche, damit sie testbar sind.
enum MetadatenBestaetigungsRegeln {
    enum Wahl: Equatable { case abbrechen, schreiben }

    /// Sperrzeit nach dem Erscheinen: Enter und Leertaste tun in dieser Zeit nichts.
    static let sperrzeit: TimeInterval = 0.4

    /// **Enter wählt „Abbrechen“, sobald die Vorschau Warnungen hat**, bei sauberer Vorschau „Schreiben“.
    static func enterWaehlt(hatWarnungen: Bool) -> Wahl { hatWarnungen ? .abbrechen : .schreiben }

    /// Wird die Taste verschluckt? Enter, Zeilenschaltung (Ziffernblock) und Leertaste: gehalten (Wiederholung) nie, und in den ersten
    /// 400 ms nach dem Erscheinen des Blatts nicht.
    static func tasteVerschluckt(keyCode: UInt16, wiederholung: Bool, seit: TimeInterval) -> Bool {
        guard [CommanderTasten.Code.rueckgabe, CommanderTasten.Code.enter, CommanderTasten.Code.leer].contains(keyCode) else { return false }
        return wiederholung || seit < sperrzeit
    }
}

/// Was das Bestätigungsblatt zeigt (Entwurf 11 Nr. 2), aus dem Plan gerechnet.
struct MetadatenBestaetigungsSumme: Equatable {
    var dateien: Int
    var groesse: Int64
    var netz: Bool
    var begleitdateien: Int
    var warnungen: Int
    /// Platz, den die Sicherungen nach dem Lauf belegen (Plan: `sicherungBelegt`).
    var sicherungBelegt: Int64
    var uebersprungen: Int
    /// Davon wegen der Begleitdatei (nicht eindeutig, kein XMP, doppelt, vorhanden).
    var uebersprungenBegleit: Int
    var beibehalten: Bool

    init(plan: MetadatenPlan, aenderungsdatumBeibehalten: Bool = false) {
        let w = plan.dateien.filter(\.wirdGeaendert)
        dateien = w.count
        groesse = w.reduce(0) { $0 + $1.groesse }
        netz = plan.hatNetz
        begleitdateien = w.filter(\.istBegleit).count
        warnungen = plan.warnungsDateien
        sicherungBelegt = plan.sicherungBelegt
        uebersprungen = plan.uebersprungen
        uebersprungenBegleit = plan.dateien.filter {
            switch $0.uebersprungen {
            case .begleitdateiVorhanden?, .begleitdateiMehrdeutig?, .begleitdateiKeinXMP?, .begleitdateiDoppelt?, .zielWerteVerschieden?: true
            default: false
            }
        }.count
        beibehalten = aenderungsdatumBeibehalten
    }

    var hatWarnungen: Bool { warnungen > 0 }
}
