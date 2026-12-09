import Foundation
import Observation

/// Verbindet Einlesen, Vorschau, Bestätigung, Umbenennen und Rückgängig für den Baustein „Umbenennen“.
@MainActor
@Observable
final class UmbenennenSteuerung {
    private(set) var wurzel: URL? { didSet { neuEinlesen() } }
    var unterordner = false { didSet { if unterordner != oldValue { neuEinlesen() } } }
    var versteckte = false { didSet { if versteckte != oldValue { neuEinlesen() } } }
    var nurEndungen = "" { didSet { if nurEndungen != oldValue { neuEinlesen() } } }
    var mitEndung = false { didSet { if mitEndung != oldValue { neuRechnen() } } }
    var regeln: [Umbenennen.Regel] = [Umbenennen.Regel()] { didSet { if regeln != oldValue { neuRechnen() } } }

    private(set) var vorschau: Umbenennen.Vorschau?
    private(set) var liest = false
    private(set) var arbeitet = false
    private(set) var bericht: Umbenennen.Bericht?
    private(set) var rueckgaengigBericht: Umbenennen.RueckgaengigBericht?
    private(set) var meldung: String?
    private(set) var fragtNach = false
    private(set) var letztes: Umbenennen.Protokoll?

    private var einlesung: Umbenennen.Einlesung?
    private var erzeugung = 0
    private var einleseTask: Task<Void, Never>?
    private let speicher: Umbenennen.ProtokollSpeicher
    @ObservationIgnored private let sperre: AktionsSperrenHalter

    init(speicher: Umbenennen.ProtokollSpeicher = .standard, sperreOrdner: URL = Commander.Journal.standardOrdner) {
        self.speicher = speicher
        sperre = AktionsSperrenHalter(ordner: sperreOrdner)
        letztesLaden()
    }

    var optionen: Umbenennen.Optionen {
        .init(unterordner: unterordner, versteckte: versteckte, nurEndungen: nurEndungen, mitEndung: mitEndung, regeln: regeln)
    }

    func waehleOrdner(_ u: URL) { bericht = nil; rueckgaengigBericht = nil; wurzel = u }

    func regelHinzu() { regeln.append(Umbenennen.Regel()) }
    func regelWeg(_ id: UUID) { regeln.removeAll { $0.id == id } }
    func regelVerschieben(_ id: UUID, um d: Int) {
        guard let i = regeln.firstIndex(where: { $0.id == id }), regeln.indices.contains(i + d) else { return }
        regeln.swapAt(i, i + d)
    }

    private func letztesLaden() {
        letztes = speicher.alle().first { $0.rueckgaengigAm == nil && !$0.schritte.isEmpty }
    }

    // MARK: Einlesen und Rechnen

    private func neuEinlesen() {
        fragtNach = false
        einleseTask?.cancel()
        einlesung = nil
        vorschau = nil
        meldung = nil
        guard !arbeitet, let w = wurzel else { return }
        erzeugung += 1
        let gen = erzeugung, o = optionen
        liest = true
        einleseTask = Task { [weak self] in
            _ = await Zugriff.bereitMachen(w.path)
            let r = await Task.detached(priority: .userInitiated) { Result { try Umbenennen.einlesen(wurzel: w, optionen: o) } }.value
            guard let self, gen == self.erzeugung else { return }
            self.liest = false
            switch r {
            case .success(let e):
                self.einlesung = e
                if e.eintraege.isEmpty { self.meldung = tr("ren.err.nothing") }
                self.neuRechnen()
            case .failure(is CancellationError): break
            case .failure: self.meldung = tr("ren.err.folder")
            }
        }
    }

    private func neuRechnen() {
        fragtNach = false
        guard !arbeitet, let e = einlesung, let w = wurzel else { return }
        vorschau = Umbenennen.vorschau(wurzel: echterPfad(w), e, optionen: optionen)
    }

    // MARK: Ausführen (nur nach Bestätigung)

    func nachfragen() { if let v = vorschau, !v.aenderungen.isEmpty, v.konflikte.isEmpty, !arbeitet { fragtNach = true } }
    func nachfrageVerwerfen() { fragtNach = false }

    func bestaetigen() {
        guard fragtNach, let v = vorschau, let ok = v.bestaetigen(angezeigteAnzahl: v.aenderungen.count) else { return }
        fragtNach = false
        guard sperre.nehmen(grund: "Ordnerwerk Umbenennen") else { meldung = AktionsSperrenHalter.meldung; return }
        arbeitet = true
        let speicher = speicher
        Task { [weak self, sperre] in
            let b = await Task.detached(priority: .userInitiated) { Umbenennen.ausfuehren(v, bestaetigung: ok, speicher: speicher) }.value
            sperre.freigeben()
            guard let self else { return }
            self.arbeitet = false
            self.bericht = b
            self.rueckgaengigBericht = nil
            self.letztesLaden()
            self.neuEinlesen()
        }
    }

    // MARK: Rückgängig

    func rueckgaengig() {
        guard let p = letztes, !arbeitet else { return }
        guard sperre.nehmen(grund: "Ordnerwerk Umbenennen") else { meldung = AktionsSperrenHalter.meldung; return }
        arbeitet = true
        let speicher = speicher
        Task { [weak self, sperre] in
            let b = await Task.detached(priority: .userInitiated) { Umbenennen.rueckgaengig(p, speicher: speicher) }.value
            sperre.freigeben()
            guard let self else { return }
            self.arbeitet = false
            self.rueckgaengigBericht = b
            self.bericht = nil
            self.letztesLaden()
            self.neuEinlesen()
        }
    }
}
