import Foundation
import Darwin

/// Baustein „Links“: Verknüpfungen anlegen (Symlink, Alias, Hardlink) und im Ordner anzeigen.
/// Anlegen: erst Vorschau, dann Bestätigung, überschreibt nie, mit Protokoll und Rückgängig (der Link geht in den Papierkorb).
/// Anzeigen liest nur.
enum Links {
    /// Ohne Bestätigung passiert nichts. Sie entsteht nur, wenn die gezeigte Anzahl zur Vorschau passt und kein Konflikt offen ist.
    struct Bestaetigung: Sendable { fileprivate init() {} }

    enum Art: String, Codable, CaseIterable, Sendable { case symlink, alias, hardlink }

    enum Konflikt: String, Sendable, Equatable {
        case originalFehlt, ordnerFehlt, nameLeer, nameUngueltig, nameVorhanden, nameDoppelt
        case hardlinkNurDatei, hardlinkAndererDatentraeger
    }

    // MARK: Vorschau

    struct Plan: Sendable, Equatable, Identifiable {
        var id: String { linkPfad }
        let original: String
        let ordner: String
        let name: String
        let art: Art
        let relativ: Bool
        let konflikt: Konflikt?
        var linkPfad: String { ordner + "/" + name }
        /// Was im Link steht: bei Symlinks der Pfad (absolut oder relativ), sonst der Pfad des Originals.
        var ziel: String { art == .symlink && relativ ? relativerPfad(von: ordner, nach: original) : original }
    }

    struct Vorschau: Sendable, Equatable {
        let zeilen: [Plan]
        var hatKonflikt: Bool { zeilen.contains { $0.konflikt != nil } }
        func bestaetigen(angezeigteAnzahl: Int) -> Bestaetigung? {
            guard !zeilen.isEmpty, !hatKonflikt, angezeigteAnzahl == zeilen.count else { return nil }
            return Bestaetigung()
        }
    }

    /// Gültiger Name für eine einzelne Datei im Ordner? (Kein „/“, nicht leer, nicht „.“ oder „..“, höchstens 255 Bytes.)
    static func nameFehler(_ n: String) -> Konflikt? {
        if n.trimmingCharacters(in: .whitespaces).isEmpty { return .nameLeer }
        if n.contains("/") || n.contains("\0") || n == "." || n == ".." || n.utf8.count > 255 { return .nameUngueltig }
        return nil
    }

    /// Rechnet die Vorschau aus. `name` gilt nur bei genau einem Original, sonst heißt der Link wie das Original.
    /// Verändert nichts.
    static func vorschau(originale: [String], ordner: String, art: Art, relativ: Bool, name: String? = nil) -> Vorschau {
        let ordnerStat = DateiStat.lese(ordner)
        let ordnerOk = ordnerStat?.art == .ordner
        let w = ordnerOk ? (realpath(ordner, nil).map { p -> String in defer { free(p) }; return String(cString: p) } ?? ordner) : ordner
        var gesehen = Set<String>()
        var zeilen: [Plan] = []
        for o in originale {
            let eigen = originale.count == 1 ? name?.trimmingCharacters(in: .newlines) : nil
            let n = (eigen?.isEmpty == false) ? eigen! : (o as NSString).lastPathComponent
            let st = DateiStat.lese(o)
            var k: Konflikt?
            if !ordnerOk { k = .ordnerFehlt }
            else if st == nil { k = .originalFehlt }
            else if let f = nameFehler(n) { k = f }
            else if !gesehen.insert(Zusammenfuehren.namensSchluessel(n)).inserted { k = .nameDoppelt }
            else if DateiStat.lese(w + "/" + n) != nil { k = .nameVorhanden }
            else if art == .hardlink, let st {
                if st.art != .datei { k = .hardlinkNurDatei }
                else if let os = ordnerStat, os.geraet != st.geraet { k = .hardlinkAndererDatentraeger }
            }
            zeilen.append(Plan(original: o, ordner: w, name: n, art: art, relativ: relativ, konflikt: k))
        }
        return Vorschau(zeilen: zeilen)
    }

    /// Relativer Pfad von einem Ordner zu einem Ziel („../a/b.txt“). Beide Pfade sollen absolut und aufgelöst sein.
    static func relativerPfad(von ordner: String, nach ziel: String) -> String {
        let a = ordner.split(separator: "/").map(String.init)
        let b = ziel.split(separator: "/").map(String.init)
        var i = 0
        while i < a.count, i < b.count, a[i] == b[i] { i += 1 }
        let teile = Array(repeating: "..", count: a.count - i) + b[i...]
        return teile.isEmpty ? "." : teile.joined(separator: "/")
    }

    // MARK: Protokoll

    struct Schritt: Codable, Sendable, Equatable {
        let link: String
        let art: Art
        /// Symlink: der Text im Link. Alias und Hardlink: Pfad des Originals.
        let ziel: String
        let inode: UInt64
        let geraet: Int32
        let geaendertNs: Int64
        let groesse: Int64
    }

    struct Protokoll: Codable, Sendable, Equatable, Identifiable {
        var id: UUID
        var datum: Date
        var schritte: [Schritt]
        var rueckgaengigAm: Date?
    }

    struct ProtokollSpeicher: Sendable {
        let ordner: URL
        static var standard: ProtokollSpeicher {
            ProtokollSpeicher(ordner: AppOrdner.basis.appendingPathComponent("Links", isDirectory: true))
        }
        private func datei(_ id: UUID) -> URL { ordner.appendingPathComponent("\(id.uuidString).json") }
        private var encoder: JSONEncoder { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return e }
        private var decoder: JSONDecoder { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }
        func speichern(_ p: Protokoll) throws {
            try FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
            try encoder.encode(p).write(to: datei(p.id), options: .atomic)
        }
        /// Neueste zuerst.
        func alle() -> [Protokoll] {
            let urls = (try? FileManager.default.contentsOfDirectory(at: ordner, includingPropertiesForKeys: nil)) ?? []
            return urls.filter { $0.pathExtension == "json" }
                .compactMap { try? decoder.decode(Protokoll.self, from: Data(contentsOf: $0)) }
                .sorted { $0.datum > $1.datum }
        }
    }

    struct Bericht: Sendable, Equatable {
        var protokoll: Protokoll
        var erledigt: Int { protokoll.schritte.count }
        var uebersprungen: [Umbenennen.Uebersprungen] = []
    }

    // MARK: Anlegen

    /// Legt die Links an. Überschreibt nie: Ist der Name inzwischen belegt, wird dieser Eintrag übersprungen.
    static func anlegen(_ v: Vorschau, bestaetigung: Bestaetigung, speicher: ProtokollSpeicher,
                        abbruch: () -> Bool = { false }) -> Bericht {
        var schritte: [Schritt] = []
        var uebersprungen: [Umbenennen.Uebersprungen] = []
        for z in v.zeilen {
            if abbruch() { break }
            guard DateiStat.lese(z.original) != nil else { uebersprungen.append(.init(pfad: z.linkPfad, grund: .fehlt)); continue }
            let ok: Bool
            switch z.art {
            case .symlink: ok = symlink(z.ziel, z.linkPfad) == 0
            case .hardlink: ok = link(z.original, z.linkPfad) == 0
            case .alias: ok = aliasSchreiben(original: z.original, nach: z.linkPfad)
            }
            guard ok else {
                uebersprungen.append(.init(pfad: z.linkPfad, grund: errno == EEXIST ? .nameVorhanden : .fehler)); continue
            }
            guard let st = DateiStat.lese(z.linkPfad) else { continue }
            schritte.append(Schritt(link: z.linkPfad, art: z.art, ziel: z.art == .symlink ? z.ziel : z.original,
                                    inode: st.inode, geraet: st.geraet, geaendertNs: st.geaendertNs, groesse: st.groesse))
        }
        let p = Protokoll(id: UUID(), datum: Date(), schritte: schritte, rueckgaengigAm: nil)
        if !schritte.isEmpty { try? speicher.speichern(p) }
        return Bericht(protokoll: p, uebersprungen: uebersprungen)
    }

    /// Alias (Finder-Alias): erst unter einem Hilfsnamen schreiben, dann ohne Überschreiben an den Platz setzen.
    private static func aliasSchreiben(original: String, nach pfad: String) -> Bool {
        let ordner = (pfad as NSString).deletingLastPathComponent
        let hilfe = ordner + "/.ordnerwerk-alias-" + UUID().uuidString
        do {
            let daten = try URL(fileURLWithPath: original).bookmarkData(options: .suitableForBookmarkFile)
            try URL.writeBookmarkData(daten, to: URL(fileURLWithPath: hilfe))
        } catch { unlink(hilfe); errno = EIO; return false }
        if renamex_np(hilfe, pfad, UInt32(RENAME_EXCL)) == 0 { return true }
        let e = errno
        unlink(hilfe)
        errno = e
        return false
    }

    // MARK: Rückgängig

    struct RueckgaengigBericht: Sendable, Equatable {
        var zurueck = 0
        var uebersprungen: [Umbenennen.Uebersprungen] = []
    }

    /// Ist der Link noch genau der, den das Protokoll angelegt hat?
    static func unveraendert(_ s: Schritt) -> Bool {
        guard let st = DateiStat.lese(s.link) else { return false }
        switch s.art {
        case .symlink:
            guard st.art == .symlink, let t = try? FileManager.default.destinationOfSymbolicLink(atPath: s.link) else { return false }
            return t == s.ziel
        case .hardlink: return st.art == .datei && st.inode == s.inode && st.geraet == s.geraet
        case .alias: return st.art == .datei && st.inode == s.inode && st.geraet == s.geraet && st.geaendertNs == s.geaendertNs && st.groesse == s.groesse
        }
    }

    /// Legt die Links in den Papierkorb, soweit sie noch unverändert sind. Das Original wird nie angefasst.
    static func rueckgaengig(_ p: Protokoll, speicher: ProtokollSpeicher,
                             papierkorb: Zusammenfuehren.Papierkorb = Zusammenfuehren.systemPapierkorb) -> RueckgaengigBericht {
        var b = RueckgaengigBericht()
        guard p.rueckgaengigAm == nil else { return b }
        var rest: [Schritt] = []
        for s in p.schritte {
            guard DateiStat.lese(s.link) != nil else { b.uebersprungen.append(.init(pfad: s.link, grund: .fehlt)); continue }
            guard unveraendert(s) else { b.uebersprungen.append(.init(pfad: s.link, grund: .geaendert)); continue }
            do {
                if try papierkorb(URL(fileURLWithPath: s.link)) != nil { b.zurueck += 1 }
                else { b.uebersprungen.append(.init(pfad: s.link, grund: .fehler)); rest.append(s) }
            } catch { b.uebersprungen.append(.init(pfad: s.link, grund: .fehler)); rest.append(s) }
        }
        var neu = p
        if rest.isEmpty { neu.rueckgaengigAm = Date() } else { neu.schritte = rest }
        try? speicher.speichern(neu)
        return b
    }

    // MARK: Anzeigen

    struct Fund: Sendable, Equatable, Identifiable {
        var id: String { pfad }
        let pfad: String
        let art: Art
        /// Symlink: Text im Link. Alias: aufgelöstes Ziel. Hardlink: leer.
        let ziel: String
        /// Link zeigt ins Leere.
        let kaputt: Bool
        /// Hardlink: wie viele Namen die Datei hat.
        let namen: Int
    }

    struct Ergebnis: Sendable, Equatable {
        var funde: [Fund]
        var abgeschnitten: Bool
    }

    static let maxFunde = 5000

    /// Sucht Symlinks, Aliase und Hardlinks (Dateien mit mehr als einem Namen) im Ordner. Liest nur, folgt keinen Links.
    static func finden(wurzel: URL, unterordner: Bool, versteckte: Bool, abbruch: () -> Bool = { Task.isCancelled }) throws -> Ergebnis {
        let w = echterPfad(wurzel)
        guard w != "/", DateiStat.lese(w)?.art == .ordner else { throw Umbenennen.Fehler.ordnerUngueltig }
        var opt: FileManager.DirectoryEnumerationOptions = [.skipsPackageDescendants]
        if !versteckte { opt.insert(.skipsHiddenFiles) }
        if !unterordner { opt.insert(.skipsSubdirectoryDescendants) }
        let schluessel: [URLResourceKey] = [.isAliasFileKey]
        guard let en = FileManager.default.enumerator(at: URL(fileURLWithPath: w), includingPropertiesForKeys: schluessel, options: opt) else {
            throw Umbenennen.Fehler.ordnerUngueltig
        }
        var r = Ergebnis(funde: [], abgeschnitten: false)
        for case let u as URL in en {
            if abbruch() { throw CancellationError() }
            if r.funde.count >= maxFunde { r.abgeschnitten = true; break }
            let pfad = u.path
            guard let st = DateiStat.lese(pfad) else { continue }
            switch st.art {
            case .symlink:
                let t = (try? FileManager.default.destinationOfSymbolicLink(atPath: pfad)) ?? ""
                var s = stat()
                r.funde.append(Fund(pfad: pfad, art: .symlink, ziel: t, kaputt: stat(pfad, &s) != 0, namen: 1))
            case .datei:
                if (try? u.resourceValues(forKeys: [.isAliasFileKey]).isAliasFile) == true {
                    let z = try? URL(resolvingAliasFileAt: u, options: [.withoutUI, .withoutMounting])
                    let kaputt = z == nil || DateiStat.lese(z!.path) == nil
                    r.funde.append(Fund(pfad: pfad, art: .alias, ziel: z?.path ?? "", kaputt: kaputt, namen: 1))
                } else if st.verknuepfungen > 1 {
                    r.funde.append(Fund(pfad: pfad, art: .hardlink, ziel: "", kaputt: false, namen: st.verknuepfungen))
                }
            default: break
            }
        }
        r.funde.sort { $0.pfad.localizedStandardCompare($1.pfad) == .orderedAscending }
        return r
    }
}
