import Foundation
import CryptoKit
import Darwin

/// Plan (Vorschau) des Commanders (ENTWURF 7.1, 10.3, 10.6, 10.7, 10.11, 10.15). Reine Logik: liest nur, verändert nichts.
/// Der Plan nennt jeden Zug; das Token (`Bestaetigung`) bindet an einen Hash über **alle** Züge und Konfliktentscheidungen.
extension Commander {
    enum Aktion: String, Codable, Sendable { case kopieren, verschieben, papierkorb, umbenennen, ordnerAnlegen }
    enum Entscheidung: String, Codable, Sendable { case ueberspringen, beideBehalten, ersetzen }

    enum ZugArt: String, Codable, Sendable {
        case ordnerAnlegen        // neuer Ordner am Ziel (mkdir)
        case ordnerAbschluss      // Rechte/Flags/Zeiten/ACL des neu angelegten Ordners, nach seinem Inhalt
        case kopieren             // Datei: Zwischendatei, prüfen, auf den Zielnamen
        case linkKopieren         // Symlink wird selbst kopiert, nie verfolgt
        case verschiebenGleich    // `rename` auf demselben Volume (Datei, Link oder ganzer Ordner)
        case quelleEntfernen      // Phase B+C: Quelle (oberster Eintrag) als Ganzes in den Papierkorb, nur wenn alles geprüft
        case quelleLeerRaeumen    // Zusammenführen auf demselben Volume: Quellordner in den Papierkorb, nur wenn leer
        case papierkorb
        case umbenennen
    }

    /// Ein Schritt des Plans. Die Ausführung nimmt nur diese Züge und rechnet nichts neu.
    struct Zug: Codable, Sendable, Equatable {
        var nr: Int
        var art: ZugArt
        var quelle: Pfad?
        var ziel: Pfad?
        var quellKennung: Kennung?
        /// Ein vorhandenes Ziel (Konflikt) oder bei `umbenennen` dasselbe Objekt (nur Schreibweise).
        var zielKennung: Kennung?
        var quellEltern: Kennung?
        var zielEltern: Kennung?
        var entscheidung: Entscheidung?
        /// Index des obersten markierten Eintrags, zu dem der Zug gehört.
        var wurzel: Int
        var oberster: Bool
        /// Prüfsumme der Kopie (bei Verschieben immer, 10.3).
        var pruefsumme: Bool
        var zielVolumeUUID: String? = nil
    }

    enum UebersprungenGrund: String, Codable, Sendable {
        case geschuetzt, systembereich, paket, papierkorb, nichtGefunden, sonderdatei, keinZugriff
        case mountpunkt, mountpunktImOrdner, keinPapierkorb, konflikt, dieselbeDatei, identisch, artPasstNicht, nurInICloud
    }

    struct Uebersprungen: Codable, Sendable, Equatable {
        var pfad: Pfad
        var grund: UebersprungenGrund
        var wurzel: Int
    }

    enum Konfliktart: String, Codable, Sendable { case namensgleich, artPasstNicht, dieselbeDatei, doppeltImPlan }

    struct Konflikt: Codable, Sendable, Equatable {
        var quelle: Pfad
        var ziel: Pfad
        var art: Konfliktart
        var quellKennung: Kennung?
        var zielKennung: Kennung?
        /// Gleiche Größe und Zeit: nur „wahrscheinlich gleich“, solange keine Prüfsumme gelesen wurde (10.11).
        var wahrscheinlichGleich: Bool
        var entscheidung: Entscheidung
        var ersetzenErlaubt: Bool
    }

    enum PlanFehler: Codable, Sendable, Equatable {
        case keineQuellen
        case zielFehlt
        case zielKeinOrdner
        case zielGesperrt(String)
        case zielNichtSchreibbar
        case zielInQuelle(Pfad)
        case zuWenigPlatz(noetig: Int64, frei: Int64)
        case journalVolumeVoll(frei: Int64)
        case nameUngueltig
        case nameBelegt
        case quelleFehlt
        case geschuetzt(String)
    }

    enum Hinweis: Codable, Sendable, Equatable {
        case warnungSystemordner
        case quelleBleibt(wurzel: Int, grund: UebersprungenGrund)
        case iCloud(dateien: Int, bytes: Int64)
        case hardlinks(Int)
        case links(gesamt: Int, insLeere: Int)
        case platzErstNachLeerenDesPapierkorbs
        case volumeOhneAtomaresAnlegen
        case attributeGehenVerloren
        /// Verschieben über Laufwerke, die Quelle liegt auf einem Laufwerk ohne Papierkorb: sie wird nach dem geprüften Kopieren endgültig gelöscht.
        case quelleEndgueltig
    }

    struct PlanSummen: Codable, Sendable, Equatable {
        var anzahl = 0
        var bytes: Int64 = 0
        var konflikte = 0
    }

    struct Plan: Codable, Sendable, Equatable {
        var aktion: Aktion
        var quellen: [Pfad]
        var zielordner: Pfad?
        var zuege: [Zug] = []
        var uebersprungen: [Uebersprungen] = []
        var konflikte: [Konflikt] = []
        var fehler: [PlanFehler] = []
        var hinweise: [Hinweis] = []
        var summen = PlanSummen()
        var neuBytes: Int64 = 0
        /// F8 auf einem Laufwerk ohne Papierkorb: je oberstem Eintrag (`wurzel`) der Baum unter ihm (ohne die Wurzel), so wie
        /// ihn die Übersicht gezählt hat. Nur Einträge mit einem Baum hier dürfen endgültig gelöscht werden, und nur, wenn
        /// der Baum beim Löschen noch genau so aussieht (Prüfung 07.12.2026). Optional, damit ältere Pläne lesbar bleiben.
        var endgueltigBaeume: [Int: [Pfad: Kennung]]? = nil
        var hash = ""

        /// Wie viele vorhandene Dateien am Ziel ersetzt werden (alte Datei in den Papierkorb, 10.2).
        var ersetzenAnzahl: Int { zuege.filter { $0.art == .kopieren && $0.entscheidung == .ersetzen }.count }
        /// Bei mindestens einem Konflikt ist Ersetzen möglich (Schalter, Volume, Dateiart, Aktion).
        var ersetzenMoeglich: Bool { konflikte.contains { $0.ersetzenErlaubt } }
        var ersetzbareKonflikte: Int { konflikte.filter { $0.ersetzenErlaubt }.count }

        /// Die Anzahl, die die Bestätigung anzeigt: Einträge, nicht die Buchhaltungszüge.
        var anzahl: Int { summen.anzahl }

        /// Das Token entsteht nur, wenn kein Planfehler vorliegt und die angezeigte Anzahl zum Plan passt (3.1 Punkt 3).
        func bestaetigen(angezeigteAnzahl: Int) -> Bestaetigung? {
            guard fehler.isEmpty, !zuege.isEmpty, angezeigteAnzahl == anzahl else { return nil }
            return Bestaetigung(planHash: hash)
        }

        static func berechneHash(_ p: Plan) -> String {
            var kopie = p
            kopie.hash = ""
            let e = JSONEncoder()
            e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            let daten = (try? e.encode(kopie)) ?? Data()
            return SHA256.hash(data: daten).map { String(format: "%02x", $0) }.joined()
        }
    }

    /// Einmaliges Token: gebunden an den Plan-Hash, nach Beginn der Ausführung verbraucht (10.15).
    final class Bestaetigung: @unchecked Sendable {
        let planHash: String
        private let lock = NSLock()
        private var verbraucht = false
        init(planHash: String) { self.planHash = planHash }
        func verbrauchen(fuer hash: String) -> Bool {
            lock.lock(); defer { lock.unlock() }
            guard !verbraucht, hash == planHash else { return false }
            verbraucht = true
            return true
        }
    }

    /// Eingabe des Planers.
    struct PlanEingabe: Sendable {
        var aktion: Aktion
        var quellen: [Pfad]
        var zielordner: Pfad?
        /// Entscheidung je Quelleintrag (Pfad der Quelle). Fehlt einer, gilt `standard`.
        var entscheidungen: [Pfad: Entscheidung] = [:]
        var standard: Entscheidung = .ueberspringen
        var ersetzenFreigegeben = Schalter.ersetzenFreigeschaltet
        /// Nur bei `umbenennen` und `ordnerAnlegen`.
        var neuerName: [UInt8]? = nil
        var journalOrdner: URL = Journal.standardOrdner
        /// Prüfsumme auch beim Kopieren (Option, Frage 4). Beim Verschieben immer.
        var pruefsummeBeimKopieren = false
        /// E4: Dateien, die nur in iCloud liegen, werden beim Kopieren heruntergeladen. Ohne diese Zustimmung (Bestätigung)
        /// werden sie übersprungen. Schritt 3: Standard an, die Bestätigung nennt die Anzahl und Größe.
        var iCloudLaden = true
    }
}

/// Baut den Plan. Verändert nichts am Dateisystem.
enum CommanderPlaner {
    static let journalMindestPlatz: Int64 = 50 * 1024 * 1024
    static let reserveMindestens: Int64 = 100 * 1024 * 1024

    static func nameGueltig(_ n: [UInt8]) -> Bool {
        !n.isEmpty && n != [0x2e] && n != [0x2e, 0x2e] && n.count <= 255 && !n.contains(0x2f) && !n.contains(0x3a) && !n.contains(0)
    }

    private struct Bau {
        var plan: Commander.Plan
        var nr = 0
        var elternCache: [Commander.Pfad: Commander.Kennung?] = [:]
        var belegt: [Commander.Pfad: [String: Commander.OrdnerEintrag]] = [:]
        var geplant: [Commander.Pfad: Set<String>] = [:]
        /// Wurzeln, deren Quelle bei Verschieben über Volumes stehen bleiben muss (Grund bereits im Plan bekannt).
        var quelleBleibt: [Int: Commander.UebersprungenGrund] = [:]
        var iCloudDateien = 0
        var iCloudBytes: Int64 = 0
        var hardlinks = 0
        var links = 0
        var linksInsLeere = 0
    }

    static func erstellen(_ e: Commander.PlanEingabe, fs: CommanderDateisystem, volumes: VolumeAuskunft,
                          umgebung: CommanderSchutz.Umgebung,
                          abbruch: @escaping @Sendable () -> Bool = { false }) throws -> Commander.Plan {
        var b = Bau(plan: Commander.Plan(aktion: e.aktion, quellen: e.quellen, zielordner: e.zielordner))

        // Journal braucht Platz (10.1): mindestens 50 MB frei auf dem Datenvolume der App.
        var jo = Commander.Pfad(e.journalOrdner.path)
        while (try? fs.kennung(jo)) == nil, jo.bytes != [0x2f] { jo = jo.eltern }
        if let frei = fs.freierPlatz(bei: jo), frei < journalMindestPlatz { b.plan.fehler.append(.journalVolumeVoll(frei: frei)) }

        if e.quellen.isEmpty { b.plan.fehler.append(.keineQuellen) }

        switch e.aktion {
        case .papierkorb: try planePapierkorb(e, &b, fs, volumes, umgebung, abbruch)
        case .kopieren, .verschieben: try planeKopierenVerschieben(e, &b, fs, volumes, umgebung, abbruch)
        case .umbenennen: try planeUmbenennen(e, &b, fs, volumes, umgebung)
        case .ordnerAnlegen: try planeOrdnerAnlegen(e, &b, fs, volumes, umgebung)
        }
        return abschliessen(b)
    }

    // MARK: Gemeinsames

    private static func zug(_ b: inout Bau, _ art: Commander.ZugArt, quelle: Commander.Pfad? = nil, ziel: Commander.Pfad? = nil,
                            wurzel: Int, oberster: Bool, quellKennung: Commander.Kennung? = nil,
                            zielKennung: Commander.Kennung? = nil, quellEltern: Commander.Kennung? = nil,
                            zielEltern: Commander.Kennung? = nil, entscheidung: Commander.Entscheidung? = nil,
                            pruefsumme: Bool = false) {
        b.nr += 1
        b.plan.zuege.append(Commander.Zug(nr: b.nr, art: art, quelle: quelle, ziel: ziel, quellKennung: quellKennung,
                                          zielKennung: zielKennung, quellEltern: quellEltern, zielEltern: zielEltern,
                                          entscheidung: entscheidung, wurzel: wurzel, oberster: oberster, pruefsumme: pruefsumme))
    }

    private static func elternKennung(_ p: Commander.Pfad, _ b: inout Bau, _ fs: CommanderDateisystem) -> Commander.Kennung? {
        if let k = b.elternCache[p] { return k }
        let k = try? fs.kennung(p)
        b.elternCache[p] = .some(k)
        return k
    }

    private static func ueberspringen(_ b: inout Bau, _ p: Commander.Pfad, _ g: Commander.UebersprungenGrund, wurzel: Int) {
        b.plan.uebersprungen.append(.init(pfad: p, grund: g, wurzel: wurzel))
    }

    private static func grund(_ e: CommanderSchutz.Einstufung) -> Commander.UebersprungenGrund {
        switch e.grund {
        case .paket: .paket
        case .papierkorb: .papierkorb
        case .systembereich: .systembereich
        default: .geschuetzt
        }
    }

    private struct BaumEintrag { var pfad: Commander.Pfad; var kennung: Commander.Kennung }

    /// Zählt einen Baum (Symlinks nicht verfolgt, Mountpunkte nicht betreten). `mountpunkt` = mindestens einer gefunden.
    private static func zaehle(_ wurzel: Commander.Pfad, _ k: Commander.Kennung, fs: CommanderDateisystem,
                               mounts: Set<String>, abbruch: @Sendable () -> Bool) throws -> (anzahl: Int, bytes: Int64, mountpunkt: Bool) {
        var anzahl = 1, bytes = k.groesse, mount = false
        guard k.istOrdner else { return (1, k.groesse, false) }
        var stapel = [wurzel]
        while let ordner = stapel.popLast() {
            if abbruch() { throw Commander.DateiFehler.abgebrochen }
            for c in (try? fs.eintraege(in: ordner)) ?? [] {
                anzahl += 1
                let pfad = ordner.anhaengen(c.name)
                if c.kennung.istOrdner {
                    if c.kennung.geraet != k.geraet || mounts.contains(pfad.text) { mount = true; continue }
                    stapel.append(pfad)
                } else if c.kennung.artWert == .datei { bytes += c.kennung.groesse }
            }
        }
        return (anzahl, bytes, mount)
    }

    /// Der Baum unter `wurzel` (ohne sie) für das endgültige Löschen. Anders als `zaehle` bricht ein nicht lesbarer Ordner
    /// ab (`nil`): sonst stünde im Blatt weniger, als gelöscht würde. Andere Laufwerke werden nicht betreten (der Aufrufer hat
    /// Mountpunkte schon abgelehnt).
    private static func endgueltigBaum(_ wurzel: Commander.Pfad, _ k: Commander.Kennung, fs: CommanderDateisystem,
                                       abbruch: @Sendable () -> Bool) throws -> [Commander.Pfad: Commander.Kennung]? {
        var baum: [Commander.Pfad: Commander.Kennung] = [:]
        guard k.istOrdner else { return baum }
        var stapel = [wurzel]
        while let ordner = stapel.popLast() {
            if abbruch() { throw Commander.DateiFehler.abgebrochen }
            guard let eintraege = try? fs.eintraege(in: ordner) else { return nil }
            for c in eintraege {
                let pfad = ordner.anhaengen(c.name)
                baum[pfad] = c.kennung
                if c.kennung.istOrdner {
                    guard c.kennung.geraet == k.geraet else { return nil }
                    stapel.append(pfad)
                }
            }
        }
        return baum
    }

    // MARK: Papierkorb

    private static func planePapierkorb(_ e: Commander.PlanEingabe, _ b: inout Bau, _ fs: CommanderDateisystem,
                                        _ volumes: VolumeAuskunft, _ u: CommanderSchutz.Umgebung,
                                        _ abbruch: @Sendable () -> Bool) throws {
        for (i, q) in e.quellen.enumerated() {
            let einst = CommanderSchutz.einstufenEintrag(q.text, umgebung: u)
            guard einst.erlaubt(.papierkorb) else { ueberspringen(&b, q, grund(einst), wurzel: i); continue }
            guard let k = try fs.kennung(q) else { ueberspringen(&b, q, .nichtGefunden, wurzel: i); continue }
            if k.artWert == .sonstiges { ueberspringen(&b, q, .sonderdatei, wurzel: i); continue }
            let v = volumes.faehigkeiten(fuer: q.eltern.text)
            // Entscheidung von Lutz (06.12.2026): ohne Papierkorb auf dem Laufwerk wird endgültig gelöscht, mit Hinweis im Blatt.
            if v.nurLesen { ueberspringen(&b, q, .keinPapierkorb, wurzel: i); continue }
            let z = try zaehle(q, k, fs: fs, mounts: u.mountpunkte, abbruch: abbruch)
            if z.mountpunkt { ueberspringen(&b, q, .mountpunktImOrdner, wurzel: i); continue }
            if v.papierkorb != .ja {
                // Endgültig: genau den gezählten Baum festhalten; was beim Löschen anders aussieht, bleibt stehen.
                guard let baum = try endgueltigBaum(q, k, fs: fs, abbruch: abbruch) else { ueberspringen(&b, q, .keinZugriff, wurzel: i); continue }
                b.plan.endgueltigBaeume = (b.plan.endgueltigBaeume ?? [:]).merging([i: baum]) { $1 }
                if !b.plan.hinweise.contains(.quelleEndgueltig) { b.plan.hinweise.append(.quelleEndgueltig) }
            }
            if einst.warnung { b.plan.hinweise.append(.warnungSystemordner) }
            zug(&b, .papierkorb, quelle: q, wurzel: i, oberster: true, quellKennung: k,
                quellEltern: elternKennung(q.eltern, &b, fs))
            b.plan.summen.anzahl += z.anzahl
            b.plan.summen.bytes += z.bytes
        }
        if !b.plan.zuege.isEmpty { b.plan.hinweise.append(.platzErstNachLeerenDesPapierkorbs) }
    }

    // MARK: Umbenennen, Ordner anlegen

    private static func planeUmbenennen(_ e: Commander.PlanEingabe, _ b: inout Bau, _ fs: CommanderDateisystem,
                                        _ volumes: VolumeAuskunft, _ u: CommanderSchutz.Umgebung) throws {
        guard e.quellen.count == 1, let q = e.quellen.first else { b.plan.fehler.append(.keineQuellen); return }
        guard let n = e.neuerName, nameGueltig(n) else { b.plan.fehler.append(.nameUngueltig); return }
        let einst = CommanderSchutz.einstufenEintrag(q.text, umgebung: u)
        guard einst.erlaubt(.umbenennen) else { b.plan.fehler.append(.geschuetzt(grund(einst).rawValue)); return }
        guard let k = try fs.kennung(q) else { b.plan.fehler.append(.quelleFehlt); return }
        // Gleicher Name, Byte für Byte: nichts zu tun (kein Zug, kein Fehler; die Bestätigung bleibt aus).
        if n == q.name { return }
        guard fs.schreibbar(q.eltern) else { b.plan.fehler.append(.zielNichtSchreibbar); return }
        let v = volumes.faehigkeiten(fuer: q.eltern.text)
        if v.nurLesen { b.plan.fehler.append(.zielNichtSchreibbar); return }
        let ziel = q.eltern.anhaengen(n)
        var zielK: Commander.Kennung?
        if let vorhanden = try fs.kennung(ziel) {
            // Nur dasselbe Objekt unter nur geänderter Schreibweise oder Normalisierung darf unter „neuem“ Namen stehen (10.11).
            // Ein Hardlink-Geschwister (gleicher Inode, anderer Name) ist **nicht** dasselbe: `rename(2)` täte dort nichts.
            let gleichesObjekt = vorhanden.inode == k.inode && vorhanden.geraet == k.geraet
            let gleicherName = Commander.namensSchluessel(n, volume: v) == Commander.namensSchluessel(q.name, volume: v)
            guard gleichesObjekt, gleicherName else { b.plan.fehler.append(.nameBelegt); return }
            zielK = vorhanden
        }
        if einst.warnung { b.plan.hinweise.append(.warnungSystemordner) }
        zug(&b, .umbenennen, quelle: q, ziel: ziel, wurzel: 0, oberster: true, quellKennung: k, zielKennung: zielK,
            quellEltern: elternKennung(q.eltern, &b, fs), zielEltern: elternKennung(q.eltern, &b, fs))
        b.plan.summen.anzahl = 1
    }

    private static func planeOrdnerAnlegen(_ e: Commander.PlanEingabe, _ b: inout Bau, _ fs: CommanderDateisystem,
                                           _ volumes: VolumeAuskunft, _ u: CommanderSchutz.Umgebung) throws {
        b.plan.fehler.removeAll { $0 == .keineQuellen }
        guard let z = e.zielordner else { b.plan.fehler.append(.zielFehlt); return }
        guard let n = e.neuerName, nameGueltig(n) else { b.plan.fehler.append(.nameUngueltig); return }
        let zielK = try pruefeZielordner(z, &b, fs, u)
        guard let zk = zielK else { return }
        let ziel = z.anhaengen(n)
        if try fs.kennung(ziel) != nil { b.plan.fehler.append(.nameBelegt); return }
        zug(&b, .ordnerAnlegen, ziel: ziel, wurzel: 0, oberster: true, zielEltern: zk)
        b.plan.summen.anzahl = 1
    }

    /// Prüft einen Zielordner (vollständig aufgelöst, 10.5). `nil` = Fehler ist eingetragen.
    private static func pruefeZielordner(_ z: Commander.Pfad, _ b: inout Bau, _ fs: CommanderDateisystem,
                                         _ u: CommanderSchutz.Umgebung) throws -> Commander.Kennung? {
        let einst = CommanderSchutz.einstufenZielordner(z.text, umgebung: u)
        guard einst.alsZielErlaubt else { b.plan.fehler.append(.zielGesperrt(einst.grund?.rawValue ?? "geschuetzt")); return nil }
        guard let k = try fs.kennung(fs.kanonisch(z)) else { b.plan.fehler.append(.zielFehlt); return nil }
        guard k.istOrdner else { b.plan.fehler.append(.zielKeinOrdner); return nil }
        guard fs.schreibbar(z) else { b.plan.fehler.append(.zielNichtSchreibbar); return nil }
        if einst.warnung { b.plan.hinweise.append(.warnungSystemordner) }
        return k
    }

    // MARK: Kopieren und Verschieben

    private struct Kontext {
        var e: Commander.PlanEingabe
        var fs: CommanderDateisystem
        var zielVolume: VolumeFaehigkeiten
        var gleichesVolume: Bool
        var mounts: Set<String>
        var abbruch: @Sendable () -> Bool
        var ersetzenMoeglich: Bool
    }

    private static func planeKopierenVerschieben(_ e: Commander.PlanEingabe, _ b: inout Bau, _ fs: CommanderDateisystem,
                                                 _ volumes: VolumeAuskunft, _ u: CommanderSchutz.Umgebung,
                                                 _ abbruch: @escaping @Sendable () -> Bool) throws {
        guard let ziel = e.zielordner else { b.plan.fehler.append(.zielFehlt); return }
        guard let zk = try pruefeZielordner(ziel, &b, fs, u) else { return }
        let zielKanon = fs.kanonisch(ziel)
        let kette = (try? fs.identitaetskette(zielKanon)) ?? []
        let zv = volumes.faehigkeiten(fuer: zielKanon.text)
        if !zv.renameExcl { b.plan.hinweise.append(.volumeOhneAtomaresAnlegen) }
        if e.aktion == .verschieben, ["exfat", "msdos", "smbfs"].contains(zv.dateisystem) { b.plan.hinweise.append(.attributeGehenVerloren) }

        // Ersetzen nur mit Schalter, Papierkorb auf dem Zielvolume, `RENAME_EXCL` und dauerhaften IDs (10.2, 10.6, 10.7, O3; Lutz E6).
        let ersetzenMoeglich = e.ersetzenFreigegeben && zv.papierkorb == .ja && zv.renameExcl && zv.dauerhafteIDs && !zv.nurLesen
        var ctx = Kontext(e: e, fs: fs, zielVolume: zv, gleichesVolume: false, mounts: u.mountpunkte,
                          abbruch: abbruch, ersetzenMoeglich: ersetzenMoeglich)

        for (i, q) in e.quellen.enumerated() {
            if abbruch() { throw Commander.DateiFehler.abgebrochen }
            let vorhaben: CommanderSchutz.Vorhaben = e.aktion == .verschieben ? .verschiebenAus : .kopierenAus
            let einst = CommanderSchutz.einstufenEintrag(q.text, umgebung: u)
            guard einst.erlaubt(vorhaben) else { ueberspringen(&b, q, grund(einst), wurzel: i); continue }
            guard let k = try fs.kennung(q) else { ueberspringen(&b, q, .nichtGefunden, wurzel: i); continue }
            if k.artWert == .sonstiges { ueberspringen(&b, q, .sonderdatei, wurzel: i); continue }
            if q.mitC({ access($0, R_OK) }) != 0 && k.artWert != .symlink { ueberspringen(&b, q, .keinZugriff, wurzel: i); continue }
            if k.istOrdner, kette.contains(.init(dev: k.geraet, ino: k.inode)) {
                b.plan.fehler.append(.zielInQuelle(q)); continue   // Identitätskette, nicht Pfadpräfix (10.11)
            }
            if einst.warnung { b.plan.hinweise.append(.warnungSystemordner) }

            let qv = volumes.faehigkeiten(fuer: q.eltern.text)
            let gleich: Bool
            if let a = qv.geraet, let c = zv.geraet { gleich = a == c } else { gleich = k.geraet == zk.geraet }
            ctx.gleichesVolume = gleich
            if e.aktion == .verschieben && !gleich {
                // Quellvolume entscheidet (10.6): ohne Papierkorb dort bleibt „Verschieben über Volumes“ verweigert, Kopieren geht.
                // Entscheidung von Lutz (06.12.2026): Ohne Papierkorb auf der Quelle wird sie nach dem geprüften Kopieren
                // endgültig gelöscht; das Blatt sagt, dass das nicht rückgängig zu machen ist. Nur ein beschreibbares Laufwerk.
                if qv.nurLesen { ueberspringen(&b, q, .keinPapierkorb, wurzel: i); continue }
                if qv.papierkorb != .ja, !b.plan.hinweise.contains(.quelleEndgueltig) { b.plan.hinweise.append(.quelleEndgueltig) }
            }
            if e.aktion == .verschieben && gleich && k.istOrdner {
                let z = try zaehle(q, k, fs: fs, mounts: u.mountpunkte, abbruch: abbruch)
                if z.mountpunkt { ueberspringen(&b, q, .mountpunktImOrdner, wurzel: i); continue }
            }

            let anzahlVorher = b.plan.zuege.count
            try planeEintrag(&b, ctx, quelle: q, kennung: k, name: q.name, zielOrdner: zielKanon, zielOrdnerKennung: zk,
                             wurzel: i, oberster: true, wurzelKennung: k)
            if e.aktion == .verschieben && !gleich && b.plan.zuege.count > anzahlVorher {
                if let g = b.quelleBleibt[i] {
                    b.plan.hinweise.append(.quelleBleibt(wurzel: i, grund: g))
                } else {
                    zug(&b, .quelleEntfernen, quelle: q, wurzel: i, oberster: true, quellKennung: k,
                        quellEltern: elternKennung(q.eltern, &b, fs))
                }
            }
            if e.aktion == .verschieben && !gleich { b.plan.hinweise.append(.platzErstNachLeerenDesPapierkorbs) }
        }

        // Platz (10.11): konservativ, Reserve = max(1 %, 100 MB); der Papierkorb gibt keinen Platz frei.
        let noetig = b.plan.neuBytes
        if noetig > 0, let frei = fs.freierPlatz(bei: zielKanon) {
            let reserve = max(noetig / 100, reserveMindestens)
            if frei < noetig + reserve { b.plan.fehler.append(.zuWenigPlatz(noetig: noetig + reserve, frei: frei)) }
        }
        if b.iCloudDateien > 0 { b.plan.hinweise.append(.iCloud(dateien: b.iCloudDateien, bytes: b.iCloudBytes)) }
        if b.hardlinks > 0 { b.plan.hinweise.append(.hardlinks(b.hardlinks)) }
        if b.links > 0 { b.plan.hinweise.append(.links(gesamt: b.links, insLeere: b.linksInsLeere)) }
    }

    private static func geladen(_ b: inout Bau, _ ordner: Commander.Pfad, _ fs: CommanderDateisystem,
                                _ v: VolumeFaehigkeiten) -> [String: Commander.OrdnerEintrag] {
        if let c = b.belegt[ordner] { return c }
        var m: [String: Commander.OrdnerEintrag] = [:]
        for eintrag in (try? fs.eintraege(in: ordner)) ?? [] { m[Commander.namensSchluessel(eintrag.name, volume: v)] = eintrag }
        b.belegt[ordner] = m
        return m
    }

    /// „Name.ext“ → „Name 2.ext“ … auf Rohbytes (kein Neubau über `String`, 10.11). Prüft gegen vorhandene **und** geplante Namen.
    static func freierName(_ name: [UInt8], belegt: (String) -> Bool, volume v: VolumeFaehigkeiten) -> [UInt8] {
        var basis = name, ext: [UInt8] = []
        if let i = name.lastIndex(of: 0x2e), i != 0 { basis = Array(name[..<i]); ext = Array(name[i...]) }
        var n = 2
        while true {
            let kandidat = basis + Commander.rohbytes(" \(n)") + ext
            if !belegt(Commander.namensSchluessel(kandidat, volume: v)) { return kandidat }
            n += 1
        }
    }

    private static func planeEintrag(_ b: inout Bau, _ c: Kontext, quelle q: Commander.Pfad, kennung k: Commander.Kennung,
                                     name: [UInt8], zielOrdner zf: Commander.Pfad, zielOrdnerKennung zfk: Commander.Kennung?,
                                     wurzel: Int, oberster: Bool, wurzelKennung: Commander.Kennung) throws {
        if c.abbruch() { throw Commander.DateiFehler.abgebrochen }
        let verschieben = c.e.aktion == .verschieben
        let laedt = !(verschieben && c.gleichesVolume)     // `rename` lädt nichts herunter
        if k.artWert == .datei, k.nurInICloud, laedt, !c.e.iCloudLaden {
            ueberspringen(&b, q, .nurInICloud, wurzel: wurzel)
            if verschieben { b.quelleBleibt[wurzel] = .nurInICloud }
            return
        }
        let schluessel = Commander.namensSchluessel(name, volume: c.zielVolume)
        let vorhanden = geladen(&b, zf, c.fs, c.zielVolume)[schluessel]
        let schonGeplant = b.geplant[zf, default: []].contains(schluessel)

        var zielName = name
        var zielKennung: Commander.Kennung? = nil
        var entscheidung: Commander.Entscheidung? = nil
        var zusammenfuehren = false

        if vorhanden != nil || schonGeplant {
            let dieselbe = vorhanden.map { $0.kennung.inode == k.inode && $0.kennung.geraet == k.geraet } ?? false
            let vorhandenOrdner = vorhanden?.kennung.istOrdner ?? false
            // Fable-Befund 3: Ein Paket (`.app`, `.photoslibrary` …) wird nie mit einem vorhandenen Ordner oder Paket gleichen
            // Namens zusammengeführt. Sonst entstünde ein Gemisch aus zwei Paketen, und das Innere eines Pakets wäre Zielordner
            // (10.5 Stufe A2). Es bleibt ein gewöhnlicher Konflikt: Überspringen oder Beide behalten.
            let paketKonflikt = k.istOrdner && vorhandenOrdner
                && (CommanderVerzeichnis.istPaketName(String(decoding: name, as: UTF8.self))
                    || CommanderVerzeichnis.istPaketName(String(decoding: vorhanden?.name ?? [], as: UTF8.self)))
            // Ordner auf Ordner: zusammenführen, nur die Dateikonflikte darin werden abgefragt (3.3).
            if k.istOrdner && vorhandenOrdner && !schonGeplant && !dieselbe && !paketKonflikt {
                zusammenfuehren = true
                zielName = vorhanden?.name ?? name
            } else {
                let art: Commander.Konfliktart
                if schonGeplant && vorhanden == nil { art = .doppeltImPlan }
                else if dieselbe { art = .dieselbeDatei }
                else if let v = vorhanden, v.kennung.artWert != k.artWert { art = .artPasstNicht }
                else { art = .namensgleich }
                var wahl = c.e.entscheidungen[q] ?? c.e.standard
                // Ersetzen nur bei zwei echten Dateien gleichen Namens, nie bei Ordner, Link, derselben Datei (10.2, 3.3).
                // Beim Verschieben auf demselben Volume gibt es in Schritt S kein Ersetzen (nur Überspringen/Beide behalten).
                let ersetzenErlaubt = c.ersetzenMoeglich && art == .namensgleich && k.artWert == .datei && !(verschieben && c.gleichesVolume)
                if wahl == .ersetzen && !ersetzenErlaubt { wahl = .ueberspringen }
                if dieselbe && (wahl == .ersetzen || (wahl == .beideBehalten && verschieben)) { wahl = .ueberspringen }
                let zielP = zf.anhaengen(vorhanden?.name ?? name)
                let gleichAussehend = vorhanden.map { !$0.kennung.istOrdner && $0.kennung.groesse == k.groesse && $0.kennung.mtimeNs == k.mtimeNs } ?? false
                b.plan.konflikte.append(.init(quelle: q, ziel: zielP, art: art, quellKennung: k, zielKennung: vorhanden?.kennung,
                                              wahrscheinlichGleich: gleichAussehend, entscheidung: wahl, ersetzenErlaubt: ersetzenErlaubt))
                b.plan.summen.konflikte += 1
                switch wahl {
                case .ueberspringen:
                    if dieselbe { ueberspringen(&b, q, .dieselbeDatei, wurzel: wurzel); b.quelleBleibt[wurzel] = .dieselbeDatei; return }
                    // Nur beim Verschieben einer Datei über Volumes prüft die Ausführung, ob das Ziel per Prüfsumme gleich ist (E1, O8).
                    let pruefbar = verschieben && !c.gleichesVolume && art == .namensgleich && k.artWert == .datei
                    if !pruefbar {
                        let g: Commander.UebersprungenGrund = art == .artPasstNicht ? .artPasstNicht : (paketKonflikt ? .paket : .konflikt)
                        ueberspringen(&b, q, g, wurzel: wurzel)
                        if verschieben { b.quelleBleibt[wurzel] = g }
                        return
                    }
                    zielKennung = vorhanden?.kennung
                    entscheidung = .ueberspringen
                    zielName = vorhanden?.name ?? name
                case .beideBehalten:
                    let gesamt = b.geplant[zf, default: []]
                    let bel = b.belegt[zf] ?? [:]
                    zielName = freierName(name, belegt: { gesamt.contains($0) || bel[$0] != nil }, volume: c.zielVolume)
                    entscheidung = .beideBehalten
                case .ersetzen:
                    zielKennung = vorhanden?.kennung
                    entscheidung = .ersetzen
                    zielName = vorhanden?.name ?? name
                }
            }
        }

        let zielP = zf.anhaengen(zielName)
        b.geplant[zf, default: []].insert(Commander.namensSchluessel(zielName, volume: c.zielVolume))

        let qEltern = elternKennung(q.eltern, &b, c.fs)
        switch k.artWert {
        case .ordner:
            if verschieben && c.gleichesVolume {
                if zusammenfuehren {
                    try rekursiv(&b, c, q, k, zielP, vorhanden?.kennung, wurzel, wurzelKennung, anlegen: false, zielEltern: zfk)
                    zug(&b, .quelleLeerRaeumen, quelle: q, wurzel: wurzel, oberster: oberster, quellKennung: k, quellEltern: qEltern)
                } else {
                    let z = try zaehle(q, k, fs: c.fs, mounts: c.mounts, abbruch: c.abbruch)
                    zug(&b, .verschiebenGleich, quelle: q, ziel: zielP, wurzel: wurzel, oberster: oberster, quellKennung: k,
                        quellEltern: qEltern, zielEltern: zfk, entscheidung: entscheidung)
                    b.plan.summen.anzahl += z.anzahl
                    b.plan.summen.bytes += z.bytes
                }
            } else {
                try rekursiv(&b, c, q, k, zielP, vorhanden?.kennung, wurzel, wurzelKennung, anlegen: !zusammenfuehren, zielEltern: zfk)
            }
        case .datei, .symlink:
            if k.artWert == .symlink { b.links += 1; if c.fs.linkZeigtInsLeere(q) { b.linksInsLeere += 1 } }
            if k.nlink > 1 && k.artWert == .datei { b.hardlinks += 1 }
            if k.nurInICloud && laedt && k.artWert == .datei { b.iCloudDateien += 1; b.iCloudBytes += k.groesse }
            if verschieben && c.gleichesVolume {
                zug(&b, .verschiebenGleich, quelle: q, ziel: zielP, wurzel: wurzel, oberster: oberster, quellKennung: k,
                    quellEltern: qEltern, zielEltern: zfk, entscheidung: entscheidung)
            } else if k.artWert == .symlink {
                zug(&b, .linkKopieren, quelle: q, ziel: zielP, wurzel: wurzel, oberster: oberster, quellKennung: k,
                    quellEltern: qEltern, zielEltern: zfk, entscheidung: entscheidung)
            } else {
                zug(&b, .kopieren, quelle: q, ziel: zielP, wurzel: wurzel, oberster: oberster, quellKennung: k,
                    zielKennung: zielKennung, quellEltern: qEltern, zielEltern: zfk, entscheidung: entscheidung,
                    pruefsumme: verschieben || c.e.pruefsummeBeimKopieren)
                if entscheidung != .ueberspringen { b.plan.neuBytes += k.groesse }
            }
            b.plan.summen.anzahl += 1
            b.plan.summen.bytes += k.groesse
        case .sonstiges:
            ueberspringen(&b, q, .sonderdatei, wurzel: wurzel)
            if verschieben { b.quelleBleibt[wurzel] = .sonderdatei }
        }
    }

    private static func rekursiv(_ b: inout Bau, _ c: Kontext, _ q: Commander.Pfad, _ k: Commander.Kennung,
                                 _ zielP: Commander.Pfad, _ vorhandenK: Commander.Kennung?, _ wurzel: Int,
                                 _ wurzelKennung: Commander.Kennung, anlegen: Bool, zielEltern: Commander.Kennung?) throws {
        // Fable-Befund 4: Ein Unterordner, der sich nicht lesen lässt, darf nicht als leerer Ordner „kopiert“ gelten (der Bericht
        // sagte sonst „fertig“, obwohl sein Inhalt fehlt). Er wird mit Grund übersprungen, beim Verschieben bleibt die Quelle.
        let kinderRoh: [Commander.OrdnerEintrag]
        do { kinderRoh = try c.fs.eintraege(in: q) }
        catch {
            ueberspringen(&b, q, .keinZugriff, wurzel: wurzel)
            b.quelleBleibt[wurzel] = .keinZugriff
            return
        }
        if anlegen {
            zug(&b, .ordnerAnlegen, quelle: q, ziel: zielP, wurzel: wurzel, oberster: q == c.e.quellen[wurzel],
                quellKennung: k, quellEltern: elternKennung(q.eltern, &b, c.fs), zielEltern: zielEltern)
            b.plan.summen.anzahl += 1
            b.belegt[zielP] = [:]
        }
        let kinder = kinderRoh.sorted { $0.name.lexicographicallyPrecedes($1.name) }
        for kind in kinder {
            let kp = q.anhaengen(kind.name)
            if kind.kennung.istOrdner, kind.kennung.geraet != wurzelKennung.geraet || c.mounts.contains(kp.text) {
                ueberspringen(&b, kp, .mountpunkt, wurzel: wurzel)
                b.quelleBleibt[wurzel] = .mountpunkt
                continue
            }
            if kind.kennung.artWert == .sonstiges {
                ueberspringen(&b, kp, .sonderdatei, wurzel: wurzel)
                b.quelleBleibt[wurzel] = .sonderdatei
                continue
            }
            if kind.kennung.artWert != .symlink && !kind.kennung.istOrdner && kp.mitC({ access($0, R_OK) }) != 0 {
                ueberspringen(&b, kp, .keinZugriff, wurzel: wurzel)
                b.quelleBleibt[wurzel] = .keinZugriff
                continue
            }
            try planeEintrag(&b, c, quelle: kp, kennung: kind.kennung, name: kind.name, zielOrdner: zielP, zielOrdnerKennung: vorhandenK,
                             wurzel: wurzel, oberster: false, wurzelKennung: wurzelKennung)
        }
        // Immer ein Abschlusszug (auch beim Zusammenführen): er hält den Ordner im Inventar der Quelle; Attribute setzt er
        // nur an Ordnern, die der Lauf selbst angelegt hat.
        zug(&b, .ordnerAbschluss, quelle: q, ziel: zielP, wurzel: wurzel, oberster: false, quellKennung: k)
    }

    private static func abschliessen(_ b: Bau) -> Commander.Plan {
        var p = b.plan
        // Nur Hinweise einmal.
        var gesehen: [Commander.Hinweis] = []
        p.hinweise = p.hinweise.filter { h in if gesehen.contains(h) { return false }; gesehen.append(h); return true }
        if p.aktion == .umbenennen || p.aktion == .ordnerAnlegen { p.summen.anzahl = p.zuege.isEmpty ? 0 : 1 }
        p.hash = Commander.Plan.berechneHash(p)
        return p
    }
}

extension Commander.Kennung {
    /// iCloud-Datei ohne Inhalt (`SF_DATALESS`).
    var nurInICloud: Bool { flags & Commander.Eintrag.flagDataless != 0 }
}
