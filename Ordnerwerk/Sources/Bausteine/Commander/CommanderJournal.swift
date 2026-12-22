import Foundation
import Darwin

/// Journal des Commanders (ENTWURF 10.1, 10.15 O2/O6): eine Datei je Aktion, JSON Lines, **nur anhängend**.
/// Pfade stehen als Rohbytes (Base64) und lesbarer Text. Vor jedem Schritt, der Daten unerreichbar machen oder
/// überschreiben kann, steht die `absicht`-Zeile **auf Platte** (`F_FULLFSYNC`). Kann das Journal nicht geschrieben
/// werden, geschieht kein verändernder Schritt.
extension Commander {
    /// Eine Zeile des Journals. Flach mit Optionalen, damit ältere Leser neue Felder überspringen.
    struct JournalZeile: Codable, Sendable, Equatable {
        /// `kopf`, `absicht`, `fertig`, `fehler`, `ende`, `zurueckAbsicht`, `zurueckFertig`
        var t: String
        var nr: Int?
        /// Art des Zuges (`ZugArt.rawValue`) in `absicht`.
        var typ: String?
        /// Schritt: `mkdir`, `link`, `tmp`, `einsetzen`, `trashAlt`, `verschieben`, `umbenennen`, `trashQuelle`.
        var s: String?
        var pfade: [String: Pfad]?
        var stats: [String: Kennung]?
        /// `fertig`: Papierkorbort (`resultingItemURL`) und Kennung der entstandenen Datei.
        var papierkorb: Pfad?
        var stat: Kennung?
        /// Index des obersten markierten Eintrags (Wurzel) in `absicht`: Rückgängig sperrt damit abhängige Schritte (Schritt 4).
        var w: Int?
        var ergebnis: String?
        var grund: String?
        // Kopf
        var version: Int?
        var aktion: String?
        var start: String?
        var planHash: String?
        var quellwurzel: Pfad?
        var zielwurzel: Pfad?
        /// Zusätzliche Schlüssel-Wert-Paare (Block 5, Bild-Metadaten: ctime, Hash, Modus). Ältere Leser überspringen das Feld.
        var extra: [String: String]?

        init(t: String) { self.t = t }
    }

    enum JournalFehler: Error, Equatable, Sendable {
        case schreiben(Int32)
        case gesperrt            // nach einem Fehler schreibt das Journal nichts mehr
        case zuWenigPlatz
    }

    /// Wohin geschrieben wird. Tests ersetzen das, um Schreibfehler und `F_FULLFSYNC`-Aufrufe zu beobachten.
    protocol JournalSenke: Sendable {
        func anhaengen(_ daten: Data) throws
        func vollSync() throws
    }

    /// Echte Datei: `O_APPEND`, jede Zeile ein einziges `write`.
    final class DateiJournalSenke: JournalSenke, @unchecked Sendable {
        private let fd: Int32
        init(url: URL) throws {
            let ordner = url.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
            fd = open(url.path, O_WRONLY | O_APPEND | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
            if fd < 0 { throw JournalFehler.schreiben(errno) }
            // Neue Journaldatei: auch den Ordner voll syncen, sonst kann der Verzeichniseintrag fehlen (10.15).
            if fcntl(fd, F_FULLFSYNC) != 0 { _ = fsync(fd) }
            let dfd = open(ordner.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
            if dfd >= 0 { if fcntl(dfd, F_FULLFSYNC) != 0 { _ = fsync(dfd) }; close(dfd) }
        }
        /// Öffnet ein vorhandenes Journal zum Anhängen (Rückgängig, Wiederanlauf).
        init(vorhandene url: URL) throws {
            // Eine halbe letzte Zeile (Absturz, Platte voll) wird abgeschnitten: sonst klebte die erste neue Zeile daran, und der Leser
            // verwürfe sie und alles danach.
            let daten = try Data(contentsOf: url)
            fd = open(url.path, O_WRONLY | O_APPEND | O_CLOEXEC)
            if fd < 0 { throw JournalFehler.schreiben(errno) }
            if let letzte = daten.last, letzte != 0x0a {
                let ende = daten.lastIndex(of: 0x0a).map { daten.distance(from: daten.startIndex, to: $0) + 1 } ?? 0
                if ftruncate(fd, off_t(ende)) != 0 { let e = errno; close(fd); throw JournalFehler.schreiben(e) }
            }
        }
        deinit { close(fd) }
        func anhaengen(_ daten: Data) throws {
            try daten.withUnsafeBytes { roh in
                var rest = roh.count
                var p = roh.baseAddress
                while rest > 0 {
                    let n = write(fd, p, rest)
                    if n < 0 { if errno == EINTR { continue }; throw JournalFehler.schreiben(errno) }
                    rest -= n; p = p.map { $0 + n }
                }
            }
        }
        func vollSync() throws {
            if fcntl(fd, F_FULLFSYNC) == 0 { return }
            if fsync(fd) != 0 { throw JournalFehler.schreiben(errno) }
        }
    }

    /// Schreibt Zeilen. Nach dem ersten Fehler ist das Journal gesperrt: alle weiteren Schreibversuche werfen.
    final class JournalSchreiber: @unchecked Sendable {
        private let senke: JournalSenke
        private let lock = NSLock()
        private var gesperrt = false
        private var ungesynct = false
        private var letzterSync = Date()
        private let encoder: JSONEncoder = {
            let e = JSONEncoder()
            e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            return e
        }()

        init(senke: JournalSenke) { self.senke = senke }

        private func zeile(_ z: JournalZeile) throws -> Data {
            var d = try encoder.encode(z)
            d.append(0x0a)
            return d
        }

        /// Schreibt und synct sofort (für `kopf`, `absicht`, `ende`).
        func fest(_ zeilen: [JournalZeile]) throws {
            lock.lock(); defer { lock.unlock() }
            if gesperrt { throw JournalFehler.gesperrt }
            do {
                var alles = Data()
                for z in zeilen { alles.append(try zeile(z)) }
                try senke.anhaengen(alles)
                try senke.vollSync()
                ungesynct = false; letzterSync = Date()
            } catch { gesperrt = true; throw error }
        }
        func fest(_ z: JournalZeile) throws { try fest([z]) }

        /// Schreibt ohne eigenen Sync (`fertig`, `fehler`); synct höchstens alle 500 ms.
        func lose(_ z: JournalZeile) throws {
            lock.lock(); defer { lock.unlock() }
            if gesperrt { throw JournalFehler.gesperrt }
            do {
                try senke.anhaengen(try zeile(z))
                ungesynct = true
                if Date().timeIntervalSince(letzterSync) > 0.5 { try senke.vollSync(); ungesynct = false; letzterSync = Date() }
            } catch { gesperrt = true; throw error }
        }

        func abschliessen() throws {
            lock.lock(); defer { lock.unlock() }
            if gesperrt { throw JournalFehler.gesperrt }
            if ungesynct { do { try senke.vollSync(); ungesynct = false } catch { gesperrt = true; throw error } }
        }
    }

    /// Inhalt eines gelesenen Journals.
    struct JournalInhalt: Sendable {
        var kopf: JournalZeile?
        var zeilen: [JournalZeile] = []
        /// Letzte Zeile war halb geschrieben (Absturz mitten im `write`): ignoriert, kein Fehler.
        var abgeschnitten = false
        /// Eine Zeile **vor** dem Ende ist unlesbar: alles danach ist unzuverlässig, Wiederanlauf ordnet „unklar“ ein.
        var beschaedigt = false
        /// Die Aktion ist abgeschlossen: ein `ende` steht da **und** nach dem letzten `ende` ist kein Rückgängig-Schritt
        /// (`zurueckAbsicht` ohne `zurueckFertig`) offen. Ein Absturz mitten im Rückgängig hält das Journal also offen,
        /// damit der Wiederanlauf das „Loch“ zeigt (10.10) und die Aufbewahrung es nicht entfernt.
        var hatEnde: Bool {
            guard let e = zeilen.lastIndex(where: { $0.t == "ende" }) else { return false }
            var offen = Set<String>()
            for z in zeilen[(e + 1)...] {
                guard let nr = z.nr, let s = z.s else { continue }
                if z.t == "zurueckAbsicht" { offen.insert("\(nr)/\(s)") }
                else if z.t == "zurueckFertig" { offen.remove("\(nr)/\(s)") }
            }
            return offen.isEmpty
        }
        var hoechsteNr: Int { zeilen.compactMap(\.nr).max() ?? 0 }
    }

    enum Journal {
        static let version = 1

        /// Liest ein Journal. Eine halbe letzte Zeile (ohne Zeilenende oder nicht lesbar am Dateiende) wird ignoriert.
        static func lesen(_ daten: Data) -> JournalInhalt {
            var r = JournalInhalt()
            let decoder = JSONDecoder()
            var teile = daten.split(separator: 0x0a, omittingEmptySubsequences: false).map { Data($0) }
            // Ohne abschließendes Zeilenende ist die letzte Zeile verdächtig (halb geschrieben).
            let endetMitZeilenende = daten.last == 0x0a
            if !teile.isEmpty { teile.removeLast() }  // Rest nach dem letzten „\n“ (leer) bzw. die unvollständige Zeile
            if !endetMitZeilenende, !daten.isEmpty { r.abgeschnitten = true }
            for (i, teil) in teile.enumerated() {
                if teil.isEmpty { continue }
                guard let z = try? decoder.decode(JournalZeile.self, from: teil) else {
                    // Unlesbar: am Ende der Datei = abgeschnitten, sonst beschädigt (Rest unzuverlässig).
                    let nachher = teile[(i + 1)...].contains { !$0.isEmpty }
                    if nachher { r.beschaedigt = true } else { r.abgeschnitten = true }
                    break
                }
                if z.t == "kopf" && r.kopf == nil { r.kopf = z } else { r.zeilen.append(z) }
            }
            return r
        }

        static func lesen(url: URL) throws -> JournalInhalt { lesen(try Data(contentsOf: url)) }

        /// Journale ohne `ende` im Ordner (unterbrochene Läufe).
        static func offene(in ordner: URL) -> [URL] {
            let urls = (try? FileManager.default.contentsOfDirectory(at: ordner, includingPropertiesForKeys: nil)) ?? []
            return urls.filter { $0.pathExtension == "jsonl" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
                .filter { u in (try? lesen(url: u)).map { !$0.hatEnde } ?? false }
        }

        /// Standardordner: `…/Ordnerwerk/Commander/`.
        static var standardOrdner: URL { AppOrdner.basis.appendingPathComponent("Commander", isDirectory: true) }

        static func dateiname(_ id: UUID) -> String { id.uuidString + ".jsonl" }

        /// Entfernt **ein Journal** (Protokolldatei der App im Journalordner, keine Nutzerdatei) bei der Aufbewahrung (50/30).
        /// Nur für Journale mit `ende`; der Aufrufer prüft das.
        static func entfernen(_ url: URL) -> Bool {
            url.pathExtension == "jsonl" && (try? FileManager.default.removeItem(at: url)) != nil
        }
    }
}
