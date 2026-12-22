import Foundation
import Observation

/// Prüfstufe des Schreibens (Entwurf 5.1, F5): *Gründlich* vergleicht zusätzlich den Bild-Hash vorher/nachher, *Schnell* nicht.
enum MetadatenPruefstufe: String, CaseIterable, Sendable, Identifiable {
    case gruendlich, schnell
    var id: String { rawValue }
}

/// Einstellungen → Metadaten (Entwurf 11 Nr. 5): Änderungsdatum, Prüfstufe je Laufwerksart, „Immer nur Begleitdatei“.
/// Daraus entstehen die `MetadatenLauf.Optionen`. Nichts hier schaltet das Schreiben frei (`MetadatenSchalter`).
@MainActor @Observable
final class MetadatenSchreibEinstellungen {
    static let shared = MetadatenSchreibEinstellungen()

    enum Schluessel {
        static let datum = "metadaten.schreiben.aenderungsdatumBeibehalten"
        static let lokal = "metadaten.schreiben.pruefstufeLokal"
        static let netz = "metadaten.schreiben.pruefstufeNetz"
        static let begleit = "metadaten.schreiben.immerNurBegleitdatei"
    }

    @ObservationIgnored private let vorgaben: UserDefaults

    /// Standard: das Änderungsdatum wird **aktualisiert** (die Datei hat sich ja geändert); *beibehalten* zeigt eine Warnung.
    var aenderungsdatumBeibehalten: Bool { didSet { vorgaben.set(aenderungsdatumBeibehalten, forKey: Schluessel.datum) } }
    /// Standard je Laufwerksart (F5): lokal *gründlich*, Netzlaufwerk *schnell*.
    var pruefstufeLokal: MetadatenPruefstufe { didSet { vorgaben.set(pruefstufeLokal.rawValue, forKey: Schluessel.lokal) } }
    var pruefstufeNetz: MetadatenPruefstufe { didSet { vorgaben.set(pruefstufeNetz.rawValue, forKey: Schluessel.netz) } }
    /// Vorbelegung der Option „Nur Begleitdatei“ im Blatt.
    var immerNurBegleitdatei: Bool { didSet { vorgaben.set(immerNurBegleitdatei, forKey: Schluessel.begleit) } }

    init(vorgaben: UserDefaults = .standard) {
        self.vorgaben = vorgaben
        aenderungsdatumBeibehalten = vorgaben.bool(forKey: Schluessel.datum)
        pruefstufeLokal = vorgaben.string(forKey: Schluessel.lokal).flatMap(MetadatenPruefstufe.init(rawValue:)) ?? .gruendlich
        pruefstufeNetz = vorgaben.string(forKey: Schluessel.netz).flatMap(MetadatenPruefstufe.init(rawValue:)) ?? .schnell
        immerNurBegleitdatei = vorgaben.bool(forKey: Schluessel.begleit)
    }

    /// Gründlich, wenn die Einstellung für eine **der betroffenen** Laufwerksarten es verlangt (ein Lauf hat nur eine Prüfstufe;
    /// bei gemischten Läufen gilt die strengere, damit eine Einstellung nie etwas abschwächt, was sie schärfen sollte).
    nonisolated static func gruendlich(lokal: MetadatenPruefstufe, netz: MetadatenPruefstufe, hatLokal: Bool, hatNetz: Bool) -> Bool {
        (hatLokal && lokal == .gruendlich) || (hatNetz && netz == .gruendlich)
    }

    /// Die Optionen für einen Lauf dieses Plans. `basis` trägt Ordner, Umgebung und die Test-Ausnahme.
    func optionen(fuer plan: MetadatenPlan, basis: MetadatenLauf.Optionen = MetadatenLauf.Optionen()) -> MetadatenLauf.Optionen {
        var o = basis
        o.aenderungsdatumBeibehalten = aenderungsdatumBeibehalten
        o.gruendlich = Self.gruendlich(lokal: pruefstufeLokal, netz: pruefstufeNetz, hatLokal: plan.hatLokal, hatNetz: plan.hatNetz)
        return o
    }
}

extension MetadatenPlan {
    /// Wird mindestens eine Datei auf einem lokalen Laufwerk geschrieben?
    var hatLokal: Bool { dateien.contains { $0.wirdGeaendert && !$0.netz } }
    /// Dateien (die geschrieben werden) mit mindestens einer Warnung in der Vorschau.
    var warnungsDateien: Int {
        dateien.filter { $0.wirdGeaendert && (!$0.warnungen.isEmpty || $0.aenderungen.contains { !$0.warnungen.isEmpty }) }.count
    }
}
