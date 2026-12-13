import Foundation
import Observation

/// Verbindet Auswahl, Vorschau, Bestätigung, Ausführen und Rückgängig für den Baustein „Komprimieren“.
@MainActor
@Observable
final class KomprimierenSteuerung {
    /// Die Seite wird beim Wechsel in der Seitenleiste neu gebaut; ein Lauf samt Bericht muss das überleben.
    static let shared = KomprimierenSteuerung()

    private(set) var quellen: [URL] = [] { didSet {
        zaehlung = nil
        // Ein neuer Name rechnet selbst, sonst hier.
        if quellen != oldValue, !archivName.isEmpty { archivName = "" } else { berechne() }
    } }
    /// Eigener Name des Archivs ohne „.zip“; leer = wie die Quelle.
    var archivName = "" { didSet { if archivName != oldValue { berechne(nurName: true) } } }
    private(set) var zielBasis: URL? { didSet { zaehlung = nil; berechne() } }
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
    /// Vorschau wird gerade berechnet; `gezaehlt` läuft dabei mit, solange noch Dateien gezählt werden.
    private(set) var zaehlt = false
    private(set) var gezaehlt: Int?
    /// Stand des laufenden Packens (`nil` = wird vorbereitet) und geschätzte Restzeit in Sekunden.
    private(set) var stand: Komprimieren.Stand?
    private(set) var rest: Double?

    @ObservationIgnored private var schaetzung = Restzeit()
    /// Gezählte Quellen merken, damit Häkchen und Teilgröße nicht jedes Mal alles neu zählen (dauert auf dem NAS).
    @ObservationIgnored private var zaehlung: (fuerWindows: Bool, ergebnis: Komprimieren.Zaehlung, wann: Date)?
    /// Meldungen einer abgelösten Zählung zählen nicht mehr.
    @ObservationIgnored private var zaehlLauf = 0
    @ObservationIgnored private var vorschauAufgabe: Task<Void, Never>?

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

    /// Beim Wechsel zu einer anderen Seite bleibt kein Passwort liegen.
    func seiteVerlassen() {
        if !arbeitet { passwort = ""; passwort2 = "" }
    }

    var teilBytes: Int64? { zerlegen ? CommanderSucheSteuerung.bytes(teilMB).flatMap { $0 > 0 ? $0 : nil } : nil }
    var teilungUngueltig: Bool { zerlegen && teilBytes == nil }
    var passwortFehlt: Bool { mitPasswort && passwort.isEmpty }
    var passwortUngleich: Bool { mitPasswort && !passwort.isEmpty && passwort != passwort2 }
    var kannStarten: Bool { !arbeitet && !zaehlt && !teilungUngueltig && !passwortFehlt && !passwortUngleich && vorschau.map { $0.konflikt == nil && $0.anzahl > 0 } == true }
    private func letztesLaden() {
        let l = speicher.alle().first { $0.rueckgaengigAm == nil }
        letztes = l?.originaleGeloescht == true ? nil : l
    }

    private func berichteLeeren() {
        bericht = nil; rueckgaengigMeldung = nil
    }

    func waehleQuellen(_ u: [URL]) { berichteLeeren(); quellen = u }
    /// Auswahl aus dem Commander: neue Quellen, Ziel „am selben Ort“, Name und Passwort leer. `false`, solange gepackt wird.
    func uebernehmen(_ u: [URL]) -> Bool {
        guard !arbeitet, !u.isEmpty else { return false }
        if zielBasis != nil { zielZuruecksetzen() }
        passwort = ""; passwort2 = ""
        waehleQuellen(u)
        archivName = ""
        return true
    }
    func waehleZiel(_ u: URL) { zielBasis = u }
    /// Zurück auf „am selben Ort“.
    func zielZuruecksetzen() { zielBasis = nil }

    private func berechne(nurName: Bool = false) {
        fragtNach = false; meldung = nil
        vorschauAufgabe?.cancel()
        zaehlLauf += 1
        let lauf = zaehlLauf
        gezaehlt = nil
        guard !quellen.isEmpty else { vorschau = nil; zaehlt = false; return }
        zaehlt = true
        let pfade = quellen.map(\.path), ziel = zielBasis?.path, windows = fuerWindows, teil = teilBytes, mitPw = mitPasswort, name = archivName
        // Länger als eine Minute alte Zahlen nicht weiterverwenden (für die Platzprüfung). Ändert sich nur der Name, zählt
        // das Alter nicht: Sonst würde auf dem NAS bei jedem Buchstaben neu gezählt.
        let bekannt = zaehlung.flatMap { $0.fuerWindows == windows && (nurName || Date().timeIntervalSince($0.wann) < 60) ? $0.ergebnis : nil }
        if bekannt == nil { vorschau = nil; gezaehlt = 0 }
        vorschauAufgabe = Task { [weak self] in
            // Beim Tippen des Namens nicht bei jedem Buchstaben den Zielordner lesen.
            if bekannt != nil { try? await Task.sleep(for: .milliseconds(250)) }
            if Task.isCancelled { return }
            let arbeit = Task.detached(priority: .userInitiated) { () -> (Komprimieren.Zaehlung, Komprimieren.Vorschau)? in
                let z = bekannt ?? Komprimieren.zaehlen(pfade, fuerWindows: windows, abbruch: { Task.isCancelled },
                                                        gezaehlt: { n in Task { @MainActor [weak self] in
                                                            if let self, self.zaehlLauf == lauf, self.gezaehlt != nil { self.gezaehlt = max(self.gezaehlt ?? 0, n) } } })
                if Task.isCancelled { return nil }
                return (z, Komprimieren.vorschau(quellen: pfade, zielBasis: ziel, fuerWindows: windows, teilGroesse: teil, mitPasswort: mitPw, gezaehlt: z, name: name))
            }
            let r = await withTaskCancellationHandler { await arbeit.value } onCancel: { arbeit.cancel() }
            guard let self, !Task.isCancelled, let (z, v) = r else { return }
            if bekannt == nil { self.zaehlung = (windows, z, Date()) }
            self.vorschau = v
            self.zaehlt = false
            self.gezaehlt = nil
        }
    }

    private func melde(_ s: Komprimieren.Stand) {
        guard arbeitet else { return }
        if s.phase != stand?.phase { schaetzung = Restzeit(); rest = nil }
        stand = s
        rest = schaetzung.neu(zeit: ProcessInfo.processInfo.systemUptime, bytes: s.fertig, gesamt: s.gesamt)
    }

    func nachfragen() { if kannStarten { fragtNach = true } }
    func nachfrageVerwerfen() { fragtNach = false }
    func abbrechen() { abbruchZeichen?.setzen() }

    func bestaetigen() {
        guard fragtNach, kannStarten, let v = vorschau else { fragtNach = false; return }
        fragtNach = false
        guard sperre.nehmen(grund: "Ordnerwerk Komprimieren") else { meldung = AktionsSperrenHalter.meldung; return }
        arbeitet = true; berichteLeeren(); stand = nil; rest = nil
        let z = Abbruchzeichen(); abbruchZeichen = z
        let speicher = speicher, korb = papierkorb
        let pw: String? = v.mitPasswort ? passwort : nil
        Task { [weak self, sperre] in
            _ = await Zugriff.bereitMachen(v.zielBasis)
            let ergebnis: Komprimieren.Bericht? = await Task.detached(priority: .userInitiated) {
                guard let ok = v.bestaetigen(angezeigteAnzahl: v.anzahl) else { return nil }
                return Komprimieren.packen(v, bestaetigung: ok, speicher: speicher, papierkorb: korb, passwort: pw, abbruch: { z.gesetzt },
                                           fortschritt: { s in Task { @MainActor [weak self] in self?.melde(s) } })
            }.value
            sperre.freigeben()
            guard let self else { return }
            self.arbeitet = false
            self.stand = nil; self.rest = nil
            self.passwort = ""; self.passwort2 = ""
            self.bericht = ergebnis
            self.letztesLaden()
            self.zaehlung = nil   // neu zählen: Seit dem Zählen kann sich etwas geändert haben.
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
            case .einzigeKopie: self.rueckgaengigMeldung = tr("kmp.undo.result.einzigeKopie")
            }
            self.letztesLaden()
            self.berechne()
        }
    }
}
