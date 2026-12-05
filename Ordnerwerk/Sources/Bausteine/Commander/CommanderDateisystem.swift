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
    func zwischendateiKopieren(von q: Commander.Pfad, erwartet: Commander.Kennung, nach tmp: Commander.Pfad,
                               elternZiel: Commander.Kennung?, abbruch: @escaping @Sendable () -> Bool) throws -> Commander.Kennung
    func linkAnlegen(inhalt: [UInt8], an p: Commander.Pfad, eltern: Commander.Kennung?) throws
    func umbenennen(von: Commander.Pfad, nach: Commander.Pfad, modus: Commander.Umbenennen,
                    elternVon: Commander.Kennung?, elternNach: Commander.Kennung?) throws
    /// Rechte, Besitz, Flags, Zeiten und ACL der Quelle auf das Ziel (nach dem `rename`). Gibt `errno` zurück, 0 = gut.
    func attributeUebertragen(von q: Commander.Pfad, auf z: Commander.Pfad) throws -> Int32
    /// Entfernt **eine eigene Zwischendatei** mit `unlinkat` relativ zum geöffneten Ordner. Prüft: reguläre Datei,
    /// Inode und Gerät wie erwartet. Alle weiteren Sicherungen (Präfix, UUID, Lauf) macht der Aufrufer (10.4).
    func zwischendateiEntfernen(_ p: Commander.Pfad, erwartet: Commander.Kennung) throws
    /// `trashItem` mit `resultingItemURL`; die Datei dort wird **nicht** aufgelöst. Wirft, wenn kein Ergebnis kam.
    func papierkorb(_ p: Commander.Pfad) throws -> Commander.Pfad
    /// `fsync` bzw. `fcntl(F_FULLFSYNC)` (bei `voll`) auf eine Datei oder einen Ordner (O1: Dauerhaftigkeit vor dem Papierkorb).
    func sync(_ p: Commander.Pfad, voll: Bool) throws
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
    init() {}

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
                               elternZiel: Commander.Kennung?, abbruch: @escaping @Sendable () -> Bool) throws -> Commander.Kennung {
        let src = q.mitC { open($0, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC) }
        if src < 0 { throw sys() }
        defer { close(src) }
        var ss = stat()
        if fstat(src, &ss) != 0 { throw sys() }
        let k = Commander.Kennung(stat: ss)
        guard k.artWert == .datei, k.gleich(wie: erwartet) else { throw Commander.DateiFehler.quelleGeaendert }

        let elternFd = try oeffneEltern(tmp, erwartet: elternZiel)
        defer { close(elternFd) }
        let dst = openat(elternFd, nameC(tmp), O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        if dst < 0 { throw sys() }
        defer { close(dst) }

        let state = copyfile_state_alloc()
        defer { copyfile_state_free(state) }
        let kontext = KopierKontext(abbruch)
        let rueckruf: copyfile_callback_t = { was, stufe, _, _, _, ctx in
            guard let ctx else { return COPYFILE_CONTINUE }
            let k = Unmanaged<KopierKontext>.fromOpaque(ctx).takeUnretainedValue()
            if was == COPYFILE_COPY_DATA && stufe == COPYFILE_PROGRESS && k.abbruch() {
                k.abgebrochen = true
                return COPYFILE_QUIT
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
        var abgebrochen = false
        init(_ a: @escaping @Sendable () -> Bool) { abbruch = a }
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

    func papierkorb(_ p: Commander.Pfad) throws -> Commander.Pfad {
        // `isDirectory: false`: kein `stat`, kein angehängter Schrägstrich; ein Link auf einen Ordner bleibt ein Link.
        let url = URL(fileURLWithPath: p.text, isDirectory: false)
        var ergebnis: NSURL?
        do { try FileManager.default.trashItem(at: url, resultingItemURL: &ergebnis) }
        catch let e as NSError { throw Commander.DateiFehler.sys(Int32(truncatingIfNeeded: e.code)) }
        guard let r = ergebnis as URL? else { throw Commander.DateiFehler.keinPapierkorbErgebnis }
        let bytes: [UInt8] = r.withUnsafeFileSystemRepresentation { p in
            guard let p else { return [] }
            return (0..<strlen(p)).map { UInt8(bitPattern: p[$0]) }
        }
        return Commander.Pfad(bytes: bytes)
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
}
