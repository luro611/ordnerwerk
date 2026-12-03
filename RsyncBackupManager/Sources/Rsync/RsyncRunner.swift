import Foundation
import Observation

/// Zustand eines Laufs.
enum LaufZustand: Equatable {
    case bereit
    case laeuft
    case fertig
    case fehler(Int32)
    case abgebrochen
    case nichtGestartet(String)
}

/// Prozess in einer Hülle, damit er sicher zwischen Aufgaben wandern darf.
final class ProzessHuelle: @unchecked Sendable {
    let prozess = Process()
    let ausgabe = Pipe()
    let fehler = Pipe()
}

/// Startet rsync, liest stdout und stderr getrennt und live, kann abbrechen.
/// Der Parser arbeitet am Zeilenstrom, nicht am (gekürzten) Protokoll.
@MainActor
@Observable
final class RsyncRunner {
    private(set) var zustand: LaufZustand = .bereit
    private(set) var protokoll: String = ""
    private(set) var eintraege: [VergleichsEintrag] = []
    private(set) var fehlerZeilen: [String] = []
    private(set) var fortschritt: Double?
    private(set) var geschwindigkeit: String?
    private(set) var exitCode: Int32?

    /// Wird nach jedem Lauf gerufen: (Exit-Code, abgebrochen?).
    @ObservationIgnored var nachLauf: ((Int32, Bool) -> Void)?

    private var huelle: ProzessHuelle?
    private var wurdeAbgebrochen = false
    private var nummer = 0
    private var art: RsyncInfo.Art = .rsync
    private static let maxZeichen = 500_000

    var laeuft: Bool { zustand == .laeuft }

    func starte(rsync: RsyncInfo, argumente: [String]) {
        guard !laeuft else { return }
        art = rsync.art
        protokoll = RsyncArguments.anzeige(rsync: rsync.pfad, argumente: argumente) + "\n\n"
        eintraege = []
        fehlerZeilen = []
        fortschritt = nil
        geschwindigkeit = nil
        exitCode = nil
        nummer = 0
        wurdeAbgebrochen = false

        let h = ProzessHuelle()
        h.prozess.executableURL = URL(fileURLWithPath: rsync.pfad)
        h.prozess.arguments = argumente
        h.prozess.standardOutput = h.ausgabe
        h.prozess.standardError = h.fehler
        do {
            try h.prozess.run()
        } catch {
            zustand = .nichtGestartet(error.localizedDescription)
            return
        }
        huelle = h
        zustand = .laeuft

        Task { [weak self] in
            async let a: Void = Self.lese(h.ausgabe.fileHandleForReading, istFehler: false, runner: self)
            async let b: Void = Self.lese(h.fehler.fileHandleForReading, istFehler: true, runner: self)
            _ = await (a, b)
            let code = await Task.detached { () -> Int32 in
                h.prozess.waitUntilExit()
                return h.prozess.terminationStatus
            }.value
            self?.beende(code: code)
        }
    }

    func abbrechen() {
        guard laeuft, let h = huelle else { return }
        wurdeAbgebrochen = true
        h.prozess.terminate()
    }

    private nonisolated static func lese(_ handle: FileHandle, istFehler: Bool, runner: RsyncRunner?) async {
        var teiler = ZeilenTeiler()
        while true {
            let daten = handle.availableData
            if daten.isEmpty { break }
            let zeilen = teiler.fuettern(daten)
            if !zeilen.isEmpty { await runner?.verarbeite(zeilen, istFehler: istFehler) }
        }
        if let letzte = teiler.ende() { await runner?.verarbeite([letzte], istFehler: istFehler) }
    }

    private func verarbeite(_ zeilen: [String], istFehler: Bool) {
        var neu: [VergleichsEintrag] = []
        for zeile in zeilen {
            if istFehler {
                fehlerZeilen.append(zeile)
                protokoll += zeile + "\n"
            } else if let e = ItemizeParser.lesen(zeile: zeile, art: art, nummer: nummer) {
                nummer += 1
                neu.append(e)
                protokoll += zeile + "\n"
            } else if !leseFortschritt(zeile) {
                protokoll += zeile + "\n"
            }
        }
        if !neu.isEmpty { eintraege.append(contentsOf: neu) }
        if protokoll.count > Self.maxZeichen {
            protokoll = "…\n" + String(protokoll.suffix(Self.maxZeichen / 2))
        }
    }

    /// `--info=progress2`: „  1,234  45%  12.3MB/s  0:00:12 (xfr#3, to-chk=…)“
    private func leseFortschritt(_ zeile: String) -> Bool {
        guard zeile.contains("%"), zeile.contains("/s") else { return false }
        let teile = zeile.split(separator: " ").map(String.init)
        if let p = teile.first(where: { $0.hasSuffix("%") }), let wert = Double(p.dropLast()) {
            fortschritt = wert / 100
        }
        geschwindigkeit = teile.first(where: { $0.hasSuffix("/s") })
        return true
    }

    private func beende(code: Int32) {
        huelle = nil
        exitCode = code
        if wurdeAbgebrochen { zustand = .abgebrochen }
        else if code == 0 { zustand = .fertig }
        else { zustand = .fehler(code) }
        nachLauf?(code, wurdeAbgebrochen)
    }
}
