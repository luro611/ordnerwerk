import Foundation
import Observation

/// Verbindet Vorschau, Bestätigung, Anlegen, Rückgängig und Anzeigen für den Baustein „Links“.
@MainActor
@Observable
final class LinksSteuerung {
    enum Reiter: Hashable { case anlegen, anzeigen }

    var reiter: Reiter = .anlegen

    // Anlegen
    private(set) var originale: [URL] = [] { didSet { berechne() } }
    private(set) var ordner: URL? { didSet { berechne() } }
    var art: Links.Art = .symlink { didSet { if art != oldValue { berechne() } } }
    var relativ = false { didSet { if relativ != oldValue { berechne() } } }
    var name = "" { didSet { if name != oldValue { berechne() } } }
    private(set) var vorschau: Links.Vorschau?
    private(set) var fragtNach = false
    private(set) var arbeitet = false
    private(set) var bericht: Links.Bericht?
    private(set) var rueckgaengigBericht: Links.RueckgaengigBericht?
    private(set) var meldung: String?
    private(set) var letztes: Links.Protokoll?

    // Anzeigen
    private(set) var wurzel: URL? { didSet { neuLesen() } }
    var unterordner = true { didSet { if unterordner != oldValue { neuLesen() } } }
    var versteckte = false { didSet { if versteckte != oldValue { neuLesen() } } }
    var filter: Links.Art? = nil
    private(set) var ergebnis: Links.Ergebnis?
    private(set) var liest = false
    private(set) var anzeigeMeldung: String?
    private var erzeugung = 0
    private var task: Task<Void, Never>?
    private var zeichen: Abbruchzeichen?

    private let speicher: Links.ProtokollSpeicher
    private let papierkorb: Zusammenfuehren.Papierkorb
    @ObservationIgnored private let sperre: AktionsSperrenHalter

    init(speicher: Links.ProtokollSpeicher = .standard, sperreOrdner: URL = Commander.Journal.standardOrdner,
         papierkorb: @escaping Zusammenfuehren.Papierkorb = Zusammenfuehren.systemPapierkorb) {
        self.speicher = speicher
        self.papierkorb = papierkorb
        sperre = AktionsSperrenHalter(ordner: sperreOrdner)
        letztesLaden()
    }

    var anzahlFuerBestaetigung: Int { vorschau?.zeilen.count ?? 0 }
    var kannStarten: Bool { !arbeitet && vorschau.map { !$0.zeilen.isEmpty && !$0.hatKonflikt } == true }
    var sichtbareFunde: [Links.Fund] { (ergebnis?.funde ?? []).filter { filter == nil || $0.art == filter } }
    /// Der Namensvorschlag gilt nur bei einem Original.
    var nameMoeglich: Bool { originale.count == 1 }

    func waehleOriginale(_ u: [URL]) { bericht = nil; rueckgaengigBericht = nil; name = ""; originale = u }
    func waehleOrdner(_ u: URL) { bericht = nil; rueckgaengigBericht = nil; ordner = u }
    func waehleWurzel(_ u: URL) { wurzel = u }

    private func letztesLaden() { letztes = speicher.alle().first { $0.rueckgaengigAm == nil && !$0.schritte.isEmpty } }

    private func berechne() {
        fragtNach = false
        meldung = nil
        guard !originale.isEmpty, let o = ordner else { vorschau = nil; return }
        vorschau = Links.vorschau(originale: originale.map { $0.standardizedFileURL.path }, ordner: o.path, art: art,
                                  relativ: relativ, name: nameMoeglich ? name : nil)
    }

    // MARK: Anlegen (nur nach Bestätigung)

    func nachfragen() { if kannStarten { fragtNach = true } }
    func nachfrageVerwerfen() { fragtNach = false }

    func bestaetigen() {
        guard fragtNach, kannStarten, let v = vorschau, let ok = v.bestaetigen(angezeigteAnzahl: anzahlFuerBestaetigung) else { fragtNach = false; return }
        fragtNach = false
        guard sperre.nehmen(grund: "Ordnerwerk Links") else { meldung = AktionsSperrenHalter.meldung; return }
        arbeitet = true
        let speicher = speicher
        Task { [weak self, sperre] in
            for z in v.zeilen { _ = await Zugriff.bereitMachen(z.ordner); _ = await Zugriff.bereitMachen(z.original) }
            let b = await Task.detached(priority: .userInitiated) { Links.anlegen(v, bestaetigung: ok, speicher: speicher) }.value
            sperre.freigeben()
            guard let self else { return }
            self.arbeitet = false
            self.bericht = b
            self.rueckgaengigBericht = nil
            self.letztesLaden()
            self.berechne()
        }
    }

    func rueckgaengig() {
        guard let p = letztes, !arbeitet else { return }
        guard sperre.nehmen(grund: "Ordnerwerk Links") else { meldung = AktionsSperrenHalter.meldung; return }
        arbeitet = true
        let speicher = speicher, korb = papierkorb
        Task { [weak self, sperre] in
            let b = await Task.detached(priority: .userInitiated) { Links.rueckgaengig(p, speicher: speicher, papierkorb: korb) }.value
            sperre.freigeben()
            guard let self else { return }
            self.arbeitet = false
            self.rueckgaengigBericht = b
            self.bericht = nil
            self.letztesLaden()
            self.berechne()
        }
    }

    // MARK: Anzeigen

    private func neuLesen() {
        task?.cancel()
        zeichen?.setzen()
        ergebnis = nil; anzeigeMeldung = nil
        guard let w = wurzel else { liest = false; return }
        erzeugung += 1
        let gen = erzeugung, u = unterordner, v = versteckte
        let z = Abbruchzeichen(); zeichen = z
        liest = true
        task = Task { [weak self] in
            _ = await Zugriff.bereitMachen(w.path)
            let r = await Task.detached(priority: .userInitiated) { Result { try Links.finden(wurzel: w, unterordner: u, versteckte: v, abbruch: { z.gesetzt }) } }.value
            guard let self, gen == self.erzeugung else { return }
            self.liest = false
            switch r {
            case .success(let e):
                self.ergebnis = e
                if e.funde.isEmpty { self.anzeigeMeldung = tr("lnk.err.none") }
            case .failure(is CancellationError): break
            case .failure: self.anzeigeMeldung = tr("lnk.err.folder")
            }
        }
    }
}
