import Foundation
import Observation

/// Verbindet Auswahl, Vorschau, Bestätigung (mit Wort), Anwenden und Rückgängig für den Baustein „Rechte“.
@MainActor
@Observable
final class RechteSteuerung {
    /// Die Eingabe für Dateien oder Ordner: „unverändert“ oder 9 Rechte-Bits.
    struct ModusEingabe: Equatable {
        var aendern = false
        var bits: UInt16 = 0o644
    }

    private(set) var pfade: [String] = [] { didSet { neuBerechnen() } }
    var rekursiv = false { didSet { if rekursiv != oldValue { neuBerechnen() } } }
    var dateien = ModusEingabe(aendern: false, bits: 0o644) { didSet { if dateien != oldValue { neuBerechnen() } } }
    var ordner = ModusEingabe(aendern: false, bits: 0o755) { didSet { if ordner != oldValue { neuBerechnen() } } }
    /// `nil` = Gruppe unverändert.
    var gruppe: gid_t? { didSet { if gruppe != oldValue { neuBerechnen() } } }
    let gruppen: [gid_t]

    private(set) var vorschau: Rechte.Vorschau?
    private(set) var liest = false
    private(set) var fehlt: String?
    var wort = ""
    private(set) var fragtNach = false
    private(set) var arbeitet = false
    private(set) var bericht: Rechte.Bericht?
    private(set) var rueckgaengigBericht: Rechte.RueckgaengigBericht?
    private(set) var meldung: String?
    private(set) var letztes: Rechte.Protokoll?

    private var erzeugung = 0
    private var task: Task<Void, Never>?
    private let speicher: Rechte.ProtokollSpeicher
    @ObservationIgnored private let sperre: AktionsSperrenHalter

    init(speicher: Rechte.ProtokollSpeicher = .standard, sperreOrdner: URL = Commander.Journal.standardOrdner,
         gruppen: [gid_t] = Rechte.eigeneGruppen()) {
        self.speicher = speicher
        self.gruppen = gruppen
        sperre = AktionsSperrenHalter(ordner: sperreOrdner)
        letztesLaden()
    }

    var einstellung: Rechte.Einstellung {
        Rechte.Einstellung(dateiModus: dateien.aendern ? dateien.bits : nil, ordnerModus: ordner.aendern ? ordner.bits : nil,
                           gruppe: gruppe, rekursiv: rekursiv)
    }
    var anzahlFuerBestaetigung: Int { vorschau?.auszufuehren.count ?? 0 }
    /// Das Wort, das getippt werden muss (in der Sprache der App).
    static var bestaetigungswort: String { String(localized: "rch.word") }
    var wortOk: Bool { wort.trimmingCharacters(in: .whitespaces) == Self.bestaetigungswort }
    var brauchtWort: Bool { vorschau?.brauchtWort == true }
    var kannStarten: Bool {
        guard !arbeitet, !liest, let v = vorschau else { return false }
        return !v.hatSperrendenKonflikt && !v.auszufuehren.isEmpty
    }

    func waehle(_ u: [URL]) { bericht = nil; rueckgaengigBericht = nil; pfade = u.map(\.path) }

    private func letztesLaden() { letztes = speicher.alle().first { $0.rueckgaengigAm == nil && !$0.schritte.isEmpty } }

    private func neuBerechnen() {
        fragtNach = false; wort = ""; meldung = nil
        task?.cancel()
        vorschau = nil; fehlt = nil
        let e = einstellung
        guard !arbeitet, !pfade.isEmpty, !e.istLeer else { liest = false; return }
        erzeugung += 1
        let gen = erzeugung, p = pfade
        liest = true
        task = Task { [weak self] in
            for x in p { _ = await Zugriff.bereitMachen(x) }
            let r = await Task.detached(priority: .userInitiated) { Result { try Rechte.vorschau(pfade: p, einstellung: e) } }.value
            guard let self, gen == self.erzeugung else { return }
            self.liest = false
            switch r {
            case .success(let v): self.vorschau = v
            case .failure(is CancellationError): break
            case .failure: self.fehlt = tr("rch.err.read")
            }
        }
    }

    // MARK: Ausführen (nur nach Bestätigung)

    func nachfragen() { if kannStarten { wort = ""; fragtNach = true } }
    func nachfrageVerwerfen() { fragtNach = false; wort = "" }

    func bestaetigen() {
        guard fragtNach, kannStarten, let v = vorschau,
              let ok = v.bestaetigen(angezeigteAnzahl: anzahlFuerBestaetigung, wortOk: wortOk) else { return }
        fragtNach = false; wort = ""
        guard sperre.nehmen(grund: "Ordnerwerk Rechte") else { meldung = AktionsSperrenHalter.meldung; return }
        arbeitet = true
        let speicher = speicher
        Task { [weak self, sperre] in
            let b = await Task.detached(priority: .userInitiated) { Rechte.anwenden(v, bestaetigung: ok, speicher: speicher) }.value
            sperre.freigeben()
            guard let self else { return }
            self.arbeitet = false
            self.bericht = b
            self.rueckgaengigBericht = nil
            self.letztesLaden()
            self.neuBerechnen()
        }
    }

    func rueckgaengig() {
        guard let p = letztes, !arbeitet else { return }
        guard sperre.nehmen(grund: "Ordnerwerk Rechte") else { meldung = AktionsSperrenHalter.meldung; return }
        arbeitet = true
        let speicher = speicher
        Task { [weak self, sperre] in
            let b = await Task.detached(priority: .userInitiated) { Rechte.rueckgaengig(p, speicher: speicher) }.value
            sperre.freigeben()
            guard let self else { return }
            self.arbeitet = false
            self.rueckgaengigBericht = b
            self.bericht = nil
            self.letztesLaden()
            self.neuBerechnen()
        }
    }
}
