import Foundation

/// Was wir über ein rsync-Programm wissen.
struct RsyncInfo: Equatable, Sendable {
    enum Art: Sendable { case rsync, openrsync }

    let pfad: String
    let versionsZeile: String
    let art: Art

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
    /// Reihenfolge: echtes rsync (Homebrew) vor dem alten System-rsync.
    static let kandidaten = [
        "/opt/homebrew/bin/rsync",
        "/usr/local/bin/rsync",
        "/usr/bin/rsync",
    ]

    static func bevorzugterPfad(existiert: (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }) -> String? {
        kandidaten.first(where: existiert)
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
