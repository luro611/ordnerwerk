import Foundation

/// Was wir über ein rsync-Programm wissen.
struct RsyncInfo: Equatable, Sendable {
    enum Art: Sendable { case rsync, openrsync }

    let pfad: String
    let versionsZeile: String
    let art: Art

    /// Ist es das rsync aus dem App-Paket?
    var istMitgeliefert: Bool { pfad == RsyncLocator.mitgeliefertPfad || pfad == RsyncLocator.ausweichKopiePfad }

    /// Gesamtfortschritt (`--info=progress2`) gibt es nur beim echten rsync 3.x.
    var kannGesamtfortschritt: Bool { art == .rsync }

    static func art(fuerVersionsAusgabe text: String) -> Art {
        text.lowercased().contains("openrsync") ? .openrsync : .rsync
    }
}

enum RsyncFehler: Error, Equatable {
    case nichtGefunden(String)
    case fehlgeschlagen(String)
}

/// Sucht und prüft rsync-Programme.
enum RsyncLocator {
    /// Das rsync im App-Paket (`Contents/Resources/rsync`), falls vorhanden.
    static var mitgeliefertPfad: String? {
        Bundle.main.url(forResource: "rsync", withExtension: nil)?.path
    }

    /// Homebrew-Orte, dann das System-rsync (openrsync).
    static let kandidaten = [
        "/opt/homebrew/bin/rsync",
        "/usr/local/bin/rsync",
        "/usr/bin/rsync",
    ]

    /// Reihenfolge: mitgeliefertes rsync, dann echtes rsync 3.x (Homebrew), dann das alte System-rsync.
    /// `istRsync3` entscheidet bei Homebrew-Orten, ob sie taugen (nicht bei `/usr/bin/rsync`).
    static func bevorzugterPfad(
        mitgeliefert: String? = RsyncLocator.laufbereitesMitgeliefertes(),
        existiert: (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) },
        istRsync3: (String) -> Bool = { RsyncLocator.pruefenSynchron(pfad: $0)?.art == .rsync }
    ) -> String? {
        if let m = mitgeliefert, existiert(m) { return m }
        for k in kandidaten where existiert(k) {
            if k == "/usr/bin/rsync" || istRsync3(k) { return k }
        }
        return nil
    }

    /// Wie `pruefen`, aber ohne async (für die Pfadsuche). Hängt ein Programm länger als 10 Sekunden, wird es beendet.
    static func pruefenSynchron(pfad: String) -> RsyncInfo? {
        guard FileManager.default.isExecutableFile(atPath: pfad) else { return nil }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: pfad)
        p.arguments = ["--version"]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        let fertig = DispatchSemaphore(value: 0)
        p.terminationHandler = { _ in fertig.signal() }
        do { try p.run() } catch { return nil }
        if fertig.wait(timeout: .now() + 10) == .timedOut {
            p.terminate()
            return nil
        }
        let daten = pipe.fileHandleForReading.readDataToEndOfFile()
        let text = String(decoding: daten, as: UTF8.self)
        guard p.terminationStatus == 0, let erste = text.split(separator: "\n").first else { return nil }
        return RsyncInfo(pfad: pfad, versionsZeile: String(erste), art: RsyncInfo.art(fuerVersionsAusgabe: text))
    }

    /// Startet `rsync --version` und liest die erste Zeile.
    static func pruefen(pfad: String) async -> Result<RsyncInfo, RsyncFehler> {
        guard FileManager.default.isExecutableFile(atPath: pfad) else {
            return .failure(.nichtGefunden(pfad))
        }
        return await Task.detached(priority: .userInitiated) { () -> Result<RsyncInfo, RsyncFehler> in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: pfad)
            p.arguments = ["--version"]
            let pipe = Pipe()
            p.standardOutput = pipe
            p.standardError = pipe
            do { try p.run() } catch { return .failure(.fehlgeschlagen(error.localizedDescription)) }
            let daten = pipe.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            let text = String(decoding: daten, as: UTF8.self)
            guard p.terminationStatus == 0, let erste = text.split(separator: "\n").first else {
                return .failure(.fehlgeschlagen(text))
            }
            return .success(RsyncInfo(pfad: pfad, versionsZeile: String(erste), art: RsyncInfo.art(fuerVersionsAusgabe: text)))
        }.value
    }
}

extension RsyncLocator {
    /// Versionsnummer des mitgelieferten rsync für das Info-Fenster (liest `rsync.version` aus dem Paket).
    static let mitgeliefertVersion: String = {
        guard let pfad = laufbereitesMitgeliefertes(), let z = pruefenSynchron(pfad: pfad)?.versionsZeile else { return "?" }
        // "rsync  version 3.5.2  protocol version 33"
        let teile = z.split(separator: " ").map(String.init)
        if let i = teile.firstIndex(of: "version"), i + 1 < teile.count { return teile[i + 1] }
        return "?"
    }()
}

extension RsyncLocator {
    /// Ort der Ausweichkopie, falls macOS das rsync im Paket nicht starten lässt.
    static var ausweichKopiePfad: String {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("rsync Backup Manager/rsync").path
    }

    /// Das mitgelieferte rsync, das sich wirklich starten lässt.
    /// Lädt jemand die App aus dem Internet, kann macOS (Quarantäne, nicht notarisiert) das rsync im Paket
    /// beenden, ohne es zu starten. Dann kopiert die App es einmal nach „Application Support“, entfernt dort
    /// die Quarantäne-Markierung und nimmt diese Kopie.
    static func laufbereitesMitgeliefertes() -> String? {
        guard let paket = mitgeliefertPfad else { return nil }
        if pruefenSynchron(pfad: paket) != nil { return paket }
        let ziel = ausweichKopiePfad
        let fm = FileManager.default
        if !fm.contentsEqual(atPath: paket, andPath: ziel) {
            do {
                try fm.createDirectory(atPath: (ziel as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
                // Erst in eine eigene Temp-Datei, dann atomar an den Platz: so sieht ein zweiter Aufruf nie eine halbe Datei.
                let temp = ziel + ".\(UUID().uuidString).tmp"
                try fm.copyItem(atPath: paket, toPath: temp)
                try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: temp)
                removexattr(temp, "com.apple.quarantine", 0)
                if rename(temp, ziel) != 0 { try? fm.removeItem(atPath: temp); return nil }
            } catch { return nil }
        }
        removexattr(ziel, "com.apple.quarantine", 0)
        return pruefenSynchron(pfad: ziel) != nil ? ziel : nil
    }
}
