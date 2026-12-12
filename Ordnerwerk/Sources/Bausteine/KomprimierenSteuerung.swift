import Foundation
import Observation

/// Verbindet Auswahl, Vorschau, Bestätigung, Ausführen und Rückgängig für den Baustein „Komprimieren“.
@MainActor
@Observable
final class KomprimierenSteuerung {
    /// Die Seite wird beim Wechsel in der Seitenleiste neu gebaut; ein Lauf samt Bericht muss das überleben.
    static let shared = KomprimierenSteuerung()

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

    // „Packen und Originale löschen“
    private(set) var phase: PackenLoeschen.Phase?
    /// Fertig geprüft, wartet auf die eingetippte Zahl. Die Aktionssperre bleibt so lange gehalten.
    private(set) var geprueft: PackenLoeschen.Geprueft?
    private(set) var loeschSperre: PackenLoeschen.Sperre?
    private(set) var loeschFehler: PackenLoeschen.Fehler?
    private(set) var loeschBericht: PackenLoeschen.LoeschBericht?
    /// Die ZIP-Datei wurde erstellt und geprüft, aber nicht gelöscht.
    private(set) var nurGepackt: String?
    private(set) var offeneLaeufe: [PackenLoeschen.Laufliste] = []
    private let journal: PackenLoeschen.JournalSpeicher
    private let einstellung: PackenLoeschen.Einstellung

    private var abbruchZeichen: Abbruchzeichen?
    private let speicher: Komprimieren.ProtokollSpeicher
    private let papierkorb: Komprimieren.Papierkorb
    @ObservationIgnored private let sperre: AktionsSperrenHalter

    init(speicher: Komprimieren.ProtokollSpeicher = .standard, sperreOrdner: URL = Commander.Journal.standardOrdner,
         papierkorb: @escaping Komprimieren.Papierkorb = Zusammenfuehren.systemPapierkorb,
         journal: PackenLoeschen.JournalSpeicher = .standard, einstellung: PackenLoeschen.Einstellung = .standard) {
        self.journal = journal
        self.einstellung = einstellung
        self.speicher = speicher
        self.papierkorb = papierkorb
        sperre = AktionsSperrenHalter(ordner: sperreOrdner)
        letztesLaden()
        // Reste einer Prüfkopie und offene Läufe nur ansehen, wenn gerade nichts läuft.
        if sperre.nehmen(grund: "Ordnerwerk Komprimieren") {
            PackenLoeschen.raeumePruefOrdner(einstellung)
            offeneLaeufe = journal.offene()
            sperre.freigeben()
        }
    }

    func geloescht(_ l: PackenLoeschen.Laufliste) -> Int { journal.geloescht(l.id) }
    func offenGesehen(_ l: PackenLoeschen.Laufliste) { journal.alsGesehen(l); offeneLaeufe.removeAll { $0.id == l.id } }

    /// Beim Wechsel zu einer anderen Seite: nichts wartet unsichtbar auf eine Antwort, kein Passwort bleibt liegen.
    func seiteVerlassen() {
        loeschenVerwerfen()
        if !arbeitet { passwort = ""; passwort2 = "" }
    }

    /// Der Bericht steht jetzt wirklich auf der Seite.
    func berichtGezeigt() {
        guard let id = loeschBericht?.lauf, let l = journal.alle().first(where: { $0.id == id }), !l.gesehen else { return }
        journal.alsGesehen(l)
    }

    var teilBytes: Int64? { zerlegen ? CommanderSucheSteuerung.bytes(teilMB).flatMap { $0 > 0 ? $0 : nil } : nil }
    var teilungUngueltig: Bool { zerlegen && teilBytes == nil }
    var passwortFehlt: Bool { mitPasswort && passwort.isEmpty }
    var passwortUngleich: Bool { mitPasswort && !passwort.isEmpty && passwort != passwort2 }
    var kannStarten: Bool { !arbeitet && !teilungUngueltig && !passwortFehlt && !passwortUngleich && vorschau.map { $0.konflikt == nil && $0.anzahl > 0 } == true }
    private func letztesLaden() {
        let l = speicher.alle().first { $0.rueckgaengigAm == nil }
        letztes = l?.originaleGeloescht == true ? nil : l
    }

    private func berichteLeeren() {
        bericht = nil; rueckgaengigMeldung = nil; loeschSperre = nil; loeschFehler = nil; loeschBericht = nil; nurGepackt = nil
    }

    func waehleQuellen(_ u: [URL]) { berichteLeeren(); quellen = u }
    func waehleZiel(_ u: URL) { zielBasis = u }
    /// Zurück auf „am selben Ort“.
    func zielZuruecksetzen() { zielBasis = nil }

    private func berechne() {
        fragtNach = false; meldung = nil; loeschSperre = nil
        guard !quellen.isEmpty else { vorschau = nil; return }
        vorschau = Komprimieren.vorschau(quellen: quellen.map(\.path), zielBasis: zielBasis?.path, fuerWindows: fuerWindows, teilGroesse: teilBytes, mitPasswort: mitPasswort)
    }

    func nachfragen() { if kannStarten { fragtNach = true } }
    func nachfrageVerwerfen() { fragtNach = false }
    func abbrechen() { abbruchZeichen?.setzen() }

    func bestaetigen() {
        guard fragtNach, kannStarten, geprueft == nil, let v = vorschau else { fragtNach = false; return }
        fragtNach = false
        guard sperre.nehmen(grund: "Ordnerwerk Komprimieren") else { meldung = AktionsSperrenHalter.meldung; return }
        arbeitet = true; berichteLeeren()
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

    // MARK: Packen und Originale löschen

    /// Was das Löschen schon an den Einstellungen scheitern lässt.
    var loeschGrund: PackenLoeschen.Grund? {
        PackenLoeschen.grundAusEinstellungen(quellen: quellen.map(\.path), fuerWindows: fuerWindows, zerlegen: zerlegen)
    }
    var kannPackenUndLoeschen: Bool { kannStarten && loeschGrund == nil }

    func packenUndLoeschen() {
        guard kannPackenUndLoeschen, geprueft == nil, let v = vorschau else { return }
        guard sperre.nehmen(grund: "Ordnerwerk Komprimieren") else { meldung = AktionsSperrenHalter.meldung; return }
        arbeitet = true; phase = .erfassen; berichteLeeren()
        let z = Abbruchzeichen(); abbruchZeichen = z
        PackenLoeschenRegister.shared.beginne { z.setzen() }
        let quellen = v.quellen, ziel = zielBasis?.path, windows = fuerWindows, teilen = zerlegen, mitPw = mitPasswort
        let pw: String? = mitPasswort ? passwort : nil
        let speicher = speicher, einstellung = einstellung
        Task { [weak self, sperre] in
            _ = await Zugriff.bereitMachen(v.zielBasis)
            let r = await Task.detached(priority: .userInitiated) {
                Result { () throws -> PackenLoeschen.Geprueft in
                    let plan = try PackenLoeschen.erfassen(quellen: quellen, zielBasis: ziel, fuerWindows: windows, zerlegen: teilen,
                                                           mitPasswort: mitPw, abbruch: { z.gesetzt })
                    return try PackenLoeschen.packenUndPruefen(plan, passwort: pw, speicher: speicher, einstellung: einstellung,
                                                               abbruch: { z.gesetzt }, fortschritt: { p in Task { @MainActor [weak self] in self?.zeige(p) } })
                }
            }.value
            PackenLoeschenRegister.shared.ende()
            guard let self else { sperre.freigeben(); return }
            self.arbeitet = false
            self.phase = nil
            self.passwort = ""; self.passwort2 = ""
            self.letztesLaden()
            self.berechne()
            switch r {
            case .success(let g): self.geprueft = g
            case .failure(let s as PackenLoeschen.Sperre): self.loeschSperre = s; self.sperre.freigeben()
            case .failure(let f as PackenLoeschen.Fehler): self.loeschFehler = f; self.sperre.freigeben()
            case .failure(is CancellationError): self.loeschFehler = .init(.abgebrochen); self.sperre.freigeben()
            case .failure(let f): self.loeschFehler = .init(.packen, [f.localizedDescription]); self.sperre.freigeben()
            }
        }
    }

    private func zeige(_ p: PackenLoeschen.Phase) { if arbeitet { phase = p } }

    /// Abbrechen im Bestätigungsblatt: Die ZIP-Datei bleibt, die Originale auch.
    func loeschenVerwerfen() {
        guard let g = geprueft, !arbeitet else { return }
        geprueft = nil
        nurGepackt = g.zip
        sperre.freigeben()
    }

    func loeschen(eingabe: String) {
        guard let g = geprueft, !arbeitet, let ok = g.bestaetigen(eingabe: eingabe) else { return }
        geprueft = nil
        arbeitet = true; phase = .loeschen(0, g.plan.dateiAnzahl)
        let z = Abbruchzeichen(); abbruchZeichen = z
        PackenLoeschenRegister.shared.beginne { z.setzen() }
        let speicher = speicher, journal = journal
        Task { [weak self, sperre] in
            let b = await Task.detached(priority: .userInitiated) {
                PackenLoeschen.loeschen(g, bestaetigung: ok, speicher: speicher, journal: journal, abbruch: { z.gesetzt },
                                        fortschritt: { p in Task { @MainActor [weak self] in self?.zeige(p) } })
            }.value
            sperre.freigeben()
            PackenLoeschenRegister.shared.ende()
            guard let self else { return }
            self.arbeitet = false
            self.phase = nil
            self.loeschBericht = b
            self.letztesLaden()
            self.quellen = []
        }
    }

    func rueckgaengig() {
        guard let p = letztes, !arbeitet, geprueft == nil else { return }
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
            case .einzigeKopie: self.rueckgaengigMeldung = tr("kmp.undo.result.einzigeKopie")
            }
            self.letztesLaden()
            self.berechne()
        }
    }
}

/// Merkt sich, dass gerade gepackt oder gelöscht wird, damit ⌘Q erst sauber abbricht (zwischen zwei Dateien).
@MainActor
final class PackenLoeschenRegister {
    static let shared = PackenLoeschenRegister()
    private var abbrechen: (() -> Void)?
    private var danach: (() -> Void)?
    var laeuft: Bool { abbrechen != nil }
    func beginne(_ abbrechen: @escaping () -> Void) { self.abbrechen = abbrechen }
    func ende() {
        abbrechen = nil
        danach?()
        danach = nil
    }
    func abbrechenUndMelden(_ danach: @escaping () -> Void) {
        self.danach = danach
        abbrechen?()
    }
}
