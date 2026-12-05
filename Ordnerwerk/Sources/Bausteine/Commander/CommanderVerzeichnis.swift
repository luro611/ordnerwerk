import Foundation
import Darwin
import UniformTypeIdentifiers

/// Liest einen Ordner (eine Ebene) mit `getattrlistbulk`: ein Systemaufruf liefert viele Einträge samt Attributen,
/// ohne `URL`-Objekt je Eintrag. Nur lesend.
enum CommanderVerzeichnis {
    /// Ergebnis des Lesens. `mountpunkte` kommt aus der Volume-Auskunft (nur Ordner in dieser Menge sind Mountpunkte).
    struct Ergebnis: Sendable {
        var pfad: String
        var eintraege: [Commander.Eintrag]
    }

    static func lese(_ pfad: String, mountpunkte: Set<String> = [],
                     abbruch: () -> Bool = { Task.isCancelled }) throws -> Ergebnis {
        let fd = open(pfad, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        if fd < 0 { throw fehler(errno, pfad: pfad) }
        defer { close(fd) }

        var al = attrlist()
        al.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        al.commonattr = attrgroup_t(ATTR_CMN_RETURNED_ATTRS) | attrgroup_t(ATTR_CMN_ERROR) | attrgroup_t(ATTR_CMN_NAME)
            | attrgroup_t(ATTR_CMN_DEVID) | attrgroup_t(ATTR_CMN_OBJTYPE) | attrgroup_t(ATTR_CMN_MODTIME)
            | attrgroup_t(ATTR_CMN_ACCESSMASK) | attrgroup_t(ATTR_CMN_FLAGS) | attrgroup_t(ATTR_CMN_USERACCESS)
            | attrgroup_t(ATTR_CMN_FILEID)
        al.fileattr = attrgroup_t(ATTR_FILE_DATALENGTH)

        let puffergroesse = 256 * 1024
        let puffer = UnsafeMutableRawPointer.allocate(byteCount: puffergroesse, alignment: 8)
        defer { puffer.deallocate() }

        var eintraege: [Commander.Eintrag] = []
        eintraege.reserveCapacity(1024)
        var paketCache: [String: Bool] = [:]
        let basis = pfad.hasSuffix("/") ? pfad : pfad + "/"

        while true {
            if abbruch() { throw Commander.LeseFehler.abgebrochen }
            let n = getattrlistbulk(fd, &al, puffer, puffergroesse, UInt64(FSOPT_PACK_INVAL_ATTRS))
            if n < 0 { throw fehler(errno, pfad: pfad) }
            if n == 0 { break }
            var zeiger = puffer
            for _ in 0..<Int(n) {
                let laenge = Int(zeiger.loadUnaligned(as: UInt32.self))
                if let e = eintrag(bei: zeiger, laenge: laenge, basis: basis, mountpunkte: mountpunkte, paketCache: &paketCache) {
                    eintraege.append(e)
                }
                zeiger += laenge
            }
        }
        return Ergebnis(pfad: pfad, eintraege: eintraege)
    }

    // MARK: Parser

    /// Zerlegt einen Eintrag des Puffers. Mit `FSOPT_PACK_INVAL_ATTRS` stehen alle angeforderten Felder
    /// in fester Reihenfolge und Breite da (ungültige mit Vorgabewerten); ob sie gültig sind, sagt `returned`.
    private static func eintrag(bei start: UnsafeMutableRawPointer, laenge: Int, basis: String,
                                mountpunkte: Set<String>, paketCache: inout [String: Bool]) -> Commander.Eintrag? {
        var p = start + 4                                            // nach der Länge
        let returnedCommon = p.loadUnaligned(as: UInt32.self); p += 4 // attribute_set_t: common, vol, dir, file, fork
        let returnedFile = (p + 8).loadUnaligned(as: UInt32.self)   // danach: vol, dir, file, fork
        p += 16
        // ATTR_CMN_ERROR: Attribute dieses Eintrags waren nicht lesbar. Der Eintrag bleibt sichtbar (mit Schloss, 3.8),
        // statt still zu fehlen; nur ohne Namen wird er übergangen.
        let err = p.loadUnaligned(as: UInt32.self); p += 4

        let nameRefStelle = p
        let offset = p.loadUnaligned(as: Int32.self)
        let nameLaenge = Int((p + 4).loadUnaligned(as: UInt32.self)) // inkl. NUL
        p += 8
        let geraet = Int32(bitPattern: p.loadUnaligned(as: UInt32.self)); p += 4
        let objtyp = p.loadUnaligned(as: UInt32.self); p += 4
        let sek = p.loadUnaligned(as: Int64.self)
        let nsek = (p + 8).loadUnaligned(as: Int64.self); p += 16
        let maske = p.loadUnaligned(as: UInt32.self); p += 4
        let flags = p.loadUnaligned(as: UInt32.self); p += 4
        let zugriff = p.loadUnaligned(as: UInt32.self); p += 4
        let inode = p.loadUnaligned(as: UInt64.self); p += 8
        let datenLaenge = p.loadUnaligned(as: Int64.self)

        guard returnedCommon & UInt32(ATTR_CMN_NAME) != 0, nameLaenge > 1 else { return nil }
        let namePtr = (nameRefStelle + Int(offset)).assumingMemoryBound(to: UInt8.self)
        let bytes = Array(UnsafeBufferPointer(start: namePtr, count: nameLaenge - 1))
        let name = String(decoding: bytes, as: UTF8.self)

        let art: Commander.Art
        switch objtyp {
        case 1: art = .datei        // VREG
        case 2: art = .ordner       // VDIR
        case 5: art = .symlink      // VLNK
        default: art = .sonstiges
        }
        let hatZeit = returnedCommon & UInt32(ATTR_CMN_MODTIME) != 0
        let hatGroesse = returnedFile & UInt32(ATTR_FILE_DATALENGTH) != 0
        var e = Commander.Eintrag(
            bytes: bytes, name: name, art: art,
            groesse: art == .datei && hatGroesse ? datenLaenge : 0,
            geaendertNs: hatZeit ? sek * 1_000_000_000 + nsek : 0,
            inode: returnedCommon & UInt32(ATTR_CMN_FILEID) != 0 ? inode : 0,
            geraet: geraet,
            modus: returnedCommon & UInt32(ATTR_CMN_ACCESSMASK) != 0 ? UInt16(truncatingIfNeeded: maske) : 0,
            flags: returnedCommon & UInt32(ATTR_CMN_FLAGS) != 0 ? flags : 0)
        if err != 0 {
            e.kannLesen = false
        } else if returnedCommon & UInt32(ATTR_CMN_USERACCESS) != 0 {
            let lesbar = art == .ordner ? (UInt32(R_OK) | UInt32(X_OK)) : UInt32(R_OK)
            e.kannLesen = zugriff & lesbar == lesbar
        }
        if art == .ordner {
            e.istPaket = istPaketName(name, cache: &paketCache)
            if !mountpunkte.isEmpty { e.istMountpunkt = mountpunkte.contains(basis + name) }
        }
        return e
    }

    // MARK: Pakete

    /// Endungen, die als Paket gelten, auch wenn das System sie nicht (oder nicht schnell) meldet.
    static let paketEndungen: Set<String> = [
        "app", "bundle", "framework", "plugin", "kext", "xpc", "appex", "photoslibrary", "musiclibrary", "tvlibrary",
        "pages", "numbers", "key", "rtfd", "xcodeproj", "xcworkspace", "playground", "saver", "prefpane",
        "qlgenerator", "mdimporter", "component", "dsym"
    ]

    /// Ordnername → ist es ein Paket? Nur nach Endung (keine Dateizugriffe), je Endung einmal zwischengespeichert.
    static func istPaketName(_ name: String, cache: inout [String: Bool]) -> Bool {
        guard let i = name.lastIndex(of: "."), i != name.startIndex else { return false }
        let endung = String(name[name.index(after: i)...]).lowercased()
        if let b = cache[endung] { return b }
        var ist = paketEndungen.contains(endung)
        if !ist, !endung.isEmpty, let t = UTType(filenameExtension: endung) { ist = t.conforms(to: .package) }
        cache[endung] = ist
        return ist
    }

    static func istPaketName(_ name: String) -> Bool {
        var c: [String: Bool] = [:]
        return istPaketName(name, cache: &c)
    }

    private static func fehler(_ code: Int32, pfad: String) -> Commander.LeseFehler {
        switch code {
        case EACCES, EPERM: .keinZugriff
        case ENOENT: .nichtGefunden
        case ENOTDIR: .keinOrdner
        default: .anderer(code)
        }
    }
}
