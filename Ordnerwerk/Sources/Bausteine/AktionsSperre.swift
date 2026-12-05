import Foundation

/// Die app-weite Aktionssperre für Steuerungen auf dem Hauptthread (ENTWURF 10.11, 10.15 O7).
///
/// Jeder verändernde Lauf, in jedem Baustein (Commander, Spiegeln, Zusammenführen, Duplikate), nimmt vor dem Start die
/// Sperre (`flock` auf `aktion.lock` im Datenordner des Commanders) und hält App Nap fern (`beginActivity`). Ist sie schon
/// vergeben, startet der Lauf nicht und die Oberfläche sagt „Es läuft schon eine Aktion.“. Der Kernel gibt die Sperre frei,
/// sobald der Prozess endet, auch nach einem Absturz.
@MainActor
final class AktionsSperrenHalter {
    private let ordner: URL
    private var sperre: CommanderSperre?
    private var aktivitaet: CommanderAktivitaet?

    init(ordner: URL = Commander.Journal.standardOrdner) { self.ordner = ordner }

    var haelt: Bool { sperre != nil }

    /// `true`, wenn die Sperre jetzt gehalten wird; `false`, wenn schon eine andere Aktion läuft (oder die Sperre nicht
    /// angelegt werden kann: dann startet auch nichts).
    @discardableResult
    func nehmen(grund: String = "Ordnerwerk") -> Bool {
        if sperre != nil { return true }
        guard let s = try? CommanderSperre.nehmen(in: ordner) else { return false }
        sperre = s
        aktivitaet = CommanderAktivitaet(grund)
        return true
    }

    func freigeben() {
        sperre?.freigeben()
        sperre = nil
        aktivitaet = nil
    }

    /// Text für die Oberfläche, wenn `nehmen()` fehlschlug.
    nonisolated static var meldung: String { tr("sperre.laeuft") }
}
