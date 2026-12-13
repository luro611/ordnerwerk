import Foundation
import Observation

/// Verbindet Auswahl, Vorschau, Bestätigung, Ausführen und Rückgängig für den Baustein „Teilen“ (Teilen und Zusammenfügen).
@MainActor
@Observable
final class TeilenSteuerung {
    enum Reiter: Hashable { case teilen, zusammenfuegen }

    var reiter: Reiter = .teilen { didSet { if reiter != oldValue { fragtNach = false } } }

    // Teilen
    private(set) var quelle: URL? { didSet { berechne() } }
    var teilMB = "700" { didSet { if teilMB != oldValue { berechne() } } }
    // Zusammenfügen
    private(set) var satz: Teilen.Satz?
    private(set) var satzFehler: String?
    // gemeinsam
    private(set) var zielBasis: URL? { didSet { berechne() } }
    private(set) var teilenVorschau: Teilen.TeilenVorschau?
    private(set) var fuegenVorschau: Teilen.FuegenVorschau?
    private(set) var fragtNach = false
    private(set) var arbeitet = false
    private(set) var gelesen: Int64 = 0
    private(set) var rest: Double?
    @ObservationIgnored private var schaetzung = Restzeit()
    private(set) var bericht: Teilen.Bericht?
    private(set) var rueckgaengigMeldung: String?
    private(set) var meldung: String?
    private(set) var letztes: Teilen.Protokoll?

    private var abbruchZeichen: Abbruchzeichen?
    private let speicher: Teilen.ProtokollSpeicher
    private let papierkorb: Teilen.Papierkorb
    @ObservationIgnored private let sperre: AktionsSperrenHalter

    init(speicher: Teilen.ProtokollSpeicher = .standard, sperreOrdner: URL = Commander.Journal.standardOrdner,
         papierkorb: @escaping Teilen.Papierkorb = Zusammenfuehren.systemPapierkorb) {
        self.speicher = speicher
        self.papierkorb = papierkorb
        sperre = AktionsSperrenHalter(ordner: sperreOrdner)
        letztesLaden()
    }

    var teilBytes: Int64? { CommanderSucheSteuerung.bytes(teilMB).flatMap { $0 > 0 ? $0 : nil } }
    var anzahlFuerBestaetigung: Int { reiter == .teilen ? (teilenVorschau?.anzahl ?? 0) : (fuegenVorschau?.anzahl ?? 0) }
    var gesamtBytes: Int64 { reiter == .teilen ? (teilenVorschau?.groesse ?? 0) : (satz?.gesamtGroesse ?? 0) }
    var kannStarten: Bool {
        guard !arbeitet else { return false }
        return reiter == .teilen ? (teilenVorschau.map { $0.konflikt == nil && $0.anzahl > 0 } == true)
                                 : (fuegenVorschau.map { $0.konflikt == nil && $0.anzahl > 0 } == true)
    }
    private func letztesLaden() { letztes = speicher.alle().first { $0.rueckgaengigAm == nil } }

    func waehleQuelle(_ u: URL) { bericht = nil; rueckgaengigMeldung = nil; quelle = u }
    func waehleZiel(_ u: URL) { zielBasis = u }
    func waehleTeile(_ u: URL) {
        bericht = nil; rueckgaengigMeldung = nil; satzFehler = nil; satz = nil
        do { satz = try Teilen.satzFinden(ausDatei: u.path) }
        catch Teilen.SatzFehler.manifestUngueltig { satzFehler = tr("tei.err.manifest") }
        catch { satzFehler = tr("tei.err.notfound") }
        berechne()
    }

    private func berechne() {
        fragtNach = false; meldung = nil
        if let q = quelle, let z = zielBasis, let b = teilBytes { teilenVorschau = Teilen.teilenVorschau(quelle: q.path, teilGroesse: b, zielBasis: z.path) }
        else { teilenVorschau = nil }
        if let s = satz, let z = zielBasis { fuegenVorschau = Teilen.fuegenVorschau(satz: s, zielBasis: z.path) } else { fuegenVorschau = nil }
    }

    private func melde(_ n: Int64) {
        guard arbeitet else { return }
        gelesen = n
        rest = schaetzung.neu(zeit: ProcessInfo.processInfo.systemUptime, bytes: n, gesamt: gesamtBytes)
    }

    func nachfragen() { if kannStarten { fragtNach = true } }
    func nachfrageVerwerfen() { fragtNach = false }
    func abbrechen() { abbruchZeichen?.setzen() }

    func bestaetigen() {
        guard fragtNach, kannStarten else { fragtNach = false; return }
        fragtNach = false
        guard sperre.nehmen(grund: "Ordnerwerk Teilen") else { meldung = AktionsSperrenHalter.meldung; return }
        arbeitet = true; gelesen = 0; rest = nil; schaetzung = Restzeit(); bericht = nil; rueckgaengigMeldung = nil
        let z = Abbruchzeichen(); abbruchZeichen = z
        let speicher = speicher, korb = papierkorb
        let fort: @Sendable (Int64) -> Void = { [weak self] n in
            if n % (16 << 20) < Int64(Teilen.stueck) { Task { @MainActor in self?.melde(n) } }
        }
        let modus = reiter, tv = teilenVorschau, fv = fuegenVorschau
        Task { [weak self, sperre] in
            if let b = (modus == .teilen ? tv?.zielBasis : fv?.zielBasis) { _ = await Zugriff.bereitMachen(b) }
            let ergebnis: Teilen.Bericht? = await Task.detached(priority: .userInitiated) {
                if modus == .teilen, let v = tv, let ok = v.bestaetigen(angezeigteAnzahl: v.anzahl) {
                    return Teilen.teilen(v, bestaetigung: ok, speicher: speicher, papierkorb: korb, abbruch: { z.gesetzt }, fortschritt: fort)
                }
                if modus == .zusammenfuegen, let v = fv, let ok = v.bestaetigen(angezeigteAnzahl: v.anzahl) {
                    return Teilen.zusammenfuegen(v, bestaetigung: ok, speicher: speicher, papierkorb: korb, abbruch: { z.gesetzt }, fortschritt: fort)
                }
                return nil
            }.value
            sperre.freigeben()
            guard let self else { return }
            self.arbeitet = false
            self.bericht = ergebnis
            self.letztesLaden()
            self.berechne()
        }
    }

    func rueckgaengig() {
        guard let p = letztes, !arbeitet else { return }
        guard sperre.nehmen(grund: "Ordnerwerk Teilen") else { meldung = AktionsSperrenHalter.meldung; return }
        arbeitet = true
        let speicher = speicher, korb = papierkorb
        Task { [weak self, sperre] in
            let r = await Task.detached(priority: .userInitiated) { Teilen.rueckgaengig(p, speicher: speicher, papierkorb: korb) }.value
            sperre.freigeben()
            guard let self else { return }
            self.arbeitet = false
            self.bericht = nil
            switch r {
            case .zurueck: self.rueckgaengigMeldung = tr("tei.undo.result.zurueck")
            case .fehlt: self.rueckgaengigMeldung = tr("tei.undo.result.fehlt")
            case .geaendert: self.rueckgaengigMeldung = tr("tei.undo.result.geaendert")
            case .fehler: self.rueckgaengigMeldung = tr("tei.undo.result.fehler")
            case .schonErledigt: self.rueckgaengigMeldung = tr("tei.undo.result.schonErledigt")
            }
            self.letztesLaden()
            self.berechne()
        }
    }
}
