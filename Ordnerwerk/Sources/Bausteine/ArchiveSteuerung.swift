import Foundation
import Observation

/// Verbindet Archiv lesen, Ordneransicht, Vorschau, Bestätigung, Entpacken und Rückgängig für den Baustein „Archive“.
@MainActor
@Observable
final class ArchiveSteuerung {
    private(set) var archiv: URL?
    private(set) var inhalt: Archive.Inhalt?
    private(set) var pfad = ""                 // aktuelle Ebene im Archiv
    var auswahl: Set<String> = []              // Pfade im Archiv (aktuelle Ebene)
    private(set) var liest = false
    private(set) var meldung: String?
    private(set) var vorschau: Archive.Vorschau?
    private(set) var fragtNach = false
    private(set) var arbeitet = false
    private(set) var phase: Archive.Phase?
    private(set) var bericht: Archive.Bericht?
    private(set) var rueckgaengigMeldung: String?
    private(set) var letztes: Archive.Protokoll?

    /// Die Dateinamen sind verschlüsselt: erst mit Passwort gibt es etwas zu sehen.
    var fragtLesePasswort = false
    /// Nur im Speicher, bis ein anderes Archiv gewählt wird; wird weder gespeichert noch protokolliert.
    private(set) var lesePasswort: String?
    private var task: Task<Void, Never>?
    private var abbruchZeichen: Abbruchzeichen?
    private var erzeugung = 0
    private let speicher: Archive.ProtokollSpeicher
    private let papierkorb: Archive.Papierkorb
    @ObservationIgnored private let sperre: AktionsSperrenHalter

    init(speicher: Archive.ProtokollSpeicher = .standard, sperreOrdner: URL = Commander.Journal.standardOrdner,
         papierkorb: @escaping Archive.Papierkorb = Zusammenfuehren.systemPapierkorb) {
        self.speicher = speicher
        self.papierkorb = papierkorb
        sperre = AktionsSperrenHalter(ordner: sperreOrdner)
        letztesLaden()
    }

    var ebene: [Archive.Kind] { inhalt.map { Archive.ebene($0, pfad: pfad) } ?? [] }
    var anzahlFuerBestaetigung: Int { vorschau?.anzahl ?? 0 }
    var kannStarten: Bool { !arbeitet && vorschau.map { $0.konflikt == nil && $0.anzahl > 0 } == true }
    var pfadTeile: [String] { pfad.split(separator: "/").map(String.init) }

    private func letztesLaden() { letztes = speicher.alle().first { $0.rueckgaengigAm == nil } }

    // MARK: Betreten (nur lesen)

    func waehleArchiv(_ u: URL) {
        task?.cancel()
        archiv = u; inhalt = nil; pfad = ""; auswahl = []; meldung = nil; vorschau = nil; bericht = nil; rueckgaengigMeldung = nil
        lesePasswort = nil; fragtLesePasswort = false
        guard Archive.istArchiv(u.lastPathComponent) else { meldung = tr("arc.err.type"); return }
        lies(u, passwort: nil)
    }

    /// Antwort auf die Passwort-Frage beim Öffnen.
    func oeffnen(passwort: String) {
        fragtLesePasswort = false
        guard let u = archiv, !passwort.isEmpty else { meldung = tr("arc.err.passwort.lesen"); return }
        meldung = nil
        lies(u, passwort: passwort)
    }
    func lesePasswortVerwerfen() {
        fragtLesePasswort = false
        meldung = tr("arc.err.passwort.lesen")
    }

    private func lies(_ u: URL, passwort: String?) {
        erzeugung += 1
        let gen = erzeugung
        liest = true
        task = Task { [weak self] in
            _ = await Zugriff.bereitMachen(u.path)
            let lesen = Task.detached(priority: .userInitiated) { Result { try Archive.lesen(archiv: u.path, passwort: passwort) } }
            let r = await withTaskCancellationHandler { await lesen.value } onCancel: { lesen.cancel() }
            guard let self, gen == self.erzeugung else { return }
            self.liest = false
            switch r {
            case .success(let i):
                self.inhalt = i
                self.lesePasswort = passwort
                if i.eintraege.isEmpty { self.meldung = tr("arc.err.empty") }
            case .failure(is CancellationError): break
            case .failure(Archive.Fehler.passwortNoetig): self.fragtLesePasswort = true
            case .failure(Archive.Fehler.passwortFalsch):
                self.meldung = tr("arc.err.passwortfalsch")
                self.fragtLesePasswort = true
            case .failure(Archive.Fehler.siebenZipFehlt): self.meldung = tr("arc.err.siebenzip")
            case .failure: self.meldung = tr("arc.err.read")
            }
        }
    }

    func betrete(_ k: Archive.Kind) {
        guard k.istOrdner else { return }
        pfad = k.pfad; auswahl = []; vorschau = nil
    }
    func hoch() {
        guard !pfad.isEmpty else { return }
        pfad = (pfad as NSString).deletingLastPathComponent; auswahl = []; vorschau = nil
    }
    func geheZu(teile n: Int) {
        pfad = pfadTeile.prefix(n).joined(separator: "/"); auswahl = []; vorschau = nil
    }

    // MARK: Entpacken (nur nach Bestätigung)

    func vorbereiten(alles: Bool, zielBasis: URL) {
        guard let a = archiv, let i = inhalt, !arbeitet else { return }
        bericht = nil; rueckgaengigMeldung = nil
        vorschau = Archive.vorschau(inhalt: i, archiv: a.path, zielBasis: zielBasis.path, auswahl: alles ? nil : auswahl.sorted())
    }

    func nachfragen() { if kannStarten { fragtNach = true } }
    func nachfrageVerwerfen() { fragtNach = false }

    func bestaetigen(passwort: String? = nil) {
        guard fragtNach, kannStarten, let v = vorschau, let ok = v.bestaetigen(angezeigteAnzahl: anzahlFuerBestaetigung) else { fragtNach = false; return }
        fragtNach = false
        guard sperre.nehmen(grund: "Ordnerwerk Archive") else { meldung = AktionsSperrenHalter.meldung; return }
        arbeitet = true
        let z = Abbruchzeichen(); abbruchZeichen = z
        let speicher = speicher, korb = papierkorb
        let passwort = lesePasswort ?? passwort
        Task { [weak self, sperre] in
            _ = await Zugriff.bereitMachen(v.zielBasis)
            let b = await Task.detached(priority: .userInitiated) {
                Archive.entpacken(v, bestaetigung: ok, speicher: speicher, papierkorb: korb, abbruch: { z.gesetzt }, passwort: passwort,
                                  fortschritt: { p in Task { @MainActor [weak self] in if self?.arbeitet == true { self?.phase = p } } })
            }.value
            sperre.freigeben()
            guard let self else { return }
            self.arbeitet = false
            self.phase = nil
            self.bericht = b
            self.vorschau = nil
            self.letztesLaden()
        }
    }

    func abbrechen() { abbruchZeichen?.setzen() }

    func rueckgaengig() {
        guard let p = letztes, !arbeitet else { return }
        guard sperre.nehmen(grund: "Ordnerwerk Archive") else { meldung = AktionsSperrenHalter.meldung; return }
        arbeitet = true
        let speicher = speicher, korb = papierkorb
        Task { [weak self, sperre] in
            let r = await Task.detached(priority: .userInitiated) { Archive.rueckgaengig(p, speicher: speicher, papierkorb: korb) }.value
            sperre.freigeben()
            guard let self else { return }
            self.arbeitet = false
            self.bericht = nil
            switch r {
            case .zurueck: self.rueckgaengigMeldung = tr("arc.undo.result.zurueck")
            case .fehlt: self.rueckgaengigMeldung = tr("arc.undo.result.fehlt")
            case .geaendert: self.rueckgaengigMeldung = tr("arc.undo.result.geaendert")
            case .fehler: self.rueckgaengigMeldung = tr("arc.undo.result.fehler")
            case .schonErledigt: self.rueckgaengigMeldung = tr("arc.undo.result.schonErledigt")
            }
            self.letztesLaden()
        }
    }
}
