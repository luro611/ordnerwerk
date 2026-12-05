import Foundation
import Darwin

/// Papierkorb- und Rückhol-Primitive (ENTWURF 10.1, 10.2, 10.6, 10.10, 10.15 O3). **Nie endgültig löschen:** alles, was
/// weg soll, geht über `trashItem`, der Ort (`resultingItemURL`) wird geprüft und festgehalten, Rückholen überschreibt nie.
enum CommanderPapierkorb {
    struct Weggelegt: Sendable, Equatable {
        var ort: Commander.Pfad
        var kennung: Commander.Kennung
    }

    enum Fehler: Error, Equatable, Sendable {
        case keinPapierkorb              // Volume ohne Papierkorb: verweigern, nie auf Löschen ausweichen
        case quelleGeaendert             // Eintrag ist nicht mehr, was der Plan sagt
        case ergebnisUnklar              // `trashItem` lief, die Datei im Papierkorb ist aber nicht zu bestätigen
        case zielBelegt
        case zielOrdnerFehlt
        case nichtAuffindbar
        case nichtEindeutig
        case verweigert(Int32)
    }

    enum Suche: Equatable, Sendable {
        case gefunden(Commander.Pfad)
        case nichtGefunden
        case nichtEindeutig
    }

    /// Hat das Volume des Eintrags einen Papierkorb (10.6: Quellvolume, nicht Zielvolume) und ist es beschreibbar?
    static func moeglich(fuer eintrag: Commander.Pfad, volumes: VolumeAuskunft) -> Bool {
        let v = volumes.faehigkeiten(fuer: eintrag.eltern.text)
        return v.papierkorb == .ja && !v.nurLesen
    }

    static func modus(_ v: VolumeFaehigkeiten) -> Commander.Umbenennen { v.renameExcl ? .exklusiv : .pruefenDann }

    /// Legt einen Eintrag in den Papierkorb. Prüft vorher die Identität (der Aufruf ist pfadbasiert) und danach, dass die Datei
    /// im Papierkorb wirklich da ist. Der Aufrufer schreibt **vorher** die Absicht ins Journal.
    static func weglegen(_ p: Commander.Pfad, erwartet: Commander.Kennung, fs: CommanderDateisystem,
                         volumes: VolumeAuskunft) throws -> Weggelegt {
        let v = volumes.faehigkeiten(fuer: p.eltern.text)
        guard v.papierkorb == .ja, !v.nurLesen else { throw Fehler.keinPapierkorb }
        guard let jetzt = try fs.kennung(p), jetzt.gleich(wie: erwartet, inodeZaehlt: true) else { throw Fehler.quelleGeaendert }
        let ort: Commander.Pfad
        do { ort = try fs.papierkorb(p) }
        catch let e as Commander.DateiFehler {
            if case .sys(let c) = e { throw Fehler.verweigert(c) }
            throw Fehler.ergebnisUnklar     // kein `resultingItemURL`: der Eintrag ist womöglich schon weg
        }
        // Verifikation: dort liegt das Objekt. Ohne dauerhafte IDs zählen Art, Größe und Zeit statt der Inode (O3).
        // Fable-Befund 1: Ab hier ist der Eintrag weggelegt. Lässt sich der Ort nicht lesen (z. B. `EPERM`/`EACCES` am Papierkorb,
        // `EIO`), darf das **nicht** als „nichts geschehen“ nach oben gehen: sonst verwirft Ersetzen die neue Fassung, obwohl
        // die alte schon im Papierkorb liegt. Jeder Fehler nach dem Weglegen heißt „Ergebnis unklar“.
        let dort: Commander.Kennung?
        do { dort = try fs.kennung(ort) }
        catch let a as Commander.SimulierterAbsturz { throw a }
        catch { throw Fehler.ergebnisUnklar }
        guard let dort, dort.gleich(wie: erwartet, inodeZaehlt: v.dauerhafteIDs) else { throw Fehler.ergebnisUnklar }
        return Weggelegt(ort: ort, kennung: dort)
    }

    /// Sucht einen Eintrag im Papierkorb seines Volumes: erst der gemerkte Ort, dann über die Inode (`rename` ändert sie nicht).
    /// Ohne dauerhafte IDs nur ein **eindeutiger** Treffer nach Art, Größe, Zeit und Namensanfang (10.15 O3).
    static func suchen(kennung k: Commander.Kennung, name: [UInt8], gemerkt: Commander.Pfad?, aufVolume pfad: Commander.Pfad,
                       dauerhafteIDs: Bool, fs: CommanderDateisystem) -> Suche {
        if let g = gemerkt, let d = try? fs.kennung(g), d.gleich(wie: k, inodeZaehlt: dauerhafteIDs) { return .gefunden(g) }
        guard let t = fs.papierkorbOrdner(fuer: pfad), let eintraege = try? fs.eintraege(in: t) else { return .nichtGefunden }
        // Opus-Befund f: Das Laufwerk heißt heute anders (anderer Einhängename), der gemerkte Ort stimmt nicht mehr. Dann gilt
        // derselbe Dateiname im heutigen Papierkorb, aber nur, wenn die Identität passt (nie ein Raten nach dem Namen allein).
        if let g = gemerkt, !g.name.isEmpty {
            let kandidat = t.anhaengen(g.name)
            if kandidat != g, let d = try? fs.kennung(kandidat), d.gleich(wie: k, inodeZaehlt: dauerhafteIDs) { return .gefunden(kandidat) }
        }
        var treffer: [Commander.Pfad] = []
        if dauerhafteIDs {
            treffer = eintraege.filter { $0.kennung.inode == k.inode && $0.kennung.art == k.art }.map { t.anhaengen($0.name) }
        } else {
            var stamm = name
            if let i = name.lastIndex(of: 0x2e), i != 0 { stamm = Array(name[..<i]) }
            treffer = eintraege.filter { $0.kennung.gleich(wie: k, inodeZaehlt: false) && $0.name.starts(with: stamm) }
                .map { t.anhaengen($0.name) }
        }
        switch treffer.count {
        case 0: return .nichtGefunden
        case 1: return .gefunden(treffer[0])
        default: return .nichtEindeutig
        }
    }

    /// Holt einen Eintrag aus dem Papierkorb an einen Ort zurück. **Überschreibt nie:** ist der Ort belegt, wird nichts getan.
    static func zurueckholen(von ort: Commander.Pfad, nach ziel: Commander.Pfad, erwartet: Commander.Kennung,
                             fs: CommanderDateisystem, volumes: VolumeAuskunft) throws {
        let v = volumes.faehigkeiten(fuer: ziel.eltern.text)
        guard let dort = try fs.kennung(ort) else { throw Fehler.nichtAuffindbar }
        guard dort.gleich(wie: erwartet, inodeZaehlt: v.dauerhafteIDs) else { throw Fehler.quelleGeaendert }
        guard let eltern = try fs.kennung(ziel.eltern), eltern.istOrdner else { throw Fehler.zielOrdnerFehlt }
        guard try fs.kennung(ziel) == nil else { throw Fehler.zielBelegt }
        do { try fs.umbenennen(von: ort, nach: ziel, modus: modus(v), elternVon: nil, elternNach: eltern) }
        catch let e as Commander.DateiFehler {
            if case .sys(let c) = e { throw c == EEXIST ? Fehler.zielBelegt : Fehler.verweigert(c) }
            throw e
        }
    }
}
