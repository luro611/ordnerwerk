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
    private(set) var markierteAnzahl = 0
    private(set) var markierteBytes: Int64 = 0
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
        markierteAnzahl = 0
        markierteBytes = 0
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
        neuZaehlen()
    }

    func nichtsWaehlen() {
        markiert = [:]
        neuZaehlen()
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
        neuZaehlen()
    }

    /// Diese Kopie bleibt, alle anderen der Gruppe werden markiert.
    func nurBehalten(_ gruppe: Int, _ pfad: String) {
        guard let g = gruppenNachId[gruppe], g.dateien.contains(where: { $0.pfad == pfad }) else { return }
        markiert[gruppe] = Set(g.dateien.map(\.pfad).filter { $0 != pfad })
        neuZaehlen()
    }

    private func neuZaehlen() {
        var n = 0
        var b: Int64 = 0
        for (id, pfade) in markiert {
            n += pfade.count
            b += Int64(pfade.count) * (gruppenNachId[id]?.groesse ?? 0)
        }
        markierteAnzahl = n
        markierteBytes = b
    }

    // MARK: In den Papierkorb

    /// Öffnet die Übersicht zur Bestätigung. Nichts wird bewegt.
    func vorbereiten() {
        meldung = nil
        guard let e = ergebnis else { return }
        do {
            let plan = try DuplikatPlan.erstellen(gruppen: e.gruppen, markiert: markiert)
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
        Task { [weak self] in
            let b = await Task.detached(priority: .userInitiated) {
                DuplikatPapierkorb.ausfuehren(plan: plan, bestaetigung: ok)
            }.value
            self?.sperre.freigeben()
            self?.nachPapierkorb(b)
        }
    }

    private func nachPapierkorb(_ b: DuplikatPapierkorb.Ergebnis) {
        bericht = b
        zustand = .fertig
        guard var e = ergebnis else { return }
        let weg = Set(b.verschoben.map(\.pfad))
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
        standardWaehlen()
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
