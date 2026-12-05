import Foundation
import Darwin

/// App-weite Aktionssperre (ENTWURF 10.11 „Lauf, Beenden, Sperre“, 10.15 O7): `flock` auf eine Datei im Datenordner.
/// Sie gilt für alle verändernden Läufe; der Kernel gibt sie frei, sobald der Prozess endet (auch nach einem Absturz).
/// Der Einbau in Spiegeln, Zusammenführen und Duplikate gehört zu Schritt 3 (O7), hier ist nur das Primitiv.
final class CommanderSperre: @unchecked Sendable {
    enum Fehler: Error, Equatable, Sendable {
        case laeuftSchon           // „Es läuft schon eine Aktion“
        case sys(Int32)
    }

    static let dateiname = "aktion.lock"
    private var fd: Int32
    private let lock = NSLock()

    private init(fd: Int32) { self.fd = fd }

    /// Nimmt die Sperre oder wirft `laeuftSchon`, wenn ein anderer Lauf sie hält (auch im selben Prozess).
    static func nehmen(in ordner: URL) throws -> CommanderSperre {
        try FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
        let fd = open(ordner.appendingPathComponent(dateiname).path, O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
        if fd < 0 { throw Fehler.sys(errno) }
        if flock(fd, LOCK_EX | LOCK_NB) != 0 {
            let e = errno
            close(fd)
            throw e == EWOULDBLOCK ? Fehler.laeuftSchon : Fehler.sys(e)
        }
        return CommanderSperre(fd: fd)
    }

    func freigeben() {
        lock.lock(); defer { lock.unlock() }
        if fd >= 0 { flock(fd, LOCK_UN); close(fd); fd = -1 }
    }
    deinit { freigeben() }
}

/// Hält App Nap und Leerlaufschlaf während eines Laufs fern (10.11). Endet mit der Freigabe des Objekts.
final class CommanderAktivitaet: @unchecked Sendable {
    private let token: NSObjectProtocol
    init(_ grund: String) {
        token = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: grund)
    }
    deinit { ProcessInfo.processInfo.endActivity(token) }
}
