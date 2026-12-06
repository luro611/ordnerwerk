import Foundation
import Observation

/// Zustand eines Panels: Ort, Liste, Cursor, Markierung, Historie. Nur Lesen und Anzeigen.
/// Die großen Arrays sind nicht beobachtet; die Ansicht lädt neu, wenn `stand` oder `markStand` steigt.
@MainActor @Observable
final class CommanderPanel {
    enum Seite: String, Sendable { case links, rechts }
    enum Ladezustand: Equatable {
        case leer, liest, fertig
        case keinZugriff
        case fehler(String)
    }

    let seite: Seite
    private(set) var pfad = ""
    private(set) var zustand: Ladezustand = .leer
    private(set) var sortierung = Commander.Sortierung()
    private(set) var versteckte = false
    /// Steigt, wenn sich die Zeilenliste ändert.
    private(set) var stand = 0
    /// Steigt, wenn sich Markierung oder Anzeige-Zustand ändert (ohne neue Liste).
    private(set) var markStand = 0
    private(set) var historie = CommanderHistorie()
    private(set) var einstufung: CommanderSchutz.Einstufung?
    private(set) var volume: VolumeFaehigkeiten?
    private(set) var freierPlatz: Int64?
    private(set) var markAnzahl = 0
    private(set) var markBytes: Int64 = 0
    private(set) var eintragsAnzahl = 0
    /// Kurze Meldung (z. B. „Ordner nicht gefunden“), bis zur nächsten Aktion.
    private(set) var meldung: Meldung?
    enum Meldung: Equatable { case nichtGefunden, keinOrdner }

    @ObservationIgnored private(set) var alle: [Commander.Eintrag] = []
    @ObservationIgnored private(set) var reihenfolge: [Int] = []
    @ObservationIgnored private(set) var markierung = Commander.Markierung()
    /// Cursor als Zeilenindex (0 = „..“ falls vorhanden). Die Tabelle ist die Quelle der Wahrheit.
    @ObservationIgnored var cursor = 0 {
        didSet { if cursor != oldValue { cursorStand &+= 1 } }
    }
    /// Zählt Cursorwechsel; nur die F-Leiste liest ihn, damit sie ihre Tasten neu bewertet (der Cursor selbst bleibt unbeobachtet, 4.2).
    private(set) var cursorStand = 0
    @ObservationIgnored private var bereichAnker: Int?
    @ObservationIgnored private var bereichBasis: Commander.Markierung?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var aufgabe: Task<Void, Never>?
    @ObservationIgnored private let volumes: VolumeAuskunft
    @ObservationIgnored private let umgebung: () -> CommanderSchutz.Umgebung
    /// Wird nach jedem abgeschlossenen Laden gerufen (z. B. zum Speichern der Orte).
    @ObservationIgnored var nachLaden: (() -> Void)?

    init(seite: Seite, volumes: VolumeAuskunft = SystemVolumeAuskunft(),
         umgebung: @escaping () -> CommanderSchutz.Umgebung = { CommanderSchutz.Umgebung.system() }) {
        self.seite = seite
        self.volumes = volumes
        self.umgebung = umgebung
    }

    // MARK: Zeilen

    var hatHoch: Bool { !pfad.isEmpty && pfad != "/" }
    var zeilenAnzahl: Int { (hatHoch ? 1 : 0) + reihenfolge.count }

    func zeile(_ i: Int) -> Commander.Zeile? {
        if hatHoch { if i == 0 { return .hoch }; return eintrag(i - 1).map { .eintrag($0) } }
        return eintrag(i).map { .eintrag($0) }
    }
    private func eintrag(_ k: Int) -> Commander.Eintrag? { reihenfolge.indices.contains(k) ? alle[reihenfolge[k]] : nil }

    /// Alle sichtbaren Einträge in Anzeigereihenfolge (ohne „..“).
    var sichtbar: LazyMapSequence<[Int], Commander.Eintrag> { reihenfolge.lazy.map { [alle] in alle[$0] } }

    func eintrag(zeile i: Int) -> Commander.Eintrag? { zeile(i)?.eintrag }
    func istMarkiert(_ e: Commander.Eintrag) -> Bool { markierung.istMarkiert(e) }
    var markierte: [Commander.Eintrag] { markierung.markierte(in: sichtbar) }
    /// Zeile mit diesem Rohnamen (oder `nil`).
    func zeile(fuerName bytes: [UInt8]) -> Int? {
        guard let k = reihenfolge.firstIndex(where: { alle[$0].bytes == bytes }) else { return nil }
        return k + (hatHoch ? 1 : 0)
    }

    // MARK: Navigation

    /// Geht in einen Ordner. `cursorAuf`: Name, auf dem der Cursor landen soll (z. B. der Ordner, aus dem man kam).
    func gehe(zu eingabe: String, cursorAuf: [UInt8]? = nil, inHistorie: Bool = true) {
        let ziel = Self.aufloesen(eingabe, relativZu: pfad)
        lade(ziel, cursorAuf: cursorAuf, historie: inHistorie)
    }

    func hoch() {
        guard hatHoch else { return }
        let (eltern, name) = CommanderSchutz.teilen(pfad)
        lade(eltern, cursorAuf: name.map { Commander.rohbytes($0) }, historie: true)
    }

    func betrete(zeile i: Int, auchPaket: Bool = false) {
        guard let z = zeile(i) else { return }
        switch z {
        case .hoch: hoch()
        case .eintrag(let e):
            let voll = (pfad == "/" ? "" : pfad) + "/" + e.name
            switch e.art {
            case .ordner:
                // Ein Paket ist ein Eintrag, kein Ordner: Enter betritt es nicht, nur ⌘↓ (3.4).
                if e.istPaket && !auchPaket { return }
                lade(CommanderSchutz.kanonisieren(voll), cursorAuf: nil, historie: true)
            case .symlink:
                // Link auf einen Ordner: dem Link folgen und den aufgelösten Pfad zeigen (nur Ansicht).
                var s = stat()
                if stat(voll, &s) == 0, s.st_mode & S_IFMT == S_IFDIR { lade(CommanderSchutz.kanonisieren(voll), cursorAuf: nil, historie: true) }
            default: break   // Dateien öffnen kommt in einem späteren Schritt.
            }
        }
    }

    /// ⌘↓: betritt auch Pakete (Inneres nur lesbar).
    func betreteAuchPaket(zeile i: Int) { betrete(zeile: i, auchPaket: true) }

    func zurueck() { if let p = historieSchritt({ $0.zurueck() }) { lade(p, cursorAuf: nil, historie: false) } }
    func vor() { if let p = historieSchritt({ $0.vor() }) { lade(p, cursorAuf: nil, historie: false) } }
    private func historieSchritt(_ f: (inout CommanderHistorie) -> String?) -> String? { f(&historie) }

    func neuLesen() { lade(pfad, cursorAuf: aktuellerName, historie: false, behalteMarkierung: true) }
    /// Liest neu und setzt den Cursor auf den Eintrag mit diesem Namen (nach Umbenennen und Ordner anlegen).
    func neuLesen(cursorAuf name: [UInt8]?) { lade(pfad, cursorAuf: name, historie: false, behalteMarkierung: true) }

    /// Ersetzt die Markierung durch genau die sichtbaren Einträge mit diesen Namen (Vergleichen, F9).
    func setzeMarkierung(namen: Set<[UInt8]>) {
        markierung.alleLoeschen()
        for e in sichtbar where namen.contains(e.bytes) { markierung.setze(e, markiert: true) }
        bereichAnker = nil; bereichBasis = nil
        aktualisiereSumme()
    }

    private var aktuellerName: [UInt8]? { eintrag(zeile: cursor)?.bytes }

    func setzeSortierung(_ s: Commander.Sortierung) {
        guard s != sortierung else { return }
        sortierung = s
        neuAufbereiten()
    }
    func sortiere(nach spalte: Commander.Spalte) {
        var s = sortierung
        if s.spalte == spalte { s.aufsteigend.toggle() } else { s.spalte = spalte; s.aufsteigend = true }
        setzeSortierung(s)
    }
    func setzeVersteckte(_ an: Bool) {
        guard an != versteckte else { return }
        versteckte = an
        neuAufbereiten()
    }

    /// Stellt gespeicherte Einstellungen wieder her, ohne zu laden.
    func stelleWiederHer(sortierung s: Commander.Sortierung, versteckte v: Bool) { sortierung = s; versteckte = v }

    // MARK: Laden (im Hintergrund)

    /// `~`, relative Pfade und `..` auflösen.
    static func aufloesen(_ eingabe: String, relativZu basis: String) -> String {
        var t = eingabe.trimmingCharacters(in: .whitespacesAndNewlines)
        if t == "~" || t.hasPrefix("~/") { t = NSHomeDirectory() + t.dropFirst() }
        if !t.hasPrefix("/") { t = (basis.isEmpty ? NSHomeDirectory() : basis) + "/" + t }
        return CommanderSchutz.kanonisieren(t)
    }

    private struct Geladen: Sendable {
        var pfad: String
        var alle: [Commander.Eintrag]
        var reihenfolge: [Int]
        var einstufung: CommanderSchutz.Einstufung
        var volume: VolumeFaehigkeiten
        var frei: Int64?
    }

    private func lade(_ ziel: String, cursorAuf: [UInt8]?, historie inHistorie: Bool, behalteMarkierung: Bool = false) {
        generation += 1
        let meine = generation
        aufgabe?.cancel()
        meldung = nil
        if ziel != pfad || zustand != .fertig { zustand = .liest; markStand += 1 }
        let sort = sortierung, versteckt = versteckte
        let volumes = self.volumes, umgebung = self.umgebung()
        let alterPfad = pfad
        aufgabe = Task { [weak self] in
            // `Task.detached` erbt den Abbruch nicht: weiterreichen, damit ein überholtes Lesen (100.000 Einträge) sofort endet.
            let innen = Task.detached(priority: .userInitiated) { () -> Result<Geladen, Commander.LeseFehler> in
                do {
                    let mounts = volumes.mountpunkte()
                    let r = try CommanderVerzeichnis.lese(ziel, mountpunkte: mounts)
                    let reihenfolge = Commander.aufbereiten(r.eintraege, sortierung: sort, versteckte: versteckt)
                    try Task.checkCancellation()
                    let v = volumes.faehigkeiten(fuer: ziel)
                    let frei = (try? URL(fileURLWithPath: ziel).resourceValues(forKeys: [.volumeAvailableCapacityKey]))?
                        .volumeAvailableCapacity.map(Int64.init)
                    return .success(Geladen(pfad: ziel, alle: r.eintraege, reihenfolge: reihenfolge,
                                            einstufung: CommanderSchutz.einstufenZielordner(ziel, umgebung: umgebung),
                                            volume: v, frei: frei))
                } catch let f as Commander.LeseFehler { return .failure(f) }
                catch { return .failure(.abgebrochen) }
            }
            let ergebnis = await withTaskCancellationHandler { await innen.value } onCancel: { innen.cancel() }
            guard let self, self.generation == meine else { return }
            switch ergebnis {
            case .success(let g):
                self.uebernehme(g, cursorAuf: cursorAuf, historie: inHistorie, behalteMarkierung: behalteMarkierung && g.pfad == alterPfad)
            case .failure(let f):
                self.fehlgeschlagen(f, ziel: ziel, alterPfad: alterPfad)
            }
            self.nachLaden?()
        }
    }

    private func uebernehme(_ g: Geladen, cursorAuf: [UInt8]?, historie inHistorie: Bool, behalteMarkierung: Bool) {
        let ortWechsel = g.pfad != pfad
        pfad = g.pfad
        alle = g.alle
        reihenfolge = g.reihenfolge
        einstufung = g.einstufung
        volume = g.volume
        freierPlatz = g.frei
        zustand = .fertig
        eintragsAnzahl = g.reihenfolge.count
        if inHistorie { historie.besuche(g.pfad) }
        if ortWechsel || !behalteMarkierung { markierung.alleLoeschen() }
        markierung.bereinigen(sichtbar: sichtbar)
        bereichAnker = nil; bereichBasis = nil
        aktualisiereSumme()
        if let n = cursorAuf, let z = zeile(fuerName: n) { cursor = z }
        else if ortWechsel { cursor = 0 }
        cursor = min(max(0, cursor), max(0, zeilenAnzahl - 1))
        stand += 1
    }

    private func fehlgeschlagen(_ f: Commander.LeseFehler, ziel: String, alterPfad: String) {
        switch f {
        case .keinZugriff:
            // Das Panel zeigt den Ort mit der Hinweiskarte; die Liste ist leer.
            pfad = ziel; alle = []; reihenfolge = []; eintragsAnzahl = 0
            einstufung = nil; volume = nil; freierPlatz = nil
            markierung.alleLoeschen(); aktualisiereSumme()
            zustand = .keinZugriff
            historie.besuche(ziel)
            cursor = 0
            stand += 1
        case .nichtGefunden, .keinOrdner:
            historie.entferne(ziel)
            zustand = alterPfad.isEmpty ? .leer : .fertig
            if alterPfad.isEmpty { gehe(zu: NSHomeDirectory()); return }
            meldung = f == .nichtGefunden ? .nichtGefunden : .keinOrdner
            // War es der aktuelle Ordner (verschwunden), eine Stufe höher gehen.
            if ziel == alterPfad { hoch() }
            markStand += 1
        case .abgebrochen: break
        case .anderer(let code):
            zustand = .fehler(String(cString: strerror(code)))
            markStand += 1
        }
    }

    /// Nur neu sortieren/filtern (Sortierung oder „Versteckte“ geändert), Cursor und Markierungen bleiben dem Namen nach.
    private func neuAufbereiten() {
        guard zustand == .fertig else { markStand += 1; return }
        generation += 1
        let meine = generation
        aufgabe?.cancel()
        let merke = aktuellerName
        let alle = self.alle, sort = sortierung, versteckt = versteckte
        aufgabe = Task { [weak self] in
            let innen = Task.detached(priority: .userInitiated) { Commander.aufbereiten(alle, sortierung: sort, versteckte: versteckt) }
            let r = await withTaskCancellationHandler { await innen.value } onCancel: { innen.cancel() }
            guard let self, self.generation == meine else { return }
            self.reihenfolge = r
            self.eintragsAnzahl = r.count
            self.markierung.bereinigen(sichtbar: self.sichtbar)   // unsichtbar gewordene Markierungen entfallen
            self.bereichAnker = nil; self.bereichBasis = nil
            self.aktualisiereSumme()
            if let n = merke, let z = self.zeile(fuerName: n) { self.cursor = z }
            self.cursor = min(max(0, self.cursor), max(0, self.zeilenAnzahl - 1))
            self.stand += 1
            self.nachLaden?()
        }
    }

    // MARK: Markieren (Schritt 2)

    private func aktualisiereSumme() {
        let s = markierung.summe(in: sichtbar)
        markAnzahl = s.anzahl; markBytes = s.bytes
        markStand += 1
    }

    /// Leertaste: Eintrag unter dem Cursor markieren/aufheben, Cursor eine Zeile weiter. „..“ ist nie markierbar.
    @discardableResult
    func umschaltenUndWeiter() -> Int {
        if let e = eintrag(zeile: cursor) { markierung.umschalten(e); aktualisiereSumme() }
        bereichAnker = nil; bereichBasis = nil
        cursor = min(cursor + 1, max(0, zeilenAnzahl - 1))
        markStand += 1   // die Tabelle übernimmt den neuen Cursor (auch auf „..“, wo sich keine Markierung ändert)
        return cursor
    }

    func umschalten(zeile i: Int) {
        if let e = eintrag(zeile: i) { markierung.umschalten(e); aktualisiereSumme() }
    }

    func markiereAlle() { markierung.alle(sichtbar); aktualisiereSumme() }
    func markierungUmkehren() { markierung.umkehren(sichtbar); aktualisiereSumme() }
    func keineMarkierung() { markierung.alleLoeschen(); aktualisiereSumme() }
    func nachMuster(_ muster: String, markieren: Bool) { markierung.nachMuster(muster, markieren: markieren, in: sichtbar); aktualisiereSumme() }

    /// Umschalt+Pfeil oder Umschalt-Klick: Bereich vom Anker bis `ende` markieren (schrumpft beim Zurückgehen).
    func bereich(bis ende: Int) {
        let anker = bereichAnker ?? cursor
        if bereichAnker == nil { bereichAnker = anker; bereichBasis = markierung }
        markierung = bereichBasis ?? markierung
        let von = min(anker, ende), bis = max(anker, ende)
        for i in von...bis { if let e = eintrag(zeile: i) { markierung.setze(e, markiert: true) } }
        aktualisiereSumme()
    }

    func endeBereich() { bereichAnker = nil; bereichBasis = nil }

    /// Zeigt die Tabelle neu (z. B. wenn das aktive Panel wechselt).
    func anzeigeNeu() { markStand += 1 }

    // MARK: Anzeige-Hinweise

    var zugriffVerweigert: Bool { zustand == .keinZugriff }
}
