import Foundation
import Darwin

/// Grundtypen für Schritt S (Plan, Journal, Ausführen, Rückgängig): Pfade als Rohbytes, Dateikennung, Fehler.
/// Gebaut nach ENTWURF-Commander.md 10.1, 10.7 und 10.15 (O2, O3).
extension Commander {
    /// Ein Pfad als Rohbytes. Nie über `String` umgebaut: Swift vergleicht NFC und NFD als gleich, ein neu gebauter Pfad
    /// könnte auf einem normalisierungsempfindlichen Volume auf eine andere Datei zeigen (10.1).
    struct Pfad: Hashable, Sendable, Codable, CustomStringConvertible {
        let bytes: [UInt8]
        init(bytes: [UInt8]) { self.bytes = bytes }
        init(_ text: String) { self.bytes = Commander.rohbytes(text) }

        /// Lesbarer Text (nur zur Anzeige; ungültiges UTF-8 wird ersetzt).
        var text: String { String(decoding: bytes, as: UTF8.self) }
        var description: String { text }

        func mitC<R>(_ koerper: (UnsafePointer<CChar>) throws -> R) rethrows -> R {
            var c = bytes.map { CChar(bitPattern: $0) }
            c.append(0)
            return try c.withUnsafeBufferPointer { try koerper($0.baseAddress!) }
        }

        var eltern: Pfad {
            guard let i = bytes.lastIndex(of: 0x2f) else { return Pfad(bytes: [0x2f]) }
            return i == 0 ? Pfad(bytes: [0x2f]) : Pfad(bytes: Array(bytes[..<i]))
        }
        var name: [UInt8] {
            guard let i = bytes.lastIndex(of: 0x2f) else { return bytes }
            return Array(bytes[(i + 1)...])
        }
        func anhaengen(_ name: [UInt8]) -> Pfad {
            bytes == [0x2f] ? Pfad(bytes: [0x2f] + name) : Pfad(bytes: bytes + [0x2f] + name)
        }
        func anhaengen(_ name: String) -> Pfad { anhaengen(Commander.rohbytes(name)) }

        /// Liegt echt unterhalb von `vorfahr` (Pfadgrenze beachtet, nicht „/a/bc“ unter „/a/b“).
        func liegtUnter(_ vorfahr: Pfad) -> Bool {
            let p = vorfahr.bytes == [0x2f] ? [0x2f] : vorfahr.bytes + [0x2f]
            return bytes.count > p.count && bytes.starts(with: p)
        }

        private enum K: String, CodingKey { case t, b }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: K.self)
            let b = try c.decode(String.self, forKey: .b)
            guard let d = Data(base64Encoded: b) else {
                throw DecodingError.dataCorruptedError(forKey: .b, in: c, debugDescription: "Base64")
            }
            bytes = [UInt8](d)
        }
        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: K.self)
            try c.encode(text, forKey: .t)
            try c.encode(Data(bytes).base64EncodedString(), forKey: .b)
        }
    }

    /// Was `lstat` über einen Eintrag sagt, dazu (für das Journal) die Volume-Kennung (O2).
    struct Kennung: Codable, Sendable, Equatable {
        var art: UInt8
        var groesse: Int64
        var mtimeNs: Int64
        var inode: UInt64
        var geraet: Int32
        var nlink: Int = 1
        var modus: UInt16 = 0
        var flags: UInt32 = 0
        /// `volumeUUIDStringKey` und Einhängepunkt des Volumes (zusätzlich zu `st_dev`, das nur innerhalb eines Laufs gilt).
        var volumeUUID: String? = nil
        var mountpunkt: String? = nil
        /// Ohne Volume-UUID (SMB): Quelle des Einhängens, damit dieselbe Freigabe nach neuem Einbinden wiedererkannt wird.
        var freigabe: String? = nil

        init(art: UInt8, groesse: Int64, mtimeNs: Int64, inode: UInt64, geraet: Int32, nlink: Int = 1) {
            self.art = art; self.groesse = groesse; self.mtimeNs = mtimeNs; self.inode = inode; self.geraet = geraet
            self.nlink = nlink
        }

        init(stat s: stat) {
            let a: Commander.Art
            switch s.st_mode & S_IFMT {
            case S_IFREG: a = .datei
            case S_IFDIR: a = .ordner
            case S_IFLNK: a = .symlink
            default: a = .sonstiges
            }
            self.init(art: a.rawValue, groesse: Int64(s.st_size),
                      mtimeNs: Int64(s.st_mtimespec.tv_sec) * 1_000_000_000 + Int64(s.st_mtimespec.tv_nsec),
                      inode: UInt64(s.st_ino), geraet: Int32(s.st_dev), nlink: Int(s.st_nlink))
            modus = UInt16(truncatingIfNeeded: s.st_mode)
            flags = s.st_flags
        }

        var artWert: Commander.Art { Commander.Art(rawValue: art) ?? .sonstiges }
        var istOrdner: Bool { artWert == .ordner }

        /// Ist es noch dasselbe Objekt im selben Zustand? Ordner: nur Art und (falls verlässlich) Inode, weil sich
        /// Größe und Zeit mit dem Inhalt ändern. Ohne dauerhafte Inodes (`inodeZaehlt == false`) zählen Art, Größe und mtime.
        func gleich(wie a: Kennung, inodeZaehlt: Bool = true) -> Bool {
            guard art == a.art else { return false }
            if inodeZaehlt && inode != a.inode { return false }
            if istOrdner { return true }
            return groesse == a.groesse && mtimeNs == a.mtimeNs
        }
    }

    /// Fehler der Dateisystem-Schnittstelle.
    enum DateiFehler: Error, Equatable, Sendable {
        case sys(Int32)                  // errno
        case quelleGeaendert             // Quelle weicht von der Kennung im Plan ab
        case abgebrochen
        case keinPapierkorbErgebnis      // `trashItem` lieferte keine `resultingItemURL`
        case kopieFehlerhaft             // Größe oder Prüfsumme der Kopie stimmt nicht
        case zwischendateiFremd(String)  // Sicherung vor dem Entfernen einer Zwischendatei hat angeschlagen
    }

    /// Testwerkzeug: „Der Prozess stirbt hier“. Wird nie behandelt, nie aufgeräumt, nie ins Journal geschrieben,
    /// sondern sofort durchgereicht, damit der Zustand wie nach einem echten Absturz liegen bleibt.
    struct SimulierterAbsturz: Error, Equatable, Sendable { var punkt: Int }

    /// Schalter für Ersetzen (Lutz E2): in Version 1 vorhanden, seit Schritt 5b an. Gesperrt bleibt Ersetzen trotzdem je Volume
    /// (ohne Papierkorb, `RENAME_EXCL` oder dauerhafte IDs, E6) und beim Verschieben auf demselben Volume (siehe `CommanderPlaner`).
    enum Schalter {
        static let ersetzenFreigeschaltet = true
    }

    /// Schlüssel für Namensvergleiche in der **Vorschau** (10.11, 10.15 O5): nach Eigenschaften des Zielvolumes.
    /// Unbekannte Dateisysteme werden konservativ behandelt (normalisiert und kleingeschrieben). Entscheidend bleibt `EXCL`.
    static func namensSchluessel(_ name: String, grossKleinUnterscheidend: Bool, normalisierend: Bool) -> String {
        var s = name
        if normalisierend { s = s.precomposedStringWithCanonicalMapping }
        if !grossKleinUnterscheidend { s = s.lowercased() }
        return s
    }

    static func namensSchluessel(_ name: [UInt8], volume v: VolumeFaehigkeiten) -> String {
        let konservativ = v.normalisierung == .unbekannt
        return namensSchluessel(String(decoding: name, as: UTF8.self),
                                grossKleinUnterscheidend: v.grossKleinUnterscheidend && !konservativ,
                                normalisierend: true)
    }

    /// Zwischendateien: Präfix plus vollständige UUID (10.4).
    static let zwischenPraefix = ".ordnerwerk-tmp-"
    static func neuerZwischenname() -> [UInt8] { rohbytes(zwischenPraefix + UUID().uuidString) }
    static func istZwischenname(_ name: [UInt8]) -> Bool {
        let p = rohbytes(zwischenPraefix)
        guard name.count == p.count + 36, name.starts(with: p) else { return false }
        return UUID(uuidString: String(decoding: name[p.count...], as: UTF8.self)) != nil
    }
}
