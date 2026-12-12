import Foundation
import CryptoKit
import Darwin

/// „Packen und Originale löschen“ (ENTWURF-Komprimieren.md, Teil B). Gelöscht wird endgültig, darum gilt überall:
/// Im Zweifel bleibt alles stehen.
///
/// Ablauf: Gründe zum Sperren prüfen und jeden Eintrag mit seiner Identität erfassen (`erfassen`), packen, die ZIP-Datei
/// sichern und gegenlesen, probeweise auf den Mac entpacken und jede Datei vergleichen (`packenUndPruefen`), Bestätigung
/// durch Eintippen der Dateizahl, dann Datei für Datei löschen, jede direkt davor noch einmal geprüft (`loeschen`).
/// Alle Zugriffe auf die Originale laufen über POSIX-Aufrufe, damit Namen Byte für Byte erhalten bleiben.
enum PackenLoeschen {
    typealias K = Komprimieren

    // MARK: Gründe zum Sperren

    enum Grund: String, Sendable, Equatable {
        case windows, teilen, verschiedeneOrdner, gleicheNamen, zielInQuelle
        case fehlt, nichtLesbar, sonderdatei, cloudPlatzhalter, verwechselbareNamen, schreibgeschuetzt
        case mediathek, systemordner, dateisystem, zweitesLaufwerk, zusatzdaten, linkNachAussen, zeilenumbruch
        case zuViele, leer, platzZiel, platzMac, siebenZipFehlt, zielNichtBeschreibbar
    }

    struct Sperre: Error, Sendable, Equatable {
        let grund: Grund
        /// Betroffene Pfade (höchstens ein paar) oder Mengenangaben.
        var betroffen: [String] = []
        init(_ grund: Grund, _ betroffen: [String] = []) { self.grund = grund; self.betroffen = Array(betroffen.prefix(5)) }
    }

    /// Was sich schon an den Einstellungen ablesen lässt (ohne die Dateien zu durchsuchen).
    static func grundAusEinstellungen(quellen: [String], fuerWindows: Bool, zerlegen: Bool) -> Grund? {
        if fuerWindows { return .windows }
        if zerlegen { return .teilen }
        if quellen.isEmpty { return .leer }
        if K.gemeinsamerOrdner(quellen) == nil { return .verschiedeneOrdner }
        if gleicheNamen(quellen.map { ($0 as NSString).lastPathComponent }) != nil { return .gleicheNamen }
        return nil
    }

    /// Schlüssel, unter dem sich zwei Namen auf anderen Dateisystemen in die Quere kämen (Groß/Klein, Umlaut-Schreibweise).
    static func faltung(_ name: String) -> [UInt8] {
        Array(name.precomposedStringWithCanonicalMapping.lowercased().utf8)
    }

    /// Das erste Paar, das sich nur in Groß/Klein oder Schreibweise unterscheidet (oder ganz gleich heißt).
    static func gleicheNamen(_ namen: [String]) -> (String, String)? {
        var da: [[UInt8]: String] = [:]
        for n in namen {
            if let alt = da[faltung(n)] { return (alt, n) }
            da[faltung(n)] = n
        }
        return nil
    }

    static let paketEndungen: Set<String> = ["app", "photoslibrary", "photolibrary", "musiclibrary", "tvlibrary", "aplibrary",
                                             "migratedphotolibrary", "imovielibrary", "fcpbundle", "lrcat", "lrdata", "lrlibrary",
                                             "logicx", "band", "sparsebundle", "backupbundle"]

    static func istMediathek(_ name: String) -> Bool { paketEndungen.contains((name as NSString).pathExtension.lowercased()) }

    /// Ordner, aus denen nie gelöscht wird.
    static func istSystemordner(_ pfad: String, home: String = NSHomeDirectory()) -> Bool {
        if pfad == "/" || home == pfad || home.hasPrefix(pfad + "/") { return true }
        let cloud = [home + "/Library/Mobile Documents/", home + "/Library/CloudStorage/"]
        if cloud.contains(where: { pfad.hasPrefix($0) }) { return false }
        let gesperrt = ["/System", "/Library", "/Applications", "/usr", "/bin", "/sbin", "/private/etc", home + "/Library"]
        return gesperrt.contains { pfad == $0 || pfad.hasPrefix($0 + "/") }
    }

    static func inDerCloud(_ pfad: String, home: String = NSHomeDirectory()) -> Bool {
        [home + "/Library/Mobile Documents", home + "/Library/CloudStorage"].contains { pfad == $0 || pfad.hasPrefix($0 + "/") }
    }

    enum Dateisystem: Sendable, Equatable { case gut, grob, gesperrt }

    static func dateisystem(art: String) -> Dateisystem {
        switch art {
        case "apfs", "hfs", "smbfs": .gut
        case "msdos", "exfat": .grob
        default: .gesperrt
        }
    }

    static func volume(_ pfad: String) -> (art: String, lokal: Bool)? {
        var s = statfs()
        guard statfs(pfad, &s) == 0 else { return nil }
        let art = withUnsafeBytes(of: s.f_fstypename) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return (art, s.f_flags & UInt32(MNT_LOCAL) != 0)
    }

    // MARK: Erweiterte Attribute

    /// Vom System oder beim Laden aus dem Netz gesetzte Angaben, deren Verlust niemandem schadet.
    static let egaleAttribute: Set<String> = ["com.apple.quarantine", "com.apple.provenance", "com.apple.macl", "com.apple.lastuseddate#PS",
                                              "com.apple.metadata:kMDItemWhereFroms", "com.apple.metadata:kMDItemDownloadedDate",
                                              "com.apple.TextEncoding"]

    /// Erweiterte Attribute, die ins ZIP nicht mitkommen und deren Verlust etwas ausmacht (Ressourcengabel, Tags, Kommentare …).
    static func bleibendeAttribute(_ pfad: String) -> [String] {
        // Was sich nicht sicher lesen lässt, gilt als „hat Zusatzdaten“.
        let laenge = listxattr(pfad, nil, 0, XATTR_NOFOLLOW)
        if laenge == 0 || (laenge < 0 && errno == ENOTSUP) { return [] }
        guard laenge > 0 else { return ["?"] }
        var puffer = [CChar](repeating: 0, count: laenge)
        let n = listxattr(pfad, &puffer, laenge, XATTR_NOFOLLOW)
        guard n > 0 else { return ["?"] }
        let namen = puffer.prefix(n).split(separator: 0).map { String(decoding: $0.map { UInt8(bitPattern: $0) }, as: UTF8.self) }
        return namen.filter { name in
            if egaleAttribute.contains(name) { return false }
            if name == "com.apple.FinderInfo" {
                var info = [UInt8](repeating: 0, count: 32)
                let g = getxattr(pfad, name, &info, 32, 0, XATTR_NOFOLLOW)
                return g < 0 || info.contains { $0 != 0 }
            }
            return true
        }
    }

    // MARK: Erfassen

    struct Identitaet: Sendable, Codable, Equatable {
        var geraet: Int32
        var inode: UInt64
        var groesse: Int64
        var geaendert: Int64
        var status: Int64

        init(_ s: stat) {
            geraet = Int32(s.st_dev); inode = UInt64(s.st_ino); groesse = Int64(s.st_size)
            geaendert = Int64(s.st_mtimespec.tv_sec) * 1_000_000_000 + Int64(s.st_mtimespec.tv_nsec)
            status = Int64(s.st_ctimespec.tv_sec) * 1_000_000_000 + Int64(s.st_ctimespec.tv_nsec)
        }
    }

    enum Art: String, Sendable, Codable { case datei, ordner, link }

    struct Eintrag: Sendable, Equatable {
        /// Pfad unterhalb des gemeinsamen Ordners.
        let rel: String
        let art: Art
        let id: Identitaet
        var linkZiel: String?
        var mehrfach = false
        var name: String { (rel as NSString).lastPathComponent }
    }

    struct Plan: Sendable, Equatable {
        let quellen: [String]
        /// Gemeinsamer Ordner der Quellen.
        let basis: String
        let namen: [String]
        let zielBasis: String
        let zielName: String
        let mitPasswort: Bool
        /// In der Reihenfolge, in der sie gefunden wurden: jeder Ordner vor seinem Inhalt.
        let eintraege: [Eintrag]
        let groesse: Int64
        var dateiAnzahl: Int { eintraege.lazy.filter { $0.art != .ordner }.count }
        var zielPfad: String { zielBasis + "/" + zielName }
    }

    private static let cloudOhneInhalt: UInt32 = 0x4000_0000        // SF_DATALESS
    private static let gesperrtFlags: UInt32 = UInt32(UF_IMMUTABLE) | UInt32(UF_APPEND) | UInt32(SF_IMMUTABLE) | UInt32(SF_APPEND) | 0x0010_0000

    private static func lstatt(_ pfad: String) -> stat? {
        var s = stat()
        return lstat(pfad, &s) == 0 ? s : nil
    }

    private static func liesLink(_ pfad: String) -> String? {
        var puffer = [UInt8](repeating: 0, count: Int(PATH_MAX) * 2)
        let n = puffer.withUnsafeMutableBytes { readlink(pfad, $0.baseAddress!.assumingMemoryBound(to: CChar.self), $0.count) }
        guard n >= 0 else { return nil }
        return String(validating: puffer.prefix(n), as: UTF8.self)
    }

    /// Alle Namen eines Ordners, roh. `nil`, wenn er nicht gelesen werden kann oder ein Name kein gültiges UTF-8 ist.
    static func namenRoh(_ ordner: String) -> [String]? {
        guard let d = opendir(ordner) else { return nil }
        defer { closedir(d) }
        var r: [String] = []
        errno = 0
        while let e = readdir(d) {
            let bytes = withUnsafeBytes(of: &e.pointee.d_name) { Array($0.prefix(Int(e.pointee.d_namlen))) }
            guard let name = String(validating: bytes, as: UTF8.self) else { return nil }
            if name != "." && name != ".." { r.append(name) }
        }
        return errno == 0 ? r.sorted { Array($0.utf8).lexicographicallyPrecedes(Array($1.utf8)) } : nil
    }

    /// Prüft alle Sperrgründe und erfasst jeden Eintrag. Verändert nichts.
    static func erfassen(quellen: [String], zielBasis gewaehlt: String?, fuerWindows: Bool, zerlegen: Bool, mitPasswort: Bool,
                         siebenZipPfad: String? = K.siebenZip(), home: String = NSHomeDirectory(),
                         abbruch: () -> Bool = { false }) throws -> Plan {
        if let g = grundAusEinstellungen(quellen: quellen, fuerWindows: fuerWindows, zerlegen: zerlegen) { throw Sperre(g) }
        if mitPasswort && siebenZipPfad == nil { throw Sperre(.siebenZipFehlt) }
        guard let basis = K.gemeinsamerOrdner(quellen) else { throw Sperre(.verschiedeneOrdner) }
        let zielBasis = gewaehlt ?? basis
        let namen = quellen.map { ($0 as NSString).lastPathComponent }
        let basisEcht = echterPfad(URL(fileURLWithPath: basis))
        let zielEcht = echterPfad(URL(fileURLWithPath: zielBasis))
        guard lstatt(zielBasis).map({ $0.st_mode & S_IFMT == S_IFDIR }) == true, access(zielBasis, W_OK) == 0 else { throw Sperre(.zielNichtBeschreibbar, [zielBasis]) }

        for n in namen {
            let q = basisEcht + "/" + n
            guard let s = lstatt(basis + "/" + n) else { throw Sperre(.fehlt, [basis + "/" + n]) }
            if istSystemordner(q, home: home) || volume(q) == nil { throw Sperre(.systemordner, [q]) }
            if s.st_mode & S_IFMT == S_IFDIR && (zielEcht == q || zielEcht.hasPrefix(q + "/")) { throw Sperre(.zielInQuelle, [q]) }
        }
        if let k = basisEcht.split(separator: "/").map(String.init).first(where: istMediathek) { throw Sperre(.mediathek, [k]) }
        for ort in [basis, zielBasis] {
            guard let v = volume(ort), dateisystem(art: v.art) != .gesperrt else { throw Sperre(.dateisystem, [ort]) }
        }
        guard let elternStat = lstatt(basis) else { throw Sperre(.fehlt, [basis]) }

        var eintraege: [Eintrag] = []
        var groesse: Int64 = 0
        var gesperrt: [Grund: [String]] = [:]
        func merke(_ g: Grund, _ p: String) { if (gesperrt[g]?.count ?? 0) < 5 { gesperrt[g, default: []].append(p) } }
        let ich = geteuid()

        // Stapel statt Rekursion; ein Ordner kommt immer vor seinem Inhalt in die Liste.
        var offen: [(rel: String, eltern: stat)] = namen.reversed().map { ($0, elternStat) }
        while let (rel, eltern) = offen.popLast() {
            if abbruch() { throw CancellationError() }
            let pfad = basis + "/" + rel
            guard let s = lstatt(pfad) else { throw Sperre(.fehlt, [pfad]) }
            let name = (rel as NSString).lastPathComponent
            let typ = s.st_mode & S_IFMT
            let art: Art
            switch typ {
            case S_IFREG: art = .datei
            case S_IFDIR: art = .ordner
            case S_IFLNK: art = .link
            default: merke(.sonderdatei, pfad); continue
            }
            if s.st_dev != elternStat.st_dev { merke(.zweitesLaufwerk, pfad); continue }
            if s.st_flags & cloudOhneInhalt != 0 || (art == .datei && name.hasPrefix(".") && name.hasSuffix(".icloud")) { merke(.cloudPlatzhalter, pfad); continue }
            if s.st_flags & gesperrtFlags != 0 || access(basis + "/" + (rel as NSString).deletingLastPathComponent, W_OK) != 0
                || (eltern.st_mode & S_ISVTX != 0 && eltern.st_uid != ich && s.st_uid != ich) { merke(.schreibgeschuetzt, pfad) }
            if istMediathek(name) { merke(.mediathek, pfad) }
            if name.contains("\n") || name.contains("\r") { merke(.zeilenumbruch, pfad) }
            if !bleibendeAttribute(pfad).isEmpty { merke(.zusatzdaten, pfad) }
            var e = Eintrag(rel: rel, art: art, id: Identitaet(s))
            if art == .datei {
                if access(pfad, R_OK) != 0 { merke(.nichtLesbar, pfad) }
                groesse += Int64(s.st_size)
                e.mehrfach = s.st_nlink > 1
            } else if art == .link {
                guard let z = liesLink(pfad) else { merke(.nichtLesbar, pfad); continue }
                e.linkZiel = z
                // 7-Zip stellt Links nach außen nicht unverändert wieder her.
                if mitPasswort && !Archive.linkBleibtDrin(pfad: rel, ziel: z) { merke(.linkNachAussen, pfad) }
            }
            eintraege.append(e)
            if eintraege.count > K.maxEintraege { throw Sperre(.zuViele) }
            if art == .ordner {
                if access(pfad, R_OK | X_OK | W_OK) != 0 { merke(.schreibgeschuetzt, pfad) }
                guard let kinder = namenRoh(pfad) else { merke(.nichtLesbar, pfad); continue }
                if let (a, b) = gleicheNamen(kinder) { merke(.verwechselbareNamen, pfad + "/" + a + " · " + b) }
                for k in kinder.reversed() { offen.append((rel + "/" + k, s)) }
            }
        }
        // Zuerst, was sich nicht beheben lässt.
        let reihenfolge: [Grund] = [.sonderdatei, .zweitesLaufwerk, .cloudPlatzhalter, .mediathek, .schreibgeschuetzt, .nichtLesbar,
                                    .verwechselbareNamen, .zeilenumbruch, .linkNachAussen, .zusatzdaten]
        for g in reihenfolge { if let p = gesperrt[g] { throw Sperre(g, p) } }
        guard eintraege.contains(where: { $0.art != .ordner }) else { throw Sperre(.leer) }

        let basisName = namen.count == 1 ? namen[0] : "Archiv"
        return Plan(quellen: quellen, basis: basis, namen: namen, zielBasis: zielBasis,
                    zielName: K.freierZipName(basisName, in: zielBasis), mitPasswort: mitPasswort, eintraege: eintraege, groesse: groesse)
    }

    // MARK: Packen und prüfen

    struct Einstellung: Sendable {
        var pruefOrdner: URL
        var siebenZipPfad: String? = K.siebenZip()
        var freierPlatz: @Sendable (String) -> Int64? = Archive.freierPlatz
        static var standard: Einstellung {
            let c = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            return Einstellung(pruefOrdner: c.appendingPathComponent("de.lurohome.Ordnerwerk/Pruefkopie", isDirectory: true))
        }
    }

    enum Phase: Sendable, Equatable { case erfassen, packen, sichern, entpacken, vergleichen(Int, Int), loeschen(Int, Int) }

    struct Fehler: Error, Sendable, Equatable {
        enum Art: String, Sendable { case packen, sichern, gegenprobe, entpacken, abweichung, geaendert, hilfsdateien, abgebrochen }
        let art: Art
        var hinweise: [String] = []
        init(_ art: Art, _ hinweise: [String] = []) { self.art = art; self.hinweise = Array(hinweise.prefix(5)) }
    }

    /// Fertig geprüft, aber noch nichts gelöscht.
    struct Geprueft: Sendable, Equatable {
        let plan: Plan
        let zip: String
        let zipId: Identitaet
        let zipSumme: String
        let protokoll: K.Protokoll
        /// Namen, die Windows nicht anlegen kann.
        let windowsNamen: [String]
        let windowsAnzahl: Int
        let mehrfachVerknuepft: Int
        let grobesDateisystem: Bool
        let cloud: Bool
        /// Gilt nur, wenn die Zahl der Dateien genau eingetippt wurde.
        func bestaetigen(eingabe: String) -> Bestaetigung? {
            eingabe.trimmingCharacters(in: .whitespaces) == String(plan.dateiAnzahl) ? Bestaetigung() : nil
        }
    }

    struct Bestaetigung: Sendable { fileprivate init() {} }

    static func windowsUntauglich(_ rel: String) -> Bool {
        let n = (rel as NSString).lastPathComponent
        return n.contains { ":\\*?\"<>|".contains($0) } || n.unicodeScalars.contains { $0.value < 32 }
            || n.hasSuffix(" ") || n.hasSuffix(".") || n.utf8.count > 255 || rel.utf16.count > 240
    }

    /// Schreibt alles im Cache des Macs wirklich auf den Datenträger (bzw. auf den Server).
    private static func sichern(_ pfad: String, ordner: Bool = false) -> Bool {
        let fd = open(pfad, ordner ? O_RDONLY | O_DIRECTORY : O_RDWR | O_NOFOLLOW)
        guard fd >= 0 else { return false }
        var ok = fcntl(fd, F_FULLFSYNC) == 0 || fsync(fd) == 0
        // Manche Netzlaufwerke kennen für Ordner kein fsync; die Datei selbst zählt.
        if !ok && ordner && (errno == ENOTSUP || errno == EINVAL) { ok = true }
        return close(fd) == 0 && ok
    }

    /// SHA-256 ohne Cache, ohne Links zu folgen, nur für gewöhnliche Dateien.
    static func summe(_ pfad: String, abbruch: () -> Bool = { false }, kopieNach ziel: Int32? = nil) -> Data? {
        let fd = open(pfad, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var s = stat()
        guard fstat(fd, &s) == 0, s.st_mode & S_IFMT == S_IFREG else { return nil }
        _ = fcntl(fd, F_NOCACHE, 1)
        var hasher = SHA256()
        var puffer = [UInt8](repeating: 0, count: max(1, min(1 << 20, Int(s.st_size))))
        while true {
            if abbruch() { return nil }
            let n = puffer.withUnsafeMutableBytes { read(fd, $0.baseAddress, $0.count) }
            if n < 0 { return nil }
            if n == 0 { break }
            let gut = puffer.withUnsafeBytes { p -> Bool in
                let teil = UnsafeRawBufferPointer(rebasing: p[0..<n])
                hasher.update(bufferPointer: teil)
                guard let ziel else { return true }
                return write(ziel, teil.baseAddress, n) == n
            }
            if !gut { return nil }
        }
        return Data(hasher.finalize())
    }

    private struct Lauf { let status: Int32; let meldungen: [String] }

    /// Führt ein Werkzeug aus und sammelt seine Fehlerausgabe. `nil` bei Abbruch.
    private static func fuehreAus(_ werkzeug: String, _ argumente: [String], ordner: String? = nil, eingabe: String? = nil,
                                  abbruch: () -> Bool) -> Lauf? {
        let log = FileManager.default.temporaryDirectory.appendingPathComponent("ordnerwerk-lauf-\(UUID().uuidString).log")
        FileManager.default.createFile(atPath: log.path, contents: nil)
        defer { try? FileManager.default.removeItem(at: log) }
        guard let fehlerAus = try? FileHandle(forWritingTo: log) else { return Lauf(status: -1, meldungen: []) }
        defer { try? fehlerAus.close() }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: werkzeug)
        p.arguments = argumente
        if let ordner { p.currentDirectoryURL = URL(fileURLWithPath: ordner) }
        p.environment = ["LC_ALL": "en_US.UTF-8", "PATH": "/usr/bin:/bin"]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = fehlerAus
        let leitung = Pipe()
        p.standardInput = eingabe == nil ? FileHandle.nullDevice : leitung
        do { try p.run() } catch { return Lauf(status: -1, meldungen: [error.localizedDescription]) }
        if let eingabe { K.sendeUndSchliesse(Data(eingabe.utf8), an: leitung.fileHandleForWriting) }
        while p.isRunning {
            if abbruch() { p.terminate(); p.waitUntilExit(); return nil }
            usleep(50_000)
        }
        let text = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
        return Lauf(status: p.terminationStatus, meldungen: text.split(separator: "\n").map(String.init).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty })
    }

    /// Ganz sauber heißt: Status 0 **und** keine Meldung.
    private static func streng(_ werkzeug: String, _ argumente: [String], art: Fehler.Art, ordner: String? = nil,
                               eingabe: String? = nil, abbruch: () -> Bool) throws {
        guard let l = fuehreAus(werkzeug, argumente, ordner: ordner, eingabe: eingabe, abbruch: abbruch) else { throw Fehler(.abgebrochen) }
        guard l.status == 0, l.meldungen.isEmpty else { throw Fehler(art, l.meldungen) }
    }

    /// Entfernt eine Prüfkopie, auch wenn darin Ordner ohne Schreibrecht liegen. Folgt keinen Links.
    static func entferne(_ ordner: String) {
        var offen = [ordner]
        while let o = offen.popLast() {
            guard let s = lstatt(o), s.st_mode & S_IFMT == S_IFDIR else { continue }
            _ = chmod(o, 0o700)
            for n in namenRoh(o) ?? [] { offen.append(o + "/" + n) }
        }
        try? FileManager.default.removeItem(atPath: ordner)
    }

    /// Reste nach einem Absturz. Nur aufrufen, wenn die Aktionssperre gehalten wird.
    static func raeumePruefOrdner(_ e: Einstellung = .standard) {
        for n in namenRoh(e.pruefOrdner.path) ?? [] { entferne(e.pruefOrdner.path + "/" + n) }
    }

    static func packenUndPruefen(_ plan: Plan, passwort: String?, speicher: K.ProtokollSpeicher, einstellung e: Einstellung = .standard,
                                 nachDemPacken: () -> Void = {}, abbruch: () -> Bool = { false },
                                 fortschritt: (Phase) -> Void = { _ in }) throws -> Geprueft {
        if plan.mitPasswort && (passwort?.isEmpty != false || e.siebenZipPfad == nil) { throw Fehler(.packen, [tr("kmp.err.password")]) }
        let fm = FileManager.default
        try fm.createDirectory(at: e.pruefOrdner, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard let zielVol = volume(plan.zielBasis) else { throw Sperre(.dateisystem, [plan.zielBasis]) }
        // Platz: ZIP am Ziel, Prüfkopie auf dem Mac; liegt beides auf demselben Datenträger, zusammen.
        let zipBedarf = plan.groesse + plan.groesse / 10 + 1_000_000
        let kopieBedarf = plan.groesse + plan.groesse / 10 + 1_000_000 + (zielVol.lokal ? 0 : zipBedarf)
        let gleich = lstatt(plan.zielBasis)?.st_dev == lstatt(e.pruefOrdner.path)?.st_dev
        if let frei = e.freierPlatz(plan.zielBasis), frei < zipBedarf { throw Sperre(.platzZiel, [Anzeige.bytes(zipBedarf), Anzeige.bytes(frei)]) }
        let macBedarf = kopieBedarf + (gleich ? zipBedarf : 0)
        if let frei = e.freierPlatz(e.pruefOrdner.path), frei < macBedarf { throw Sperre(.platzMac, [Anzeige.bytes(macBedarf), Anzeige.bytes(frei)]) }

        let kennung = UUID().uuidString
        let tmp = plan.zielBasis + "/.ordnerwerk-" + kennung
        let pruef = e.pruefOrdner.path + "/" + kennung
        guard mkdir(tmp, 0o700) == 0 else { throw Fehler(.packen, [String(cString: strerror(errno))]) }
        defer { entferne(tmp) }                                   // nur unsere eigene Arbeitsdatei
        guard mkdir(pruef, 0o700) == 0 else { throw Fehler(.entpacken, [String(cString: strerror(errno))]) }
        defer { entferne(pruef) }

        // 1. Packen. Die Namen gehen über eine Liste, damit sie Byte für Byte ankommen.
        fortschritt(.packen)
        let zipTmp = tmp + "/" + plan.zielName
        let liste = pruef + "/liste"
        let trenner = plan.mitPasswort ? "\n" : "\0"
        guard fm.createFile(atPath: liste, contents: Data(plan.namen.map { $0 + trenner }.joined().utf8)) else { throw Fehler(.packen) }
        if plan.mitPasswort, let pw = passwort, let sz = e.siebenZipPfad {
            try streng(sz, ["a", "-tzip", "-mem=AES256", "-p", "-spd", "-snl", "-mmt=on", "-bd", "-y", "-bso0", "-bse2", "-bsp0", zipTmp, "@" + liste],
                       art: .packen, ordner: plan.basis, eingabe: pw + "\n" + pw + "\n", abbruch: abbruch)
        } else {
            try streng(Archive.bsdtar, ["--format", "zip", "-c", "-f", zipTmp, "-C", plan.basis, "--null", "-T", liste],
                       art: .packen, abbruch: abbruch)
        }
        nachDemPacken()

        // 2. Sichern und von einem zweiten Werkzeug gegenlesen.
        fortschritt(.sichern)
        guard sichern(zipTmp) else { throw Fehler(.sichern, [String(cString: strerror(errno))]) }
        if plan.mitPasswort {
            // `bsdtar` scheitert an verschlüsselten Links; `unzip` liest hier nur das Inhaltsverzeichnis.
            try streng("/usr/bin/unzip", ["-Z", "-1", zipTmp], art: .gegenprobe, abbruch: abbruch)
        } else if let sz = e.siebenZipPfad {
            try streng(sz, ["t", "-bd", "-bso0", "-bse2", "-bsp0", "--", zipTmp], art: .gegenprobe, abbruch: abbruch)
        } else {
            try streng("/usr/bin/unzip", ["-tqq", zipTmp], art: .gegenprobe, abbruch: abbruch)
        }

        // 3. Probeweise auf den Mac entpacken. Von einem Netzlaufwerk wird die ZIP-Datei erst zurückgelesen.
        fortschritt(.entpacken)
        var quelle = zipTmp
        // Stand der ZIP-Datei, der geprüft wird; nach dem Umbenennen muss es noch genau dieser sein.
        let geprueft: Data
        if !zielVol.lokal {
            let kopie = pruef + "/kopie.zip"
            let fd = open(kopie, O_WRONLY | O_CREAT | O_EXCL, 0o600)
            guard fd >= 0 else { throw Fehler(.entpacken) }
            let gelesen = summe(zipTmp, abbruch: abbruch, kopieNach: fd)
            guard close(fd) == 0, let gelesen else { throw abbruch() ? Fehler(.abgebrochen) : Fehler(.sichern) }
            geprueft = gelesen
            quelle = kopie
        } else {
            guard let d = summe(zipTmp, abbruch: abbruch) else { throw abbruch() ? Fehler(.abgebrochen) : Fehler(.sichern) }
            geprueft = d
        }
        let aus = pruef + "/inhalt"
        guard mkdir(aus, 0o700) == 0 else { throw Fehler(.entpacken) }
        if plan.mitPasswort, let pw = passwort, let sz = e.siebenZipPfad {
            guard let l = fuehreAus(sz, ["x", "-o" + aus, "-bd", "-y", "-bso0", "-bse2", "-bsp0", "--", quelle], eingabe: pw + "\n", abbruch: abbruch) else { throw Fehler(.abgebrochen) }
            guard l.status == 0, !l.meldungen.contains(where: { $0.contains("ERROR") || $0.contains("WARNING") }) else { throw Fehler(.entpacken, l.meldungen) }
        } else {
            try streng(Archive.bsdtar, ["-x", "--no-same-owner", "-f", quelle, "-C", aus], art: .entpacken, abbruch: abbruch)
        }

        // 4. Vergleichen: dieselben Namen, dieselbe Art, derselbe Inhalt, und die Originale unverändert.
        try vergleichen(plan, mit: aus, abbruch: abbruch, fortschritt: fortschritt)

        // 5. An den endgültigen Namen, nie überschreiben.
        let stamm = String(plan.zielName.dropLast(4))
        var ziel = plan.zielPfad
        var n = 2
        while renamex_np(zipTmp, ziel, UInt32(RENAME_EXCL)) != 0 {
            if errno == EEXIST && n < 1000 { ziel = plan.zielBasis + "/" + stamm + " \(n).zip"; n += 1; continue }
            guard (errno == ENOTSUP || errno == EINVAL), lstatt(ziel) == nil, rename(zipTmp, ziel) == 0 else { throw Fehler(.sichern, [String(cString: strerror(errno))]) }
            break
        }
        guard sichern(plan.zielBasis, ordner: true), let d = summe(ziel, abbruch: abbruch), let s = lstatt(ziel),
              let abdruck = K.dateiAbdruck(ziel) else { throw abbruch() ? Fehler(.abgebrochen) : Fehler(.sichern) }
        guard d == geprueft else { throw Fehler(.abweichung, [ziel]) }
        let protokoll = K.Protokoll(id: UUID(), datum: Date(), quellen: plan.quellen, ziel: ziel, istOrdner: false,
                                    anzahl: plan.eintraege.count, fingerabdruck: abdruck, rueckgaengigAm: nil)
        try? speicher.speichern(protokoll)
        let windows = plan.eintraege.filter { windowsUntauglich($0.rel) }
        return Geprueft(plan: plan, zip: ziel, zipId: Identitaet(s), zipSumme: d.map { String(format: "%02x", $0) }.joined(),
                        protokoll: protokoll, windowsNamen: windows.prefix(5).map(\.rel), windowsAnzahl: windows.count,
                        mehrfachVerknuepft: plan.eintraege.filter(\.mehrfach).count,
                        grobesDateisystem: volume(plan.basis).map { dateisystem(art: $0.art) == .grob } ?? false,
                        cloud: inDerCloud(echterPfad(URL(fileURLWithPath: plan.basis))))
    }

    static func vergleichen(_ plan: Plan, mit aus: String, abbruch: () -> Bool, fortschritt: (Phase) -> Void) throws {
        // Was wurde wirklich entpackt?
        var da: [[UInt8]: (art: Art, pfad: String)] = [:]
        var offen = [""]
        while let rel = offen.popLast() {
            if abbruch() { throw Fehler(.abgebrochen) }
            guard let namen = namenRoh(rel.isEmpty ? aus : aus + "/" + rel) else { throw Fehler(.abweichung, [rel]) }
            for n in namen {
                let r = rel.isEmpty ? n : rel + "/" + n
                guard let s = lstatt(aus + "/" + r) else { throw Fehler(.abweichung, [r]) }
                let art: Art = s.st_mode & S_IFMT == S_IFDIR ? .ordner : (s.st_mode & S_IFMT == S_IFLNK ? .link : .datei)
                da[Array(r.utf8)] = (art, aus + "/" + r)
                if art == .ordner { offen.append(r) }
            }
        }
        let erwartet = Set(plan.eintraege.map { Array($0.rel.utf8) })
        if erwartet != Set(da.keys) {
            let fehlt = plan.eintraege.filter { da[Array($0.rel.utf8)] == nil }.map(\.rel)
            let zuviel = da.keys.filter { !erwartet.contains($0) }.map { String(decoding: $0, as: UTF8.self) }
            // „._“-Dateien, die als echte Dateien vorliegen, gehen im ZIP verloren.
            let art: Fehler.Art = (fehlt + zuviel).allSatisfy { ($0 as NSString).lastPathComponent.hasPrefix("._") } ? .hilfsdateien : .abweichung
            throw Fehler(art, fehlt + zuviel)
        }
        let gesamt = plan.dateiAnzahl
        var fertig = 0
        for e in plan.eintraege {
            if abbruch() { throw Fehler(.abgebrochen) }
            let kopie = da[Array(e.rel.utf8)]!
            let original = plan.basis + "/" + e.rel
            // Der Finder schreibt „.DS_Store“ jederzeit neu; ihr Inhalt ist ohne Belang.
            let dsStore = e.name == ".DS_Store" && e.art == .datei
            guard kopie.art == e.art else { throw Fehler(.abweichung, [e.rel]) }
            switch e.art {
            case .ordner:
                guard let s = lstatt(original), s.st_mode & S_IFMT == S_IFDIR, UInt64(s.st_ino) == e.id.inode else { throw Fehler(.geaendert, [e.rel]) }
            case .link:
                guard let z = e.linkZiel, let echt = liesLink(kopie.pfad), Array(z.utf8) == Array(echt.utf8) else { throw Fehler(.abweichung, [e.rel]) }
                guard lstatt(original).map(Identitaet.init) == e.id else { throw Fehler(.geaendert, [e.rel]) }
                fertig += 1
            case .datei:
                _ = chmod(kopie.pfad, 0o600)
                let a = summe(original, abbruch: abbruch), b = summe(kopie.pfad, abbruch: abbruch)
                if abbruch() { throw Fehler(.abgebrochen) }
                if !dsStore {
                    guard lstatt(original).map(Identitaet.init) == e.id else { throw Fehler(.geaendert, [e.rel]) }
                    guard let a, let b, a == b else { throw Fehler(.abweichung, [e.rel]) }
                }
                fertig += 1
            }
            if fertig % 20 == 0 || fertig == gesamt { fortschritt(.vergleichen(fertig, gesamt)) }
        }
    }

    // MARK: Laufliste (Journal)

    struct Laufliste: Codable, Sendable, Equatable, Identifiable {
        var id: UUID
        var datum: Date
        var basis: String
        var zip: String
        var zipSumme: String
        /// Alles, was gelöscht werden soll (Dateien und Links).
        var dateien: [String]
        var fertig: Bool
        var gesehen: Bool
    }

    struct JournalSpeicher: Sendable {
        let ordner: URL
        static var standard: JournalSpeicher { .init(ordner: AppOrdner.basis.appendingPathComponent("Komprimieren/Loeschen", isDirectory: true)) }
        private func datei(_ id: UUID) -> URL { ordner.appendingPathComponent("\(id.uuidString).json") }
        func verlauf(_ id: UUID) -> URL { ordner.appendingPathComponent("\(id.uuidString).log") }
        func speichern(_ l: Laufliste) throws {
            try FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
            let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601
            try e.encode(l).write(to: datei(l.id), options: .atomic)
        }
        func alle() -> [Laufliste] {
            let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
            let urls = (try? FileManager.default.contentsOfDirectory(at: ordner, includingPropertiesForKeys: nil)) ?? []
            return urls.filter { $0.pathExtension == "json" }.compactMap { try? d.decode(Laufliste.self, from: Data(contentsOf: $0)) }
                .sorted { $0.datum > $1.datum }
        }
        func geloescht(_ id: UUID) -> Int {
            ((try? String(contentsOf: verlauf(id), encoding: .utf8)) ?? "").split(separator: "\n").count
        }
        /// Läufe, deren Ergebnis noch niemand gesehen hat (Absturz, ⌘Q, Stromausfall).
        func offene() -> [Laufliste] { alle().filter { !$0.gesehen } }
        func alsGesehen(_ l: Laufliste) { var n = l; n.gesehen = true; try? speichern(n) }
    }

    // MARK: Löschen

    struct LoeschBericht: Sendable, Equatable {
        enum Ende: Sendable, Equatable { case vollstaendig, teilweise, abgebrochen, zipWeg, nichtBegonnen }
        var ende: Ende
        /// Dateien und Links.
        var geloescht: Int
        var uebrig: Int
        var beispiele: [String] = []
        var zip: String
        /// Kennung der Laufliste, um sie als gesehen zu vermerken.
        var lauf: UUID?
    }

    /// Öffnet den Ordner `rel` unterhalb von `wurzel` Ebene für Ebene, ohne Links zu folgen.
    private static func oeffne(_ wurzel: Int32, _ rel: String) -> Int32? {
        var fd = dup(wurzel)
        for teil in rel.split(separator: "/", omittingEmptySubsequences: true) {
            guard fd >= 0 else { return nil }
            let n = openat(fd, String(teil), O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
            close(fd)
            fd = n
        }
        return fd >= 0 ? fd : nil
    }

    /// Löscht, was im Plan steht und noch genau so daliegt. `vorDatei` dient den Tests.
    static func loeschen(_ g: Geprueft, bestaetigung: Bestaetigung, speicher: K.ProtokollSpeicher, journal: JournalSpeicher,
                         vorDatei: (String) -> Void = { _ in }, abbruch: () -> Bool = { false },
                         fortschritt: (Phase) -> Void = { _ in }) -> LoeschBericht {
        let plan = g.plan
        let dateien = plan.eintraege.filter { $0.art != .ordner }
        var bericht = LoeschBericht(ende: .nichtBegonnen, geloescht: 0, uebrig: dateien.count, zip: g.zip)
        func zipDa() -> Bool {
            guard let s = lstatt(g.zip), s.st_mode & S_IFMT == S_IFREG else { return false }
            let i = Identitaet(s)
            return i.geraet == g.zipId.geraet && i.inode == g.zipId.inode && i.groesse == g.zipId.groesse && i.geaendert == g.zipId.geaendert
        }
        guard zipDa() else { bericht.ende = .zipWeg; return bericht }
        let wurzel = open(plan.basis, O_RDONLY | O_DIRECTORY)
        guard wurzel >= 0 else { return bericht }
        defer { close(wurzel) }

        var liste = Laufliste(id: UUID(), datum: Date(), basis: plan.basis, zip: g.zip, zipSumme: g.zipSumme,
                              dateien: dateien.map(\.rel), fertig: false, gesehen: false)
        do { try journal.speichern(liste) } catch { return bericht }
        // Endet es hier, wurde nichts gelöscht: nicht als offenen Lauf stehen lassen.
        func verwerfen() { liste.fertig = true; journal.alsGesehen(liste) }
        let verlauf = open(journal.verlauf(liste.id).path, O_WRONLY | O_CREAT | O_APPEND, 0o600)
        guard verlauf >= 0 else { verwerfen(); return bericht }
        defer { close(verlauf) }
        // Ab jetzt ist die ZIP-Datei die einzige Kopie: kein „Rückgängig“ mehr, das sie in den Papierkorb legt.
        var protokoll = g.protokoll
        protokoll.originaleGeloescht = true
        do { try speicher.speichern(protokoll) } catch { verwerfen(); return bericht }
        bericht.lauf = liste.id

        var abgebrochen = false, ohneZip = false
        /// Mehrfach verknüpfte Dateien: ihr Stand direkt nach unserem eigenen Löschen eines anderen Namens.
        var nachLoeschen: [UInt64: Identitaet] = [:]
        for e in dateien {
            if abbruch() { abgebrochen = true; break }
            vorDatei(e.rel)
            if !zipDa() { ohneZip = true; break }
            guard let ordner = oeffne(wurzel, (e.rel as NSString).deletingLastPathComponent) else { merke(&bericht, e.rel); continue }
            defer { close(ordner) }
            var s = stat()
            if fstatat(ordner, e.name, &s, AT_SYMLINK_NOFOLLOW) != 0 {
                // macOS entfernt „._x“ auf manchen Datenträgern selbst zusammen mit „x“.
                if errno == ENOENT && e.name.hasPrefix("._") { bericht.geloescht += 1; bericht.uebrig -= 1 } else { merke(&bericht, e.rel) }
                continue
            }
            let i = Identitaet(s)
            // Wurde ein anderer Name derselben Datei eben gelöscht, gilt der Stand von danach.
            var gleich = i == (nachLoeschen[e.id.inode] ?? e.id)
            if e.name == ".DS_Store" && e.art == .datei { gleich = s.st_mode & S_IFMT == S_IFREG }
            let offen = gleich && e.mehrfach ? openat(ordner, e.name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK) : -1
            defer { if offen >= 0 { close(offen) } }
            guard gleich, unlinkat(ordner, e.name, 0) == 0 else { merke(&bericht, e.rel); continue }
            var danach = stat()
            if offen >= 0, fstat(offen, &danach) == 0 { nachLoeschen[e.id.inode] = Identitaet(danach) }
            bericht.geloescht += 1; bericht.uebrig -= 1
            let zeile = e.rel + "\n"
            _ = zeile.withCString { write(verlauf, $0, strlen($0)) }
            if bericht.geloescht % 20 == 0 || bericht.uebrig == 0 { fortschritt(.loeschen(bericht.geloescht, dateien.count)) }
        }

        // Leere Ordner von unten nach oben; nie rekursiv, nie über die gewählten Quellen hinaus.
        if !abgebrochen && !ohneZip {
            for e in plan.eintraege.reversed() where e.art == .ordner {
                guard let eltern = oeffne(wurzel, (e.rel as NSString).deletingLastPathComponent) else { continue }
                defer { close(eltern) }
                var s = stat()
                guard fstatat(eltern, e.name, &s, AT_SYMLINK_NOFOLLOW) == 0, s.st_mode & S_IFMT == S_IFDIR,
                      UInt64(s.st_ino) == e.id.inode, Int32(s.st_dev) == e.id.geraet else { continue }
                // Nachträglich vergebene Tags gingen verloren: dann bleibt der Ordner.
                if !bleibendeAttribute(plan.basis + "/" + e.rel).isEmpty { continue }
                if unlinkat(eltern, e.name, AT_REMOVEDIR) == 0 { continue }
                guard namenRoh(plan.basis + "/" + e.rel) == [".DS_Store"], let innen = oeffne(wurzel, e.rel) else { continue }
                _ = unlinkat(innen, ".DS_Store", 0)
                close(innen)
                _ = unlinkat(eltern, e.name, AT_REMOVEDIR)
            }
        }
        _ = fsync(verlauf)
        liste.fertig = true
        try? journal.speichern(liste)
        bericht.ende = ohneZip ? .zipWeg : abgebrochen ? .abgebrochen : bericht.uebrig == 0 ? .vollstaendig : .teilweise
        return bericht
    }

    private static func merke(_ b: inout LoeschBericht, _ rel: String) {
        if b.beispiele.count < 5 { b.beispiele.append(rel) }
    }
}
