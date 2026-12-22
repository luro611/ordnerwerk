import Foundation
import Darwin

/// Wiederanlauf nach einem unterbrochenen Metadaten-Lauf (Block 5c, Entwurf 9.2 und 9.3). Liest die Journale ohne `ende` und ordnet jede
/// `absicht` ohne `fertig`/`fehler` über die **Inode am Zielnamen** ein (nie über Zeitstempel). **Nichts geschieht automatisch:** Der
/// Befund wird nur gelesen; verändert wird erst auf einen ausdrücklichen Schritt hin, mit frischer Einordnung davor.
///
/// Grundsätze: Eine Datei mit der Inode O (Original) ist nie ein Rest. Im Zustand „getauscht“ wird nie „W entfernt“. Reste gehen nur in den
/// Papierkorb (nie `unlink`). Hat das Ziel eine dritte Kennung, wird nichts außer den sicheren Resten angeboten. Ein Journal ohne `ende`
/// wird nie gelöscht; „Abschließen“ schreibt ein `ende`, nachdem der Nutzer den Befund gesehen hat.
enum MetadatenWiederanlauf {
    enum Status: String, Sendable, Equatable {
        /// `arbeit` (und evtl. `sicherung`), Ziel unverändert: nur Arbeitsreste.
        case nichtBegonnen
        /// `tausch` angekündigt, Ziel noch das Original.
        case nichtGetauscht
        /// Zielname trägt die Datei W (Z4/Z5): das Original liegt unter dem Arbeitsnamen oder schon in der Sicherung.
        case getauscht
        /// `tausch.rueck` ist geschehen: Ziel ist wieder das Original, unsere Datei liegt unter W.
        case zurueckgetauscht
        /// Das Journal kennt `fertig tausch`; höchstens Hilfsdateien liegen noch da.
        case fertig
        /// Kein Raten (dritte Kennung, Ziel fehlt, Merkmale nicht unterscheidbar, Original nicht auffindbar).
        case unklar
        /// Laufwerk nicht eingebunden: nichts tun.
        case nichtAngeschlossen
    }

    /// Warum etwas „unklar“ ist bzw. was zu beachten ist (die Oberfläche macht daraus Text).
    enum Hinweis: String, Sendable, Equatable {
        case keiner, dritteKennung, zielFehlt, mehrdeutig, originalNichtGefunden, laufwerkUnklar
    }

    enum Aktion: Hashable, Sendable {
        /// Arbeitsreste und überflüssige Sicherungskopien **in den Papierkorb**.
        case resteInPapierkorb(nr: Int)
        /// Journal vervollständigen: `fertig tausch` bzw. (nicht getauscht/zurückgetauscht) den Eintrag als verworfen schließen.
        case eintragNachtragen(nr: Int)
        /// Z4: Das Original liegt noch unter dem Arbeitsnamen in A und geht nach S.
        case originalInSicherung(nr: Int)
        /// Z4: Rück-Swap (nur wenn der Zielname W ist und der Name W das Original).
        case zurueckTauschen(nr: Int)

        var nr: Int {
            switch self {
            case .resteInPapierkorb(let n), .eintragNachtragen(let n), .originalInSicherung(let n), .zurueckTauschen(let n): n
            }
        }
    }

    struct Rest: Sendable, Equatable {
        var pfad: Commander.Pfad
        var kennung: Commander.Kennung
    }

    struct Datei: Sendable, Equatable {
        var nr: Int
        var ziel: Commander.Pfad
        /// `swap`, `ersetzen` oder `neu`.
        var modus: String
        var status: Status
        var hinweis: Hinweis = .keiner
        var reste: [Rest] = []
        /// Z4: Hier liegt das Original (unter dem Arbeitsnamen in A), solange es noch nicht in der Sicherung ist.
        var originalLiegtUnter: Commander.Pfad?
        /// Hier liegt das Original bzw. die Sicherungskopie (Sicherung S).
        var sicherungOrt: Commander.Pfad?
        /// Wohin das Original aus A kommt (Sicherungspfad laut Journal, heutiger Ort).
        var sicherungSoll: Commander.Pfad?
        var angebote: [Aktion] = []
        /// Noch nicht aufgelöst (blockiert einen neuen Lauf auf dieselbe Datei, bis der Befund angesehen wurde).
        var offen: Bool { status != .fertig }
    }

    struct Befund: Sendable {
        var url: URL
        var start: Date?
        var dateien: [Datei] = []
        var beschaedigt = false
        var abgeschnitten = false
        var hoechsteNr = 0
        /// Alle Angebote über alle Dateien.
        var angebote: [Aktion] { dateien.flatMap(\.angebote) }
        /// „Abschließen“ (= `ende`) ist erst erlaubt, wenn kein Original mehr unter dem Arbeitsnamen liegt und kein Laufwerk fehlt.
        var kannAbschliessen: Bool {
            !dateien.contains { ($0.status == .getauscht && $0.originalLiegtUnter != nil) || $0.status == .nichtAngeschlossen }
        }
        var offene: [Datei] { dateien.filter(\.offen) }
    }

    enum Fehler: Error, Equatable, Sendable {
        case nichtMoeglich(String)
    }

    // MARK: Hilfen

    /// Dasselbe Objekt? Mit dauerhaften IDs entscheidet nur die Inode (nicht Zeit, nicht Größe); sonst Art, Größe und mtime.
    static func gleichesObjekt(_ k: Commander.Kennung?, _ ref: Commander.Kennung?, dauerhaft: Bool) -> Bool {
        guard let k, let ref, k.art == ref.art else { return false }
        if dauerhaft { return k.inode == ref.inode }
        return k.groesse == ref.groesse && k.mtimeNs == ref.mtimeNs
    }

    private static let hilfsSuffixe = [".args", "_exiftool_tmp", ".quelle"]

    private static func nameText(_ p: Commander.Pfad) -> String { String(decoding: p.name, as: UTF8.self) }

    // MARK: Journal lesen (ohne Dateisystem)

    /// Je Nr die Zeilen (in Reihenfolge).
    private static func jeNr(_ j: Commander.JournalInhalt) -> [Int: [Commander.JournalZeile]] {
        var m: [Int: [Commander.JournalZeile]] = [:]
        for z in j.zeilen { if let n = z.nr { m[n, default: []].append(z) } }
        return m
    }

    /// Ziele der noch unaufgelösten Dateien eines Journals (ohne Dateisystem; für die Start-Prüfung, Entwurf 4 Schritt 0).
    static func unaufgeloesteZiele(_ j: Commander.JournalInhalt) -> Set<Commander.Pfad> {
        var r = Set<Commander.Pfad>()
        for (_, z) in jeNr(j) {
            guard let arb = z.last(where: { $0.t == "absicht" && $0.s == "arbeit" }), let ziel = arb.pfade?["ziel"] else { continue }
            if z.contains(where: { $0.t == "fehler" }) { continue }
            if z.contains(where: { $0.t == "fertig" && $0.s == "tausch" }) { continue }
            r.insert(ziel)
        }
        return r
    }

    /// Offene Journale (ohne `ende`), die eines der Ziele betreffen. Nur Lesen. Wird mit gehaltener Aktionssperre aufgerufen, damit ein
    /// laufendes Journal nie als unterbrochen erscheint.
    static func konflikte(mit ziele: [Commander.Pfad], journalOrdner: URL) -> [URL] {
        let wanted = Set(ziele)
        return Commander.Journal.offene(in: journalOrdner).filter { u in
            guard let j = try? Commander.Journal.lesen(url: u) else { return true }   // nicht lesbar: lieber verweigern
            return !unaufgeloesteZiele(j).isDisjoint(with: wanted)
        }
    }

    // MARK: Einordnung

    /// Ordnet ein unterbrochenes Journal ein. Verändert nichts.
    static func analysiere(_ url: URL, fs: CommanderDateisystem, volumes: VolumeAuskunft) throws -> Befund {
        let j = try Commander.Journal.lesen(url: url)
        var b = Befund(url: url)
        b.beschaedigt = j.beschaedigt
        b.abgeschnitten = j.abgeschnitten
        b.hoechsteNr = j.hoechsteNr
        b.start = j.kopf?.start.flatMap { ISO8601DateFormatter().date(from: $0) }
        for (nr, z) in jeNr(j).sorted(by: { $0.key < $1.key }) {
            if let d = einordnen(nr: nr, zeilen: z, fs: fs, volumes: volumes) { b.dateien.append(d) }
        }
        return b
    }

    /// Alle Journale ohne `ende` im Ordner, eingeordnet.
    static func offeneLaeufe(in ordner: URL, fs: CommanderDateisystem, volumes: VolumeAuskunft) -> [Befund] {
        Commander.Journal.offene(in: ordner).compactMap { try? analysiere($0, fs: fs, volumes: volumes) }
    }

    /// Die Tabelle 9.3 als Code. `nil`, wenn die Datei im Journal nicht (mehr) offen ist (`fehler`) oder keine `absicht arbeit` hat.
    static func einordnen(nr: Int, zeilen z: [Commander.JournalZeile], fs: CommanderDateisystem, volumes: VolumeAuskunft) -> Datei? {
        guard let arb = z.last(where: { $0.t == "absicht" && $0.s == "arbeit" }), let zielJ = arb.pfade?["ziel"] else { return nil }
        if z.contains(where: { $0.t == "fehler" }) { return nil }
        let tau = z.last(where: { $0.t == "absicht" && $0.s == "tausch" })
        let tauFertig = z.contains { $0.t == "fertig" && $0.s == "tausch" }
        let sich = z.last(where: { $0.t == "absicht" && $0.s == "sicherung" })
        let wFertig = z.last(where: { $0.t == "fertig" && $0.s == "arbeit" })
        let modus = tau?.extra?["modus"] ?? arb.extra?["modus"] ?? "ersetzen"
        let neu = modus == "neu"
        let reihenfolge: Set<String> = ["arbeit", "sicherung", "tausch", "tausch.rueck"]
        let letzte = z.last(where: { $0.t == "absicht" && reihenfolge.contains($0.s ?? "") })?.s ?? "arbeit"
        let o = arb.stats?["ziel"]
        let wRef = tau?.stats?["arbeit"] ?? wFertig?.stat
        let wJ = arb.pfade?["arbeit"] ?? tau?.pfade?["arbeit"]
        let aJ = arb.pfade?["arbeitsordner"]
        let sJ = tau?.pfade?["sicherung"] ?? arb.pfade?["sicherung"]

        var d = Datei(nr: nr, ziel: zielJ, modus: modus, status: .unklar)

        // Volume zuerst (Volume-UUID, dann heutiges `st_dev`): `CommanderIdentitaet`.
        var ref = o ?? wRef
        var synthetisch = false
        if ref == nil { ref = Commander.Kennung(art: Commander.Art.datei.rawValue, groesse: 0, mtimeNs: 0, inode: 0, geraet: 0); synthetisch = true }
        if ref?.volumeUUID == nil, let u = arb.extra?["volume"] { ref?.volumeUUID = u }
        guard let refK = ref else { return d }
        let ohneVolumeKennung = synthetisch && refK.volumeUUID == nil

        let zielBefund: CommanderIdentitaet.Befund
        let zielOrt: Commander.Pfad
        if ohneVolumeKennung {
            zielOrt = zielJ
            if let k = try? fs.kennung(zielJ) { zielBefund = .anders(k) } else { zielBefund = .fehlt }
        } else if let r = try? CommanderIdentitaet.pruefe(zielJ, journal: refK, fs: fs, volumes: volumes) {
            (zielBefund, zielOrt) = r
        } else { zielBefund = .unklar; zielOrt = zielJ }
        switch zielBefund {
        case .nichtAngeschlossen: d.status = .nichtAngeschlossen; return d
        case .unklar: d.status = .unklar; d.hinweis = .laufwerkUnklar; return d
        default: break
        }
        var dauerhaft = volumes.faehigkeiten(fuer: zielOrt.eltern.text).dauerhafteIDs
        if !ohneVolumeKennung, case .ort(let ort) = CommanderIdentitaet.aufloesen(zielJ, kennung: refK, volumes: volumes) { dauerhaft = ort.dauerhafteIDs }
        func ort(_ p: Commander.Pfad?) -> Commander.Pfad? {
            guard let p else { return nil }
            if ohneVolumeKennung { return p }
            if case .ort(let o) = CommanderIdentitaet.aufloesen(p, kennung: refK, volumes: volumes) { return o.pfad }
            return nil
        }
        let zk: Commander.Kennung?
        switch zielBefund { case .gleich(let k), .anders(let k): zk = k; default: zk = nil }

        let wOrt = ort(wJ), aOrt = ort(aJ), sOrt = ort(sJ)
        let zielIstO = !neu && gleichesObjekt(zk, o, dauerhaft: dauerhaft)
        let passtW = gleichesObjekt(zk, wRef, dauerhaft: dauerhaft)
        let zielIstW = passtW && !zielIstO
        // Volume ohne dauerhafte IDs, Ziel und W unter denselben Merkmalen: kein Raten.
        let mehrdeutig = zielIstO && passtW
        d.sicherungSoll = sOrt

        // Wo liegt das Original (Swap) bzw. die Sicherung?
        var originalInA: Commander.Pfad?
        if modus == "swap", let wOrt, let k = try? fs.kennung(wOrt), gleichesObjekt(k, o, dauerhaft: dauerhaft) { originalInA = wOrt }
        var sicherungOrt: Commander.Pfad?
        if modus != "neu" {
            var kandidaten: [Commander.Pfad] = []
            if let sOrt { kandidaten.append(sOrt) }
            if modus == "swap", let sOrt {
                // Wiederholter Versuch bei EEXIST legt `<Lauf>-2` an (Entwurf 9.2 Fall 1).
                let lauf = nameText(sOrt.eltern)
                kandidaten.append(sOrt.eltern.eltern.anhaengen(lauf + "-2").anhaengen(zielJ.name))
            }
            for p in kandidaten {
                guard let k = try? fs.kennung(p), k.artWert == .datei else { continue }
                if modus == "swap" { if gleichesObjekt(k, o, dauerhaft: dauerhaft) { sicherungOrt = p; break } }
                else {
                    // Sicherungskopie (Kopie-Betriebsart): die Kopie, die `absicht sicherung` kennt (oder jedenfalls vorhanden und nicht O).
                    if let t = sich?.stats?["sicherungTmp"], !gleichesObjekt(k, t, dauerhaft: dauerhaft) { continue }
                    if gleichesObjekt(k, o, dauerhaft: dauerhaft) && dauerhaft { continue }
                    sicherungOrt = p; break
                }
            }
        }
        d.sicherungOrt = sicherungOrt

        // Reste (Entwurf 9.3: Inode W ≠ O; ohne Kennung nur mit frisch gelesener Kennung im `.ordnerwerk-tmp`)
        func reste(mitW: Bool, mitSicherungskopie: Bool) -> [Rest] {
            var r: [Rest] = []
            func rest(_ p: Commander.Pfad, inode: UInt64?, zwischenname: Bool) -> Rest? {
                guard let k = try? fs.kennung(p), k.artWert == .datei, k.nlink == 1 else { return nil }
                // Eine Datei mit der Inode O ist nie ein Rest.
                if let o, gleichesObjekt(k, o, dauerhaft: dauerhaft) { return nil }
                // Bekannte Inode muss passen (dauerhafte IDs); sonst gilt die frisch gelesene Kennung, aber nur am bekannten Ort mit Namensmuster.
                if let inode, dauerhaft, k.inode != inode { return nil }
                if zwischenname, !Commander.istZwischenname(p.name) { return nil }
                return Rest(pfad: p, kennung: k)
            }
            if let wOrt, let aOrt, wOrt.eltern == aOrt, Commander.istZwischenname(wOrt.name), nameText(aOrt) == ".ordnerwerk-tmp" {
                if mitW, let x = rest(wOrt, inode: wRef?.inode, zwischenname: true) { r.append(x) }
                let wn = nameText(wOrt)
                for s in hilfsSuffixe {
                    if let x = rest(aOrt.anhaengen(wn + s), inode: nil, zwischenname: false) { r.append(x) }
                }
            }
            if mitSicherungskopie, modus == "ersetzen" {
                if let t = sich?.pfade?["sicherungTmp"].flatMap({ ort($0) }), Commander.istZwischenname(t.name) {
                    if let x = rest(t, inode: sich?.stats?["sicherungTmp"]?.inode, zwischenname: true) { r.append(x) }
                }
                if let s = sOrt, sich != nil, sOrt.map({ nameText($0.eltern.eltern) == ".ordnerwerk-sicherung" }) == true,
                   let k = try? fs.kennung(s), k.artWert == .datei, k.nlink == 1, !Commander.istZwischenname(s.name) {
                    let t = sich?.stats?["sicherungTmp"]
                    if gleichesObjekt(k, t, dauerhaft: dauerhaft), !(o != nil && gleichesObjekt(k, o, dauerhaft: dauerhaft)) {
                        r.append(Rest(pfad: s, kennung: k))
                    }
                }
                // Die Sicherungskopie wurde angelegt, aber `absicht sicherung` fehlt noch (Absturz davor, Entwurf 4 Schritt 7): kein Journaleintrag
                // kennt sie. Sie liegt als Zwischenname im Sicherungsordner dieses Laufs und ist so groß wie das Original.
                if sich == nil, letzte == "arbeit", let s = sOrt, let o,
                   let eintraege = try? fs.eintraege(in: s.eltern) {
                    for e in eintraege where Commander.istZwischenname(e.name) && e.kennung.artWert == .datei && e.kennung.nlink == 1 && e.kennung.groesse == o.groesse {
                        r.append(Rest(pfad: s.eltern.anhaengen(e.name), kennung: e.kennung))
                    }
                }
            }
            return r
        }

        if tauFertig {
            d.status = .fertig
            d.reste = reste(mitW: false, mitSicherungskopie: false)
            if !d.reste.isEmpty { d.angebote = [.resteInPapierkorb(nr: nr)] }
            return d
        }

        if mehrdeutig {
            d.status = .unklar; d.hinweis = .mehrdeutig
            d.reste = reste(mitW: false, mitSicherungskopie: false)
            if !d.reste.isEmpty { d.angebote = [.resteInPapierkorb(nr: nr)] }
            return d
        }

        switch letzte {
        case "arbeit", "sicherung", "tausch":
            if zielIstW, letzte == "tausch" {
                // getauscht
                d.status = .getauscht
                d.originalLiegtUnter = originalInA
                var angebote: [Aktion] = []
                switch modus {
                case "swap":
                    if originalInA != nil { angebote = [.originalInSicherung(nr: nr), .zurueckTauschen(nr: nr)] }
                    else if sicherungOrt != nil { angebote = [.eintragNachtragen(nr: nr)] }
                    else { d.status = .unklar; d.hinweis = .originalNichtGefunden }
                case "ersetzen":
                    if sicherungOrt != nil { angebote = [.eintragNachtragen(nr: nr)] }
                    else { d.status = .unklar; d.hinweis = .originalNichtGefunden }
                default: angebote = [.eintragNachtragen(nr: nr)]
                }
                // „A aufräumen erst danach“: solange das Original noch in A liegt, wird nichts weggelegt.
                if originalInA == nil {
                    d.reste = reste(mitW: false, mitSicherungskopie: false)
                    if !d.reste.isEmpty { angebote.append(.resteInPapierkorb(nr: nr)) }
                }
                d.angebote = angebote
                return d
            }
            if zielIstO || (neu && zk == nil) {
                d.status = letzte == "tausch" ? .nichtGetauscht : .nichtBegonnen
                d.reste = reste(mitW: true, mitSicherungskopie: true)
                d.angebote = d.reste.isEmpty ? [.eintragNachtragen(nr: nr)] : [.resteInPapierkorb(nr: nr)]
                return d
            }
            // Dritte Kennung oder Ziel fehlt: kein Raten, nur die sicheren Reste (W-Inode ≠ O).
            d.status = .unklar
            d.hinweis = zk == nil ? .zielFehlt : .dritteKennung
            d.reste = reste(mitW: true, mitSicherungskopie: false)
            if !d.reste.isEmpty { d.angebote = [.resteInPapierkorb(nr: nr)] }
            return d
        case "tausch.rueck":
            if zielIstO {
                d.status = .zurueckgetauscht
                d.reste = reste(mitW: true, mitSicherungskopie: false)
                d.angebote = d.reste.isEmpty ? [.eintragNachtragen(nr: nr)] : [.resteInPapierkorb(nr: nr)]
                return d
            }
            if zielIstW {
                // Rück-Swap nicht erfolgt: wie getauscht.
                d.status = .getauscht
                d.originalLiegtUnter = originalInA
                if originalInA != nil { d.angebote = [.originalInSicherung(nr: nr), .zurueckTauschen(nr: nr)] }
                else if sicherungOrt != nil { d.angebote = [.eintragNachtragen(nr: nr)] }
                else { d.status = .unklar; d.hinweis = .originalNichtGefunden }
                return d
            }
            d.status = .unklar
            d.hinweis = zk == nil ? .zielFehlt : .dritteKennung
            d.reste = reste(mitW: true, mitSicherungskopie: false)
            if !d.reste.isEmpty { d.angebote = [.resteInPapierkorb(nr: nr)] }
            return d
        default:
            return d
        }
    }

    // MARK: Schritte ausführen (nur auf Wunsch)

    struct Werkzeug: Sendable {
        var fs: CommanderDateisystem
        var volumes: VolumeAuskunft
        var senke: (@Sendable (URL) throws -> Commander.JournalSenke)? = nil

        init(fs: CommanderDateisystem, volumes: VolumeAuskunft, senke: (@Sendable (URL) throws -> Commander.JournalSenke)? = nil) {
            self.fs = fs; self.volumes = volumes; self.senke = senke
        }

        private func schreiber(_ url: URL) throws -> Commander.JournalSchreiber {
            Commander.JournalSchreiber(senke: try senke?(url) ?? Commander.DateiJournalSenke(vorhandene: url))
        }

        private func mitVolume(_ k: Commander.Kennung, _ p: Commander.Pfad) -> Commander.Kennung {
            var k = k
            let v = volumes.faehigkeiten(fuer: p.eltern.text)
            k.volumeUUID = v.volumeUUID; k.mountpunkt = v.mountpunkt
            return k
        }

        private func zeile(_ t: String, nr: Int, _ s: String?) -> Commander.JournalZeile {
            var z = Commander.JournalZeile(t: t); z.nr = nr; z.s = s; return z
        }

        private func datei(_ b: Befund, _ nr: Int) throws -> Datei {
            guard let d = b.dateien.first(where: { $0.nr == nr }) else { throw Fehler.nichtMoeglich("keine offene Datei") }
            return d
        }

        /// Reste in den Papierkorb (nie `unlink`). Pfade und Kennungen kommen aus der **frischen** Einordnung. Gibt die Zahl der weggelegten Dateien zurück.
        func resteWeglegen(_ b: Befund, nr: Int) throws -> Int {
            let d = try datei(b, nr)
            guard b.angebote.contains(.resteInPapierkorb(nr: nr)) else { throw Fehler.nichtMoeglich("keine Reste") }
            let w = try schreiber(b.url)
            var n = 0
            var fehlend = false
            for r in d.reste {
                var a = zeile("absicht", nr: nr, "wiederanlauf.papierkorb")
                a.typ = "wiederanlauf"; a.pfade = ["objekt": r.pfad]; a.stats = ["objekt": mitVolume(r.kennung, r.pfad)]
                try w.fest(a)
                do {
                    let gw = try CommanderPapierkorb.weglegen(r.pfad, erwartet: r.kennung, fs: fs, volumes: volumes)
                    var f = zeile("fertig", nr: nr, "wiederanlauf.papierkorb")
                    f.papierkorb = gw.ort
                    try w.lose(f)
                    n += 1
                } catch let x as Commander.SimulierterAbsturz { throw x }
                catch { fehlend = true }   // z. B. Volume ohne Papierkorb: bleibt liegen, wird gemeldet
            }
            // Leere Hilfsordner (nur wenn wirklich leer; nie etwas anderes entfernen).
            if !fehlend, d.reste.isEmpty == false { try? leereOrdnerAufraeumen(d) }
            try w.abschliessen()
            if fehlend { throw Fehler.nichtMoeglich("papierkorb") }
            return n
        }

        private func leereOrdnerAufraeumen(_ d: Datei) throws {
            for r in d.reste {
                var p = r.pfad.eltern
                for _ in 0..<2 {
                    let n = String(decoding: p.name, as: UTF8.self)
                    if n == ".ordnerwerk-tmp" || n == ".ordnerwerk-sicherung" || p.eltern.name == Commander.rohbytes(".ordnerwerk-sicherung") {
                        if let k = try? fs.kennung(p), k.istOrdner, let e = try? fs.eintraege(in: p), e.isEmpty {
                            try? fs.leerenOrdnerEntfernen(p, erwartet: k)
                        }
                    }
                    p = p.eltern
                }
            }
        }

        /// Z4: Original aus A in die Sicherung (`RENAME_EXCL`, kein Überschreiben).
        func originalInSicherung(_ b: Befund, nr: Int) throws {
            let d = try datei(b, nr)
            guard b.angebote.contains(.originalInSicherung(nr: nr)), let von = d.originalLiegtUnter, let nach = d.sicherungSoll else {
                throw Fehler.nichtMoeglich("Original liegt nicht mehr unter dem Arbeitsnamen")
            }
            guard try fs.kennung(nach) == nil else { throw Fehler.nichtMoeglich("Sicherungsname ist belegt") }
            guard let aK = try fs.kennung(von.eltern) else { throw Fehler.nichtMoeglich("Arbeitsordner fehlt") }
            let ordner = nach.eltern
            if try fs.kennung(ordner) == nil {
                let wurzel = ordner.eltern
                if try fs.kennung(wurzel) == nil {
                    guard let pK = try fs.kennung(wurzel.eltern), pK.istOrdner else { throw Fehler.nichtMoeglich("Bildordner fehlt") }
                    do { try fs.ordnerAnlegen(wurzel, modus: 0o700, eltern: pK) } catch Commander.DateiFehler.sys(let c) where c == EEXIST {}
                }
                do { try fs.ordnerAnlegen(ordner, modus: 0o700, eltern: try fs.kennung(wurzel)) } catch Commander.DateiFehler.sys(let c) where c == EEXIST {}
            }
            guard let sK = try fs.kennung(ordner), sK.istOrdner else { throw Fehler.nichtMoeglich("Sicherungsordner fehlt") }
            let ok = try fs.kennung(von)
            let w = try schreiber(b.url)
            var a = zeile("absicht", nr: nr, "wiederanlauf.sicherung")
            a.typ = "wiederanlauf"; a.pfade = ["von": von, "nach": nach]
            if let ok { a.stats = ["objekt": mitVolume(ok, von)] }
            try w.fest(a)
            let v = volumes.faehigkeiten(fuer: nach.eltern.text)
            try fs.umbenennen(von: von, nach: nach, modus: CommanderPapierkorb.modus(v), elternVon: aK, elternNach: sK)
            try? fs.sync(nach.eltern, voll: true)
            try? fs.sync(von.eltern, voll: true)
            var f = zeile("fertig", nr: nr, "wiederanlauf.sicherung")
            f.pfade = ["sicherung": nach]
            try w.lose(f)
            try w.abschliessen()
        }

        /// Z4: Rück-Swap. Nur wenn der Zielname noch W ist **und** der Name W noch das Original (Bedingung der frischen Einordnung).
        func zurueckTauschen(_ b: Befund, nr: Int) throws {
            let d = try datei(b, nr)
            guard b.angebote.contains(.zurueckTauschen(nr: nr)), let wOrt = d.originalLiegtUnter else {
                throw Fehler.nichtMoeglich("Zurücktauschen ist nicht mehr möglich")
            }
            guard let aK = try fs.kennung(wOrt.eltern), let pK = try fs.kennung(d.ziel.eltern) else { throw Fehler.nichtMoeglich("Ordner fehlt") }
            let w = try schreiber(b.url)
            var a = zeile("absicht", nr: nr, "tausch.rueck")   // fest, **vor** dem Rück-Swap (Entwurf 9.1)
            a.pfade = ["ziel": d.ziel, "arbeit": wOrt]
            a.grund = "wiederanlauf"
            try w.fest(a)
            try fs.tauschen(a: wOrt, b: d.ziel, elternA: aK, elternB: pK)
            try? fs.sync(d.ziel.eltern, voll: true)
            var f = zeile("fertig", nr: nr, "tausch.rueck")
            if let k = try fs.kennung(d.ziel) { f.stat = mitVolume(k, d.ziel) }
            try w.lose(f)
            try w.abschliessen()
        }

        /// Journal vervollständigen. `getauscht`: `fertig tausch` (damit Rückgängig es kennt). Sonst: den Eintrag als verworfen schließen.
        func eintragNachtragen(_ b: Befund, nr: Int) throws {
            let d = try datei(b, nr)
            guard b.angebote.contains(.eintragNachtragen(nr: nr)) else { throw Fehler.nichtMoeglich("nichts nachzutragen") }
            let w = try schreiber(b.url)
            if d.status == .getauscht {
                var f = zeile("fertig", nr: nr, "tausch")
                if let k = try fs.kennung(d.ziel) { f.stat = mitVolume(k, d.ziel) }
                if d.modus != "neu", let s = d.sicherungOrt { f.pfade = ["sicherung": s] }
                f.extra = ["modus": d.modus, "wiederanlauf": "ja"]
                try w.lose(f)
            } else {
                if d.status == .zurueckgetauscht, b.jetztFehlt(nr: nr, art: "fertig", s: "tausch.rueck") {
                    var f = zeile("fertig", nr: nr, "tausch.rueck")
                    if let k = try fs.kennung(d.ziel) { f.stat = mitVolume(k, d.ziel) }
                    try w.lose(f)
                }
                var x = zeile("fehler", nr: nr, nil)
                x.grund = d.status == .zurueckgetauscht ? "wiederanlauf.zurueckgetauscht" : "wiederanlauf.verworfen"
                try w.lose(x)
            }
            try w.abschliessen()
        }

        /// Schließt ein unterbrochenes Journal ab, nachdem der Nutzer den Befund gesehen hat. Danach gilt es nicht mehr als offen.
        func abschliessen(_ b: Befund) throws {
            guard b.kannAbschliessen else { throw Fehler.nichtMoeglich("ein Original liegt noch unter dem Arbeitsnamen oder ein Laufwerk fehlt") }
            let w = try schreiber(b.url)
            var z = Commander.JournalZeile(t: "ende")
            z.ergebnis = "unterbrochen"
            try w.fest(z)
        }
    }

    // MARK: Ein Schritt auf ausdrücklichen Wunsch

    enum Schritt: Equatable, Sendable, Hashable {
        case aktion(Aktion)
        case abschliessen
    }

    /// Führt **einen** Schritt aus. Ordnet vorher **neu** ein (der Zustand kann sich seit der Anzeige geändert haben) und nimmt die
    /// app-weite Aktionssperre (die des Commanders). Gibt die neue Einordnung zurück, nach „abschließen“ `nil`. Löscht nie, überschreibt nie.
    static func fuehreAus(_ schritt: Schritt, journal url: URL, fs: CommanderDateisystem, volumes: VolumeAuskunft,
                          sperreOrdner: URL = Commander.Journal.standardOrdner,
                          senke: (@Sendable (URL) throws -> Commander.JournalSenke)? = nil) throws -> Befund? {
        let sperre: CommanderSperre
        do { sperre = try CommanderSperre.nehmen(in: sperreOrdner) } catch { throw Fehler.nichtMoeglich("läuft schon eine Aktion") }
        defer { sperre.freigeben() }
        let befund = try analysiere(url, fs: fs, volumes: volumes)
        let w = Werkzeug(fs: fs, volumes: volumes, senke: senke)
        switch schritt {
        case .abschliessen:
            try w.abschliessen(befund)
            return nil
        case .aktion(let a):
            switch a {
            case .resteInPapierkorb(let nr): _ = try w.resteWeglegen(befund, nr: nr)
            case .eintragNachtragen(let nr): try w.eintragNachtragen(befund, nr: nr)
            case .originalInSicherung(let nr): try w.originalInSicherung(befund, nr: nr)
            case .zurueckTauschen(let nr): try w.zurueckTauschen(befund, nr: nr)
            }
            return try analysiere(url, fs: fs, volumes: volumes)
        }
    }
}

extension MetadatenWiederanlauf.Befund {
    /// Hat das Journal diese Zeile schon? (Aus dem Befund selbst nicht ableitbar, deshalb frisch gelesen.)
    func jetztFehlt(nr: Int, art: String, s: String) -> Bool {
        guard let j = try? Commander.Journal.lesen(url: url) else { return true }
        return !j.zeilen.contains { $0.nr == nr && $0.t == art && $0.s == s }
    }
}
