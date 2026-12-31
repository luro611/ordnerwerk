import Foundation
import AppKit
import Observation

/// Rückfrage „Programm oder Skript wirklich öffnen?“ (Entwurf 1.1, F4). Enter und Leertaste wirken erst nach 400 ms (10.9).
@MainActor @Observable
final class CommanderOeffnenFrage: Identifiable {
    let id = UUID()
    let name: String
    let pfad: String
    let art: Commander.OeffnenArt
    var freigegeben = false
    init(name: String, pfad: String, art: Commander.OeffnenArt) { self.name = name; self.pfad = pfad; self.art = art }
}

/// Info-Blatt zu einem Eintrag; bei Ordnern mit Ordnergröße (abbrechbar).
@MainActor @Observable
final class CommanderInfoAnfrage: Identifiable {
    let id = UUID()
    let daten: Commander.InfoDaten
    var groesse: Commander.GroessenErgebnis?
    var rechnet = false
    @ObservationIgnored var abbruch = Abbruchzeichen()
    @ObservationIgnored var aufgabe: Task<Void, Never>?
    init(daten: Commander.InfoDaten) { self.daten = daten }
}

/// Schritt 8: Ansehen (F3, ⌘Y), Öffnen (F4, Enter auf Dateien), Info, Im Finder zeigen, Pfad kopieren, F-Leiste.
/// Nichts davon verändert Dateien.
extension CommanderSteuerung {

    /// Eintrag unter dem Cursor (nie „..“) samt vollem Pfad.
    private func eintragUnterCursor(_ p: CommanderPanel, zeile: Int? = nil) -> (eintrag: Commander.Eintrag, pfad: String)? {
        guard p.zustand == .fertig, !p.pfad.isEmpty, let e = p.eintrag(zeile: zeile ?? p.cursor) else { return nil }
        return (e, (p.pfad == "/" ? "" : p.pfad) + "/" + e.name)
    }

    /// Eine Aktion, die ein Blatt braucht, läuft nur, wenn keines offen ist und kein Lauf arbeitet.
    var blattOffen: Bool { anfrage != nil || lauf.aktiv || oeffnenFrage != nil || info != nil || musterDialog != nil || suche != nil || pruefsummen != nil || metadatenAuftrag != nil }

    /// Enter auf dieser Zeile öffnet statt zu betreten: Dateien, Pakete, Sonderdateien, Links auf Dateien.
    func oeffnetAlsDatei(_ p: CommanderPanel, zeile: Int) -> Bool {
        guard let e = p.eintrag(zeile: zeile) else { return false }
        switch e.art {
        case .datei, .sonstiges: return true
        case .ordner: return e.istPaket
        case .symlink:
            var s = stat()
            let voll = (p.pfad == "/" ? "" : p.pfad) + "/" + e.name
            return !(stat(voll, &s) == 0 && s.st_mode & S_IFMT == S_IFDIR)
        }
    }

    // MARK: Öffnen (F4)

    /// Öffnet den Eintrag unter dem Cursor mit der Standard-App. Programme und Skripte fragen vorher (Standard: Abbrechen).
    func oeffnen(von seite: CommanderPanel.Seite? = nil, zeile: Int? = nil) {
        guard !blattOffen, let (e, pfad) = eintragUnterCursor(panel(seite ?? aktiv), zeile: zeile) else { return }
        bericht = nil
        hinweisText = nil
        let art = Commander.Oeffnen.einstufen(pfad: pfad)
        switch art {
        case .ordner, .normal: starteOeffnen(pfad)
        case .programm, .skript:
            let f = CommanderOeffnenFrage(name: e.name, pfad: pfad, art: art)
            oeffnenFrage = f
            Task { [weak f] in
                try? await Task.sleep(for: .milliseconds(400))
                f?.freigegeben = true
            }
        case .nichtOeffenbar: hinweisText = tr("cmd.open.nicht")
        }
    }

    private func starteOeffnen(_ pfad: String) {
        if !oeffner.oeffne(pfad) { hinweisText = tr("cmd.open.fehler") }
    }

    /// „Trotzdem öffnen“ in der Rückfrage. Wirkt erst, wenn die Rückfrage 400 ms offen war.
    func oeffnenBestaetigen() {
        guard let f = oeffnenFrage, f.freigegeben else { return }
        oeffnenFrage = nil
        starteOeffnen(f.pfad)
        fokusZurueck()
    }

    func oeffnenAbbrechen() {
        oeffnenFrage = nil
        fokusZurueck()
    }

    // MARK: Ansehen (F3, ⌘Y)

    /// Dateien: Schnellansicht (Quick Look). Ordner, Pakete und Sonderdateien: Info mit berechneter Größe.
    func ansehen(von seite: CommanderPanel.Seite? = nil) {
        guard !blattOffen, let (e, _) = eintragUnterCursor(panel(seite ?? aktiv)) else { return }
        if e.istOrdner || e.istPaket || e.art == .sonstiges || e.art == .ordner { infoOeffnen(von: seite, groesseStarten: true) }
        else { schnellblickUmschalten() }
    }

    /// Die URL, die die Schnellansicht zeigt: der Eintrag unter dem Cursor des aktiven Panels (nur Dateien und Links).
    func schnellblickURL() -> URL? {
        guard let (e, pfad) = eintragUnterCursor(aktivesPanel), e.art == .datei || e.art == .symlink || e.istPaket else { return nil }
        return URL(fileURLWithPath: pfad, isDirectory: e.istPaket)
    }

    /// ⌥⌘Y: öffnet das Betrachter-Fenster (folgt danach dem Cursor des aktiven Panels). Nur lesen.
    func betrachterOeffnen(von seite: CommanderPanel.Seite? = nil) {
        if let seite { aktiviere(seite) }
        BetrachterModell.fenster.oeffnen(self)
        betrachterFenster?()
    }

    // MARK: Info und Ordnergröße

    func infoOeffnen(von seite: CommanderPanel.Seite? = nil, groesseStarten: Bool = false) {
        guard !blattOffen, let (_, pfad) = eintragUnterCursor(panel(seite ?? aktiv)) else { return }
        guard let d = Commander.Info.lese(pfad: pfad) else { hinweisText = tr("cmd.open.nicht"); return }
        bericht = nil
        info = CommanderInfoAnfrage(daten: d)
        if groesseStarten && d.art == .ordner { groesseBerechnen() }
    }

    /// Berechnet die Größe des Ordners im Info-Blatt im Hintergrund. Abbrechbar; das Ergebnis eines Abbruchs ist ein Zwischenstand.
    func groesseBerechnen() {
        guard let i = info, i.daten.art == .ordner, !i.rechnet else { return }
        i.rechnet = true
        i.groesse = nil
        let zeichen = Abbruchzeichen()
        i.abbruch = zeichen
        let pfad = i.daten.pfad
        i.aufgabe = Task {
            let r = await Task.detached(priority: .userInitiated) {
                Commander.Groesse.berechne(pfad, abbruch: { zeichen.gesetzt }, fortschritt: { z in
                    Task { @MainActor in if i.rechnet, i.abbruch === zeichen { i.groesse = z } }
                })
            }.value
            guard i.abbruch === zeichen else { return }
            i.groesse = r
            i.rechnet = false
        }
    }

    func groesseAbbrechen() { info?.abbruch.setzen() }

    func infoSchliessen() {
        info?.abbruch.setzen()
        info?.aufgabe?.cancel()
        info = nil
        fokusZurueck()
    }

    // MARK: Kontextmenü: Im Finder zeigen, Pfad kopieren

    private func pfadeFuerAktion(_ seite: CommanderPanel.Seite?) -> [String] {
        quellenFuerAktion(in: panel(seite ?? aktiv)).map { $0.pfad.text }
    }

    func imFinderZeigen(von seite: CommanderPanel.Seite? = nil) {
        let p = pfadeFuerAktion(seite)
        if !p.isEmpty { oeffner.zeigeImFinder(p) }
    }

    /// Gibt die markierten Einträge (sonst den unter dem Cursor) an die Seite „Komprimieren“ weiter und wechselt dorthin.
    /// Gepackt wird erst dort, mit Vorschau und Rückfrage. Nie, solange hier etwas läuft: Der Seitenwechsel nähme
    /// Fortschritt, Ergebnis und Rückgängig mit.
    func komprimierenOeffnen(von seite: CommanderPanel.Seite? = nil) {
        guard !beschaeftigt else { hinweisText = tr("cmd.komprimieren.busy"); return }
        let q = quellenFuerAktion(in: panel(seite ?? aktiv))
        guard !q.isEmpty else { return }
        // „Komprimieren“ arbeitet mit Textpfaden: Ein Name, der kein gültiges UTF-8 ist, käme verfälscht an.
        guard q.allSatisfy({ String(bytes: $0.pfad.bytes, encoding: .utf8) != nil }) else { hinweisText = tr("cmd.komprimieren.name"); return }
        if !anKomprimieren(q.map { URL(fileURLWithPath: $0.pfad.text) }) { hinweisText = tr("cmd.komprimieren.busy") }
    }

    /// Gibt die markierten Dateien (sonst die unter dem Cursor) an das Blatt „Metadaten bearbeiten“. Geschrieben wird erst
    /// dort, nach Vorschau und Bestätigung. Ordner und Pakete werden nicht mitgenommen (kein Durchsuchen).
    func metadatenOeffnen(von seite: CommanderPanel.Seite? = nil) {
        guard !beschaeftigt, !verlaufOffen, !wiederanlaufOffen, !detailsOffen else { return }   // nie zwei Blätter zugleich
        let von = panel(seite ?? aktiv)
        guard von.zustand == .fertig, !von.pfad.isEmpty else { return }
        let q = quellenFuerAktion(in: von)
        guard !q.isEmpty else { return }
        guard q.allSatisfy({ String(bytes: $0.pfad.bytes, encoding: .utf8) != nil }) else { hinweisText = tr("cmd.metadaten.name"); return }
        let urls = q.map { URL(fileURLWithPath: $0.pfad.text) }.filter {
            var ordner: ObjCBool = false
            // Eine Verknüpfung, die ins Leere zeigt, bleibt dabei: die Vorschau sagt, warum sie übersprungen wird.
            return !(FileManager.default.fileExists(atPath: $0.path, isDirectory: &ordner) && ordner.boolValue)
        }
        guard !urls.isEmpty else { hinweisText = tr("cmd.metadaten.nurOrdner"); return }
        hinweisText = urls.count < q.count ? tr("cmd.metadaten.ohneOrdner") : nil
        metadatenAuftrag = MetadatenAuftrag(urls: urls)
    }

    private var beschaeftigt: Bool { blattOffen || rueckgaengigLaeuft || vergleichLaeuft }

    /// Ist der Knopf „Komprimieren“ der Leiste unten bedienbar?
    var kannKomprimieren: Bool {
        let p = aktivesPanel
        _ = p.cursorStand
        return !beschaeftigt && p.zustand == .fertig && !pfadeFuerAktion(nil).isEmpty
    }

    func pfadKopieren(von seite: CommanderPanel.Seite? = nil) {
        let p = pfadeFuerAktion(seite)
        if !p.isEmpty { oeffner.kopiere(text: p.joined(separator: "\n")) }
    }

    /// „Terminal hier öffnen“: steht der Cursor auf einem Ordner (ohne Markierung), dieser Ordner, sonst der Ordner des Panels.
    /// Pakete (.app) zählen als Datei. Verändert nichts.
    func terminalZiel(von seite: CommanderPanel.Seite? = nil) -> String? {
        let p = panel(seite ?? aktiv)
        guard !p.pfad.isEmpty, p.zustand == .fertig else { return nil }
        if p.markierte.isEmpty, let (e, pfad) = eintragUnterCursor(p), e.art == .ordner, !e.istPaket { return pfad }
        return p.pfad
    }

    func terminalHierOeffnen(von seite: CommanderPanel.Seite? = nil) {
        if let z = terminalZiel(von: seite) { oeffner.oeffneTerminal(in: z) }
    }

    // MARK: Kontextmenü und F-Leiste

    /// Menüpunkte für die angeklickte Zeile (Rechtsklick).
    func kontextPunkte(seite: CommanderPanel.Seite, zeile: Int) -> [CommanderKontextmenue.Punkt] {
        let p = panel(seite)
        let andere = seite == .links ? rechts : links
        guard let z = p.zeile(zeile) else { return [] }
        let papierkorb = z.eintrag.map { _ in
            CommanderSchutz.einstufenEintrag((p.pfad == "/" ? "" : p.pfad) + "/" + (z.eintrag?.name ?? ""), umgebung: umgebungQuelle()).imPapierkorb
        } ?? false
        return CommanderKontextmenue.punkte(zeile: z, imPapierkorb: papierkorb, hatAnderesPanel: !andere.pfad.isEmpty,
                                            nurLesen: p.volume?.nurLesen == true || p.einstufung?.systembereich == true
                                                || p.einstufung?.grund == .paket)
    }

    /// Vor dem Kontextmenü: Gehört die Zeile nicht zur Markierung, wird die Markierung aufgehoben, damit das Menü auf genau
    /// das wirkt, was angeklickt wurde.
    func vorKontextmenue(seite: CommanderPanel.Seite, zeile: Int) {
        aktiviere(seite)
        let p = panel(seite)
        if let e = p.eintrag(zeile: zeile), !p.istMarkiert(e), p.markAnzahl > 0 { p.keineMarkierung() }
        if p.eintrag(zeile: zeile) == nil, p.markAnzahl > 0 { p.keineMarkierung() }
        if zeile != p.cursor { p.cursor = zeile }
    }

    /// Ist die Zelle der F-Leiste gerade bedienbar? (Grau, wenn nicht; der Klick tut dann nichts.)
    func istMoeglich(_ t: CommanderFTaste) -> Bool {
        let p = aktivesPanel
        _ = p.cursorStand; _ = anderesPanel.zustand
        let bereit = p.zustand == .fertig && !p.pfad.isEmpty
        if lauf.aktiv || anfrage != nil || oeffnenFrage != nil || info != nil { return false }
        switch t {
        case .f2: return bereit && p.eintrag(zeile: p.cursor) != nil
        case .f3, .f4: return bereit && p.eintrag(zeile: p.cursor) != nil
        case .f5, .f6, .f8: return bereit && (!p.markierte.isEmpty || p.eintrag(zeile: p.cursor) != nil) && (t == .f8 || !anderesPanel.pfad.isEmpty)
        case .f7: return bereit
        case .f9: return !vergleichLaeuft && bereit && !anderesPanel.pfad.isEmpty
        case .f10: return letzteAktion != nil && !rueckgaengigLaeuft
        }
    }
}
