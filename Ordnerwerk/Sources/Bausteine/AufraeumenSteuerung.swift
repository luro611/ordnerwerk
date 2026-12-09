import Foundation
import Observation

/// Verbindet Einlesen, Vorschau, Bestätigung, Ausführen und Rückgängig für den Baustein „Aufräumen“.
@MainActor
@Observable
final class AufraeumenSteuerung {
    enum Reiter: Hashable { case sortieren, leere }

    var reiter: Reiter = .sortieren { didSet { if reiter != oldValue { fragtNach = false; neuLesen() } } }
    private(set) var wurzel: URL? { didSet { neuLesen() } }
    var modus: Aufraeumen.Modus = .jahrMonatGeaendert { didSet { if modus != oldValue { neuLesen() } } }
    var versteckte = false { didSet { if versteckte != oldValue { neuLesen() } } }

    private(set) var sortierVorschau: Aufraeumen.Vorschau?
    private(set) var leere: [Aufraeumen.LeererOrdner] = []
    var auswahl: Set<String> = []
    private(set) var liest = false
    private(set) var arbeitet = false
    private(set) var bericht: Aufraeumen.Bericht?
    private(set) var rueckgaengigBericht: Aufraeumen.RueckgaengigBericht?
    private(set) var meldung: String?
    private(set) var fragtNach = false
    private(set) var letztes: Aufraeumen.Protokoll?

    private var erzeugung = 0
    private var task: Task<Void, Never>?
    private let speicher: Aufraeumen.ProtokollSpeicher
    private let papierkorb: Aufraeumen.Papierkorb
    @ObservationIgnored private let sperre: AktionsSperrenHalter

    init(speicher: Aufraeumen.ProtokollSpeicher = .standard, sperreOrdner: URL = Commander.Journal.standardOrdner,
         papierkorb: @escaping Aufraeumen.Papierkorb = Aufraeumen.systemPapierkorb) {
        self.speicher = speicher
        self.papierkorb = papierkorb
        sperre = AktionsSperrenHalter(ordner: sperreOrdner)
        letztesLaden()
    }

    var gewaehlteLeere: [Aufraeumen.LeererOrdner] { leere.filter { auswahl.contains($0.pfad) } }
    /// Anzahl, die der Bestätigungsdialog nennt.
    var anzahlFuerBestaetigung: Int { reiter == .sortieren ? (sortierVorschau?.zeilen.count ?? 0) : gewaehlteLeere.count }
    var kannStarten: Bool { !arbeitet && !liest && anzahlFuerBestaetigung > 0 }

    func waehleOrdner(_ u: URL) { bericht = nil; rueckgaengigBericht = nil; wurzel = u }

    private func letztesLaden() { letztes = speicher.alle().first { $0.rueckgaengigAm == nil && !$0.schritte.isEmpty } }

    // MARK: Einlesen

    private func neuLesen() {
        fragtNach = false
        task?.cancel()
        sortierVorschau = nil; leere = []; auswahl = []; meldung = nil
        guard !arbeitet, let w = wurzel else { return }
        erzeugung += 1
        let gen = erzeugung, art = reiter, m = modus, v = versteckte
        liest = true
        task = Task { [weak self] in
            _ = await Zugriff.bereitMachen(w.path)
            let r: Result<(Aufraeumen.Vorschau?, [Aufraeumen.LeererOrdner]), Error> = await Task.detached(priority: .userInitiated) {
                Result {
                    art == .sortieren ? (try Aufraeumen.sortierVorschau(wurzel: w, modus: m, versteckte: v), []) : (nil, try Aufraeumen.leereFinden(wurzel: w))
                }
            }.value
            guard let self, gen == self.erzeugung else { return }
            self.liest = false
            switch r {
            case .success(let (vorschau, leere)):
                self.sortierVorschau = vorschau
                self.leere = leere
                self.auswahl = Set(leere.map(\.pfad))
                if art == .sortieren, vorschau?.zeilen.isEmpty != false { self.meldung = tr("auf.err.nothing") }
                if art == .leere, leere.isEmpty { self.meldung = tr("auf.err.noEmpty") }
            case .failure(is CancellationError): break
            case .failure: self.meldung = tr("auf.err.folder")
            }
        }
    }

    // MARK: Ausführen (nur nach Bestätigung)

    func nachfragen() { if kannStarten { fragtNach = true } }
    func nachfrageVerwerfen() { fragtNach = false }

    func bestaetigen() {
        guard fragtNach, kannStarten else { return }
        fragtNach = false
        guard sperre.nehmen(grund: "Ordnerwerk Aufräumen") else { meldung = AktionsSperrenHalter.meldung; return }
        let speicher = speicher, korb = papierkorb
        let angezeigt = anzahlFuerBestaetigung
        enum Auftrag { case sortieren(Aufraeumen.Vorschau, Aufraeumen.Bestaetigung), leere([Aufraeumen.LeererOrdner], String, Aufraeumen.Bestaetigung) }
        let auftrag: Auftrag
        if reiter == .sortieren, let v = sortierVorschau, let ok = v.bestaetigen(angezeigteAnzahl: angezeigt) {
            auftrag = .sortieren(v, ok)
        } else if reiter == .leere, let w = wurzel {
            let gewaehlt = gewaehlteLeere
            let lv = Aufraeumen.LeereVorschau(wurzel: echterPfad(w), ordner: leere)
            guard let ok = lv.bestaetigen(auswahl: gewaehlt, angezeigteAnzahl: angezeigt) else { sperre.freigeben(); return }
            auftrag = .leere(gewaehlt, lv.wurzel, ok)
        } else { sperre.freigeben(); return }
        arbeitet = true
        Task { [weak self, sperre] in
            let b: Aufraeumen.Bericht = await Task.detached(priority: .userInitiated) {
                switch auftrag {
                case .sortieren(let v, let ok): Aufraeumen.sortieren(v, bestaetigung: ok, speicher: speicher)
                case .leere(let l, let w, let ok): Aufraeumen.inPapierkorb(l, wurzel: w, bestaetigung: ok, speicher: speicher, papierkorb: korb)
                }
            }.value
            sperre.freigeben()
            guard let self else { return }
            self.arbeitet = false
            self.bericht = b
            self.rueckgaengigBericht = nil
            self.letztesLaden()
            self.neuLesen()
        }
    }

    // MARK: Rückgängig

    func rueckgaengig() {
        guard let p = letztes, !arbeitet else { return }
        guard sperre.nehmen(grund: "Ordnerwerk Aufräumen") else { meldung = AktionsSperrenHalter.meldung; return }
        arbeitet = true
        let speicher = speicher
        Task { [weak self, sperre] in
            let b = await Task.detached(priority: .userInitiated) { Aufraeumen.rueckgaengig(p, speicher: speicher) }.value
            sperre.freigeben()
            guard let self else { return }
            self.arbeitet = false
            self.rueckgaengigBericht = b
            self.bericht = nil
            self.letztesLaden()
            self.neuLesen()
        }
    }
}
