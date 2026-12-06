import Foundation
import Darwin

/// Rückgängig-Motor (ENTWURF 10.10, 10.15 O6). Arbeitet **streng rückwärts in Journal-Reihenfolge**, schreibt seine Zeilen
/// (`zurueckAbsicht` vor dem Schritt, `zurueckFertig` danach) in **das Journal der Aktion** und nimmt nie etwas ein zweites
/// Mal zurück. Er **überschreibt nie** und löscht nie: alles geht über den Papierkorb oder zurück an den alten Ort.
/// Ist der alte Platz belegt oder die Datei verändert, bleibt der Eintrag stehen („nicht zurückgenommen“, mit Grund).
struct CommanderRueckgaengig: Sendable {
    /// Ein im Journal erledigter Schritt, der zurückgenommen werden kann.
    struct Schritt: Sendable, Equatable {
        var nr: Int
        var typ: String
        var s: String
        var pfade: [String: Commander.Pfad]
        var stats: [String: Commander.Kennung]
        var papierkorb: Commander.Pfad?
        var stat: Commander.Kennung?
        /// Wurzel (oberster markierter Eintrag) des Zuges, aus der `absicht`-Zeile; ältere Journale haben keine.
        var wurzel: Int? = nil
    }

    struct Ergebnis: Sendable {
        var zurueck: [(nr: Int, s: String)] = []
        var nichtZurueck: [(nr: Int, s: String, grund: String)] = []
        var beschaedigt = false
        /// Nach einem Fehler ist das Journal gesperrt: der Rest wurde nicht versucht.
        var journalGestoert = false
    }

    var fs: CommanderDateisystem
    var volumes: VolumeAuskunft
    /// Tests setzen hier eine eigene Senke (Journal-Schreibfehler).
    var senke: (@Sendable (URL) throws -> Commander.JournalSenke)? = nil
    var sperreOrdner: URL? = nil

    /// Liest die erledigten Schritte aus dem Journal, in der Reihenfolge ihres `fertig`, ohne bereits zurückgenommene.
    static func schritte(aus j: Commander.JournalInhalt) -> [Schritt] {
        struct Schluessel: Hashable { var nr: Int; var s: String }
        var absichten: [Schluessel: Commander.JournalZeile] = [:]
        var erledigt = Set<Schluessel>()
        var liste: [Schritt] = []
        for z in j.zeilen {
            guard let nr = z.nr, let s = z.s else { continue }
            let key = Schluessel(nr: nr, s: s)
            switch z.t {
            case "absicht": absichten[key] = z
            case "fertig":
                guard s != "tmp", s != "trashTmp" else { continue }
                let a = absichten[key]
                liste.append(Schritt(nr: nr, typ: a?.typ ?? z.typ ?? "", s: s, pfade: a?.pfade ?? [:], stats: a?.stats ?? [:],
                                     papierkorb: z.papierkorb, stat: z.stat, wurzel: a?.w))
            case "zurueckFertig": erledigt.insert(key)
            default: break
            }
        }
        return liste.filter { !erledigt.contains(Schluessel(nr: $0.nr, s: $0.s)) }
    }

    func ausfuehren(journal url: URL, abbruch: @Sendable () -> Bool = { false }) throws -> Ergebnis {
        let inhalt = try Commander.Journal.lesen(url: url)
        var erg = Ergebnis()
        erg.beschaedigt = inhalt.beschaedigt
        let offen = Self.schritte(aus: inhalt)
        if offen.isEmpty { return erg }

        let sperre = try sperreOrdner.map { try CommanderSperre.nehmen(in: $0) }
        defer { withExtendedLifetime(sperre) {} }
        let s = try senke?(url) ?? Commander.DateiJournalSenke(vorhandene: url)
        let journal = Commander.JournalSchreiber(senke: s)
        let lauf = Lauf(fs: fs, volumes: volumes, journal: journal)

        var blockiert: [Commander.Pfad] = []
        var erledigteSchluessel = Set<String>()
        /// Wurzeln, deren Quelle sich nicht aus dem Papierkorb zurückholen ließ: ihre Kopien bleiben am Ziel (10.10: „Schlägt (1)
        /// fehl, bleibt die Kopie am Ziel unberührt“). Sonst läge die letzte Fassung im Papierkorb, die Kopie auch.
        var gesperrteWurzeln = Set<Int>()
        for schritt in offen.reversed() {
            if abbruch() {
                erg.nichtZurueck.append((schritt.nr, schritt.s, "abgebrochen"))
                continue
            }
            if erledigteSchluessel.contains("\(schritt.nr)/\(schritt.s)") { continue }
            let betroffen = lauf.betroffenePfade(schritt)
            if schritt.s != "trashQuelle", schritt.s != "loeschQuelle", let w = schritt.wurzel, gesperrteWurzeln.contains(w) {
                erg.nichtZurueck.append((schritt.nr, schritt.s, "Original ließ sich nicht zurückholen: die Kopie bleibt"))
                continue
            }
            if let b = blockiert.first(where: { x in betroffen.contains { Self.haengtZusammen($0, x) } }) {
                erg.nichtZurueck.append((schritt.nr, schritt.s, "abhängig von einem nicht zurückgenommenen Eintrag (\(b.text))"))
                continue
            }
            do {
                let gepaart = offen.first { $0.nr == schritt.nr && $0.s == "trashAlt" && schritt.s == "einsetzen" }
                if let alt = gepaart {
                    try lauf.ersetztZurueck(neu: schritt, alt: alt)
                    erledigteSchluessel.insert("\(alt.nr)/trashAlt")
                    erg.zurueck.append((alt.nr, "trashAlt"))
                } else if schritt.s == "trashAlt" {
                    throw Grund("Ersetzen unvollständig: Wiederanlauf nötig")
                } else {
                    try lauf.zurueck(schritt)
                }
                erg.zurueck.append((schritt.nr, schritt.s))
            } catch let a as Commander.SimulierterAbsturz {
                throw a
            } catch is Commander.JournalFehler {
                erg.nichtZurueck.append((schritt.nr, schritt.s, "Journal nicht beschreibbar"))
                erg.journalGestoert = true
                break
            } catch let g as Grund {
                erg.nichtZurueck.append((schritt.nr, schritt.s, g.text))
                blockiert.append(contentsOf: betroffen)
                if schritt.s == "trashQuelle" || schritt.s == "loeschQuelle", let w = schritt.wurzel { gesperrteWurzeln.insert(w) }
            } catch let e as CommanderPapierkorb.Fehler {
                erg.nichtZurueck.append((schritt.nr, schritt.s, "\(e)"))
                blockiert.append(contentsOf: betroffen)
                if schritt.s == "trashQuelle" || schritt.s == "loeschQuelle", let w = schritt.wurzel { gesperrteWurzeln.insert(w) }
            } catch {
                erg.nichtZurueck.append((schritt.nr, schritt.s, "\(error)"))
                blockiert.append(contentsOf: betroffen)
                if schritt.s == "trashQuelle" || schritt.s == "loeschQuelle", let w = schritt.wurzel { gesperrteWurzeln.insert(w) }
            }
        }
        try? journal.abschliessen()
        return erg
    }

    struct Grund: Error { let text: String; init(_ t: String) { text = t } }

    /// Zwei Pfade hängen zusammen, wenn einer über dem anderen liegt oder beide gleich sind.
    static func haengtZusammen(_ a: Commander.Pfad, _ b: Commander.Pfad) -> Bool {
        a == b || a.liegtUnter(b) || b.liegtUnter(a)
    }

    // MARK: Ein Lauf

    private final class Lauf: @unchecked Sendable {
        let fs: CommanderDateisystem
        let volumes: VolumeAuskunft
        let journal: Commander.JournalSchreiber
        let cache = CommanderIdentitaet.VolumeCache()
        init(fs: CommanderDateisystem, volumes: VolumeAuskunft, journal: Commander.JournalSchreiber) {
            self.fs = fs; self.volumes = volumes; self.journal = journal
        }

        func betroffenePfade(_ s: Schritt) -> [Commander.Pfad] {
            switch s.s {
            case "verschieben", "umbenennen": return [s.pfade["quelle"], s.pfade["ziel"]].compactMap { $0 }
            case "trashQuelle", "loeschQuelle": return [s.pfade["quelle"]].compactMap { $0 }
            default: return [s.pfade["ziel"]].compactMap { $0 }
            }
        }

        // MARK: Hilfen

        func aufloesen(_ p: Commander.Pfad, _ k: Commander.Kennung) throws -> CommanderIdentitaet.Ort {
            switch CommanderIdentitaet.aufloesen(p, kennung: k, volumes: volumes) {
            case .ort(let o): return o
            case .nichtAngeschlossen: throw Grund("Laufwerk nicht angeschlossen")
            case .unklar: throw Grund("Laufwerk nicht eindeutig erkennbar")
            }
        }

        func zeile(_ t: String, _ s: Schritt, _ sub: String? = nil) -> Commander.JournalZeile {
            var l = Commander.JournalZeile(t: t)
            l.nr = s.nr; l.typ = s.typ; l.s = sub ?? s.s
            return l
        }

        func absicht(_ s: Schritt, sub: String? = nil, _ pfade: [String: Commander.Pfad], objekt: (Commander.Pfad, Commander.Kennung)? = nil) throws {
            var l = zeile("zurueckAbsicht", s, sub)
            l.pfade = pfade
            if let o = objekt { l.stats = ["objekt": CommanderIdentitaet.mitVolume(o.1, bei: o.0, volumes: volumes, cache: cache)] }
            try journal.fest(l)
        }

        func fertig(_ s: Schritt, sub: String? = nil, papierkorb: Commander.Pfad? = nil) throws {
            var l = zeile("zurueckFertig", s, sub)
            l.papierkorb = papierkorb
            try journal.lose(l)
        }

        func pruefe(_ p: Commander.Pfad, _ k: Commander.Kennung?, wasIst: String) throws -> (Commander.Kennung, Commander.Pfad) {
            guard let k else { throw Grund("Journal ohne Kennung (\(wasIst))") }
            let (b, ort) = try CommanderIdentitaet.pruefe(p, journal: k, fs: fs, volumes: volumes)
            switch b {
            case .gleich(let jetzt): return (jetzt, ort)
            case .fehlt: throw Grund("\(wasIst) ist nicht mehr da")
            case .anders: throw Grund("\(wasIst) wurde verändert oder ersetzt")
            case .nichtAngeschlossen: throw Grund("Laufwerk nicht angeschlossen")
            case .unklar: throw Grund("Laufwerk nicht eindeutig erkennbar")
            }
        }

        // MARK: Zurücknehmen

        func zurueck(_ s: Schritt) throws {
            switch s.s {
            case "einsetzen", "link": try erzeugtWeglegen(s, nurLeerer: false)
            case "mkdir": try erzeugtWeglegen(s, nurLeerer: true)
            case "verschieben": try zurueckVerschieben(s, einfachErlaubt: false)
            case "umbenennen": try zurueckVerschieben(s, einfachErlaubt: true)
            case "trashQuelle": try quelleZurueckholen(s)
            case "loeschQuelle": throw Grund("Die Quelle wurde endgültig gelöscht: nicht rückgängig zu machen")
            default: throw Grund("unbekannter Schritt „\(s.s)“")
            }
        }

        /// Kopie, Link oder angelegter Ordner: in den Papierkorb, **nur wenn unverändert** (Kennung der entstandenen Datei).
        func erzeugtWeglegen(_ s: Schritt, nurLeerer: Bool) throws {
            guard let ziel = s.pfade["ziel"] else { throw Grund("Journal ohne Pfad") }
            let (jetzt, ort) = try pruefe(ziel, s.stat, wasIst: nurLeerer ? "Ordner" : "Kopie")
            guard CommanderPapierkorb.moeglich(fuer: ort, volumes: volumes) else { throw Grund("Laufwerk ohne Papierkorb") }
            if nurLeerer {
                // Angelegte Ordner erst nach ihren Dateien, und nur, wenn nichts Unverzeichnetes darin liegt (10.10).
                let inhalt = try fs.eintraege(in: ort).filter { $0.name != Commander.rohbytes(".DS_Store") }
                guard inhalt.isEmpty else { throw Grund("Ordner ist nicht leer") }
            }
            try absicht(s, ["ziel": ort], objekt: (ort, jetzt))
            let gw = try CommanderPapierkorb.weglegen(ort, erwartet: jetzt, fs: fs, volumes: volumes)
            try fertig(s, papierkorb: gw.ort)
        }

        func zurueckVerschieben(_ s: Schritt, einfachErlaubt: Bool) throws {
            guard let ziel = s.pfade["ziel"], let quelle = s.pfade["quelle"], let von = s.stats["von"] else { throw Grund("Journal ohne Pfad") }
            let (jetzt, zOrt) = try pruefe(ziel, s.stat, wasIst: "Eintrag")
            let qOrt = try aufloesen(quelle, von).pfad
            let v = volumes.faehigkeiten(fuer: qOrt.eltern.text)
            var modus = CommanderPapierkorb.modus(v)
            if let da = try fs.kennung(qOrt) {
                // Nur dasselbe Objekt (Schreibweise/Normalisierung) darf unter dem alten Namen stehen: einfaches rename(2), 10.15 O6.
                guard einfachErlaubt, da.inode == jetzt.inode, da.geraet == jetzt.geraet else { throw Grund("alter Platz ist belegt") }
                modus = .einfach
            }
            guard let eltern = try fs.kennung(qOrt.eltern), eltern.istOrdner else { throw Grund("alter Ordner fehlt") }
            try absicht(s, ["ziel": zOrt, "quelle": qOrt], objekt: (zOrt, jetzt))
            do { try fs.umbenennen(von: zOrt, nach: qOrt, modus: modus, elternVon: nil, elternNach: eltern) }
            catch Commander.DateiFehler.sys(let c) where c == EEXIST { throw Grund("alter Platz ist belegt") }
            try fertig(s)
        }

        /// Quelle aus dem Papierkorb an den alten Ort (Verschieben über Volumes, F8): nur wenn der Platz frei ist.
        func quelleZurueckholen(_ s: Schritt) throws {
            guard let quelle = s.pfade["quelle"], let objekt = s.stats["quelle"] else { throw Grund("Journal ohne Pfad") }
            let ort = try aufloesen(quelle, objekt)
            let suche = CommanderPapierkorb.suchen(kennung: objekt, name: ort.pfad.name, gemerkt: s.papierkorb,
                                                   aufVolume: ort.pfad.eltern, dauerhafteIDs: ort.dauerhafteIDs, fs: fs)
            let pk: Commander.Pfad
            switch suche {
            case .gefunden(let p): pk = p
            case .nichtGefunden: throw Grund("nicht mehr im Papierkorb auffindbar")
            case .nichtEindeutig: throw Grund("im Papierkorb nicht eindeutig zu finden")
            }
            guard try fs.kennung(ort.pfad) == nil else { throw Grund("alter Platz ist belegt") }
            try absicht(s, ["quelle": ort.pfad, "papierkorb": pk], objekt: (pk, objekt))
            try CommanderPapierkorb.zurueckholen(von: pk, nach: ort.pfad, erwartet: objekt, fs: fs, volumes: volumes)
            try fertig(s)
        }

        /// „ersetzt“ (10.10): (1) alte Datei als Zwischendatei neben das Ziel, (2) neue in den Papierkorb, (3) Zwischendatei auf
        /// den Zielnamen. Zwischen (2) und (3) liegt kein Datenverlust, nur ein sichtbares Loch, das der Wiederanlauf erkennt.
        func ersetztZurueck(neu: Schritt, alt: Schritt) throws {
            guard let ziel = neu.pfade["ziel"], let altK = alt.stats["alt"] else { throw Grund("Journal ohne Pfad") }
            let (jetzt, zOrt) = try pruefe(ziel, neu.stat, wasIst: "Neue Datei")
            let v = volumes.faehigkeiten(fuer: zOrt.eltern.text)
            guard v.papierkorb == .ja, v.renameExcl, v.dauerhafteIDs, !v.nurLesen else { throw Grund("Ersetzen ist auf diesem Laufwerk gesperrt") }
            let suche = CommanderPapierkorb.suchen(kennung: altK, name: zOrt.name, gemerkt: alt.papierkorb, aufVolume: zOrt.eltern,
                                                   dauerhafteIDs: true, fs: fs)
            let pk: Commander.Pfad
            switch suche {
            case .gefunden(let p): pk = p
            case .nichtGefunden: throw Grund("alte Datei ist nicht mehr im Papierkorb")
            case .nichtEindeutig: throw Grund("alte Datei im Papierkorb nicht eindeutig")
            }
            guard let eltern = try fs.kennung(zOrt.eltern) else { throw Grund("Zielordner fehlt") }
            let tmp = zOrt.eltern.anhaengen(Commander.neuerZwischenname())

            try absicht(neu, sub: "ersetzt.1", ["papierkorb": pk, "tmp": tmp], objekt: (pk, altK))
            try CommanderPapierkorb.zurueckholen(von: pk, nach: tmp, erwartet: altK, fs: fs, volumes: volumes)
            try fertig(neu, sub: "ersetzt.1")

            try absicht(neu, sub: "ersetzt.2", ["ziel": zOrt], objekt: (zOrt, jetzt))
            let gw = try CommanderPapierkorb.weglegen(zOrt, erwartet: jetzt, fs: fs, volumes: volumes)
            try fertig(neu, sub: "ersetzt.2", papierkorb: gw.ort)

            try absicht(neu, sub: "ersetzt.3", ["tmp": tmp, "ziel": zOrt], objekt: (tmp, altK))
            try fs.umbenennen(von: tmp, nach: zOrt, modus: .exklusiv, elternVon: eltern, elternNach: eltern)
            try fs.sync(zOrt.eltern, voll: false)
            try fertig(neu, sub: "ersetzt.3")
            try fertig(neu, papierkorb: gw.ort)         // markiert „einsetzen“ als zurückgenommen
            try fertig(alt)                             // und „trashAlt“
        }
    }
}
