import Foundation

/// Was wir über das mitgelieferte ExifTool wissen.
struct ExifToolInfo: Equatable, Sendable {
    let version: String
    let perlPfad: String
    let skriptPfad: String
}

enum ExifToolFehler: Error, Equatable, Sendable {
    /// `/usr/bin/perl` fehlt: „Metadaten brauchen Perl, das auf diesem Mac fehlt“.
    case perlFehlt
    /// ExifTool fehlt im App-Paket (Bau unvollständig).
    case exifToolFehlt
    case startFehler(String)
    case zeitgrenze
    /// Der Aufrufer hat über den `abbruch`-Rückruf beendet (Block 5).
    case abgebrochen
    /// Mehr Ausgabe als die Grenze erlaubt; der Prozess wurde beendet.
    case ausgabeZuGross
    case unerwarteteAusgabe(String)
}

/// Findet und prüft ExifTool (Skript und `lib/` im App-Paket) und das Perl des Macs.
/// Nur Pfade aus dem Paket und `/usr/bin/perl`, nie `PATH` (Entwurf Bild-Metadaten, 2.3 und 3.2).
enum ExifToolLocator {
    static let perlPfad = "/usr/bin/perl"

    /// `Contents/Resources/exiftool` im App-Paket.
    static var ordner: URL? {
        Bundle.main.resourceURL?.appendingPathComponent("exiftool", isDirectory: true)
    }
    static var skriptPfad: String? { ordner?.appendingPathComponent("exiftool").path }
    static var libPfad: String? { ordner?.appendingPathComponent("lib").path }
    /// Leere Konfigurationsdatei (`1;`): ExifTool liest damit nie die `~/.ExifTool_config` des Benutzers.
    static var konfigPfad: String? { Bundle.main.url(forResource: "exiftool-leer", withExtension: "config")?.path }

    /// Feste Umgebung: kein `PATH` außer dem System, keine Perl-Variablen, feste Sprache (stabile ExifTool-Texte).
    /// `TZ` bleibt, nur die `File:`-Zeiten hängen davon ab.
    static func umgebung(aus env: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] {
        var neu = ["PATH": "/usr/bin:/bin", "LANG": "en_US.UTF-8", "LC_ALL": "en_US.UTF-8"]
        if let tz = env["TZ"] { neu["TZ"] = tz }
        // HOME bleibt leer-sicher: ohne -config würde ExifTool dort suchen; wir geben immer -config mit.
        neu["HOME"] = env["HOME"] ?? "/var/empty"
        return neu
    }

    /// Argumente bis einschließlich der Optionen vor den Pfaden: `-I <lib> <skript> -config <leer>`.
    /// `-config` muss das erste ExifTool-Argument sein.
    static func grundArgumente(skript: String, lib: String, konfig: String) -> [String] {
        ["-I", lib, skript, "-config", konfig]
    }

    /// Startet `perl … exiftool -ver`, liest die Versionsnummer. Beendet den Prozess nach `zeitgrenze` Sekunden.
    /// Ausgabe wird auf 4 KB begrenzt. Läuft synchron, für den Aufrufer in einem Task.
    static func pruefenSynchron(
        perl: String = ExifToolLocator.perlPfad,
        skript: String? = ExifToolLocator.skriptPfad,
        lib: String? = ExifToolLocator.libPfad,
        konfig: String? = ExifToolLocator.konfigPfad,
        zeitgrenze: TimeInterval = 15
    ) -> Result<ExifToolInfo, ExifToolFehler> {
        let fm = FileManager.default
        guard fm.isExecutableFile(atPath: perl) else { return .failure(.perlFehlt) }
        guard let skript, let lib, let konfig,
              fm.fileExists(atPath: skript), fm.fileExists(atPath: lib + "/Image/ExifTool.pm"),
              fm.fileExists(atPath: lib + "/File/RandomAccess.pm"), fm.fileExists(atPath: konfig)
        else { return .failure(.exifToolFehlt) }

        let p = Process()
        p.executableURL = URL(fileURLWithPath: perl)
        p.arguments = grundArgumente(skript: skript, lib: lib, konfig: konfig) + ["-ver"]
        p.environment = umgebung()
        let aus = Pipe()
        p.standardOutput = aus
        p.standardError = aus
        p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { return .failure(.startFehler(error.localizedDescription)) }

        let abgelaufen = Mutex(false)
        let wache = DispatchWorkItem {
            abgelaufen.setzen(true)
            p.terminate()
            // Ignoriert der Prozess SIGTERM, hängt sonst das Lesen unten für immer: nach 2 s hart beenden.
            let pid = p.processIdentifier
            DispatchQueue.global().asyncAfter(deadline: .now() + 2) { if p.isRunning { kill(pid, SIGKILL) } }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + zeitgrenze, execute: wache)
        var daten = Data()
        while let stueck = try? aus.fileHandleForReading.read(upToCount: 4096), !stueck.isEmpty {
            daten.append(stueck)
            if daten.count > 4096 { p.terminate(); break }
        }
        p.waitUntilExit()
        wache.cancel()
        if abgelaufen.wert { return .failure(.zeitgrenze) }

        let text = String(decoding: daten.prefix(4096), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard p.terminationStatus == 0, istVersion(text) else { return .failure(.unerwarteteAusgabe(String(text.prefix(200)))) }
        return .success(ExifToolInfo(version: text, perlPfad: perl, skriptPfad: skript))
    }

    static func pruefen() async -> Result<ExifToolInfo, ExifToolFehler> {
        await Task.detached(priority: .userInitiated) { pruefenSynchron() }.value
    }

    /// „13.69“ (nur Ziffern und Punkte, zwei bis drei Teile).
    static func istVersion(_ s: String) -> Bool {
        let teile = s.split(separator: ".", omittingEmptySubsequences: false)
        return (2...3).contains(teile.count) && teile.allSatisfy { !$0.isEmpty && $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) }
    }
}

/// Kleiner Schalter zwischen Threads (Zeitgrenze des Prozesses).
private final class Mutex: @unchecked Sendable {
    private let sperre = NSLock()
    private var v: Bool
    init(_ v: Bool) { self.v = v }
    var wert: Bool { sperre.lock(); defer { sperre.unlock() }; return v }
    func setzen(_ n: Bool) { sperre.lock(); v = n; sperre.unlock() }
}
