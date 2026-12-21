import Foundation
import SwiftUI

/// Hält die Voreinstellungen im Speicher, schreibt jede Änderung sofort und führt Beispiele und Importe zusammen.
@MainActor @Observable
final class MetadatenVoreinstellungenSteuerung {
    /// Eine gemeinsame Instanz für Einstellungen und Blatt, damit sich zwei Ansichten nicht gegenseitig überschreiben.
    static let gemeinsam = MetadatenVoreinstellungenSteuerung()

    var daten = MetadatenVoreinstellungen()
    /// Meldung zum Laden/Speichern (Schlüssel für die Oberfläche), `nil` wenn alles in Ordnung ist.
    var meldung: Meldung?
    private(set) var darfSpeichern = true
    private let ordner: URL

    enum Meldung: Equatable {
        case defekt([String])
        case zuNeu([String])
        case speichernFehlt
    }

    init(ordner: URL = MetadatenVoreinstellungenSpeicher.standardOrdner) {
        self.ordner = ordner
        laden()
    }

    func laden() {
        let e = MetadatenVoreinstellungenSpeicher.laden(ordner: ordner)
        daten = e.daten
        darfSpeichern = e.darfSpeichern
        if !e.zuNeu.isEmpty { meldung = .zuNeu(e.zuNeu) } else if !e.defekt.isEmpty { meldung = .defekt(e.defekt) } else { meldung = nil }
    }

    /// Schreibt den Stand. Aus einer neueren Programmversion gelesene Dateien werden nie überschrieben.
    func sichern() {
        guard darfSpeichern else { return }
        if MetadatenVoreinstellungenSpeicher.speichern(daten, ordner: ordner) {
            if meldung == .speichernFehlt { meldung = nil }
        } else {
            meldung = .speichernFehlt
        }
    }

    func aendern(_ block: (inout MetadatenVoreinstellungen) -> Void) {
        block(&daten)
        sichern()
    }

    // MARK: Beispiele

    static func beispiele() -> MetadatenVoreinstellungen? {
        guard let url = Bundle.main.url(forResource: "metadaten-beispiele", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? MetadatenAustausch.lesen(data)
    }

    /// Fügt die mitgelieferten Beispiele hinzu (nichts Vorhandenes wird überschrieben). Gibt die Zahl neuer Einträge zurück.
    @discardableResult
    func beispieleLaden(_ beispiele: MetadatenVoreinstellungen? = MetadatenVoreinstellungenSteuerung.beispiele()) -> Int {
        guard let beispiele else { return 0 }
        let vor = MetadatenAustausch.vorschau(importiert: beispiele, in: daten)
        aendern { $0 = MetadatenAustausch.zusammenfuehren(importiert: beispiele, in: $0) }
        return vor.neu
    }

    // MARK: Export und Import

    func exportieren(persoenlicheAngaben: Bool) throws -> Data {
        try MetadatenAustausch.exportieren(daten, persoenlicheAngaben: persoenlicheAngaben)
    }

    /// Wendet einen geprüften Import an.
    func importieren(_ i: MetadatenVoreinstellungen, entscheidungen: [String: MetadatenAustausch.Entscheidung]) {
        aendern { $0 = MetadatenAustausch.zusammenfuehren(importiert: i, in: $0, entscheidungen: entscheidungen) }
    }
}
