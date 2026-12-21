import Foundation

struct ExifToolAusgabe: Sendable, Equatable {
    let stdout: Data
    let stderr: String
    let status: Int32
}

/// Ein Lauf von ExifTool als eigener Prozess (Entwurf Bild-Metadaten, 3.2): fester Perl-Pfad aus dem Paket, bereinigte Umgebung,
/// Zeitgrenze (SIGTERM, nach 2 s SIGKILL), Ausgabegrenze, Standardausgabe und Fehlerausgabe getrennt und gleichzeitig gelesen.
/// Der Exit-Code wird nicht ausgewertet (ExifTool meldet Fehler im Text).
enum ExifToolProzess {
    static let zeitgrenzeLokal: TimeInterval = 30
    static let zeitgrenzeNetz: TimeInterval = 120
    static let ausgabeGrenze = 20_000_000
    static let fehlerGrenze = 1_000_000

    /// Läuft synchron; der Aufrufer ruft es aus einem Hintergrund-Task. `exifArgumente` kommen nach `-config <leer>`.
    static func lauf(
        _ exifArgumente: [String],
        perl: String = ExifToolLocator.perlPfad,
        skript: String? = ExifToolLocator.skriptPfad,
        lib: String? = ExifToolLocator.libPfad,
        konfig: String? = ExifToolLocator.konfigPfad,
        zeitgrenze: TimeInterval = zeitgrenzeLokal,
        ausgabeGrenze: Int = ExifToolProzess.ausgabeGrenze,
        /// Nur für Tests: anderes `HOME` (prüft, dass `~/.ExifTool_config` nie gelesen wird).
        home: String? = nil
    ) -> Result<ExifToolAusgabe, ExifToolFehler> {
        let fm = FileManager.default
        guard fm.isExecutableFile(atPath: perl) else { return .failure(.perlFehlt) }
        guard let skript, let lib, let konfig,
              fm.fileExists(atPath: skript), fm.fileExists(atPath: lib + "/Image/ExifTool.pm"),
              fm.fileExists(atPath: lib + "/File/RandomAccess.pm"), fm.fileExists(atPath: konfig)
        else { return .failure(.exifToolFehlt) }

        let p = Process()
        p.executableURL = URL(fileURLWithPath: perl)
        p.arguments = ExifToolLocator.grundArgumente(skript: skript, lib: lib, konfig: konfig) + exifArgumente
        var umgebung = ExifToolLocator.umgebung()
        if let home { umgebung["HOME"] = home }
        p.environment = umgebung
        p.standardInput = FileHandle.nullDevice
        let aus = Pipe(), fehler = Pipe()
        p.standardOutput = aus
        p.standardError = fehler
        do { try p.run() } catch { return .failure(.startFehler(error.localizedDescription)) }

        let zustand = Zustand()
        let beenden: @Sendable () -> Void = {
            p.terminate()
            // Ignoriert der Prozess SIGTERM, bliebe das Lesen unten hängen: nach 2 s hart beenden.
            let pid = p.processIdentifier
            DispatchQueue.global().asyncAfter(deadline: .now() + 2) { if p.isRunning { kill(pid, SIGKILL) } }
        }
        let gruppe = DispatchGroup()
        func lesen(_ pipe: Pipe, grenze: Int, uebergross: Bool, ziel: @escaping @Sendable (Data) -> Void) {
            gruppe.enter()
            DispatchQueue.global().async {
                var summe = 0
                while let stueck = try? pipe.fileHandleForReading.read(upToCount: 65536), !stueck.isEmpty {
                    summe += stueck.count
                    if summe > grenze {
                        if uebergross && summe - stueck.count <= grenze { zustand.zuGross(); beenden() }
                        continue   // weiterlesen und verwerfen, bis der Prozess weg ist
                    }
                    ziel(stueck)
                }
                gruppe.leave()
            }
        }
        lesen(aus, grenze: ausgabeGrenze, uebergross: true) { zustand.anhaengenAus($0) }
        lesen(fehler, grenze: fehlerGrenze, uebergross: false) { zustand.anhaengenFehler($0) }

        // Läuft der Prozess beim Ablauf schon nicht mehr (Ende und Wache fallen zusammen), ist das Ergebnis gültig.
        let wache = DispatchWorkItem { if p.isRunning { zustand.zeitUeberschritten(); beenden() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + zeitgrenze, execute: wache)
        p.waitUntilExit()
        gruppe.wait()
        wache.cancel()

        let ergebnis = zustand.stand()
        if ergebnis.abgelaufen { return .failure(.zeitgrenze) }
        if ergebnis.zuGross { return .failure(.ausgabeZuGross) }
        return .success(ExifToolAusgabe(stdout: ergebnis.aus, stderr: String(decoding: ergebnis.fehler, as: UTF8.self), status: p.terminationStatus))
    }

    /// Gemeinsamer Zustand der Lese-Threads und der Zeitwache.
    private final class Zustand: @unchecked Sendable {
        private let sperre = NSLock()
        private var aus = Data(), fehler = Data()
        private var abgelaufen = false, uebergross = false
        func anhaengenAus(_ d: Data) { sperre.lock(); aus.append(d); sperre.unlock() }
        func anhaengenFehler(_ d: Data) { sperre.lock(); fehler.append(d); sperre.unlock() }
        func zeitUeberschritten() { sperre.lock(); abgelaufen = true; sperre.unlock() }
        func zuGross() { sperre.lock(); uebergross = true; sperre.unlock() }
        func stand() -> (aus: Data, fehler: Data, abgelaufen: Bool, zuGross: Bool) {
            sperre.lock(); defer { sperre.unlock() }
            return (aus, fehler, abgelaufen, uebergross)
        }
    }
}
