import Foundation

struct ExifToolAusgabe: Sendable, Equatable {
    let stdout: Data
    let stderr: String
    let status: Int32
}

/// Zeitwache eines Laufs mit verlängerbarer Frist (Block 5, Entwurf 2 und 8.3). Von außen erreichbar nur über den
/// `fortschritt`-Rückruf von `ExifToolProzess.lauf`.
final class ExifToolWache: @unchecked Sendable {
    private let sperre = NSLock()
    private var arbeit: DispatchWorkItem?
    private let start = Date()
    private var frist: TimeInterval
    private let hoechstens: TimeInterval
    private let aktion: @Sendable () -> Void

    init(frist: TimeInterval, hoechstens: TimeInterval? = nil, aktion: @escaping @Sendable () -> Void) {
        self.frist = frist
        self.hoechstens = max(frist, hoechstens ?? frist)
        self.aktion = aktion
        planen()
    }

    private func planen() {
        sperre.lock(); defer { sperre.unlock() }
        arbeit?.cancel()
        let rest = max(0.01, start.timeIntervalSinceNow + frist)
        let w = DispatchWorkItem { [aktion] in aktion() }
        arbeit = w
        DispatchQueue.global().asyncAfter(deadline: .now() + rest, execute: w)
    }

    /// Verlängert die Frist um `sekunden`, insgesamt höchstens bis `hoechstens`. `false`, wenn schon am Höchstwert.
    @discardableResult func verlaengern(um sekunden: TimeInterval) -> Bool {
        sperre.lock()
        let neu = min(frist + sekunden, hoechstens)
        let ok = neu > frist
        frist = neu
        sperre.unlock()
        if ok { planen() }
        return ok
    }

    var aktuelleFrist: TimeInterval { sperre.lock(); defer { sperre.unlock() }; return frist }

    func abbrechen() { sperre.lock(); arbeit?.cancel(); sperre.unlock() }
}

/// Ein Lauf von ExifTool als eigener Prozess (Entwurf Bild-Metadaten, 3.2): fester Perl-Pfad aus dem Paket, bereinigte Umgebung,
/// Zeitgrenze (SIGTERM, nach 2 s SIGKILL), Ausgabegrenze, Standardausgabe und Fehlerausgabe getrennt und gleichzeitig gelesen.
/// Der Exit-Code steht in `ExifToolAusgabe.status`; das Lesen wertet ihn nicht aus (ExifTool meldet dort Fehler im Text), das
/// Schreiben (Block 5) schon.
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
        home: String? = nil,
        /// Block 5: Arbeitsordner des Prozesses. ExifTool bekommt dann nur relative ASCII-Namen, nie einen Nutzerpfad (Entwurf 5.4).
        arbeitsordner: String? = nil,
        /// Block 5: alle `fortschrittIntervall` Sekunden gefragt; `true` verlängert die Frist um `fortschrittPlus`, höchstens auf das Vierfache.
        fortschritt: (@Sendable () -> Bool)? = nil,
        fortschrittIntervall: TimeInterval = 5,
        fortschrittPlus: TimeInterval = 30,
        /// Block 5: alle 200 ms gefragt; `true` beendet den Prozess (SIGTERM, nach 2 s SIGKILL), Ergebnis `.abgebrochen`.
        abbruch: (@Sendable () -> Bool)? = nil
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
        if let arbeitsordner { p.currentDirectoryURL = URL(fileURLWithPath: arbeitsordner, isDirectory: true) }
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
        let wache = ExifToolWache(frist: zeitgrenze, hoechstens: fortschritt == nil ? zeitgrenze : zeitgrenze * 4) {
            if p.isRunning { zustand.zeitUeberschritten(); beenden() }
        }
        let beobachter = DispatchQueue(label: "exiftool.beobachter")
        var uhren: [DispatchSourceTimer] = []
        if let abbruch {
            let t = DispatchSource.makeTimerSource(queue: beobachter)
            t.schedule(deadline: .now() + 0.2, repeating: 0.2)
            t.setEventHandler { if p.isRunning, abbruch() { zustand.abgebrochenWerden(); beenden(); t.cancel() } }
            t.resume(); uhren.append(t)
        }
        if let fortschritt {
            let t = DispatchSource.makeTimerSource(queue: beobachter)
            t.schedule(deadline: .now() + fortschrittIntervall, repeating: fortschrittIntervall)
            t.setEventHandler { if p.isRunning, fortschritt() { wache.verlaengern(um: fortschrittPlus) } }
            t.resume(); uhren.append(t)
        }
        p.waitUntilExit()
        gruppe.wait()
        wache.abbrechen()
        uhren.forEach { $0.cancel() }

        let ergebnis = zustand.stand()
        if ergebnis.abgebrochen { return .failure(.abgebrochen) }
        if ergebnis.abgelaufen { return .failure(.zeitgrenze) }
        if ergebnis.zuGross { return .failure(.ausgabeZuGross) }
        return .success(ExifToolAusgabe(stdout: ergebnis.aus, stderr: String(decoding: ergebnis.fehler, as: UTF8.self), status: p.terminationStatus))
    }

    /// Gemeinsamer Zustand der Lese-Threads und der Zeitwache.
    private final class Zustand: @unchecked Sendable {
        private let sperre = NSLock()
        private var aus = Data(), fehler = Data()
        private var abgelaufen = false, uebergross = false, abgebrochen = false
        func anhaengenAus(_ d: Data) { sperre.lock(); aus.append(d); sperre.unlock() }
        func anhaengenFehler(_ d: Data) { sperre.lock(); fehler.append(d); sperre.unlock() }
        func zeitUeberschritten() { sperre.lock(); abgelaufen = true; sperre.unlock() }
        func zuGross() { sperre.lock(); uebergross = true; sperre.unlock() }
        func abgebrochenWerden() { sperre.lock(); abgebrochen = true; sperre.unlock() }
        func stand() -> (aus: Data, fehler: Data, abgelaufen: Bool, zuGross: Bool, abgebrochen: Bool) {
            sperre.lock(); defer { sperre.unlock() }
            return (aus, fehler, abgelaufen, uebergross, abgebrochen)
        }
    }
}
