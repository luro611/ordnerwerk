import Foundation
import Darwin

/// Wiederanlauf nach einem Absturz (ENTWURF 10.1, 10.2, 10.15 O2): Journale ohne `ende` werden gelesen, jede `absicht` ohne
/// `fertig` wird gegen den **tatsächlichen Dateisystemzustand** eingeordnet. **Nichts geschieht automatisch.** Angeboten
/// werden nur: das sicher Erledigte als erledigt eintragen (damit Rückgängig es kennt), eigene Zwischendateien in den
/// Papierkorb (nie löschen) und bei „halb“ (Ersetzen) die zwei Wege: Fertigstellen oder alte Fassung zurückholen.
enum CommanderWiederanlauf {
    enum Status: String, Sendable, Equatable {
        case nichtBegonnen          // alles wie vorher
        case vollendet              // Ergebnis da, nur `fertig` fehlte
        case halb                   // Ersetzen: Ziel fehlt, alt im Papierkorb, neu als Zwischendatei
        case halbRueckgaengig       // Rückgängig „ersetzt“: Ziel fehlt, alte Fassung als Zwischendatei, neue im Papierkorb
        case unklar                 // kein Raten
        case nichtAngeschlossen     // Laufwerk nicht eingebunden: nichts tun
        case zwischendatei          // eigene Zwischendatei liegt noch da
    }

    struct Einordnung: Sendable, Equatable {
        var nr: Int
        var s: String
        /// `true` bei Zeilen des Rückgängig-Motors (`zurueckAbsicht`).
        var rueckgaengig: Bool
        var status: Status
        var hinweis: String
        /// Wo die Datei im Papierkorb liegt (bei „vollendet“ eines Papierkorbschritts).
        var papierkorb: Commander.Pfad?
        /// Zum Eintragen von `fertig`: der Zustand des Ergebnisses.
        var ergebnisPfad: Commander.Pfad?
    }

    struct HalbErsetzen: Sendable, Equatable {
        var nr: Int
        var ziel: Commander.Pfad
        var tmp: Commander.Pfad
        var tmpKennung: Commander.Kennung?
        var alt: Commander.Pfad?          // Ort der alten Fassung im Papierkorb
        var altKennung: Commander.Kennung
        /// Im Journal steht für das Weglegen der alten Datei schon `fertig` (sonst trägt der Wiederanlauf es beim Abschluss nach).
        var altFertigVorhanden = true
        /// Halbes Rückgängig (10.10): `tmp` ist die **alte** Fassung, die neue liegt im Papierkorb. Nur ein Weg: den Namen füllen.
        var rueckgaengig = false
    }

    enum Angebot: Sendable, Equatable {
        case erledigtesEintragen
        case rueckgaengigDesErledigten
        case zwischendateienInPapierkorb([Commander.Pfad])
        case ersetzenFertigstellen(nr: Int)
        case alteFassungZurueckholen(nr: Int)
    }

    struct Befund: Sendable {
        var url: URL
        var offene: [Einordnung] = []
        var zwischendateien: [Commander.Pfad] = []
        var halbe: [HalbErsetzen] = []
        var beschaedigt = false
        var abgeschnitten = false
        var hatEnde = false
        var angebote: [Angebot] = []
        var hoechsteNr = 0
        /// Aus dem Kopf des Journals (für die Anzeige „Unterbrochene Aktion vom …“).
        var aktion: String = ""
        var start: Date?
    }

    enum Fehler: Error, Equatable, Sendable {
        case nichtMoeglich(String)
    }

    // MARK: Einordnung

    /// Die Bewegung, die ein Schritt auslöst: Objekt von A nach B (B kann der Papierkorb sein) oder „neu entstanden“.
    private struct Bewegung {
        var objekt: Commander.Kennung?
        var von: Commander.Pfad?
        var nach: Commander.Pfad?
        var nachPapierkorb = false
        var neu = false
        /// Was an `nach` stehen muss, damit es unser Ergebnis ist (Befund a): Ordner für `mkdir`, Link für `link`.
        var erwarteteArt: Commander.Art?
        /// Bei `link`: die Quelle, deren Linkinhalt der neue Link haben muss.
        var linkQuelle: Commander.Pfad?
    }

    private static func bewegung(_ z: Commander.JournalZeile) -> Bewegung? {
        guard let s = z.s else { return nil }
        let p = z.pfade ?? [:], st = z.stats ?? [:]
        if z.t == "absicht" {
            switch s {
            case "tmp": return Bewegung(nach: p["tmp"], neu: true)
            case "mkdir": return Bewegung(nach: p["ziel"], neu: true, erwarteteArt: .ordner)
            case "link": return Bewegung(nach: p["ziel"], neu: true, erwarteteArt: .symlink, linkQuelle: p["quelle"])
            case "einsetzen": return Bewegung(objekt: st["von"], von: p["tmp"], nach: p["ziel"])
            case "trashAlt": return Bewegung(objekt: st["alt"], von: p["ziel"], nachPapierkorb: true)
            case "verschieben", "umbenennen": return Bewegung(objekt: st["von"], von: p["quelle"], nach: p["ziel"])
            case "trashQuelle": return Bewegung(objekt: st["quelle"], von: p["quelle"], nachPapierkorb: true)
            case "trashTmp": return Bewegung(objekt: st["objekt"], von: p["tmp"], nachPapierkorb: true)
            default: return nil
            }
        }
        if z.t == "zurueckAbsicht" {
            let o = st["objekt"]
            switch s {
            case "einsetzen", "link", "mkdir", "ersetzt.2": return Bewegung(objekt: o, von: p["ziel"], nachPapierkorb: true)
            case "verschieben", "umbenennen": return Bewegung(objekt: o, von: p["ziel"], nach: p["quelle"])
            case "trashQuelle": return Bewegung(objekt: o, von: p["papierkorb"], nach: p["quelle"])
            case "ersetzt.1": return Bewegung(objekt: o, von: p["papierkorb"], nach: p["tmp"])
            case "ersetzt.3": return Bewegung(objekt: o, von: p["tmp"], nach: p["ziel"])
            default: return nil
            }
        }
        return nil
    }

    private static func ordne(_ b: Bewegung, nr: Int, s: String, rueck: Bool, fs: CommanderDateisystem,
                              volumes: VolumeAuskunft, start: Date? = nil) -> Einordnung {
        func e(_ st: Status, _ h: String, pk: Commander.Pfad? = nil, ergebnis: Commander.Pfad? = nil) -> Einordnung {
            Einordnung(nr: nr, s: s, rueckgaengig: rueck, status: st, hinweis: h, papierkorb: pk, ergebnisPfad: ergebnis)
        }
        if b.neu {
            guard let nach = b.nach else { return e(.unklar, "Pfad fehlt im Journal") }
            guard let k = try? fs.kennung(nach) else { return e(.nichtBegonnen, "noch nicht angelegt") }
            if s == "tmp" { return e(.zwischendatei, "Zwischendatei liegt noch da", ergebnis: nach) }
            // Befund a: „irgendetwas liegt unter dem Namen“ genügt nicht. Es muss die erwartete Art sein, nicht älter als die
            // Aktion sein und (Link) denselben Inhalt wie die Quelle haben, sonst ist es nicht unser Ergebnis: kein Raten.
            if let art = b.erwarteteArt {
                let kk = k
                guard kk.artWert == art else { return e(.unklar, "Unter dem Namen liegt etwas anderes") }
                if let start, !rueck, kk.mtimeNs < Int64((start.timeIntervalSince1970 - 2) * 1_000_000_000) {
                    return e(.unklar, "Unter dem Namen liegt etwas Älteres als diese Aktion")
                }
                if art == .symlink, let q = b.linkQuelle, (try? fs.kennung(q)) != nil {
                    guard let a = try? fs.linkInhalt(nach), let c = try? fs.linkInhalt(q), a == c else {
                        return e(.unklar, "Der Link zeigt nicht auf das Ziel der Quelle")
                    }
                }
            }
            return e(.vollendet, "ist angelegt", ergebnis: nach)
        }
        guard let objekt = b.objekt else { return e(.unklar, "Kennung fehlt im Journal") }
        func befund(_ p: Commander.Pfad?) -> CommanderIdentitaet.Befund? {
            guard let p else { return nil }
            return (try? CommanderIdentitaet.pruefe(p, journal: objekt, fs: fs, volumes: volumes))?.0 ?? .unklar
        }
        let vonB = befund(b.von), nachB = befund(b.nach)
        for x in [vonB, nachB] {
            if x == .nichtAngeschlossen { return e(.nichtAngeschlossen, "Laufwerk nicht angeschlossen") }
            if x == .unklar { return e(.unklar, "Laufwerk nicht eindeutig erkennbar") }
        }
        func gleich(_ x: CommanderIdentitaet.Befund?) -> Bool { if case .gleich = x { return true }; return false }
        func fehlt(_ x: CommanderIdentitaet.Befund?) -> Bool { x == .fehlt }
        if b.nachPapierkorb {
            if gleich(vonB) { return e(.nichtBegonnen, "alles wie vorher") }
            if fehlt(vonB), let von = b.von {
                let ort: CommanderIdentitaet.Aufloesung = CommanderIdentitaet.aufloesen(von, kennung: objekt, volumes: volumes)
                guard case .ort(let o) = ort else { return e(.unklar, "Laufwerk nicht eindeutig erkennbar") }
                switch CommanderPapierkorb.suchen(kennung: objekt, name: von.name, gemerkt: nil, aufVolume: o.pfad.eltern,
                                                  dauerhafteIDs: o.dauerhafteIDs, fs: fs) {
                case .gefunden(let pk): return e(.vollendet, "liegt im Papierkorb", pk: pk, ergebnis: pk)
                case .nichtGefunden: return e(.unklar, "alte Datei nicht auffindbar")
                case .nichtEindeutig: return e(.unklar, "im Papierkorb nicht eindeutig zu finden")
                }
            }
            return e(.unklar, "Zustand passt zu keiner Möglichkeit")
        }
        if gleich(vonB) && fehlt(nachB) { return e(.nichtBegonnen, "alles wie vorher") }
        if fehlt(vonB) && gleich(nachB) { return e(.vollendet, "Ergebnis ist da", ergebnis: b.nach) }
        return e(.unklar, "Zustand passt zu keiner Möglichkeit")
    }

    /// Ordnet ein unterbrochenes Journal ein. Verändert nichts.
    static func analysiere(_ url: URL, fs: CommanderDateisystem, volumes: VolumeAuskunft) throws -> Befund {
        let j = try Commander.Journal.lesen(url: url)
        var b = Befund(url: url)
        b.beschaedigt = j.beschaedigt
        b.abgeschnitten = j.abgeschnitten
        b.hatEnde = j.hatEnde
        b.hoechsteNr = j.hoechsteNr
        b.aktion = j.kopf?.aktion ?? ""
        b.start = j.kopf?.start.flatMap { ISO8601DateFormatter().date(from: $0) }

        struct Schluessel: Hashable { var nr: Int; var s: String }
        var absicht: [Schluessel: Commander.JournalZeile] = [:], fertig: [Schluessel: Commander.JournalZeile] = [:]
        var zurueckAbsicht: [Schluessel: Commander.JournalZeile] = [:], zurueckFertig = Set<Schluessel>()
        /// Schritte, die das Journal als „nicht geschehen“ abschließt (z. B. `verschieben`, das an EXDEV scheiterte): kein Loch.
        var verworfen = Set<Schluessel>()
        var tmpAbsichten: [Int: Commander.JournalZeile] = [:]
        for z in j.zeilen {
            guard let nr = z.nr, let s = z.s else { continue }
            let k = Schluessel(nr: nr, s: s)
            switch z.t {
            case "absicht": absicht[k] = z; if s == "tmp" { tmpAbsichten[nr] = z }
            case "fertig": fertig[k] = z
            case "zurueckAbsicht": zurueckAbsicht[k] = z
            case "zurueckFertig": zurueckFertig.insert(k)
            case "fehler": verworfen.insert(k)
            default: break
            }
        }

        // Offene Absichten einordnen (vorwärts und Rückgängig).
        var ordnungen: [Schluessel: Einordnung] = [:]
        for (k, z) in absicht where fertig[k] == nil && !verworfen.contains(k) {
            guard let bew = bewegung(z) else { continue }
            let o = ordne(bew, nr: k.nr, s: k.s, rueck: false, fs: fs, volumes: volumes, start: b.start)
            ordnungen[k] = o
            b.offene.append(o)
        }
        for (k, z) in zurueckAbsicht where !zurueckFertig.contains(k) {
            // Der Sammelmarker von „ersetzt“ steht als `zurueckFertig` unter dem Namen des Vorwärtsschritts.
            guard let bew = bewegung(z) else { continue }
            b.offene.append(ordne(bew, nr: k.nr, s: k.s, rueck: true, fs: fs, volumes: volumes))
        }
        b.offene.sort { ($0.nr, $0.s) < ($1.nr, $1.s) }

        // Halbes Rückgängig von „ersetzt“ (10.10): Schritt 1 (alte Fassung als Zwischendatei neben das Ziel) und 2 (neue in den
        // Papierkorb) sind geschehen, Schritt 3 (Zwischendatei auf den Zielnamen) fehlt. Kein Datenverlust, nur ein sichtbares Loch.
        for (k, z1) in zurueckAbsicht where k.s == "ersetzt.1" {
            let nr = k.nr
            guard !zurueckFertig.contains(Schluessel(nr: nr, s: "einsetzen")),
                  let tmp = z1.pfade?["tmp"], let altK = z1.stats?["objekt"],
                  let z2 = zurueckAbsicht[Schluessel(nr: nr, s: "ersetzt.2")], let ziel = z2.pfade?["ziel"],
                  let tk = try? fs.kennung(tmp), tk.artWert == .datei, tk.gleich(wie: altK, inodeZaehlt: true),
                  (try? fs.kennung(ziel)) == nil else { continue }
            b.halbe.append(HalbErsetzen(nr: nr, ziel: ziel, tmp: tmp, tmpKennung: tk, alt: nil, altKennung: altK,
                                        altFertigVorhanden: true, rueckgaengig: true))
            b.offene.removeAll { $0.nr == nr && $0.rueckgaengig && $0.s.hasPrefix("ersetzt.") }
            b.offene.append(Einordnung(nr: nr, s: "ersetzt", rueckgaengig: true, status: .halbRueckgaengig,
                                       hinweis: "Ziel fehlt, alte Fassung als Zwischendatei, neue Fassung im Papierkorb", papierkorb: nil, ergebnisPfad: tmp))
        }

        // Halbes Ersetzen (10.2): alte Datei im Papierkorb, Ziel fehlt, neue liegt als Zwischendatei da.
        var halbeTmp = Set<Commander.Pfad>()
        for h in b.halbe where h.rueckgaengig { halbeTmp.insert(h.tmp) }
        for (k, ta) in absicht where k.s == "trashAlt" {
            let nr = k.nr
            guard let tmpZeile = tmpAbsichten[nr], let tmp = tmpZeile.pfade?["tmp"], let ziel = ta.pfade?["ziel"], let altK = ta.stats?["alt"] else { continue }
            // Ziel fehlt und die neue Fassung liegt als Zwischendatei da: die alte Datei ist **nicht mehr am Ziel**. Ob sie noch
            // auffindbar ist (Papierkorb geleert?), entscheidet nur, ob „Alte Fassung zurückholen“ angeboten wird. Ohne diese
            // Einordnung bliebe nur „Zwischendatei in den Papierkorb“, und der Nutzer verlöre den Weg, die neue Fassung einzusetzen.
            if ordnungen[k]?.status == .nichtAngeschlossen { continue }
            let einsetzenDone = fertig[Schluessel(nr: nr, s: "einsetzen")] != nil
                || ordnungen[Schluessel(nr: nr, s: "einsetzen")]?.status == .vollendet
            if einsetzenDone { continue }
            guard (try? fs.kennung(tmp)) != nil, (try? fs.kennung(ziel)) == nil else { continue }
            var pk = fertig[k]?.papierkorb ?? ordnungen[k]?.papierkorb
            if pk == nil, case .ort(let o) = CommanderIdentitaet.aufloesen(ziel, kennung: altK, volumes: volumes),
               case .gefunden(let p) = CommanderPapierkorb.suchen(kennung: altK, name: ziel.name, gemerkt: nil, aufVolume: o.pfad.eltern,
                                                                    dauerhafteIDs: o.dauerhafteIDs, fs: fs) { pk = p }
            let tmpK = fertig[Schluessel(nr: nr, s: "tmp")]?.stat
            b.halbe.append(HalbErsetzen(nr: nr, ziel: ziel, tmp: tmp, tmpKennung: tmpK, alt: pk, altKennung: altK,
                                        altFertigVorhanden: fertig[k] != nil))
            halbeTmp.insert(tmp)
            // Der Zustand „halb“ ersetzt die Einzelordnungen dieses Zuges.
            b.offene.removeAll { $0.nr == nr && !$0.rueckgaengig && ($0.s == "trashAlt" || $0.s == "einsetzen" || $0.s == "tmp") }
            b.offene.append(Einordnung(nr: nr, s: "ersetzen", rueckgaengig: false, status: .halb,
                                       hinweis: "Ziel fehlt, alte Fassung im Papierkorb, neue Fassung als Zwischendatei", papierkorb: pk, ergebnisPfad: tmp))
        }
        b.halbe.sort { $0.nr < $1.nr }

        // Eigene Zwischendateien, die noch daliegen.
        for (nr, z) in tmpAbsichten.sorted(by: { $0.key < $1.key }) {
            guard let tmp = z.pfade?["tmp"], !halbeTmp.contains(tmp), Commander.istZwischenname(tmp.name),
                  let k = try? fs.kennung(tmp), k.artWert == .datei else { continue }
            if let bekannt = fertig[Schluessel(nr: nr, s: "tmp")]?.stat, bekannt.inode != k.inode { continue }   // nicht mehr unsere Datei
            // Schon umbenannt (Ergebnis da): kein Rest.
            b.zwischendateien.append(tmp)
        }
        // Rückgängig „ersetzt“, das nach Schritt 1 stehen blieb (Opus-Befund e): Die alte Fassung liegt als versteckte Zwischendatei
        // neben dem Ziel, die neue Fassung steht noch am Ziel. Kein Datenverlust, aber der Rest bliebe sonst unbemerkt liegen.
        for (k, z1) in zurueckAbsicht.sorted(by: { ($0.key.nr, $0.key.s) < ($1.key.nr, $1.key.s) }) where k.s == "ersetzt.1" {
            guard !zurueckFertig.contains(Schluessel(nr: k.nr, s: "ersetzt.3")), !zurueckFertig.contains(Schluessel(nr: k.nr, s: "einsetzen")),
                  let tmp = z1.pfade?["tmp"], !halbeTmp.contains(tmp), !b.zwischendateien.contains(tmp),
                  Commander.istZwischenname(tmp.name), let tk = try? fs.kennung(tmp), tk.artWert == .datei,
                  let altK = z1.stats?["objekt"], tk.gleich(wie: altK, inodeZaehlt: true) else { continue }
            b.zwischendateien.append(tmp)
        }

        // Angebote
        let erledigtes = b.offene.contains { $0.status == .vollendet }
        if erledigtes { b.angebote.append(.erledigtesEintragen) }
        if j.zeilen.contains(where: { $0.t == "fertig" }) || erledigtes { b.angebote.append(.rueckgaengigDesErledigten) }
        if !b.zwischendateien.isEmpty { b.angebote.append(.zwischendateienInPapierkorb(b.zwischendateien)) }
        for h in b.halbe {
            b.angebote.append(.ersetzenFertigstellen(nr: h.nr))
            if !h.rueckgaengig, h.alt != nil { b.angebote.append(.alteFassungZurueckholen(nr: h.nr)) }
        }
        return b
    }

    /// Alle Journale ohne `ende` im Ordner, eingeordnet.
    static func offeneAktionen(in ordner: URL, fs: CommanderDateisystem, volumes: VolumeAuskunft) -> [Befund] {
        Commander.Journal.offene(in: ordner).compactMap { try? analysiere($0, fs: fs, volumes: volumes) }
    }

    // MARK: Angebote ausführen (nur auf Wunsch)

    struct Werkzeug: Sendable {
        var fs: CommanderDateisystem
        var volumes: VolumeAuskunft
        var senke: (@Sendable (URL) throws -> Commander.JournalSenke)? = nil

        private func schreiber(_ url: URL) throws -> Commander.JournalSchreiber {
            Commander.JournalSchreiber(senke: try senke?(url) ?? Commander.DateiJournalSenke(vorhandene: url))
        }
        private let cache = CommanderIdentitaet.VolumeCache()
        init(fs: CommanderDateisystem, volumes: VolumeAuskunft, senke: (@Sendable (URL) throws -> Commander.JournalSenke)? = nil) {
            self.fs = fs; self.volumes = volumes; self.senke = senke
        }
        private func vol(_ k: Commander.Kennung, _ p: Commander.Pfad) -> Commander.Kennung {
            CommanderIdentitaet.mitVolume(k, bei: p, volumes: volumes, cache: cache)
        }

        /// Trägt als erledigt ein, was der Zustand als „vollendet“ zeigt (damit Rückgängig es kennt). Ändert keine Nutzerdateien.
        @discardableResult
        func erledigtesEintragen(_ befund: Befund) throws -> Int {
            let w = try schreiber(befund.url)
            var n = 0
            for o in befund.offene where o.status == .vollendet {
                var z = Commander.JournalZeile(t: o.rueckgaengig ? "zurueckFertig" : "fertig")
                z.nr = o.nr; z.s = o.s
                if !o.rueckgaengig {
                    z.papierkorb = o.papierkorb
                    if let p = o.ergebnisPfad, let k = try fs.kennung(p) { z.stat = vol(k, p) }
                }
                try w.lose(z)
                n += 1
            }
            try w.abschliessen()
            return n
        }

        /// Eigene Zwischendateien **in den Papierkorb** (nie löschen). Nur Dateien, die das Journal als eigene kennt.
        func zwischendateienWeglegen(_ befund: Befund) throws -> [Commander.Pfad] {
            let w = try schreiber(befund.url)
            var nr = befund.hoechsteNr
            var weg: [Commander.Pfad] = []
            for tmp in befund.zwischendateien {
                guard Commander.istZwischenname(tmp.name), let k = try fs.kennung(tmp), k.artWert == .datei else { continue }
                nr += 1
                var a = Commander.JournalZeile(t: "absicht")
                a.nr = nr; a.typ = "wiederanlauf"; a.s = "trashTmp"; a.pfade = ["tmp": tmp]; a.stats = ["objekt": vol(k, tmp)]
                try w.fest(a)
                let gw = try CommanderPapierkorb.weglegen(tmp, erwartet: k, fs: fs, volumes: volumes)
                var f = Commander.JournalZeile(t: "fertig")
                f.nr = nr; f.s = "trashTmp"; f.papierkorb = gw.ort
                try w.lose(f)
                weg.append(tmp)
            }
            try w.abschliessen()
            return weg
        }

        /// Weg (a) aus 10.2: die Zwischendatei auf den Zielnamen, **nur wenn der Name frei ist** (`RENAME_EXCL`, nie überschreiben).
        /// Beim halben Rückgängig (10.10) ist die Zwischendatei die alte Fassung; dann wird Schritt 3 des Rückgängig nachgeholt.
        func ersetzenFertigstellen(_ befund: Befund, nr: Int) throws {
            guard let h = befund.halbe.first(where: { $0.nr == nr }) else { throw Fehler.nichtMoeglich("kein halbes Ersetzen") }
            guard try fs.kennung(h.ziel) == nil else { throw Fehler.nichtMoeglich("Zielname ist belegt") }
            guard let tk = try fs.kennung(h.tmp), tk.artWert == .datei else { throw Fehler.nichtMoeglich("Zwischendatei fehlt") }
            guard let eltern = try fs.kennung(h.ziel.eltern), eltern.istOrdner else { throw Fehler.nichtMoeglich("Zielordner fehlt") }
            if h.rueckgaengig { guard tk.gleich(wie: h.altKennung, inodeZaehlt: true) else { throw Fehler.nichtMoeglich("Zwischendatei ist nicht die alte Fassung") } }
            // Die Zwischendatei muss die sein, die das Journal kennt (Ersetzen gibt es nur auf Volumes mit dauerhaften IDs).
            else if let bekannt = h.tmpKennung, !tk.gleich(wie: bekannt, inodeZaehlt: true) { throw Fehler.nichtMoeglich("Zwischendatei wurde verändert") }
            let w = try schreiber(befund.url)
            let v = volumes.faehigkeiten(fuer: h.ziel.eltern.text)
            if h.rueckgaengig {
                var a = Commander.JournalZeile(t: "zurueckAbsicht")
                a.nr = nr; a.s = "ersetzt.3"; a.pfade = ["tmp": h.tmp, "ziel": h.ziel]; a.stats = ["objekt": vol(tk, h.tmp)]
                try w.fest(a)
                try fs.umbenennen(von: h.tmp, nach: h.ziel, modus: .exklusiv, elternVon: eltern, elternNach: eltern)
                try fs.sync(h.ziel.eltern, voll: false)
                for sub in ["ersetzt.1", "ersetzt.2", "ersetzt.3", "einsetzen", "trashAlt"] {
                    var f = Commander.JournalZeile(t: "zurueckFertig")
                    f.nr = nr; f.s = sub
                    try w.lose(f)
                }
                try w.abschliessen()
                return
            }
            // Das Journal kennt das Weglegen der alten Datei noch nicht: nachtragen (vor `einsetzen`, damit Rückgängig es kennt).
            if !h.altFertigVorhanden {
                var af = Commander.JournalZeile(t: "fertig")
                af.nr = nr; af.s = "trashAlt"; af.papierkorb = h.alt
                try w.lose(af)
            }
            var a = Commander.JournalZeile(t: "absicht")
            a.nr = nr; a.typ = "kopieren"; a.s = "einsetzen"; a.pfade = ["tmp": h.tmp, "ziel": h.ziel]; a.stats = ["von": vol(tk, h.tmp)]
            try w.fest(a)
            try fs.umbenennen(von: h.tmp, nach: h.ziel, modus: CommanderPapierkorb.modus(v), elternVon: eltern, elternNach: eltern)
            try fs.sync(h.ziel.eltern, voll: false)
            var f = Commander.JournalZeile(t: "fertig")
            f.nr = nr; f.s = "einsetzen"
            if let k = try fs.kennung(h.ziel) { f.stat = vol(k, h.ziel) }
            try w.lose(f)
            try w.abschliessen()
        }

        /// Weg (b) aus 10.2: alte Fassung aus dem Papierkorb an den Zielnamen (nur wenn frei), danach die Zwischendatei in den Papierkorb.
        func alteFassungZurueckholen(_ befund: Befund, nr: Int) throws {
            guard let h = befund.halbe.first(where: { $0.nr == nr }) else { throw Fehler.nichtMoeglich("kein halbes Ersetzen") }
            guard let alt = h.alt else { throw Fehler.nichtMoeglich("alte Datei nicht auffindbar") }
            guard try fs.kennung(h.ziel) == nil else { throw Fehler.nichtMoeglich("Zielname ist belegt") }
            let w = try schreiber(befund.url)
            var a = Commander.JournalZeile(t: "zurueckAbsicht")
            a.nr = nr; a.s = "trashAlt"; a.pfade = ["papierkorb": alt, "ziel": h.ziel, "quelle": h.ziel]; a.stats = ["objekt": h.altKennung]
            try w.fest(a)
            try CommanderPapierkorb.zurueckholen(von: alt, nach: h.ziel, erwartet: h.altKennung, fs: fs, volumes: volumes)
            var f = Commander.JournalZeile(t: "zurueckFertig")
            f.nr = nr; f.s = "trashAlt"
            try w.lose(f)
            // Dann die neue Fassung (Zwischendatei) in den Papierkorb.
            if let tk = try fs.kennung(h.tmp), tk.artWert == .datei {
                var t = Commander.JournalZeile(t: "absicht")
                t.nr = befund.hoechsteNr + 1; t.typ = "wiederanlauf"; t.s = "trashTmp"; t.pfade = ["tmp": h.tmp]; t.stats = ["objekt": vol(tk, h.tmp)]
                try w.fest(t)
                let gw = try CommanderPapierkorb.weglegen(h.tmp, erwartet: tk, fs: fs, volumes: volumes)
                var tf = Commander.JournalZeile(t: "fertig")
                tf.nr = befund.hoechsteNr + 1; tf.s = "trashTmp"; tf.papierkorb = gw.ort
                try w.lose(tf)
            }
            try w.abschliessen()
        }

        /// Schließt ein unterbrochenes Journal ab (nachdem der Nutzer es gesehen hat). Danach taucht es nicht mehr als offen auf.
        func abschliessen(_ befund: Befund) throws {
            let w = try schreiber(befund.url)
            var z = Commander.JournalZeile(t: "ende")
            z.ergebnis = "unterbrochen"
            try w.fest(z)
        }
    }
}

// MARK: Oberfläche: ein Schritt auf ausdrücklichen Wunsch

extension CommanderWiederanlauf {
    /// Was der Nutzer in der Oberfläche anklicken kann. Jede Auswahl geschieht erst nach einer Bestätigung, nie von selbst.
    enum Schritt: Equatable, Sendable, Hashable {
        case erledigtesEintragen
        case erledigtesZurueck
        case zwischendateien
        case fertigstellen(nr: Int)
        case alteFassung(nr: Int)
        case abschliessen
    }

    /// Führt **einen** Schritt aus. Ordnet vorher **neu** ein (der Zustand kann sich seit der Anzeige geändert haben) und
    /// nimmt die app-weite Sperre (außer beim Rückgängig-Motor, der sie selbst nimmt). Gibt die neue Einordnung zurück,
    /// nach „abschließen“ `nil`. Löscht nie, überschreibt nie.
    static func fuehreAus(_ schritt: Schritt, journal url: URL, fs: CommanderDateisystem, volumes: VolumeAuskunft,
                          journalOrdner: URL, senke: (@Sendable (URL) throws -> Commander.JournalSenke)? = nil) throws -> Befund? {
        var befund = try analysiere(url, fs: fs, volumes: volumes)
        let werkzeug = Werkzeug(fs: fs, volumes: volumes, senke: senke)
        if schritt == .erledigtesZurueck {
            guard befund.angebote.contains(.rueckgaengigDesErledigten) else { throw Fehler.nichtMoeglich("nichts zurückzunehmen") }
            _ = try CommanderRueckgaengig(fs: fs, volumes: volumes, senke: senke, sperreOrdner: journalOrdner).ausfuehren(journal: url)
            return try analysiere(url, fs: fs, volumes: volumes)
        }
        let sperre = try CommanderSperre.nehmen(in: journalOrdner)
        defer { withExtendedLifetime(sperre) {} }
        switch schritt {
        case .erledigtesEintragen:
            guard befund.angebote.contains(.erledigtesEintragen) else { throw Fehler.nichtMoeglich("nichts einzutragen") }
            try werkzeug.erledigtesEintragen(befund)
        case .zwischendateien:
            guard !befund.zwischendateien.isEmpty else { throw Fehler.nichtMoeglich("keine Zwischendateien") }
            _ = try werkzeug.zwischendateienWeglegen(befund)
        case .fertigstellen(let nr): try werkzeug.ersetzenFertigstellen(befund, nr: nr)
        case .alteFassung(let nr): try werkzeug.alteFassungZurueckholen(befund, nr: nr)
        case .abschliessen:
            try werkzeug.abschliessen(befund)
            return nil
        case .erledigtesZurueck: break
        }
        befund = try analysiere(url, fs: fs, volumes: volumes)
        return befund
    }
}
