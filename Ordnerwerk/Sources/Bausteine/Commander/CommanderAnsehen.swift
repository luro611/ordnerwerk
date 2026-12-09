import Foundation
import AppKit
import Darwin
import UniformTypeIdentifiers

/// Schritt 8: Ansehen und Öffnen, Info, Ordnergröße. Reine Logik, **nichts davon verändert Dateien**.
/// (Öffnen startet höchstens die Standard-App; Programme und Skripte nur nach Rückfrage, 3.4/Entwurf 1.1 „F4“.)
extension Commander {

    // MARK: Öffnen: Einstufung

    /// Was passiert beim Öffnen? `programm` und `skript` verlangen eine Rückfrage, die anderen nicht.
    enum OeffnenArt: Equatable, Sendable {
        case ordner        // normaler Ordner: der Finder zeigt ihn
        case normal        // Dokument o. Ä.: Standard-App
        case programm      // .app, Installer, Mach-O-Datei: startet Code
        case skript        // Skript (Endung oder `#!`): kann Code ausführen
        case nichtOeffenbar // kaputter Link, Socket, Gerät
    }

    enum Oeffnen {
        /// Endungen von Paketen und Dateien, die ein Programm sind oder ein Programm starten.
        static let programmEndungen: Set<String> = ["app", "pkg", "mpkg", "jar", "exe", "msi", "prefpane", "saver", "action",
                                                    "workflow", "xpc", "kext", "appex", "plugin", "component", "dmg"]
        static let skriptEndungen: Set<String> = ["sh", "bash", "zsh", "fish", "command", "tool", "py", "rb", "pl", "php", "lua", "tcl",
                                                  "scpt", "applescript", "scptd", "ps1", "bat", "cmd", "terminal", "jsx", "osascript"]

        /// Stuft den Eintrag ein. Links werden aufgelöst (ein Link auf ein Programm ist ein Programm); `kopf` liest die ersten
        /// Bytes einer Datei (Austauschpunkt für Tests; Standard: aus dem Dateisystem).
        static func einstufen(pfad: String, kopf: (String) -> [UInt8] = Self.leseKopf) -> OeffnenArt {
            var s = stat()
            guard stat(pfad, &s) == 0 else { return .nichtOeffenbar }       // `stat` folgt Links: kaputter Link → nichts zu öffnen
            // Die Endung und die Paketart gelten für das Ziel eines Links, nicht für den Namen des Links.
            let echt = realpath(pfad, nil).map { p -> String in defer { free(p) }; return String(cString: p) } ?? pfad
            let endung = (echt as NSString).pathExtension.lowercased()
            let pfad = echt
            switch s.st_mode & S_IFMT {
            case S_IFDIR:
                if programmEndungen.contains(endung) { return .programm }   // Pakete wie .app
                if istPaket(pfad) { return .normal }                        // .pages, .photoslibrary …
                return .ordner
            case S_IFREG:
                if programmEndungen.contains(endung) { return .programm }
                if skriptEndungen.contains(endung) { return .skript }
                let k = kopf(pfad)
                if k.starts(with: [0x23, 0x21]) { return .skript }          // „#!“
                if istMachO(k) { return .programm }
                // Ein gesetztes Ausführen-Bit allein macht noch kein Programm (auf FAT/exFAT hat jede Datei es), wohl aber zusammen
                // mit dem Typ „Unix-Programm“: Eine ausführbare Datei ohne Endung öffnet macOS im Terminal und führt sie aus, auch
                // ohne „#!“ (die Shell liest sie dann als Skript). Darum dort Rückfrage wie bei Skripten.
                if s.st_mode & 0o111 != 0, endung.isEmpty || istUnixProgrammTyp(pfad) { return .skript }
                return .normal
            default:
                return .nichtOeffenbar
            }
        }

        /// Sieht Launch Services die Datei als ausführbares Unix-Programm (`public.unix-executable`)?
        private static func istUnixProgrammTyp(_ pfad: String) -> Bool {
            guard let t = try? URL(fileURLWithPath: pfad).resourceValues(forKeys: [.contentTypeKey]).contentType else { return false }
            return t.conforms(to: .unixExecutable)
        }

        private static func istPaket(_ pfad: String) -> Bool {
            (try? URL(fileURLWithPath: pfad).resourceValues(forKeys: [.isPackageKey]).isPackage) ?? false
        }

        /// Mach-O (32/64 Bit, beide Byte-Reihenfolgen) und Universal-Binaries. (`cafebabe` ist auch Java; beides startet Code.)
        static func istMachO(_ k: [UInt8]) -> Bool {
            guard k.count >= 4 else { return false }
            let m = k[0..<4].map { $0 }
            return [[0xfe, 0xed, 0xfa, 0xce], [0xfe, 0xed, 0xfa, 0xcf], [0xce, 0xfa, 0xed, 0xfe], [0xcf, 0xfa, 0xed, 0xfe],
                    [0xca, 0xfe, 0xba, 0xbe], [0xbe, 0xba, 0xfe, 0xca]].contains(m)
        }

        static func leseKopf(_ pfad: String) -> [UInt8] {
            let fd = open(pfad, O_RDONLY | O_NONBLOCK)
            guard fd >= 0 else { return [] }
            defer { close(fd) }
            var puffer = [UInt8](repeating: 0, count: 4)
            let n = read(fd, &puffer, 4)
            return n > 0 ? Array(puffer[0..<n]) : []
        }
    }

    // MARK: Info

    /// Was das Info-Blatt zeigt (aus `lstat`, ohne den Link zu verfolgen).
    struct InfoDaten: Sendable, Equatable {
        var name: String
        var pfad: String
        var art: Art
        var istPaket: Bool
        var groesse: Int64
        var belegt: Int64
        var geaendertNs: Int64
        var erstelltNs: Int64
        var modus: UInt16
        var besitzer: String
        var linkZiel: String?
        var nurInICloud: Bool

        var rechteText: String { Commander.rechteText(modus) }
    }

    enum Info {
        static func lese(pfad: String) -> InfoDaten? {
            var s = stat()
            guard lstat(pfad, &s) == 0 else { return nil }
            let art: Art
            switch s.st_mode & S_IFMT {
            case S_IFREG: art = .datei
            case S_IFDIR: art = .ordner
            case S_IFLNK: art = .symlink
            default: art = .sonstiges
            }
            var ziel: String?
            if art == .symlink {
                var puffer = [CChar](repeating: 0, count: Int(PATH_MAX) + 1)
                let n = readlink(pfad, &puffer, Int(PATH_MAX))
                if n > 0 { ziel = String(decoding: puffer[0..<n].map { UInt8(bitPattern: $0) }, as: UTF8.self) }
            }
            let besitzer = getpwuid(s.st_uid).map { String(cString: $0.pointee.pw_name) } ?? String(s.st_uid)
            let paket = art == .ordner && ((try? URL(fileURLWithPath: pfad).resourceValues(forKeys: [.isPackageKey]).isPackage) ?? false)
            return InfoDaten(
                name: (pfad as NSString).lastPathComponent, pfad: pfad, art: art, istPaket: paket,
                groesse: Int64(s.st_size), belegt: Int64(s.st_blocks) * 512,
                geaendertNs: Int64(s.st_mtimespec.tv_sec) * 1_000_000_000 + Int64(s.st_mtimespec.tv_nsec),
                erstelltNs: Int64(s.st_birthtimespec.tv_sec) * 1_000_000_000 + Int64(s.st_birthtimespec.tv_nsec),
                modus: UInt16(truncatingIfNeeded: s.st_mode), besitzer: besitzer, linkZiel: ziel,
                nurInICloud: s.st_flags & Eintrag.flagDataless != 0)
        }
    }

    /// `rwxr-xr-x`
    static func rechteText(_ modus: UInt16) -> String {
        let stellen: [(UInt16, Character)] = [(0o400, "r"), (0o200, "w"), (0o100, "x"), (0o040, "r"), (0o020, "w"), (0o010, "x"),
                                              (0o004, "r"), (0o002, "w"), (0o001, "x")]
        return String(stellen.map { modus & $0.0 != 0 ? $0.1 : "-" })
    }

    // MARK: Ordnergröße

    /// Summe über einen Ordnerbaum. Zählt Dateien (auch Links als eigene Einträge, ohne sie zu verfolgen), bleibt auf dem
    /// Volume der Wurzel (eingebundene Laufwerke werden nicht betreten, 10.11) und lässt sich jederzeit abbrechen.
    struct GroessenErgebnis: Sendable, Equatable {
        var dateien = 0
        var ordner = 0
        var links = 0
        var bytes: Int64 = 0            // Summe der Dateigrößen
        var belegt: Int64 = 0           // auf der Platte belegt (Blöcke)
        var uebersprungen = 0           // anderes Volume oder nicht lesbar
        var abgebrochen = false
        var anzahl: Int { dateien + ordner + links }
    }

    enum Groesse {
        /// `fortschritt` wird höchstens alle 500 Einträge mit dem Zwischenstand gerufen (nicht auf dem Hauptthread).
        static func berechne(_ wurzel: String, abbruch: () -> Bool, fortschritt: ((GroessenErgebnis) -> Void)? = nil) -> GroessenErgebnis {
            var e = GroessenErgebnis()
            var s = stat()
            guard lstat(wurzel, &s) == 0 else { e.uebersprungen += 1; return e }
            let geraet = s.st_dev
            switch s.st_mode & S_IFMT {
            case S_IFDIR: break
            case S_IFREG: e.dateien = 1; e.bytes = Int64(s.st_size); e.belegt = Int64(s.st_blocks) * 512; return e
            case S_IFLNK: e.links = 1; return e
            default: return e
            }
            var offen = [wurzel]
            var seit = 0
            while let ordner = offen.popLast() {
                if abbruch() { e.abgebrochen = true; return e }
                guard let d = opendir(ordner) else { e.uebersprungen += 1; continue }
                e.ordner += 1
                while let ent = readdir(d) {
                    if abbruch() { closedir(d); e.abgebrochen = true; return e }
                    let name = withUnsafePointer(to: &ent.pointee.d_name) {
                        $0.withMemoryRebound(to: CChar.self, capacity: Int(ent.pointee.d_namlen) + 1) { String(cString: $0) }
                    }
                    if name == "." || name == ".." { continue }
                    let voll = (ordner == "/" ? "" : ordner) + "/" + name
                    var st = stat()
                    guard lstat(voll, &st) == 0 else { e.uebersprungen += 1; continue }
                    switch st.st_mode & S_IFMT {
                    case S_IFDIR:
                        if st.st_dev != geraet { e.uebersprungen += 1 } else { offen.append(voll) }
                    case S_IFREG:
                        e.dateien += 1; e.bytes += Int64(st.st_size); e.belegt += Int64(st.st_blocks) * 512
                    case S_IFLNK: e.links += 1
                    default: break
                    }
                    seit += 1
                    if seit >= 500 { seit = 0; fortschritt?(e) }
                }
                closedir(d)
            }
            return e
        }
    }
}

// MARK: Austauschbare Systemaufrufe (damit Tests nichts öffnen)

/// Alles, was nach außen wirkt: Öffnen mit der Standard-App, im Finder zeigen, Text in die Zwischenablage.
@MainActor
protocol CommanderOeffner: AnyObject {
    func oeffne(_ pfad: String) -> Bool
    func zeigeImFinder(_ pfade: [String])
    func kopiere(text: String)
    /// „Terminal hier öffnen“: ein neues Terminal-Fenster im Ordner.
    func oeffneTerminal(in ordner: String)
}

@MainActor
final class SystemOeffner: CommanderOeffner {
    func oeffne(_ pfad: String) -> Bool { NSWorkspace.shared.open(URL(fileURLWithPath: pfad)) }
    func zeigeImFinder(_ pfade: [String]) { NSWorkspace.shared.activateFileViewerSelecting(pfade.map { URL(fileURLWithPath: $0) }) }
    func oeffneTerminal(in ordner: String) {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") else { return }
        NSWorkspace.shared.open([URL(fileURLWithPath: ordner, isDirectory: true)], withApplicationAt: app,
                                configuration: NSWorkspace.OpenConfiguration())
    }
    func kopiere(text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
