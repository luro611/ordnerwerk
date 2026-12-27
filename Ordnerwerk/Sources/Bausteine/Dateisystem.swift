import Foundation
import CryptoKit
import Darwin

/// Was `lstat` über einen Pfad sagt: ohne Symlinks zu folgen, ohne Umweg über FileManager (schnell bei 100.000+ Dateien).
struct DateiStat: Sendable, Equatable {
    enum Art: Sendable { case datei, ordner, symlink, sonstiges }
    var art: Art
    var groesse: Int64
    /// Änderungszeit in Nanosekunden seit 1970 (genau genug, um „unverändert“ zu prüfen).
    var geaendertNs: Int64
    var inode: UInt64
    var geraet: Int32
    var verknuepfungen: Int

    /// Wie `lese`, öffnet eine Datei aber vorher einmal: Netzlaufwerke (SMB) rücken die Änderungszeit einer gerade
    /// geschriebenen Datei beim nächsten Öffnen noch um Millisekunden nach, danach steht sie. Nur-iCloud-Dateien bleiben zu.
    static func leseBeruhigt(_ pfad: String) -> DateiStat? {
        var s = stat()
        if lstat(pfad, &s) == 0, s.st_mode & S_IFMT == S_IFREG, s.st_flags & 0x4000_0000 == 0 {   // SF_DATALESS
            let fd = open(pfad, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
            if fd >= 0 { close(fd) }
        }
        return lese(pfad)
    }

    static func lese(_ pfad: String) -> DateiStat? {
        var s = stat()
        guard lstat(pfad, &s) == 0 else { return nil }
        let art: Art
        switch s.st_mode & S_IFMT {
        case S_IFREG: art = .datei
        case S_IFDIR: art = .ordner
        case S_IFLNK: art = .symlink
        default: art = .sonstiges
        }
        let ns = Int64(s.st_mtimespec.tv_sec) * 1_000_000_000 + Int64(s.st_mtimespec.tv_nsec)
        return DateiStat(art: art, groesse: Int64(s.st_size), geaendertNs: ns, inode: UInt64(s.st_ino),
                         geraet: Int32(s.st_dev), verknuepfungen: Int(s.st_nlink))
    }
}

/// Löst Symlinks und „..“ auf (`realpath`). Nötig, damit Pfade aus dem Enumerator und der Auswahl vergleichbar sind
/// (`standardizedFileURL` macht aus „/private/var“ ein „/var“ und passt dann nicht mehr zum Enumerator).
func echterPfad(_ url: URL) -> String {
    guard let r = realpath(url.path, nil) else { return url.standardizedFileURL.path }
    defer { free(r) }
    return String(cString: r)
}

/// SHA-256 streamend: liest in 1-MiB-Stücken, nie die ganze Datei im Speicher.
enum Pruefsumme {
    static let stueck = 1 << 20

    /// `bis`: nur die ersten Bytes lesen (Teil-Hash). `nil` bei nicht lesbarer Datei.
    /// Wirft `CancellationError`, sobald `abbruch` wahr wird.
    static func sha256(pfad: String, bis limit: Int64? = nil,
                       abbruch: () -> Bool = { Task.isCancelled },
                       gelesen: (Int) -> Void = { _ in }) throws -> Data? {
        let fd = open(pfad, O_RDONLY)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var hasher = SHA256()
        // Kleine Dateien nicht mit einem 1-MiB-Puffer bedienen (bei vielen Dateien wäre das reine Nullfüllerei).
        var st = stat()
        let dateiGroesse = fstat(fd, &st) == 0 ? Int(st.st_size) : stueck
        var buffer = [UInt8](repeating: 0, count: max(1, min(stueck, dateiGroesse)))
        var rest = limit ?? Int64.max
        while rest > 0 {
            if abbruch() { throw CancellationError() }
            let wunsch = Int(min(Int64(buffer.count), rest))
            let n = buffer.withUnsafeMutableBytes { read(fd, $0.baseAddress, wunsch) }
            if n < 0 { return nil }
            if n == 0 { break }
            buffer.withUnsafeBytes { hasher.update(bufferPointer: UnsafeRawBufferPointer(rebasing: $0[0..<n])) }
            rest -= Int64(n)
            gelesen(n)
        }
        return Data(hasher.finalize())
    }
}

/// Zeigt Beträge und Mengen einheitlich an.
enum Anzeige {
    static func bytes(_ b: Int64) -> String { b.formatted(.byteCount(style: .file)) }
}
