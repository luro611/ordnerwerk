import Foundation
import Observation

/// Verbindet Vorschau, Bestätigung, Verschieben und Rückgängig für den Baustein „Ordner zusammenführen“.
@MainActor
@Observable
final class ZusammenfuehrenSteuerung {
    private(set) var wurzel: URL? { didSet { vorschauVerwerfen() } }
    /// `nil` heißt: der gewählte Ordner selbst.
    private(set) var ziel: URL? { didSet { vorschauVerwerfen() } }
    var regel: Zusammenfuehren.Konfliktregel = .umbenennen { didSet { if regel != oldValue { vorschauVerwerfen() } } }
    var versteckte = false { didSet { if versteckte != oldValue { vorschauVerwerfen() } } }
    var leereOrdnerInPapierkorb = true { didSet { if leereOrdnerInPapierkorb != oldValue { vorschauVerwerfen() } } }

    private(set) var vorschau: Zusammenfuehren.Vorschau?
    private(set) var arbeitet = false
    private(set) var bericht: Zusammenfuehren.Bericht?
    private(set) var rueckgaengigBericht: Zusammenfuehren.RueckgaengigBericht?
    private(set) var meldung: String?
    private(set) var fragtNach = false
    private(set) var letztes: Zusammenfuehren.Protokoll?

    private let speicher: Zusammenfuehren.ProtokollSpeicher
    private let papierkorb: Zusammenfuehren.Papierkorb
    @ObservationIgnored private let sperre: AktionsSperrenHalter

    init(speicher: Zusammenfuehren.ProtokollSpeicher = .standard,
         papierkorb: @escaping Zusammenfuehren.Papierkorb = Zusammenfuehren.systemPapierkorb,
         sperreOrdner: URL = Commander.Journal.standardOrdner) {
        self.sperre = AktionsSperrenHalter(ordner: sperreOrdner)
        self.speicher = speicher
        self.papierkorb = papierkorb
        letztesLaden()
    }

    var optionen: Zusammenfuehren.Optionen {
        .init(regel: regel, versteckte: versteckte, leereOrdnerInPapierkorb: leereOrdnerInPapierkorb)
    }

    func waehleOrdner(_ u: URL) { wurzel = u; ziel = nil }
    func waehleZiel(_ u: URL?) { ziel = u }

    private func vorschauVerwerfen() {
        if !arbeitet { vorschau = nil; fragtNach = false }
    }

    private func letztesLaden() {
        letztes = speicher.alle().first { $0.rueckgaengigAm == nil && !$0.zuege.isEmpty }
    }

    // MARK: Vorschau

    func vorschauErstellen() {
        guard let wurzel, !arbeitet else { return }
        meldung = nil
        bericht = nil
        rueckgaengigBericht = nil
        arbeitet = true
        let ziel = ziel, optionen = optionen
        Task { [weak self] in
            let r = await Task.detached(priority: .userInitiated) { () -> Result<Zusammenfuehren.Vorschau, Error> in
                Result { try Zusammenfuehren.vorschau(wurzel: wurzel, ziel: ziel, optionen: optionen) }
            }.value
            guard let self else { return }
            self.arbeitet = false
            switch r {
            case .success(let v): self.vorschau = v
                if v.zuege.isEmpty { self.meldung = tr("merge.err.nothing") }
            case .failure(let f as Zusammenfuehren.Fehler):
                self.meldung = f == .zielUngueltig ? tr("merge.err.target") : tr("merge.err.folder")
            case .failure(let f): self.meldung = f.localizedDescription
            }
        }
    }

    // MARK: Ausführen (nur nach Bestätigung)

    func nachfragen() { if let v = vorschau, !v.zuege.isEmpty, !arbeitet { fragtNach = true } }
    func nachfrageVerwerfen() { fragtNach = false }

    func bestaetigen() {
        guard fragtNach, let v = vorschau,
              let ok = v.bestaetigen(angezeigteAnzahl: v.zuege.count) else { return }
        fragtNach = false
        // App-weite Aktionssperre (10.15 O7): läuft anderswo schon eine verändernde Aktion, startet nichts.
        guard sperre.nehmen(grund: "Ordnerwerk Zusammenführen") else { meldung = AktionsSperrenHalter.meldung; return }
        arbeitet = true
        let speicher = speicher, papierkorb = papierkorb
        // Die Sperre hält die Arbeit selbst: Wird die Ansicht vorher geschlossen, bleibt sie bis zum Ende gesperrt.
        Task { [weak self, sperre] in
            let b = await Task.detached(priority: .userInitiated) {
                Zusammenfuehren.ausfuehren(v, bestaetigung: ok, speicher: speicher, papierkorb: papierkorb)
            }.value
            sperre.freigeben()
            guard let self else { return }
            self.arbeitet = false
            self.bericht = b
            self.vorschau = nil
            self.letztesLaden()
        }
    }

    // MARK: Rückgängig

    func rueckgaengig() {
        guard let p = letztes, !arbeitet else { return }
        guard sperre.nehmen(grund: "Ordnerwerk Zusammenführen") else { meldung = AktionsSperrenHalter.meldung; return }
        arbeitet = true
        let speicher = speicher
        Task { [weak self, sperre] in
            let b = await Task.detached(priority: .userInitiated) { Zusammenfuehren.rueckgaengig(p, speicher: speicher) }.value
            sperre.freigeben()
            guard let self else { return }
            self.arbeitet = false
            self.rueckgaengigBericht = b
            self.bericht = nil
            self.letztesLaden()
        }
    }
}
