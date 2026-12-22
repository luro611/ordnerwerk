import Foundation
import Darwin

/// Baustein „Rechte“: Zugriffsrechte (lesen, schreiben, ausführen) und Gruppe von Dateien und Ordnern ändern, auch rekursiv.
/// Risiko HOCH, deshalb: erst Vorschau, ausdrückliche Bestätigung (bei viel oder Rekursion zusätzlich das Wort tippen),
/// Protokoll VOR dem Ändern, Rückgängig nur bei unveränderten Einträgen. Nie: Besitzer ändern (braucht Administrator),
/// Sonderbits (setuid, setgid, sticky), ACLs, Flags oder Attribute anfassen, Symlinks folgen oder Volumes wechseln.
enum Rechte {
    /// Ohne Bestätigung passiert nichts. Sie entsteht nur bei passender Anzahl, ohne sperrenden Konflikt und (wo nötig) mit dem Wort.
    struct Bestaetigung: Sendable { fileprivate init() {} }

    static let rechteMaske: UInt16 = 0o777
    static let sonderMaske: UInt16 = 0o7000
    /// Ab so vielen Änderungen verlangt die App das Wort.
    static let wortAb = 100
    /// Ab so vielen Änderungen gibt es zusätzlich eine Warnung.
    static let vieleAb = 1000
    /// Mehr Einträge zeigt und ändert ein Lauf nicht.
    static let maxEintraege = 100_000

    struct Einstellung: Sendable, Equatable {
        /// Neue Rechte (9 Bits); `nil` = unverändert.
        var dateiModus: UInt16?
        var ordnerModus: UInt16?
        /// Neue Gruppe; `nil` = unverändert.
        var gruppe: gid_t?
        var rekursiv = false
        var istLeer: Bool { dateiModus == nil && ordnerModus == nil && gruppe == nil }
    }

    enum Art: String, Codable, Sendable { case datei, ordner }

    enum Konflikt: String, Sendable, Equatable {
        /// Sperren den ganzen Lauf:
        case ausgesperrt, gesperrterOrt, gruppeNichtErlaubt
        /// Der Eintrag wird übersprungen, der Lauf bleibt möglich:
        case fremderBesitzer
        var blockiert: Bool { self != .fremderBesitzer }
    }

    enum Warnung: String, Sendable, Equatable, CaseIterable { case andereSchreiben, paket, geschuetzterBereich }

    struct Zeile: Sendable, Equatable, Identifiable {
        var id: String { pfad }
        let pfad: String
        let art: Art
        let altModus: UInt16          // alle 12 Bits (mit Sonderbits)
        let neuModus: UInt16          // alle 12 Bits, Sonderbits unverändert
        let altGid: UInt32
        let neuGid: UInt32
        let uid: UInt32
        let inode: UInt64
        let geraet: Int32
        let konflikt: Konflikt?
        let warnungen: [Warnung]
        var aendert: Bool { altModus != neuModus || altGid != neuGid }
        /// Wird ausgeführt: ändert etwas und hat keinen Konflikt.
        var ausfuehrbar: Bool { aendert && konflikt == nil }
    }

    struct Vorschau: Sendable, Equatable {
        let einstellung: Einstellung
        let zeilen: [Zeile]
        /// Symlinks, Sonderdateien, andere Volumes und Paketinneres: nicht angefasst.
        let uebersprungen: Int
        let zuViele: Bool

        var auszufuehren: [Zeile] { zeilen.filter(\.ausfuehrbar) }
        var schonSo: Int { zeilen.filter { !$0.aendert && $0.konflikt == nil }.count }
        var fremde: Int { zeilen.filter { $0.konflikt == .fremderBesitzer }.count }
        var hatSperrendenKonflikt: Bool { zuViele || zeilen.contains { $0.konflikt?.blockiert == true } }
        var warnungen: Set<Warnung> { Set(auszufuehren.flatMap(\.warnungen)) }
        var vieleEintraege: Bool { auszufuehren.count > vieleAb }
        /// Muss Lutz das Wort eintippen?
        var brauchtWort: Bool {
            einstellung.rekursiv || !warnungen.isEmpty || vieleEintraege || auszufuehren.count >= wortAb
        }

        /// `wortOk`: das Wort wurde richtig getippt (nur nötig, wenn `brauchtWort`).
        func bestaetigen(angezeigteAnzahl: Int, wortOk: Bool) -> Bestaetigung? {
            guard !hatSperrendenKonflikt, !auszufuehren.isEmpty, angezeigteAnzahl == auszufuehren.count else { return nil }
            guard !brauchtWort || wortOk else { return nil }
            return Bestaetigung()
        }
    }

    // MARK: Anzeige-Hilfen

    /// „rwxr-xr-x“
    static func symbolisch(_ m: UInt16) -> String {
        let z: [(UInt16, Character)] = [(0o400, "r"), (0o200, "w"), (0o100, "x"), (0o040, "r"), (0o020, "w"), (0o010, "x"),
                                        (0o004, "r"), (0o002, "w"), (0o001, "x")]
        return String(z.map { m & $0.0 != 0 ? $0.1 : "-" })
    }
    /// „755“
    static func oktal(_ m: UInt16) -> String { String(m & rechteMaske, radix: 8).leftPad(3) }

    static func benutzerName(_ uid: UInt32) -> String {
        getpwuid(uid).map { String(cString: $0.pointee.pw_name) } ?? String(uid)
    }
    static func gruppenName(_ gid: UInt32) -> String {
        getgrgid(gid).map { String(cString: $0.pointee.gr_name) } ?? String(gid)
    }

    /// Gruppen, in die der angemeldete Benutzer selbst gehört (nur diese darf macOS ohne Administrator setzen).
    static func eigeneGruppen() -> [gid_t] {
        var n = getgroups(0, nil)
        var g = [gid_t](repeating: 0, count: max(Int(n), 0))
        if n > 0 { n = getgroups(n, &g); g = Array(g.prefix(Int(max(n, 0)))) }
        return Array(Set(g + [getegid()])).sorted()
    }

    // MARK: Vorschau

    /// Rechnet aus, was geändert würde. Verändert nichts. `erlaubteGruppen` und `uid` sind für Tests ersetzbar.
    static func vorschau(pfade: [String], einstellung e: Einstellung,
                         umgebung: CommanderSchutz.Umgebung = .system(),
                         uid: uid_t = geteuid(), erlaubteGruppen: Set<gid_t> = Set(eigeneGruppen()),
                         maxEintraege: Int = Rechte.maxEintraege,
                         abbruch: () -> Bool = { Task.isCancelled }) throws -> Vorschau {
        var zeilen: [Zeile] = []
        var weg = 0
        var zuViele = false
        var gesehen = Set<String>()
        let gruppeOk = e.gruppe.map(erlaubteGruppen.contains) ?? true

        func aufnehmen(_ pfad: String, _ st: stat, _ art: Art, gesperrt: Bool, warnungen: [Warnung]) {
            let alt = UInt16(st.st_mode & 0o7777)
            let wunsch = art == .datei ? e.dateiModus : e.ordnerModus
            let neu = wunsch.map { (alt & sonderMaske) | ($0 & rechteMaske) } ?? alt
            let gid = e.gruppe ?? st.st_gid
            var konflikt: Konflikt?
            var w = warnungen
            if gesperrt { konflikt = .gesperrterOrt }
            else if !gruppeOk && e.gruppe != nil && gid != st.st_gid { konflikt = .gruppeNichtErlaubt }
            else if st.st_uid != uid { konflikt = .fremderBesitzer }
            else if neu != alt {
                let noetig: UInt16 = art == .ordner ? 0o500 : 0o400
                if neu & noetig != noetig { konflikt = .ausgesperrt }
            }
            if neu != alt, neu & 0o002 != 0 { w.append(.andereSchreiben) }
            zeilen.append(Zeile(pfad: pfad, art: art, altModus: alt, neuModus: neu, altGid: st.st_gid, neuGid: gid, uid: st.st_uid,
                                inode: UInt64(st.st_ino), geraet: Int32(st.st_dev), konflikt: konflikt, warnungen: w))
        }

        for wurzel in pfade {
            if abbruch() { throw CancellationError() }
            let top = wurzel.count > 1 && wurzel.hasSuffix("/") ? String(wurzel.dropLast()) : wurzel
            var st = stat()
            guard lstat(top, &st) == 0 else { weg += 1; continue }
            let typ = st.st_mode & S_IFMT
            guard typ == S_IFREG || typ == S_IFDIR else { weg += 1; continue }       // Symlinks und Sonderdateien nie
            let ein = CommanderSchutz.einstufenEintrag(top, umgebung: umgebung)
            let gesperrt = !ein.erlaubt(.umbenennen)
            var wa: [Warnung] = []
            if ein.warnung { wa.append(.geschuetzterBereich) }
            let istPaket = typ == S_IFDIR && CommanderVerzeichnis.istPaketName((top as NSString).lastPathComponent)
            if istPaket { wa.append(.paket) }
            let geraet = st.st_dev
            if gesehen.insert(top).inserted { aufnehmen(top, st, typ == S_IFDIR ? .ordner : .datei, gesperrt: gesperrt, warnungen: wa) }
            guard e.rekursiv, typ == S_IFDIR, !istPaket, !gesperrt else { continue }
            var stapel = [top]
            while let ordner = stapel.popLast() {
                if abbruch() { throw CancellationError() }
                guard let namen = try? FileManager.default.contentsOfDirectory(atPath: ordner) else { weg += 1; continue }
                for n in namen.sorted() {
                    let p = ordner + "/" + n
                    var s = stat()
                    guard lstat(p, &s) == 0 else { continue }
                    let t = s.st_mode & S_IFMT
                    guard t == S_IFREG || t == S_IFDIR else { weg += 1; continue }
                    if t == S_IFDIR, s.st_dev != geraet { weg += 1; continue }        // anderes Volume (Mountpunkt)
                    guard gesehen.insert(p).inserted else { continue }
                    if zeilen.count >= maxEintraege { zuViele = true; break }
                    if t == S_IFDIR {
                        let paket = CommanderVerzeichnis.istPaketName(n)
                        aufnehmen(p, s, .ordner, gesperrt: false, warnungen: paket && !wa.contains(.paket) ? wa + [.paket] : wa)
                        if paket { weg += 1 } else { stapel.append(p) }                                  // Paketinneres bleibt unberührt
                    } else {
                        aufnehmen(p, s, .datei, gesperrt: false, warnungen: wa)
                    }
                }
                if zuViele { break }
            }
        }
        return Vorschau(einstellung: e, zeilen: zeilen, uebersprungen: weg, zuViele: zuViele)
    }

    // MARK: Protokoll

    struct Schritt: Codable, Sendable, Equatable {
        let pfad: String
        let inode: UInt64
        let geraet: Int32
        let altModus: UInt16
        let neuModus: UInt16
        let altGid: UInt32
        let neuGid: UInt32
    }

    struct Protokoll: Codable, Sendable, Equatable, Identifiable {
        var id: UUID
        var datum: Date
        var schritte: [Schritt]
        /// `false`, solange der Lauf noch nicht zu Ende geschrieben hat (Absturz oder Abbruch mittendrin).
        var abgeschlossen: Bool
        var rueckgaengigAm: Date?
    }

    struct ProtokollSpeicher: Sendable {
        let ordner: URL
        static var standard: ProtokollSpeicher {
            ProtokollSpeicher(ordner: AppOrdner.basis.appendingPathComponent("Rechte", isDirectory: true))
        }
        private func datei(_ id: UUID) -> URL { ordner.appendingPathComponent("\(id.uuidString).json") }
        private var encoder: JSONEncoder { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return e }
        private var decoder: JSONDecoder { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }
        func speichern(_ p: Protokoll) throws {
            try FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
            // Ohne `.completeFileProtection`: damit scheitert das Schreiben bei gesperrtem Bildschirm (Lauf mit gesperrtem Mac, Tests).
            try encoder.encode(p).write(to: datei(p.id), options: [.atomic])
        }
        /// Neueste zuerst.
        func alle() -> [Protokoll] {
            let urls = (try? FileManager.default.contentsOfDirectory(at: ordner, includingPropertiesForKeys: nil)) ?? []
            return urls.filter { $0.pathExtension == "json" }
                .compactMap { try? decoder.decode(Protokoll.self, from: Data(contentsOf: $0)) }
                .sorted { $0.datum > $1.datum }
        }
    }

    struct Bericht: Sendable, Equatable {
        var protokoll: Protokoll
        var geaendert: Int { protokoll.schritte.count }
        var uebersprungen: [Umbenennen.Uebersprungen] = []
        /// Das Protokoll konnte nicht geschrieben werden: dann wird nichts geändert.
        var ohneProtokoll = false
    }

    // MARK: Ändern

    /// Setzt Modus und Gruppe, ohne Links zu folgen (`AT_SYMLINK_NOFOLLOW`). Davor wird der Eintrag noch einmal mit `lstat`
    /// geprüft (gleiche Inode, gleicher Besitzer, Modus und Gruppe wie erwartet). Über ein offenes Handle geht es nicht überall:
    /// Dateien ohne jedes Recht (000) lassen sich auf macOS gar nicht öffnen.
    private static func setze(pfad: String, inode: UInt64, geraet: Int32, erwartet: (modus: UInt16, gid: UInt32),
                              ziel: (modus: UInt16, gid: UInt32), uid: uid_t) -> Umbenennen.Grund? {
        var st = stat()
        guard lstat(pfad, &st) == 0 else { return errno == ENOENT ? .fehlt : .fehler }
        let typ = st.st_mode & S_IFMT
        guard typ == S_IFREG || typ == S_IFDIR, UInt64(st.st_ino) == inode, Int32(st.st_dev) == geraet, st.st_uid == uid,
              UInt16(st.st_mode & 0o7777) == erwartet.modus, st.st_gid == erwartet.gid else { return .geaendert }
        if ziel.gid != st.st_gid, fchownat(AT_FDCWD, pfad, uid_t.max, ziel.gid, AT_SYMLINK_NOFOLLOW) != 0 { return .fehler }
        // Ein Gruppenwechsel löscht auf macOS setuid/setgid von allein: den Modus danach neu lesen und notfalls nachsetzen.
        var jetzt = erwartet.modus
        if ziel.gid != st.st_gid {
            var s2 = stat()
            if lstat(pfad, &s2) == 0 { jetzt = UInt16(s2.st_mode & 0o7777) }
        }
        if ziel.modus != jetzt, fchmodat(AT_FDCWD, pfad, mode_t(ziel.modus), AT_SYMLINK_NOFOLLOW) != 0 {
            if ziel.gid != st.st_gid { _ = fchownat(AT_FDCWD, pfad, uid_t.max, st.st_gid, AT_SYMLINK_NOFOLLOW) }   // halbe Änderung zurücknehmen
            return .fehler
        }
        return nil
    }

    /// Führt aus. Das Protokoll wird zuerst geschrieben; gelingt das nicht, ändert sich nichts.
    static func anwenden(_ v: Vorschau, bestaetigung: Bestaetigung, speicher: ProtokollSpeicher, uid: uid_t = geteuid(),
                         abbruch: () -> Bool = { false }) -> Bericht {
        let ziele = v.auszufuehren
        let alle = ziele.map { Schritt(pfad: $0.pfad, inode: $0.inode, geraet: $0.geraet, altModus: $0.altModus, neuModus: $0.neuModus,
                                       altGid: $0.altGid, neuGid: $0.neuGid) }
        var p = Protokoll(id: UUID(), datum: Date(), schritte: alle, abgeschlossen: false, rueckgaengigAm: nil)
        guard (try? speicher.speichern(p)) != nil else {
            return Bericht(protokoll: Protokoll(id: p.id, datum: p.datum, schritte: [], abgeschlossen: true, rueckgaengigAm: nil),
                           uebersprungen: [], ohneProtokoll: true)
        }
        var fertig: [Schritt] = []
        var uebersprungen: [Umbenennen.Uebersprungen] = []
        for (z, s) in zip(ziele, alle) {
            if abbruch() { break }
            if let grund = setze(pfad: z.pfad, inode: z.inode, geraet: z.geraet, erwartet: (z.altModus, z.altGid),
                                 ziel: (z.neuModus, z.neuGid), uid: uid) {
                uebersprungen.append(.init(pfad: z.pfad, grund: grund))
            } else { fertig.append(s) }
        }
        p.schritte = fertig
        p.abgeschlossen = true
        if (try? speicher.speichern(p)) == nil {
            // Das erste Protokoll (mit allen geplanten Schritten) bleibt liegen; Rückgängig prüft den echten Zustand.
            p.schritte = alle
        }
        return Bericht(protokoll: p, uebersprungen: uebersprungen)
    }

    // MARK: Rückgängig

    struct RueckgaengigBericht: Sendable, Equatable {
        var zurueck = 0
        var uebersprungen: [Umbenennen.Uebersprungen] = []
    }

    /// Stellt alten Modus und alte Gruppe wieder her, nur wo noch genau der Wert steht, den dieser Lauf gesetzt hat.
    /// Einträge, die noch den alten Wert haben (Lauf kam dort nicht an), bleiben still liegen.
    static func rueckgaengig(_ p: Protokoll, speicher: ProtokollSpeicher, uid: uid_t = geteuid()) -> RueckgaengigBericht {
        var b = RueckgaengigBericht()
        guard p.rueckgaengigAm == nil else { return b }
        var rest: [Schritt] = []
        for s in p.schritte {
            guard DateiStat.lese(s.pfad) != nil else { b.uebersprungen.append(.init(pfad: s.pfad, grund: .fehlt)); continue }
            var st = stat()
            guard lstat(s.pfad, &st) == 0 else { b.uebersprungen.append(.init(pfad: s.pfad, grund: .fehler)); rest.append(s); continue }
            let jetzt = (modus: UInt16(st.st_mode & 0o7777), gid: UInt32(st.st_gid))
            if jetzt == (s.altModus, s.altGid) { continue }                                   // nichts zu tun
            guard UInt64(st.st_ino) == s.inode, Int32(st.st_dev) == s.geraet, jetzt == (s.neuModus, s.neuGid) else {
                b.uebersprungen.append(.init(pfad: s.pfad, grund: .geaendert)); continue
            }
            if let g = setze(pfad: s.pfad, inode: s.inode, geraet: s.geraet, erwartet: (s.neuModus, s.neuGid),
                             ziel: (s.altModus, s.altGid), uid: uid) {
                b.uebersprungen.append(.init(pfad: s.pfad, grund: g)); if g == .fehler { rest.append(s) }
            } else { b.zurueck += 1 }
        }
        var neu = p
        if rest.isEmpty { neu.rueckgaengigAm = Date() } else { neu.schritte = rest }
        try? speicher.speichern(neu)
        return b
    }
}

private extension String {
    func leftPad(_ n: Int) -> String { count >= n ? self : String(repeating: "0", count: n - count) + self }
}
