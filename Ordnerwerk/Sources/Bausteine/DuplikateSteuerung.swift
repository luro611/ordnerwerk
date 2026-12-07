import Foundation
import Observation

/// Verbindet Suche, Auswahl und Papierkorb für den Baustein „Duplikate finden“.
@MainActor
@Observable
final class DuplikateSteuerung {
    enum Zustand: Equatable { case leer, sucht, fertig }

    private(set) var wurzel: URL?
    private(set) var zustand: Zustand = .leer
    private(set) var fortschritt: Duplikate.Fortschritt?
    private(set) var ergebnis: Duplikate.Ergebnis?
    /// Je Gruppe die Pfade, die in den Papierkorb sollen. Mindestens eine Kopie je Gruppe bleibt immer unmarkiert.
    private(set) var markiert: [Int: Set<String>] = [:]
    /// Hat der Nutzer die Auswahl selbst geändert? Dann fragt „Vorschlag“ erst nach.
    private(set) var eigeneAuswahl = false
    /// Wartende Rückfrage, ob der Vorschlag die eigene Auswahl ersetzen darf.
    private(set) var vorschlagFrage: VorschlagArt?
    enum VorschlagArt: Equatable { case nurWaehlen, uebernehmen }
    private(set) var bericht: DuplikatPapierkorb.Ergebnis?
    private(set) var meldung: String?
    private(set) var anfrage: DuplikatPlan?
    private(set) var abgebrochen = false

    // Darstellung (ändert nichts an Auswahl oder Löschlogik)
    enum Ansicht: Hashable { case ordner, gruppen }
    var ansicht: Ansicht = .ordner
    /// Nur Gruppen ab dieser Dateigröße zeigen (0 = alle). Betrifft nur die Anzeige.
    var mindestgroesse: Int64 = 0
    private(set) var paarFilter: DuplikateAnsicht.OrdnerPaar?
    private(set) var eingeklappt: Set<Int> = []
    private(set) var ordnerPaare: [DuplikateAnsicht.OrdnerPaar] = []

    private var task: Task<Void, Never>?
    @ObservationIgnored private let sperre: AktionsSperrenHalter
    private var abbruchZeichen: Abbruchzeichen?
    private var gruppenNachId: [Int: Duplikate.Gruppe] = [:]

    var laeuft: Bool { zustand == .sucht }

    init(sperreOrdner: URL = Commander.Journal.standardOrdner) { sperre = AktionsSperrenHalter(ordner: sperreOrdner) }

    // MARK: Suche

    func suchen(in ordner: URL) {
        guard !laeuft else { return }
        wurzel = ordner
        zustand = .sucht
        fortschritt = nil
        ergebnis = nil
        bericht = nil
        meldung = nil
        abgebrochen = false
        markiert = [:]
        eigeneAuswahl = false
        vorschlagFrage = nil
        gruppenNachId = [:]
        ordnerPaare = []
        paarFilter = nil
        eingeklappt = []
        // `Task.detached` erbt den Abbruch des äußeren Tasks nicht: Das Zeichen reicht ihn an die Suche durch.
        let zeichen = Abbruchzeichen()
        abbruchZeichen = zeichen
        task = Task { [weak self] in
            let ausgang = await Task.detached(priority: .userInitiated) { () -> Result<Duplikate.Ergebnis, Error> in
                do {
                    return .success(try Duplikate.suche(in: ordner, abbruch: { zeichen.gesetzt || Task.isCancelled }, fortschritt: { f in
                        Task { @MainActor in self?.setzeFortschritt(f) }
                    }))
                } catch { return .failure(error) }
            }.value
            self?.suchEnde(ausgang)
        }
    }

    private func setzeFortschritt(_ f: Duplikate.Fortschritt) {
        // Späte Meldungen eines abgeschlossenen Laufs nicht mehr anzeigen.
        if zustand == .sucht { fortschritt = f }
    }

    func abbrechen() { abbruchZeichen?.setzen(); task?.cancel() }

    private func suchEnde(_ ausgang: Result<Duplikate.Ergebnis, Error>) {
        task = nil
        abbruchZeichen = nil
        fortschritt = nil
        switch ausgang {
        case .success(let e):
            ergebnis = e
            zustand = .fertig
            gruppenNachId = Dictionary(uniqueKeysWithValues: e.gruppen.map { ($0.id, $0) })
            ordnerPaare = DuplikateAnsicht.ordnerPaare(e.gruppen)
            standardWaehlen()
        case .failure(let fehler):
            zustand = ergebnis == nil ? .leer : .fertig
            if fehler is CancellationError { abgebrochen = true }
            else { meldung = fehler.localizedDescription }
        }
    }

    // MARK: Auswahl

    /// Je Gruppe bleibt die älteste Kopie (bei Gleichstand der kürzeste Pfad), alle anderen sind markiert.
    func standardWaehlen() {
        markiert = [:]
        guard let e = ergebnis else { return }
        for g in e.gruppen {
            let behalten = Duplikate.standardBehalten(g).pfad
            markiert[g.id] = Set(g.dateien.map(\.pfad).filter { $0 != behalten })
        }
        eigeneAuswahl = false
    }

    /// Vorschlag aus der Oberfläche: Eigene Auswahl wird erst nach Rückfrage ersetzt.
    func vorschlagAnfordern(_ art: VorschlagArt) {
        if eigeneAuswahl { vorschlagFrage = art } else { vorschlagAusfuehren(art) }
    }

    func vorschlagVerwerfen() { vorschlagFrage = nil }

    /// Nach „Ersetzen“ in der Rückfrage.
    func vorschlagErsetzen(_ art: VorschlagArt) {
        vorschlagFrage = nil
        vorschlagAusfuehren(art)
    }

    private func vorschlagAusfuehren(_ art: VorschlagArt) {
        switch art {
        case .nurWaehlen: standardWaehlen()
        case .uebernehmen: vorschlagUebernehmen()
        }
    }

    func nichtsWaehlen() {
        markiert = [:]
        eigeneAuswahl = true
    }

    func istMarkiert(_ gruppe: Int, _ pfad: String) -> Bool { markiert[gruppe]?.contains(pfad) ?? false }

    /// Darf die Datei (weiter) markiert werden? Nein, wenn sie die letzte unmarkierte der Gruppe wäre.
    func darfMarkieren(_ gruppe: Int, _ pfad: String) -> Bool {
        guard let g = gruppenNachId[gruppe] else { return false }
        if istMarkiert(gruppe, pfad) { return true }
        return (markiert[gruppe]?.count ?? 0) < g.dateien.count - 1
    }

    func umschalten(_ gruppe: Int, _ pfad: String) {
        guard let g = gruppenNachId[gruppe], g.dateien.contains(where: { $0.pfad == pfad }) else { return }
        if istMarkiert(gruppe, pfad) { markiert[gruppe]?.remove(pfad) }
        else if darfMarkieren(gruppe, pfad) { markiert[gruppe, default: []].insert(pfad) }
        eigeneAuswahl = true
    }

    /// Diese Kopie bleibt, alle anderen der Gruppe werden markiert.
    func nurBehalten(_ gruppe: Int, _ pfad: String) {
        guard let g = gruppenNachId[gruppe], g.dateien.contains(where: { $0.pfad == pfad }) else { return }
        markiert[gruppe] = Set(g.dateien.map(\.pfad).filter { $0 != pfad })
        eigeneAuswahl = true
    }

    // MARK: Was wirklich gelöscht würde

    /// Gelöscht wird nur, was die Anzeige gerade nicht wegfiltert: In der Einzelansicht gelten Mindestgröße
    /// und Ordnerpaar, in der Ordneransicht gibt es keinen Filter. Eingeklappte Gruppen zählen als sichtbar.
    var loeschAuswahl: [Int: Set<String>] {
        guard ansicht == .gruppen else { return markiert }
        let sichtbar = Set(sichtbareGruppen.map(\.id))
        return markiert.filter { sichtbar.contains($0.key) }
    }
    var markierteAnzahl: Int { loeschAuswahl.values.reduce(0) { $0 + $1.count } }
    var markierteBytes: Int64 {
        loeschAuswahl.reduce(0) { $0 + Int64($1.value.count) * (gruppenNachId[$1.key]?.groesse ?? 0) }
    }
    /// Markierte Dateien, die wegen eines Filters ausgeblendet sind und deshalb bleiben.
    var ausgeblendetMarkiert: Int { markiert.values.reduce(0) { $0 + $1.count } - markierteAnzahl }

    // MARK: In den Papierkorb

    /// Öffnet die Übersicht zur Bestätigung. Nichts wird bewegt.
    func vorbereiten() {
        meldung = nil
        guard let e = ergebnis else { return }
        do {
            let plan = try DuplikatPlan.erstellen(gruppen: e.gruppen, markiert: loeschAuswahl)
            if plan.anzahl == 0 { meldung = tr("dup.err.nothing"); return }
            anfrage = plan
        } catch { meldung = tr("dup.err.plan") }
    }

    func anfrageVerwerfen() { anfrage = nil }

    /// Erst nach „Bestätigen“ in der Übersicht: legt genau die angezeigten Dateien in den Papierkorb.
    func bestaetigen() {
        guard let plan = anfrage,
              let ok = plan.bestaetigen(angezeigteAnzahl: plan.anzahl, angezeigteBytes: plan.bytes) else { return }
        // App-weite Aktionssperre (10.15 O7): läuft anderswo schon eine verändernde Aktion, startet nichts.
        guard sperre.nehmen(grund: "Ordnerwerk Duplikate") else { anfrage = nil; meldung = AktionsSperrenHalter.meldung; return }
        anfrage = nil
        zustand = .sucht
        fortschritt = nil
        // Die Sperre hält die Arbeit selbst, nicht nur die Steuerung: Wird die Ansicht vorher geschlossen,
        // bleibt sie bis zum Ende gesperrt (sonst könnte ein Update mitten hinein neu starten).
        Task { [weak self, sperre] in
            let b = await Task.detached(priority: .userInitiated) {
                DuplikatPapierkorb.ausfuehren(plan: plan, bestaetigung: ok)
            }.value
            sperre.freigeben()
            self?.nachPapierkorb(b)
        }
    }

    private func nachPapierkorb(_ b: DuplikatPapierkorb.Ergebnis) {
        bericht = b
        zustand = .fertig
        guard var e = ergebnis else { return }
        let weg = Set(b.verschoben.map(\.pfad))
        // Die Auswahl der übrigen (auch ausgeblendeten) Gruppen bleibt, wie der Nutzer sie hatte.
        let vorher = markiert.values.reduce(into: Set<String>()) { $0.formUnion($1) }
        var neu: [Duplikate.Gruppe] = []
        for g in e.gruppen {
            var g = g
            g.dateien.removeAll { weg.contains($0.pfad) }
            if g.dateien.count > 1 { neu.append(g) }
        }
        e.gruppen = Duplikate.nummerieren(neu)
        ergebnis = e
        gruppenNachId = Dictionary(uniqueKeysWithValues: e.gruppen.map { ($0.id, $0) })
        ordnerPaare = DuplikateAnsicht.ordnerPaare(e.gruppen)
        paarFilter = nil
        eingeklappt = []
        markiert = [:]
        for g in e.gruppen {
            let pfade = Set(g.dateien.map(\.pfad)).intersection(vorher)
            // Nie alle Kopien: Ist die behaltene Kopie verschwunden, wird in der Gruppe nichts markiert.
            if !pfade.isEmpty, pfade.count < g.dateien.count { markiert[g.id] = pfade }
        }
    }

    // MARK: Darstellung

    /// Die Gruppen, die gerade sichtbar sind (nach Mindestgröße und gewähltem Ordnerpaar). Größte Ersparnis zuerst.
    var sichtbareGruppen: [Duplikate.Gruppe] {
        guard let e = ergebnis else { return [] }
        return e.gruppen.filter { g in
            g.groesse >= mindestgroesse && (paarFilter.map { DuplikateAnsicht.gruppe(g, trifft: $0) } ?? true)
        }
    }

    /// Zeigt die Einzelgruppen eines Ordnerpaars.
    func zeigeGruppen(von paar: DuplikateAnsicht.OrdnerPaar) {
        paarFilter = paar
        ansicht = .gruppen
    }

    func paarFilterLoeschen() { paarFilter = nil }

    func istEingeklappt(_ gruppe: Int) -> Bool { eingeklappt.contains(gruppe) }
    func einklappenUmschalten(_ gruppe: Int) {
        if eingeklappt.contains(gruppe) { eingeklappt.remove(gruppe) } else { eingeklappt.insert(gruppe) }
    }
    func alleEinklappen() { eingeklappt = Set(sichtbareGruppen.map(\.id)) }
    func alleAusklappen() { eingeklappt = [] }

    /// „Vorschlag übernehmen“: setzt für alle Gruppen die Auswahl „älteste bleibt“ und öffnet die Bestätigung.
    /// Gelöscht wird erst nach „Bestätigen“ dort.
    func vorschlagUebernehmen() {
        standardWaehlen()
        vorbereiten()
    }
}

/// Schalter, den ein Hintergrund-Task regelmäßig liest (thread-sicher).
final class Abbruchzeichen: @unchecked Sendable {
    private let sperre = NSLock()
    private var wert = false
    var gesetzt: Bool { sperre.lock(); defer { sperre.unlock() }; return wert }
    func setzen() { sperre.lock(); wert = true; sperre.unlock() }
}
