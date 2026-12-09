import Foundation
import Darwin

/// Suche unterhalb eines Ordners: nach Name (Teil oder Muster mit `*` und `?`), Größe, Änderungsdatum, Art und Inhalt.
/// Liest nur, verändert nichts. Folgt keinen Symlinks und geht nicht in Pakete hinein (das Paket selbst kann ein Treffer sein).
enum Suche {
    enum Art: String, CaseIterable, Sendable { case alle, dateien, ordner }

    struct Kriterien: Equatable, Sendable {
        var name = ""
        var art: Art = .alle
        var groesseVon: Int64?
        var groesseBis: Int64?
        var geaendertVon: Date?
        var geaendertBis: Date?
        /// Text in der Datei (nur Textdateien bis `maxInhaltBytes`).
        var inhalt = ""
        var versteckte = false

        /// Ohne jede Angabe wird nicht gesucht.
        var istLeer: Bool {
            name.trimmingCharacters(in: .whitespaces).isEmpty && inhalt.isEmpty && groesseVon == nil && groesseBis == nil
                && geaendertVon == nil && geaendertBis == nil && art == .alle
        }
    }

    struct Treffer: Identifiable, Sendable, Equatable {
        var id: String { pfad }
        let pfad: String
        let name: String
        let ordner: String
        let istOrdner: Bool
        let groesse: Int64
        let geaendertNs: Int64
    }

    static let maxInhaltBytes: Int64 = 20 * 1024 * 1024
    static let maxTreffer = 5000

    struct Ergebnis: Sendable, Equatable {
        var gesehen = 0
        var treffer = 0
        /// Es gab mehr Treffer als `maxTreffer`.
        var abgeschnitten = false
    }

    /// Vergleichsform: ohne Groß-/Kleinschreibung, ohne Akzente, einheitliche Unicode-Form.
    static func glatt(_ s: String) -> String {
        s.precomposedStringWithCanonicalMapping.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    static func passtName(_ name: String, muster: String) -> Bool {
        let m = glatt(muster.trimmingCharacters(in: .whitespaces))
        if m.isEmpty { return true }
        let n = glatt(name)
        if m.contains("*") || m.contains("?") { return fnmatch(m, n, 0) == 0 }
        return n.contains(m)
    }

    /// Sucht und meldet Treffer in Schüben. Wirft `CancellationError`, wenn `abbruch` wahr wird.
    @discardableResult
    static func suchen(wurzel: String, _ k: Kriterien, abbruch: () -> Bool = { Task.isCancelled },
                       schub: ([Treffer]) -> Void) throws -> Ergebnis {
        var erg = Ergebnis()
        guard !k.istLeer else { return erg }
        var puffer: [Treffer] = []
        let inhaltGlatt = glatt(k.inhalt)
        let nameMuster = k.name
        func abliefern() { if !puffer.isEmpty { schub(puffer); puffer = [] } }
        func geht(_ pfad: String, _ name: String, _ st: stat) -> Bool {
            let art = st.st_mode & S_IFMT
            let istOrdner = art == S_IFDIR
            switch k.art {
            case .dateien where istOrdner: return false
            case .ordner where !istOrdner: return false
            default: break
            }
            if !k.inhalt.isEmpty && art != S_IFREG { return false }
            if !passtName(name, muster: nameMuster) { return false }
            let groesse = Int64(st.st_size)
            if !istOrdner {   // Größenfilter gilt für Dateien; bei Ordnern wäre st_size nichtssagend
                if let v = k.groesseVon, groesse < v { return false }
                if let b = k.groesseBis, groesse > b { return false }
            } else if k.groesseVon != nil || k.groesseBis != nil { return false }
            let sek = Double(st.st_mtimespec.tv_sec)
            if let v = k.geaendertVon, sek < v.timeIntervalSince1970 { return false }
            if let b = k.geaendertBis, sek > b.timeIntervalSince1970 { return false }
            if !k.inhalt.isEmpty { return enthaelt(pfad, text: inhaltGlatt, groesse: groesse) }
            return true
        }
        func gehe(_ ordner: String) throws {
            if abbruch() { throw CancellationError() }
            guard let namen = try? FileManager.default.contentsOfDirectory(atPath: ordner) else { return }
            for n in namen {
                if abbruch() { throw CancellationError() }
                if n.hasPrefix(".") && !k.versteckte { continue }
                let pfad = (ordner == "/" ? "" : ordner) + "/" + n
                var st = stat()
                guard lstat(pfad, &st) == 0 else { continue }
                erg.gesehen += 1
                let art = st.st_mode & S_IFMT
                if geht(pfad, n, st) {
                    if erg.treffer >= maxTreffer { erg.abgeschnitten = true; abliefern(); return }
                    erg.treffer += 1
                    puffer.append(Treffer(pfad: pfad, name: n, ordner: ordner, istOrdner: art == S_IFDIR, groesse: Int64(st.st_size),
                                          geaendertNs: Int64(st.st_mtimespec.tv_sec) * 1_000_000_000 + Int64(st.st_mtimespec.tv_nsec)))
                    if puffer.count >= 50 { abliefern() }
                }
                if art == S_IFDIR, (try? URL(fileURLWithPath: pfad).resourceValues(forKeys: [.isPackageKey]).isPackage) != true {
                    try gehe(pfad)
                    if erg.abgeschnitten { return }
                }
            }
        }
        try gehe(wurzel)
        abliefern()
        return erg
    }

    /// Steht der Text in der Datei? Nur Textdateien: Dateien mit Nullbytes am Anfang gelten als binär.
    static func enthaelt(_ pfad: String, text gesucht: String, groesse: Int64) -> Bool {
        guard groesse > 0, groesse <= maxInhaltBytes, let f = FileHandle(forReadingAtPath: pfad) else { return false }
        defer { try? f.close() }
        guard let kopf = try? f.read(upToCount: 8192), !kopf.contains(0) else { return false }
        try? f.seek(toOffset: 0)
        guard let daten = try? f.readToEnd() else { return false }
        let s = String(decoding: daten, as: UTF8.self)
        return glatt(s).contains(gesucht)
    }
}
