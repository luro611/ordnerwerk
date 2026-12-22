import Foundation
import CryptoKit
import Darwin

/// Austauschbare Dateisystem-Schnittstelle des Commanders (ENTWURF 4.1, 10.7, 10.13).
///
/// **Jeder verändernde Aufruf** ist ein „Kill-Punkt“: Tests wickeln die Schnittstelle ein und lassen sie vor oder nach
/// jedem Aufruf mit `SimulierterAbsturz` abbrechen (Fehlerinjektion an jedem Teilschritt).
/// Schreibende Aufrufe arbeiten relativ zu geöffneten Ordner-Deskriptoren (`openat`, `renameatx_np`, `unlinkat`) und
/// prüfen dabei die Identität des Ordners gegen die Kennung aus dem Plan (10.7, 10.15), statt den Pfad neu aufzulösen.
protocol CommanderDateisystem: Sendable {
    // MARK: Lesen (verändert nichts)
    /// `lstat`; `nil` bei „gibt es nicht“.
    func kennung(_ p: Commander.Pfad) throws -> Commander.Kennung?
    /// Eine Ebene eines Ordners (Rohbytes der Namen, `lstat` je Eintrag).
    func eintraege(in ordner: Commander.Pfad) throws -> [Commander.OrdnerEintrag]
    func linkInhalt(_ p: Commander.Pfad) throws -> [UInt8]
    /// Der Link zeigt ins Leere (`stat` folgt dem Link und scheitert).
    func linkZeigtInsLeere(_ p: Commander.Pfad) -> Bool
    /// SHA-256, ohne Symlinks zu folgen (`O_NOFOLLOW`).
    func pruefsumme(_ p: Commander.Pfad, abbruch: @Sendable () -> Bool) throws -> Data
    /// Identitäten `(dev, ino)` vom aufgelösten Ordner bis zur Wurzel (für „Ziel liegt in der Quelle“, 10.11).
    func identitaetskette(_ ordner: Commander.Pfad) throws -> [Commander.Identitaet]
    func kanonisch(_ p: Commander.Pfad) -> Commander.Pfad
    func freierPlatz(bei p: Commander.Pfad) -> Int64?
    func schreibbar(_ ordner: Commander.Pfad) -> Bool
    /// Papierkorb des Volumes (nur nachsehen, `create: false`), oder `nil`.
    func papierkorbOrdner(fuer p: Commander.Pfad) -> Commander.Pfad?

    // MARK: Schreiben (jeder Aufruf ist ein Kill-Punkt)
    /// `mkdirat`, scheitert mit `EEXIST` bei vorhandenem Namen.
    func ordnerAnlegen(_ p: Commander.Pfad, modus: UInt16, eltern: Commander.Kennung?) throws
    /// Legt die Zwischendatei neu an (`O_CREAT | O_EXCL | O_NOFOLLOW`, `0600`), kopiert Daten und erweiterte Attribute
    /// (**ohne** Rechte, ACL, Flags, Zeiten: die kommen erst nach dem `rename`, 10.4/O4) und `fsync`t sie.
    /// Prüft die Quelle am offenen Deskriptor gegen `erwartet`. Gibt die Kennung der Zwischendatei zurück.
    /// `bytes` meldet den Fortschritt innerhalb der Datei (bereits geschriebene Bytes).
    func zwischendateiKopieren(von q: Commander.Pfad, erwartet: Commander.Kennung, nach tmp: Commander.Pfad,
                               elternZiel: Commander.Kennung?, abbruch: @escaping @Sendable () -> Bool,
                               bytes: @escaping @Sendable (Int64) -> Void) throws -> Commander.Kennung
    func linkAnlegen(inhalt: [UInt8], an p: Commander.Pfad, eltern: Commander.Kennung?) throws
    func umbenennen(von: Commander.Pfad, nach: Commander.Pfad, modus: Commander.Umbenennen,
                    elternVon: Commander.Kennung?, elternNach: Commander.Kennung?) throws
    /// Rechte, Besitz, Flags, Zeiten und ACL der Quelle auf das Ziel (nach dem `rename`). Gibt `errno` zurück, 0 = gut.
    func attributeUebertragen(von q: Commander.Pfad, auf z: Commander.Pfad) throws -> Int32
    /// Entfernt **eine eigene Zwischendatei** mit `unlinkat` relativ zum geöffneten Ordner. Prüft: reguläre Datei,
    /// Inode und Gerät wie erwartet. Alle weiteren Sicherungen (Präfix, UUID, Lauf) macht der Aufrufer (10.4).
    func zwischendateiEntfernen(_ p: Commander.Pfad, erwartet: Commander.Kennung) throws
    /// Entfernt eine Quelle **endgültig** (nur Verschieben von einem Laufwerk ohne Papierkorb, Entscheidung von Lutz 06.12.2026):
    /// prüft vorher die Identität, löscht Ordner samt Inhalt, folgt nie einem Link und betritt kein anderes Laufwerk.
    /// Gelöscht wird **nur**, was `baum` (Pfad → Kennung aus dem Plan) kennt und unverändert ist; ein neuer oder geänderter
    /// Eintrag bricht ab und bleibt stehen. Nicht rückgängig zu machen.
    func endgueltigEntfernen(_ p: Commander.Pfad, erwartet: Commander.Kennung, baum: [Commander.Pfad: Commander.Kennung]) throws
    /// `trashItem` mit `resultingItemURL`; die Datei dort wird **nicht** aufgelöst. Wirft, wenn kein Ergebnis kam.
    func papierkorb(_ p: Commander.Pfad) throws -> Commander.Pfad
    /// `fsync` bzw. `fcntl(F_FULLFSYNC)` (bei `voll`) auf eine Datei oder einen Ordner (O1: Dauerhaftigkeit vor dem Papierkorb).
    func sync(_ p: Commander.Pfad, voll: Bool) throws

    // MARK: Block 5 (Bild-Metadaten schreiben). Pflicht ohne Standardimplementierung: jeder Wrapper muss delegieren.
    /// `renameatx_np(RENAME_SWAP)` relativ zu Ordner-Deskriptoren: beide Namen tauschen atomar die Dateien (nur APFS).
    func tauschen(a: Commander.Pfad, b: Commander.Pfad, elternA: Commander.Kennung?, elternB: Commander.Kennung?) throws
    /// Wie `attributeUebertragen(von:auf:)`, aber **ohne Änderungsdatum**, wenn `zeiten` falsch ist: dann nur ACL und die Flags
    /// `UF_HIDDEN` und `UF_NODUMP`. Mit `zeiten` gleich dem Bestand. Gibt `errno` zurück, 0 = gut.
    func attributeUebertragen(von q: Commander.Pfad, auf z: Commander.Pfad, zeiten: Bool) throws -> Int32
    /// `setattrlist(ATTR_CMN_CRTIME)` (Erstelldatum), Nanosekunden seit 1970.
    func erstelldatumSetzen(_ p: Commander.Pfad, ns: Int64) throws
    /// `utimensat`: Zugriffs- und Änderungszeit (Nanosekunden seit 1970).
    func zeitenSetzen(_ p: Commander.Pfad, zugriffNs: Int64, aenderungNs: Int64) throws
    /// Modus (`& 0o777`) und Gruppe der Quelle auf das Ziel (`fchmod`, `fchown`). Der Besitzer wird nur **geprüft**: gehört das
    /// Ziel nicht dem Besitzer der Quelle und ist er nicht der aktuelle Benutzer, wirft es `EPERM`. `fchmod`-Fehler werfen.
    /// Rückgabe: `errno` des Gruppen-Wechsels (0 = gut oder unnötig).
    func rechteUebernehmen(von q: Commander.Pfad, auf z: Commander.Pfad) throws -> Int32
    /// Legt eine **neue** Datei mit Inhalt an (`O_CREAT | O_EXCL | O_NOFOLLOW`, `0600`, `fsync`): die Arbeitskopie einer neuen Begleitdatei
    /// (Entwurf 4 Schritt 2.3). Gibt die Kennung zurück.
    func dateiAnlegen(_ p: Commander.Pfad, inhalt: Data, eltern: Commander.Kennung?) throws -> Commander.Kennung
    /// `chmod -N`: entfernt die ACL eines Eintrags (ohne Link zu folgen). Vor jedem Entfernen einer Datei, die eine ACL bekam
    /// (Entwurf 4 Schritt 8b: „deny delete“ macht sie sonst unlöschbar). „Gibt es nicht“ und „Volume kennt keine ACL“ sind kein Fehler.
    func aclEntfernen(_ p: Commander.Pfad) throws
    /// `rmdir` eines **leeren** Ordners (`unlinkat(AT_REMOVEDIR)`, Inode wie erwartet). Wirft `ENOTEMPTY`, wenn etwas darin liegt.
    func leerenOrdnerEntfernen(_ p: Commander.Pfad, erwartet: Commander.Kennung) throws
    /// `fchmod` auf einen festen Modus (`& 0o777`), ohne Link zu folgen. Metadaten, Entwurf 4 Schritt 6.1: die neue Begleitdatei bekommt mindestens `0600`.
    func modusSetzen(_ p: Commander.Pfad, modus: UInt16) throws
}

extension CommanderDateisystem {
    /// Sichere Vorgabe: ohne eigene Umsetzung wird nie endgültig gelöscht.
    func endgueltigEntfernen(_ p: Commander.Pfad, erwartet: Commander.Kennung, baum: [Commander.Pfad: Commander.Kennung]) throws { throw Commander.DateiFehler.sys(EPERM) }
}

extension Commander {
    enum Umbenennen: Sendable, Equatable {
        /// `RENAME_EXCL`: scheitert mit `EEXIST`, wenn das Ziel existiert.
        case exklusiv
        /// Einfaches `rename(2)`: nur für Groß-/Kleinschreibung oder Normalisierung desselben Objekts (10.11).
        case einfach
        /// Volume ohne `RENAME_EXCL` (10.7): `lstat` + `rename`, Restrisiko in 10.14.
        case pruefenDann
    }

    struct OrdnerEintrag: Sendable, Equatable {
        var name: [UInt8]
        var kennung: Kennung
    }

    struct Identitaet: Hashable, Sendable, Codable {
        var dev: Int32
        var ino: UInt64
    }
}

/// Die echte Schnittstelle. Der Papierkorb ist hier der des Systems; Tests setzen einen eigenen davor.
struct SystemDateisystem: CommanderDateisystem {
    /// Klonen auf demselben APFS-Volume (Standard an); Tests schalten es ab, um den Kopierweg `fcopyfile` zu prüfen.
    var klonenErlaubt = true
    init(klonen: Bool = true) { klonenErlaubt = klonen }

    private func sys(_ code: Int32 = errno) -> Commander.DateiFehler { .sys(code) }

    // MARK: Lesen

    func kennung(_ p: Commander.Pfad) throws -> Commander.Kennung? {
        var s = stat()
        if p.mitC({ lstat($0, &s) }) != 0 {
            if errno == ENOENT || errno == ENOTDIR { return nil }
            throw sys()
        }
        return Commander.Kennung(stat: s)
    }

    func eintraege(in ordner: Commander.Pfad) throws -> [Commander.OrdnerEintrag] {
        let fd = ordner.mitC { open($0, O_RDONLY | O_DIRECTORY | O_CLOEXEC) }
        if fd < 0 { throw sys() }
        guard let dir = fdopendir(fd) else { let e = errno; close(fd); throw sys(e) }
        defer { closedir(dir) }
        var liste: [Commander.OrdnerEintrag] = []
        errno = 0
        while let e = readdir(dir) {
            let name: [UInt8] = withUnsafePointer(to: &e.pointee.d_name) { p in
                p.withMemoryRebound(to: UInt8.self, capacity: Int(e.pointee.d_namlen)) {
                    Array(UnsafeBufferPointer(start: $0, count: Int(e.pointee.d_namlen)))
                }
            }
            if name == [0x2e] || name == [0x2e, 0x2e] { continue }
            var s = stat()
            let ok = name.withUnsafeBufferPointer { buf -> Bool in
                var c = buf.map { CChar(bitPattern: $0) }; c.append(0)
                return fstatat(dirfd(dir), c, &s, AT_SYMLINK_NOFOLLOW) == 0
            }
            if !ok { continue }   // inzwischen verschwunden
            liste.append(.init(name: name, kennung: Commander.Kennung(stat: s)))
        }
        if errno != 0 { throw sys() }
        return liste
    }

    func linkInhalt(_ p: Commander.Pfad) throws -> [UInt8] {
        var puffer = [CChar](repeating: 0, count: Int(PATH_MAX) + 1)
        let n = p.mitC { readlink($0, &puffer, Int(PATH_MAX)) }
        if n < 0 { throw sys() }
        return puffer[0..<n].map { UInt8(bitPattern: $0) }
    }

    func linkZeigtInsLeere(_ p: Commander.Pfad) -> Bool {
        var s = stat()
        return p.mitC { stat($0, &s) } != 0
    }

    func pruefsumme(_ p: Commander.Pfad, abbruch: @Sendable () -> Bool) throws -> Data {
        let fd = p.mitC { open($0, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC) }
        if fd < 0 { throw sys() }
        defer { close(fd) }
        var hasher = SHA256()
        var puffer = [UInt8](repeating: 0, count: 1 << 20)
        while true {
            if abbruch() { throw Commander.DateiFehler.abgebrochen }
            let n = puffer.withUnsafeMutableBytes { read(fd, $0.baseAddress, $0.count) }
            if n < 0 { throw sys() }
            if n == 0 { break }
            puffer.withUnsafeBytes { hasher.update(bufferPointer: UnsafeRawBufferPointer(rebasing: $0[0..<n])) }
        }
        return Data(hasher.finalize())
    }

    func kanonisch(_ p: Commander.Pfad) -> Commander.Pfad {
        Commander.Pfad(CommanderSchutz.kanonisieren(p.text))
    }

    func identitaetskette(_ ordner: Commander.Pfad) throws -> [Commander.Identitaet] {
        var kette: [Commander.Identitaet] = []
        var aktuell = kanonisch(ordner)
        while true {
            var s = stat()
            if aktuell.mitC({ stat($0, &s) }) != 0 { throw sys() }
            kette.append(.init(dev: Int32(s.st_dev), ino: UInt64(s.st_ino)))
            if aktuell.bytes == [0x2f] { break }
            aktuell = aktuell.eltern
        }
        return kette
    }

    func freierPlatz(bei p: Commander.Pfad) -> Int64? {
        let werte = try? URL(fileURLWithPath: p.text).resourceValues(forKeys: [.volumeAvailableCapacityKey])
        return werte?.volumeAvailableCapacity.map(Int64.init)
    }

    func schreibbar(_ ordner: Commander.Pfad) -> Bool { ordner.mitC { access($0, W_OK | X_OK) } == 0 }

    func papierkorbOrdner(fuer p: Commander.Pfad) -> Commander.Pfad? {
        guard let u = try? FileManager.default.url(for: .trashDirectory, in: .userDomainMask,
                                                   appropriateFor: URL(fileURLWithPath: p.text), create: false) else { return nil }
        return Commander.Pfad(u.path)
    }

    // MARK: Schreiben

    /// Öffnet den Elternordner und prüft seine Identität gegen den Plan (Art und Inode).
    private func oeffneEltern(_ p: Commander.Pfad, erwartet: Commander.Kennung?) throws -> Int32 {
        let fd = p.eltern.mitC { open($0, O_RDONLY | O_DIRECTORY | O_CLOEXEC) }
        if fd < 0 { throw sys() }
        if let erwartet {
            var s = stat()
            if fstat(fd, &s) != 0 { let e = errno; close(fd); throw sys(e) }
            let k = Commander.Kennung(stat: s)
            if k.art != erwartet.art || k.inode != erwartet.inode { close(fd); throw Commander.DateiFehler.quelleGeaendert }
        }
        return fd
    }

    private func nameC(_ p: Commander.Pfad) -> [CChar] { var c = p.name.map { CChar(bitPattern: $0) }; c.append(0); return c }

    func ordnerAnlegen(_ p: Commander.Pfad, modus: UInt16, eltern: Commander.Kennung?) throws {
        let fd = try oeffneEltern(p, erwartet: eltern)
        defer { close(fd) }
        if mkdirat(fd, nameC(p), mode_t(modus)) != 0 { throw sys() }
    }

    func zwischendateiKopieren(von q: Commander.Pfad, erwartet: Commander.Kennung, nach tmp: Commander.Pfad,
                               elternZiel: Commander.Kennung?, abbruch: @escaping @Sendable () -> Bool,
                               bytes: @escaping @Sendable (Int64) -> Void) throws -> Commander.Kennung {
        let src = q.mitC { open($0, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC) }
        if src < 0 { throw sys() }
        defer { close(src) }
        var ss = stat()
        if fstat(src, &ss) != 0 { throw sys() }
        let k = Commander.Kennung(stat: ss)
        guard k.artWert == .datei, k.gleich(wie: erwartet) else { throw Commander.DateiFehler.quelleGeaendert }
        // E4: Die Datei war im Plan nicht „nur in iCloud“, ist es jetzt aber. Das Lesen würde sie stillschweigend herunterladen.
        if k.nurInICloud && !erwartet.nurInICloud { throw Commander.DateiFehler.quelleGeaendert }

        let elternFd = try oeffneEltern(tmp, erwartet: elternZiel)
        defer { close(elternFd) }

        // Gleiches APFS-Volume: Klon statt Kopie (sofort, kein zusätzlicher Platz). `fcopyfile` kann nicht klonen (10.15).
        var es = stat()
        if klonenErlaubt, fstat(elternFd, &es) == 0, es.st_dev == ss.st_dev, Self.klonbar(k),
           let klon = try klonen(src: src, elternFd: elternFd, name: nameC(tmp)) {
            bytes(klon.groesse)
            return klon
        }
        let dst = openat(elternFd, nameC(tmp), O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        if dst < 0 { throw sys() }
        defer { close(dst) }

        let state = copyfile_state_alloc()
        defer { copyfile_state_free(state) }
        let kontext = KopierKontext(abbruch, bytes)
        let rueckruf: copyfile_callback_t = { was, stufe, state, _, _, ctx in
            guard let ctx else { return COPYFILE_CONTINUE }
            let k = Unmanaged<KopierKontext>.fromOpaque(ctx).takeUnretainedValue()
            if was == COPYFILE_COPY_DATA && stufe == COPYFILE_PROGRESS {
                if k.abbruch() {
                    k.abgebrochen = true
                    return COPYFILE_QUIT
                }
                var kopiert: off_t = 0
                if let state, copyfile_state_get(state, UInt32(COPYFILE_STATE_COPIED), &kopiert) == 0 { k.bytes(Int64(kopiert)) }
            }
            return COPYFILE_CONTINUE
        }
        _ = copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CB), unsafeBitCast(rueckruf, to: UnsafeRawPointer.self))
        _ = copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CTX), Unmanaged.passUnretained(kontext).toOpaque())
        let r = fcopyfile(src, dst, state, copyfile_flags_t(COPYFILE_DATA | COPYFILE_XATTR))
        let fehler = errno
        if kontext.abgebrochen { throw Commander.DateiFehler.abgebrochen }
        if r != 0 { throw sys(fehler) }
        if fsync(dst) != 0 { throw sys() }
        var ds = stat()
        if fstat(dst, &ds) != 0 { throw sys() }
        return Commander.Kennung(stat: ds)
    }

    private final class KopierKontext {
        let abbruch: @Sendable () -> Bool
        let bytes: @Sendable (Int64) -> Void
        var abgebrochen = false
        init(_ a: @escaping @Sendable () -> Bool, _ b: @escaping @Sendable (Int64) -> Void) { abbruch = a; bytes = b }
    }

    /// Flags, die ein Klon mitnehmen würde und die die Zwischendatei unumbenennbar machen könnten: dann wird normal kopiert.
    private static let klonSperrFlags: UInt32 = UInt32(UF_IMMUTABLE | UF_APPEND | SF_IMMUTABLE | SF_APPEND | SF_NOUNLINK | SF_RESTRICTED)
    /// Nur reguläre Dateien mit Inhalt auf dem Gerät und ohne Sperr-Flags werden geklont.
    static func klonbar(_ k: Commander.Kennung) -> Bool {
        k.artWert == .datei && !k.nurInICloud && k.flags & klonSperrFlags == 0
    }

    /// `fclonefileat` vom **offenen** Quelldeskriptor (kein erneutes Auflösen, `CLONE_NOFOLLOW`; scheitert bei belegtem Namen
    /// von selbst). Danach sofort so wie eine normale Zwischendatei: `0600`, ohne ACL (Rechte, ACL, Zeiten kommen erst nach
    /// dem `rename`, 10.4/O4). `nil` = Klon nicht möglich (anderes Dateisystem …), der Aufrufer kopiert normal.
    private func klonen(src: Int32, elternFd: Int32, name: [CChar]) throws -> Commander.Kennung? {
        if fclonefileat(src, elternFd, name, UInt32(CLONE_NOFOLLOW)) != 0 {
            let e = errno
            if e == EEXIST || e == EACCES || e == EPERM || e == ENOSPC || e == EROFS || e == EDQUOT { throw sys(e) }
            return nil
        }
        let fd = openat(elternFd, name, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { let e = errno; unlinkat(elternFd, name, 0); throw sys(e) }
        defer { close(fd) }
        if fchmod(fd, 0o600) != 0 { let e = errno; unlinkat(elternFd, name, 0); throw sys(e) }
        // `fclonefileat` kopiert ACLs nur mit `CLONE_ACL`; das Flag wird bewusst nicht gesetzt (ACL erst nach dem `rename`, O4).
        var ds = stat()
        if fstat(fd, &ds) != 0 { let e = errno; unlinkat(elternFd, name, 0); throw sys(e) }
        if fsync(fd) != 0 { let e = errno; unlinkat(elternFd, name, 0); throw sys(e) }
        return Commander.Kennung(stat: ds)
    }

    /// Klon-Kennung einer Datei (`ATTR_CMNEXT_CLONEID`): zwei Dateien mit gleicher Kennung teilen ihre Daten (Testhilfe).
    static func klonKennung(_ p: Commander.Pfad) -> UInt64? {
        var al = attrlist()
        al.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        al.forkattr = attrgroup_t(ATTR_CMNEXT_CLONEID)
        var puffer = [UInt8](repeating: 0, count: 32)
        let ok = p.mitC { c in puffer.withUnsafeMutableBytes { getattrlist(c, &al, $0.baseAddress, $0.count, UInt32(FSOPT_ATTR_CMN_EXTENDED | FSOPT_NOFOLLOW)) } } == 0
        guard ok else { return nil }
        return puffer.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4, as: UInt64.self) }
    }

    func linkAnlegen(inhalt: [UInt8], an p: Commander.Pfad, eltern: Commander.Kennung?) throws {
        let fd = try oeffneEltern(p, erwartet: eltern)
        defer { close(fd) }
        var ziel = inhalt.map { CChar(bitPattern: $0) }; ziel.append(0)
        if symlinkat(ziel, fd, nameC(p)) != 0 { throw sys() }
    }

    func umbenennen(von: Commander.Pfad, nach: Commander.Pfad, modus: Commander.Umbenennen,
                    elternVon: Commander.Kennung?, elternNach: Commander.Kennung?) throws {
        let a = try oeffneEltern(von, erwartet: elternVon)
        defer { close(a) }
        let b = try oeffneEltern(nach, erwartet: elternNach)
        defer { close(b) }
        switch modus {
        case .exklusiv:
            if renameatx_np(a, nameC(von), b, nameC(nach), UInt32(RENAME_EXCL)) != 0 { throw sys() }
        case .einfach:
            if renameat(a, nameC(von), b, nameC(nach)) != 0 { throw sys() }
        case .pruefenDann:
            var s = stat()
            if fstatat(b, nameC(nach), &s, AT_SYMLINK_NOFOLLOW) == 0 { throw sys(EEXIST) }
            if errno != ENOENT { throw sys() }
            if renameat(a, nameC(von), b, nameC(nach)) != 0 { throw sys() }
        }
    }

    func attributeUebertragen(von q: Commander.Pfad, auf z: Commander.Pfad) throws -> Int32 {
        let flags = copyfile_flags_t(COPYFILE_STAT | COPYFILE_ACL | COPYFILE_NOFOLLOW)
        let r = q.mitC { qc in z.mitC { zc in copyfile(qc, zc, nil, flags) } }
        return r == 0 ? 0 : errno
    }

    func zwischendateiEntfernen(_ p: Commander.Pfad, erwartet: Commander.Kennung) throws {
        let fd = try oeffneEltern(p, erwartet: nil)
        defer { close(fd) }
        var s = stat()
        if fstatat(fd, nameC(p), &s, AT_SYMLINK_NOFOLLOW) != 0 { throw sys() }
        let k = Commander.Kennung(stat: s)
        guard k.artWert == .datei, k.inode == erwartet.inode, k.geraet == erwartet.geraet else {
            throw Commander.DateiFehler.zwischendateiFremd("Inode oder Gerät weichen ab")
        }
        if unlinkat(fd, nameC(p), 0) != 0 { throw sys() }
    }

    func endgueltigEntfernen(_ p: Commander.Pfad, erwartet: Commander.Kennung, baum: [Commander.Pfad: Commander.Kennung]) throws {
        let efd = try oeffneEltern(p, erwartet: nil)
        defer { close(efd) }
        var s = stat()
        if fstatat(efd, nameC(p), &s, AT_SYMLINK_NOFOLLOW) != 0 { throw sys() }
        guard Commander.Kennung(stat: s).gleich(wie: erwartet, inodeZaehlt: true) else {
            throw Commander.DateiFehler.zwischendateiFremd("Quelle weicht vom Plan ab")
        }
        if erwartet.istOrdner {
            let fd = openat(efd, nameC(p), O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            if fd < 0 { throw sys() }
            defer { close(fd) }
            var t = stat()
            if fstat(fd, &t) != 0 { throw sys() }
            guard t.st_ino == s.st_ino, t.st_dev == s.st_dev else { throw Commander.DateiFehler.quelleGeaendert }
            try inhaltLoeschen(fd, p, geraet: s.st_dev, baum: baum)
            if unlinkat(efd, nameC(p), AT_REMOVEDIR) != 0 { throw sys() }
        } else if unlinkat(efd, nameC(p), 0) != 0 { throw sys() }
    }

    /// Löscht den Inhalt eines geöffneten Ordners relativ zu dessen Deskriptor (`unlinkat`, `O_NOFOLLOW`): Links werden
    /// als Links entfernt, nie verfolgt; ein Unterordner auf anderem Gerät (Mountpunkt) wird nicht betreten.
    private func inhaltLoeschen(_ fd: Int32, _ pfad: Commander.Pfad, geraet: dev_t, baum: [Commander.Pfad: Commander.Kennung]) throws {
        let d = dup(fd)
        if d < 0 { throw sys() }
        guard let dir = fdopendir(d) else { let e = errno; close(d); throw sys(e) }
        var namen: [[UInt8]] = []
        errno = 0
        while let e = readdir(dir) {
            let name: [UInt8] = withUnsafePointer(to: &e.pointee.d_name) { p in
                p.withMemoryRebound(to: UInt8.self, capacity: Int(e.pointee.d_namlen)) {
                    Array(UnsafeBufferPointer(start: $0, count: Int(e.pointee.d_namlen)))
                }
            }
            if name == [0x2e] || name == [0x2e, 0x2e] { continue }
            namen.append(name)
        }
        let lesefehler = errno
        closedir(dir)
        if lesefehler != 0 { throw sys(lesefehler) }
        for name in namen {
            let c = pfad.anhaengen(name)
            var cn = name.map { CChar(bitPattern: $0) }; cn.append(0)
            var s = stat()
            if fstatat(fd, cn, &s, AT_SYMLINK_NOFOLLOW) != 0 {
                if errno == ENOENT { continue }
                throw sys()
            }
            let k = Commander.Kennung(stat: s)
            guard let soll = baum[c], k.gleich(wie: soll, inodeZaehlt: true) else {
                throw Commander.DateiFehler.zwischendateiFremd("neuer oder geänderter Eintrag in der Quelle (\(c.text))")
            }
            if k.istOrdner {
                guard s.st_dev == geraet else { throw Commander.DateiFehler.zwischendateiFremd("eingebundenes Laufwerk in der Quelle (\(c.text))") }
                let sub = openat(fd, cn, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
                if sub < 0 { throw sys() }
                defer { close(sub) }
                var t = stat()
                if fstat(sub, &t) != 0 { throw sys() }
                guard t.st_ino == s.st_ino, t.st_dev == s.st_dev else { throw Commander.DateiFehler.quelleGeaendert }
                try inhaltLoeschen(sub, c, geraet: geraet, baum: baum)
                if unlinkat(fd, cn, AT_REMOVEDIR) != 0 { throw sys() }
            } else if unlinkat(fd, cn, 0) != 0 { throw sys() }
        }
    }

    func papierkorb(_ p: Commander.Pfad) throws -> Commander.Pfad {
        // `isDirectory: false`: kein `stat`, kein angehängter Schrägstrich; ein Link auf einen Ordner bleibt ein Link.
        let url = URL(fileURLWithPath: p.text, isDirectory: false)
        var ergebnis: NSURL?
        do { try FileManager.default.trashItem(at: url, resultingItemURL: &ergebnis) }
        catch let e as NSError { throw Commander.DateiFehler.sys(Self.fehlerCode(aus: e)) }
        guard let r = ergebnis as URL? else { throw Commander.DateiFehler.keinPapierkorbErgebnis }
        let bytes: [UInt8] = r.withUnsafeFileSystemRepresentation { p in
            guard let p else { return [] }
            return (0..<strlen(p)).map { UInt8(bitPattern: p[$0]) }
        }
        return Commander.Pfad(bytes: bytes)
    }

    /// `errno` aus einem `NSError` von `trashItem` (Befund d): Cocoa-Codes (z. B. 4 = „Datei nicht gefunden“) sind keine `errno`-Werte
    /// und würden als falscher Fehler (4 = EINTR) weitergegeben. Reihenfolge: POSIX-Fehler direkt, sonst der darunterliegende POSIX-Fehler,
    /// sonst eine Abbildung der geläufigen Cocoa-Codes, sonst `EIO`.
    static func fehlerCode(aus e: NSError) -> Int32 {
        if e.domain == NSPOSIXErrorDomain { return Int32(truncatingIfNeeded: e.code) }
        if let u = e.userInfo[NSUnderlyingErrorKey] as? NSError, u.domain == NSPOSIXErrorDomain { return Int32(truncatingIfNeeded: u.code) }
        guard e.domain == NSCocoaErrorDomain else { return EIO }
        switch e.code {
        case NSFileNoSuchFileError, NSFileReadNoSuchFileError: return ENOENT
        case NSFileWriteFileExistsError: return EEXIST
        case NSFileWriteNoPermissionError, NSFileReadNoPermissionError: return EACCES
        case NSFileWriteOutOfSpaceError: return ENOSPC
        case NSFileWriteVolumeReadOnlyError: return EROFS
        case NSFileWriteInvalidFileNameError: return EINVAL
        default: return EIO
        }
    }

    func sync(_ p: Commander.Pfad, voll: Bool) throws {
        let fd = p.mitC { open($0, O_RDONLY | O_CLOEXEC) }
        if fd < 0 { throw sys() }
        defer { close(fd) }
        if voll {
            if fcntl(fd, F_FULLFSYNC) == 0 { return }
            if errno != ENOTSUP && errno != ENOTTY && errno != EINVAL { throw sys() }
        }
        if fsync(fd) != 0 && errno != EINVAL && errno != ENOTSUP { throw sys() }
    }
    // MARK: Block 5

    func tauschen(a: Commander.Pfad, b: Commander.Pfad, elternA: Commander.Kennung?, elternB: Commander.Kennung?) throws {
        let fa = try oeffneEltern(a, erwartet: elternA)
        defer { close(fa) }
        let fb = try oeffneEltern(b, erwartet: elternB)
        defer { close(fb) }
        if renameatx_np(fa, nameC(a), fb, nameC(b), UInt32(RENAME_SWAP)) != 0 { throw sys() }
    }

    func attributeUebertragen(von q: Commander.Pfad, auf z: Commander.Pfad, zeiten: Bool) throws -> Int32 {
        if zeiten { return try attributeUebertragen(von: q, auf: z) }
        var fehler: Int32 = 0
        let r = q.mitC { qc in z.mitC { zc in copyfile(qc, zc, nil, copyfile_flags_t(COPYFILE_ACL | COPYFILE_NOFOLLOW)) } }
        if r != 0 { fehler = errno }
        var s = stat()
        if q.mitC({ lstat($0, &s) }) == 0 {
            let erlaubt = UInt32(UF_HIDDEN | UF_NODUMP)
            var t = stat()
            if z.mitC({ lstat($0, &t) }) == 0 {
                let neu = (t.st_flags & ~erlaubt) | (s.st_flags & erlaubt)
                if neu != t.st_flags, z.mitC({ lchflags($0, neu) }) != 0, fehler == 0 { fehler = errno }
            }
        }
        return fehler
    }

    func erstelldatumSetzen(_ p: Commander.Pfad, ns: Int64) throws {
        var al = attrlist()
        al.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        al.commonattr = attrgroup_t(ATTR_CMN_CRTIME)
        var t = timespec(tv_sec: Int(ns / 1_000_000_000), tv_nsec: Int(ns % 1_000_000_000))
        if p.mitC({ setattrlist($0, &al, &t, MemoryLayout<timespec>.size, UInt32(FSOPT_NOFOLLOW)) }) != 0 { throw sys() }
    }

    func zeitenSetzen(_ p: Commander.Pfad, zugriffNs: Int64, aenderungNs: Int64) throws {
        let zeiten = [timespec(tv_sec: Int(zugriffNs / 1_000_000_000), tv_nsec: Int(zugriffNs % 1_000_000_000)),
                      timespec(tv_sec: Int(aenderungNs / 1_000_000_000), tv_nsec: Int(aenderungNs % 1_000_000_000))]
        if p.mitC({ utimensat(AT_FDCWD, $0, zeiten, AT_SYMLINK_NOFOLLOW) }) != 0 { throw sys() }
    }

    func rechteUebernehmen(von q: Commander.Pfad, auf z: Commander.Pfad) throws -> Int32 {
        var qs = stat()
        if q.mitC({ lstat($0, &qs) }) != 0 { throw sys() }
        let fd = z.mitC { open($0, O_RDONLY | O_NOFOLLOW | O_CLOEXEC) }
        if fd < 0 { throw sys() }
        defer { close(fd) }
        var zs = stat()
        if fstat(fd, &zs) != 0 { throw sys() }
        // Der Besitzer ist nicht änderbar (die App läuft nie als root): er muss schon stimmen.
        if zs.st_uid != qs.st_uid && qs.st_uid != geteuid() { throw sys(EPERM) }
        let modus = mode_t(qs.st_mode & 0o777)
        // Erst die Gruppe, dann die Rechte: Sonst gälten die Gruppen-Rechte kurz für eine andere Gruppe.
        var gruppe: Int32 = 0
        if qs.st_gid != zs.st_gid, fchown(fd, uid_t.max, qs.st_gid) != 0 {
            gruppe = errno
            if let f = Self.gruppeFehlgeschlagen(fd: fd, modus: modus, errno: gruppe) { throw f }
        }
        if fchmod(fd, modus) != 0 { throw sys() }
        return gruppe
    }

    /// Entwurf 6.3 „nie weiter öffnen“: Scheitert das Übernehmen der Gruppe und unterscheiden sich Gruppen- und Welt-Rechte des Originals
    /// (z. B. `0640`, `0664`), gälten sie für eine **andere** Gruppe: Fehler `EPERM` (der Aufrufer wirft die Arbeitskopie weg), vorher Kürzung auf den
    /// Besitzerteil, damit sie auch bei einem Aufrufer, der Fehler nur zählt, nie weiter offen ist. Sind beide gleich (`0600`, `0644`, `0755`),
    /// ändert die Gruppe nichts: Rückgabe `nil`, der Aufrufer zählt nur das `errno`.
    static func gruppeFehlgeschlagen(fd: Int32, modus: mode_t, errno e: Int32) -> Error? {
        // Nur wenn Gruppen- und Welt-Bits sich unterscheiden, hängt der Zugriff davon ab, **welche** Gruppe die Datei hat.
        guard (modus >> 3) & 7 != modus & 7 else { return nil }
        _ = fchmod(fd, modus & 0o700)
        return Commander.DateiFehler.sys(e == 0 ? EPERM : e)
    }

    func dateiAnlegen(_ p: Commander.Pfad, inhalt: Data, eltern: Commander.Kennung?) throws -> Commander.Kennung {
        let efd = try oeffneEltern(p, erwartet: eltern)
        defer { close(efd) }
        let fd = openat(efd, nameC(p), O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        if fd < 0 { throw sys() }
        defer { close(fd) }
        do {
            try inhalt.withUnsafeBytes { roh in
                var rest = roh.count
                var q = roh.baseAddress
                while rest > 0 {
                    let n = write(fd, q, rest)
                    if n < 0 { if errno == EINTR { continue }; throw sys() }
                    rest -= n; q = q.map { $0 + n }
                }
            }
            if fsync(fd) != 0 { throw sys() }
        } catch {
            unlinkat(efd, nameC(p), 0)
            throw error
        }
        var s = stat()
        if fstat(fd, &s) != 0 { throw sys() }
        return Commander.Kennung(stat: s)
    }

    func aclEntfernen(_ p: Commander.Pfad) throws {
        guard let leer = acl_init(0) else { throw sys(ENOMEM) }
        defer { acl_free(UnsafeMutableRawPointer(leer)) }
        if p.mitC({ acl_set_link_np($0, ACL_TYPE_EXTENDED, leer) }) != 0 {
            let e = errno
            if e == ENOENT || e == ENOTSUP || e == EINVAL || e == EOPNOTSUPP { return }
            throw sys(e)
        }
    }

    func modusSetzen(_ p: Commander.Pfad, modus: UInt16) throws {
        // Relativ zum Ordner-Deskriptor (`openat`, `O_NOFOLLOW`), nie den Pfad neu auflösen (Opus 5d, niedrig).
        let efd = try oeffneEltern(p, erwartet: nil)
        defer { close(efd) }
        let fd = openat(efd, nameC(p), O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        if fd < 0 { throw sys() }
        defer { close(fd) }
        if fchmod(fd, mode_t(modus & 0o777)) != 0 { throw sys() }
    }

    func leerenOrdnerEntfernen(_ p: Commander.Pfad, erwartet: Commander.Kennung) throws {
        let fd = try oeffneEltern(p, erwartet: nil)
        defer { close(fd) }
        var s = stat()
        if fstatat(fd, nameC(p), &s, AT_SYMLINK_NOFOLLOW) != 0 { throw sys() }
        let k = Commander.Kennung(stat: s)
        guard k.istOrdner, k.inode == erwartet.inode, k.geraet == erwartet.geraet else {
            throw Commander.DateiFehler.zwischendateiFremd("Ordner weicht ab")
        }
        if unlinkat(fd, nameC(p), AT_REMOVEDIR) != 0 { throw sys() }
    }
}
