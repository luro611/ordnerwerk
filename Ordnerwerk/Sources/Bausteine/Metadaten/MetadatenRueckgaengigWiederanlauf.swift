import Foundation
import Darwin

/// Die Schritte zu Tabelle 10.4 (Entwurf, Wiederanlauf mitten im Rückgängig). Jeder Schritt braucht einen ausdrücklichen Aufruf, ordnet vorher
/// **neu** ein (`fuehreAus` übergibt den frischen Befund) und löscht oder überschreibt nie: Dateien gehen nur in den Papierkorb, `W′` nur mit
/// `RENAME_EXCL` auf den Zielnamen, „zurückholen“ nie über eine vorhandene Datei. Geschlossen wird mit `zurueckFertig` (`ok` = zurückgenommen,
/// `nichtBegonnen` = nichts Bleibendes geschehen, Rückgängig kann wiederholt werden).
extension MetadatenWiederanlauf.Werkzeug {
    typealias WA = MetadatenWiederanlauf

    /// Offene Rückgängig-Schritte der Nr, frisch aus dem Journal.
    private func offeneSchritte(_ b: WA.Befund, _ nr: Int) -> [String] {
        guard let j = try? Commander.Journal.lesen(url: b.url) else { return [] }
        return MetadatenRueckgaengig.referenzen(j)[nr]?.offeneSchritte ?? []
    }

    /// Schließt alle offenen Schritte der Nr mit diesem Ergebnis.
    private func schliessen(_ b: WA.Befund, nr: Int, ergebnis: String, w: Commander.JournalSchreiber, stat: Commander.Kennung?) throws {
        for s in offeneSchritte(b, nr).reversed() {
            var z = zeile("zurueckFertig", nr: nr, s)
            z.ergebnis = ergebnis
            z.grund = "wiederanlauf"
            z.stat = stat
            z.extra = ["wiederanlauf": "ja"]
            try w.lose(z)
        }
        try w.abschliessen()
    }

    /// Leere Ablageordner, die ein Absturz vor dem Verschieben hinterlassen hat.
    private func ablageAufraeumen(_ b: WA.Befund, nr: Int) throws {
        guard let j = try? Commander.Journal.lesen(url: b.url) else { return }
        for z in j.zeilen where z.nr == nr {
            if let a = z.pfade?["ablage"] { try MetadatenAblage.aufraeumen(a.eltern, fs: fs) }
        }
    }

    private func angeboten(_ b: WA.Befund, _ a: WA.Aktion) throws -> WA.Datei {
        guard b.angebote.contains(a), let d = b.dateien.first(where: { $0.nr == a.nr }) else {
            throw WA.Fehler.nichtMoeglich("Dieser Schritt ist nicht mehr möglich")
        }
        return d
    }

    private func zielKennungMitVolume(_ d: WA.Datei) -> Commander.Kennung? {
        guard let z = d.rueckZiel, let k = (try? fs.kennung(z)) ?? nil else { return nil }
        return mitVolume(k, z)
    }

    /// Zeile 1 und `rueck.einsetzen` geschehen: nur das Protokoll fehlt.
    func rueckNachtragen(_ b: WA.Befund, nr: Int) throws {
        let d = try angeboten(b, .rueckNachtragen(nr: nr))
        let w = try schreiber(b.url)
        try schliessen(b, nr: nr, ergebnis: "ok", w: w, stat: zielKennungMitVolume(d))
        try leereOrdnerAufraeumen(d)
    }

    /// Nichts Bleibendes geschehen (Zeile 2): den Schritt schließen; Rückgängig kann wiederholt werden.
    func rueckSchliessen(_ b: WA.Befund, nr: Int) throws {
        _ = try angeboten(b, .rueckSchliessen(nr: nr))
        let w = try schreiber(b.url)
        try schliessen(b, nr: nr, ergebnis: "nichtBegonnen", w: w, stat: nil)
        try ablageAufraeumen(b, nr: nr)
    }

    /// Eine Datei (frische Kennung aus der Einordnung) in den Papierkorb, mit `absicht`/`fertig` im Journal.
    private func inDenPapierkorb(_ r: WA.Rest, nr: Int, w: Commander.JournalSchreiber) throws {
        var ablage: Commander.Pfad?
        if MetadatenAblage.noetig(volumes.faehigkeiten(fuer: r.pfad.eltern.text)) {
            do { ablage = try MetadatenAblage.ziel(fuer: r.pfad, lauf: UUID().uuidString, fs: fs) }
            catch let x as Commander.SimulierterAbsturz { throw x }
            catch { throw WA.Fehler.nichtMoeglich("ablage") }
        }
        var a = zeile("absicht", nr: nr, "wiederanlauf.papierkorb")
        a.typ = "wiederanlauf"; a.pfade = ["objekt": r.pfad]; a.stats = ["objekt": mitVolume(r.kennung, r.pfad)]
        a.pfade?["ablage"] = ablage
        try w.fest(a)
        do {
            let ort: Commander.Pfad
            if let ablage {
                try MetadatenAblage.verschieben(r.pfad, nach: ablage, erwartet: r.kennung, fs: fs, volumes: volumes)
                ort = ablage
            } else {
                ort = try CommanderPapierkorb.weglegen(r.pfad, erwartet: r.kennung, fs: fs, volumes: volumes).ort
            }
            var f = zeile("fertig", nr: nr, "wiederanlauf.papierkorb")
            f.papierkorb = ort
            try w.lose(f)
        } catch let x as Commander.SimulierterAbsturz { throw x }
        catch { throw WA.Fehler.nichtMoeglich("papierkorb") }
    }

    /// Zeile 1 (Swap-Weg): unsere Fassung liegt noch unter dem Namen der Sicherung ⇒ in den Papierkorb, dann das Protokoll schließen.
    func rueckDateiInPapierkorb(_ b: WA.Befund, nr: Int) throws {
        let d = try angeboten(b, .rueckDateiInPapierkorb(nr: nr))
        guard let r = d.rueckDatei else { throw WA.Fehler.nichtMoeglich("Die Datei liegt nicht mehr dort") }
        let w = try schreiber(b.url)
        try inDenPapierkorb(r, nr: nr, w: w)
        try MetadatenRueckgaengig.weich { try fs.sync(r.pfad.eltern, voll: true) }
        try schliessen(b, nr: nr, ergebnis: "ok", w: w, stat: zielKennungMitVolume(d))
        try leereOrdnerAufraeumen(d)
    }

    /// Zeile 4: W′ liegt neben dem Ziel, Rückgängig nicht begonnen ⇒ W′ in den Papierkorb, Schritt schließen.
    func rueckResteInPapierkorb(_ b: WA.Befund, nr: Int) throws {
        let d = try angeboten(b, .rueckResteInPapierkorb(nr: nr))
        guard let r = d.reste.first else { throw WA.Fehler.nichtMoeglich("Keine Kopie neben dem Ziel") }
        let w = try schreiber(b.url)
        try inDenPapierkorb(r, nr: nr, w: w)
        try schliessen(b, nr: nr, ergebnis: "nichtBegonnen", w: w, stat: nil)
        try ablageAufraeumen(b, nr: nr)
    }

    /// Zeile 3 (Fenster): W′ auf den Zielnamen setzen. `RENAME_EXCL`: ist der Name inzwischen belegt, geschieht nichts.
    func rueckEinsetzen(_ b: WA.Befund, nr: Int) throws {
        let d = try angeboten(b, .rueckEinsetzen(nr: nr))
        guard let neben = d.reste.first, let ziel = d.rueckZiel else { throw WA.Fehler.nichtMoeglich("Keine Kopie neben dem Ziel") }
        guard try fs.kennung(ziel) == nil else { throw WA.Fehler.nichtMoeglich("Der Zielname ist belegt") }
        guard let pK = try fs.kennung(ziel.eltern), pK.istOrdner else { throw WA.Fehler.nichtMoeglich("Ordner fehlt") }
        let w = try schreiber(b.url)
        var a = zeile("zurueckAbsicht", nr: nr, "rueck.einsetzen")
        a.pfade = ["neben": neben.pfad, "ziel": ziel]
        a.grund = "wiederanlauf"
        try w.fest(a)
        let v = volumes.faehigkeiten(fuer: ziel.eltern.text)
        try fs.umbenennen(von: neben.pfad, nach: ziel, modus: CommanderPapierkorb.modus(v), elternVon: pK, elternNach: pK)
        try MetadatenRueckgaengig.weich { try fs.sync(ziel.eltern, voll: true) }
        var neuD = d; neuD.rueckZiel = ziel
        try schliessen(b, nr: nr, ergebnis: "ok", w: w, stat: zielKennungMitVolume(neuD))
    }

    /// Fenster (und neue Begleitdatei im Papierkorb): unsere Fassung aus dem Papierkorb an den Zielnamen zurückholen. **Überschreibt nie.**
    /// Danach ordnet der Wiederanlauf neu ein (Ziel ist wieder unsere Datei: W′ in den Papierkorb bzw. Schritt schließen).
    func rueckAusPapierkorbHolen(_ b: WA.Befund, nr: Int) throws {
        let d = try angeboten(b, .rueckAusPapierkorbHolen(nr: nr))
        guard let pk = d.rueckPapierkorb, let ziel = d.rueckZiel else { throw WA.Fehler.nichtMoeglich("Nicht im Papierkorb gefunden") }
        let w = try schreiber(b.url)
        var a = zeile("absicht", nr: nr, "wiederanlauf.holen")
        a.typ = "wiederanlauf"; a.pfade = ["von": pk.pfad, "nach": ziel]; a.stats = ["objekt": mitVolume(pk.kennung, ziel)]
        try w.fest(a)
        do { try CommanderPapierkorb.zurueckholen(von: pk.pfad, nach: ziel, erwartet: pk.kennung, fs: fs, volumes: volumes) }
        catch let x as Commander.SimulierterAbsturz { throw x }
        catch CommanderPapierkorb.Fehler.zielBelegt { throw WA.Fehler.nichtMoeglich("Der Zielname ist belegt") }
        catch { throw WA.Fehler.nichtMoeglich("zurückholen") }
        try MetadatenRueckgaengig.weich { try fs.sync(ziel.eltern, voll: true) }
        var f = zeile("fertig", nr: nr, "wiederanlauf.holen")
        f.pfade = ["ziel": ziel]
        try w.lose(f)
        try MetadatenAblage.aufraeumen(pk.pfad.eltern, fs: fs)
        try w.abschliessen()
    }
}
