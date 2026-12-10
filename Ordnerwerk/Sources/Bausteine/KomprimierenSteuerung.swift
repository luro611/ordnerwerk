import Foundation
import Observation

/// Verbindet Auswahl, Vorschau, Bestätigung, Ausführen und Rückgängig für den Baustein „Komprimieren“.
@MainActor
@Observable
final class KomprimierenSteuerung {
    private(set) var quellen: [URL] = [] { didSet { berechne() } }
    private(set) var zielBasis: URL? { didSet { berechne() } }
    var fuerWindows = true { didSet { if fuerWindows != oldValue { berechne() } } }
    var zerlegen = false { didSet { if zerlegen != oldValue { berechne() } } }
    /// Nur im Speicher; wird weder gespeichert noch protokolliert.
    var mitPasswort = false { didSet { if mitPasswort != oldValue { berechne() } } }
    var passwort = "" { didSet { fragtNach = false } }
    var passwort2 = "" { didSet { fragtNach = false } }
    var teilMB = "700" { didSet { if teilMB != oldValue { berechne() } } }

    private(set) var vorschau: Komprimieren.Vorschau?
    private(set) var fragtNach = false
    private(set) var arbeitet = false
    private(set) var bericht: Komprimieren.Bericht?
    private(set) var rueckgaengigMeldung: String?
    private(set) var meldung: String?
    private(set) var letztes: Komprimieren.Protokoll?

    private var abbruchZeichen: Abbruchzeichen?
    private let speicher: Komprimieren.ProtokollSpeicher
    private let papierkorb: Komprimieren.Papierkorb
    @ObservationIgnored private let sperre: AktionsSperrenHalter

    init(speicher: Komprimieren.ProtokollSpeicher = .standard, sperreOrdner: URL = Commander.Journal.standardOrdner,
         papierkorb: @escaping Komprimieren.Papierkorb = Zusammenfuehren.systemPapierkorb) {
        self.speicher = speicher
        self.papierkorb = papierkorb
        sperre = AktionsSperrenHalter(ordner: sperreOrdner)
        letztesLaden()
    }

    var teilBytes: Int64? { zerlegen ? CommanderSucheSteuerung.bytes(teilMB).flatMap { $0 > 0 ? $0 : nil } : nil }
    var teilungUngueltig: Bool { zerlegen && teilBytes == nil }
    var passwortFehlt: Bool { mitPasswort && passwort.isEmpty }
    var passwortUngleich: Bool { mitPasswort && !passwort.isEmpty && passwort != passwort2 }
    var kannStarten: Bool { !arbeitet && !teilungUngueltig && !passwortFehlt && !passwortUngleich && vorschau.map { $0.konflikt == nil && $0.anzahl > 0 } == true }
    private func letztesLaden() { letztes = speicher.alle().first { $0.rueckgaengigAm == nil } }

    func waehleQuellen(_ u: [URL]) { bericht = nil; rueckgaengigMeldung = nil; quellen = u }
    func waehleZiel(_ u: URL) { zielBasis = u }

    private func berechne() {
        fragtNach = false; meldung = nil
        guard !quellen.isEmpty, let z = zielBasis else { vorschau = nil; return }
        vorschau = Komprimieren.vorschau(quellen: quellen.map(\.path), zielBasis: z.path, fuerWindows: fuerWindows, teilGroesse: teilBytes, mitPasswort: mitPasswort)
    }

    func nachfragen() { if kannStarten { fragtNach = true } }
    func nachfrageVerwerfen() { fragtNach = false }
    func abbrechen() { abbruchZeichen?.setzen() }

    func bestaetigen() {
        guard fragtNach, kannStarten, let v = vorschau else { fragtNach = false; return }
        fragtNach = false
        guard sperre.nehmen(grund: "Ordnerwerk Komprimieren") else { meldung = AktionsSperrenHalter.meldung; return }
        arbeitet = true; bericht = nil; rueckgaengigMeldung = nil
        let z = Abbruchzeichen(); abbruchZeichen = z
        let speicher = speicher, korb = papierkorb
        let pw: String? = v.mitPasswort ? passwort : nil
        Task { [weak self, sperre] in
            _ = await Zugriff.bereitMachen(v.zielBasis)
            let ergebnis: Komprimieren.Bericht? = await Task.detached(priority: .userInitiated) {
                guard let ok = v.bestaetigen(angezeigteAnzahl: v.anzahl) else { return nil }
                return Komprimieren.packen(v, bestaetigung: ok, speicher: speicher, papierkorb: korb, passwort: pw, abbruch: { z.gesetzt })
            }.value
            sperre.freigeben()
            guard let self else { return }
            self.arbeitet = false
            self.passwort = ""; self.passwort2 = ""
            self.bericht = ergebnis
            self.letztesLaden()
            self.berechne()
        }
    }

    func rueckgaengig() {
        guard let p = letztes, !arbeitet else { return }
        guard sperre.nehmen(grund: "Ordnerwerk Komprimieren") else { meldung = AktionsSperrenHalter.meldung; return }
        arbeitet = true
        let speicher = speicher, korb = papierkorb
        Task { [weak self, sperre] in
            let r = await Task.detached(priority: .userInitiated) { Komprimieren.rueckgaengig(p, speicher: speicher, papierkorb: korb) }.value
            sperre.freigeben()
            guard let self else { return }
            self.arbeitet = false
            self.bericht = nil
            switch r {
            case .zurueck: self.rueckgaengigMeldung = tr("kmp.undo.result.zurueck")
            case .fehlt: self.rueckgaengigMeldung = tr("kmp.undo.result.fehlt")
            case .geaendert: self.rueckgaengigMeldung = tr("kmp.undo.result.geaendert")
            case .fehler: self.rueckgaengigMeldung = tr("kmp.undo.result.fehler")
            case .schonErledigt: self.rueckgaengigMeldung = tr("kmp.undo.result.schonErledigt")
            }
            self.letztesLaden()
            self.berechne()
        }
    }
}
