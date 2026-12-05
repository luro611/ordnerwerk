import Foundation

/// Namensraum des Bausteins „Commander“: gemeinsame Typen. Schritt 1–2 lesen nur; nichts hier schreibt auf Nutzerdateien.
enum Commander {
    enum Art: UInt8, Sendable { case datei, ordner, symlink, sonstiges }

    /// Ein Eintrag eines Ordners (eine Ebene). Der Name steht als Rohbytes (maßgeblich) und als Anzeigetext.
    struct Eintrag: Sendable, Equatable {
        var bytes: [UInt8]
        var name: String
        var art: Art
        var groesse: Int64
        var geaendertNs: Int64
        var inode: UInt64
        var geraet: Int32
        var modus: UInt16
        var flags: UInt32
        var kannLesen: Bool = true
        var istPaket: Bool = false
        var istMountpunkt: Bool = false

        static let flagVersteckt: UInt32 = 0x8000          // UF_HIDDEN
        static let flagDataless: UInt32 = 0x4000_0000      // SF_DATALESS

        var istOrdner: Bool { art == .ordner && !istPaket }
        var istVersteckt: Bool { bytes.first == 0x2e || flags & Self.flagVersteckt != 0 }
        var nurInICloud: Bool { flags & Self.flagDataless != 0 }
        /// Endung in Kleinschrift (ohne Punkt); leer bei Ordnern ohne Endung und bei Namen wie „.profile“.
        var endung: String {
            guard let i = name.lastIndex(of: "."), i != name.startIndex else { return "" }
            return String(name[name.index(after: i)...]).lowercased()
        }
    }

    /// Eine sichtbare Zeile der Panelliste: entweder „..“ oder ein Eintrag.
    enum Zeile: Sendable, Equatable {
        case hoch
        case eintrag(Eintrag)
        var eintrag: Eintrag? { if case .eintrag(let e) = self { e } else { nil } }
    }

    enum LeseFehler: Error, Equatable, Sendable {
        case nichtGefunden
        case keinOrdner
        case keinZugriff
        case abgebrochen
        case anderer(Int32)
    }

    /// Rohbytes eines Pfads (so, wie ihn das Dateisystem kennt; nie über `String` umgebaut).
    static func rohbytes(_ pfad: String) -> [UInt8] { Array(pfad.utf8CString.dropLast().map { UInt8(bitPattern: $0) }) }
}
