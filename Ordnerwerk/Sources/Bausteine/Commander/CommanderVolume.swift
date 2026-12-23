import Foundation
import Darwin

/// Was ein Volume kann (nur gelesen, nie etwas angelegt oder probiert).
struct VolumeFaehigkeiten: Sendable, Equatable {
    enum Papierkorb: Sendable, Equatable { case ja, nein }
    enum Normalisierung: Sendable, Equatable {
        /// APFS: Zwei Schreibweisen desselben Namens (é als ein oder zwei Zeichen) sind dieselbe Datei, der Name bleibt erhalten.
        case unempfindlich
        /// HFS+: speichert Namen zerlegt (NFD).
        case speichertNFD
        /// Alles andere: unbekannt, wird vorsichtig behandelt (Schlüssel normalisiert und kleingeschrieben).
        case unbekannt
    }
    var mountpunkt: String
    var dateisystem: String
    var geraet: Int32?
    var nurLesen: Bool
    var lokal: Bool
    var papierkorb: Papierkorb
    var renameExcl: Bool
    /// `VOL_CAP_FMT_PERSISTENTOBJECTIDS`: Inode-Nummern bleiben beim Umbenennen und Wiederanstecken gleich (FAT, SMB, NFS: meist nicht).
    var dauerhafteIDs: Bool
    /// `volumeUUIDStringKey`; fehlt bei manchen Netz- und FAT-Volumes.
    var volumeUUID: String?
    var grossKleinUnterscheidend: Bool
    var normalisierung: Normalisierung
    /// `VOL_CAP_INT_RENAME_SWAP`: `renameatx_np(RENAME_SWAP)` geht (APFS; nicht HFS+, exFAT, SMB). Block 5.
    var renameSwap = false
    /// `VOL_CAP_INT_CLONE`: `clonefile` geht. Block 5.
    var klonen = false
    /// Quelle des Einhängens ohne Benutzername (`//server/freigabe`); nur ohne Volume-UUID gesetzt.
    var freigabe: String? = nil

    /// Konservative Vorgabe, wenn nichts bekannt ist (verweigern statt raten).
    static func unbekannt(mountpunkt: String = "/") -> VolumeFaehigkeiten {
        VolumeFaehigkeiten(mountpunkt: mountpunkt, dateisystem: "", geraet: nil, nurLesen: false, lokal: false,
                           papierkorb: .nein, renameExcl: false, dauerhafteIDs: false, volumeUUID: nil,
                           grossKleinUnterscheidend: false, normalisierung: .unbekannt)
    }
}

/// Auskunft über Volumes. Tests ersetzen sie, um Mountpunkte, fehlende Papierkörbe und fremde Dateisysteme zu simulieren.
protocol VolumeAuskunft: Sendable {
    /// Alle eingehängten Mountpunkte (kanonische Pfade).
    func mountpunkte() -> Set<String>
    func faehigkeiten(fuer pfad: String) -> VolumeFaehigkeiten
}

struct SystemVolumeAuskunft: VolumeAuskunft {
    /// Dateisysteme, bei denen ein Papierkorb sicher vorgesehen ist (10.6).
    static let papierkorbTypen: Set<String> = ["apfs", "hfs", "exfat", "msdos", "smbfs"]

    func mountpunkte() -> Set<String> {
        var liste: UnsafeMutablePointer<statfs>?
        let n = getmntinfo(&liste, MNT_NOWAIT)
        guard n > 0, let liste else { return [] }
        var r = Set<String>()
        for i in 0..<Int(n) {
            r.insert(withUnsafePointer(to: liste[i].f_mntonname) { $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) } })
        }
        return r
    }

    /// `//name@server/freigabe` → `//server/freigabe`.
    static func ohneBenutzer(_ quelle: String) -> String {
        quelle.replacingOccurrences(of: "^//[^/@]*@", with: "//", options: .regularExpression)
    }

    func faehigkeiten(fuer pfad: String) -> VolumeFaehigkeiten {
        var fs = statfs()
        guard statfs(pfad, &fs) == 0 else { return .unbekannt() }
        let mount = withUnsafePointer(to: fs.f_mntonname) { $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) } }
        let typ = withUnsafePointer(to: fs.f_fstypename) { $0.withMemoryRebound(to: CChar.self, capacity: Int(MFSTYPENAMELEN)) { String(cString: $0) } }
        let nurLesen = fs.f_flags & UInt32(MNT_RDONLY) != 0
        let lokal = fs.f_flags & UInt32(MNT_LOCAL) != 0
        var st = stat()
        let geraet: Int32? = stat(mount, &st) == 0 ? Int32(st.st_dev) : nil

        // Papierkorb (nur lesend, `create: false`): bekannter Typ UND das System kennt den Papierkorb dieses Volumes.
        // Ein beschreibbares lokales Volume ohne `.Trashes` (frischer Stick) gilt als „Papierkorb anlegbar“ (10.15).
        var papierkorb = VolumeFaehigkeiten.Papierkorb.nein
        if Self.papierkorbTypen.contains(typ) {
            let vorhanden = (try? FileManager.default.url(for: .trashDirectory, in: .userDomainMask,
                                                          appropriateFor: URL(fileURLWithPath: pfad), create: false)) != nil
            if vorhanden || (!nurLesen && lokal) { papierkorb = .ja }
        }

        let werte = try? URL(fileURLWithPath: pfad).resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey, .volumeUUIDStringKey])
        let caps = Self.volumeCaps(mount)
        let erweitert = Self.volumeCapsErweitert(mount)
        // Groß-/Kleinschreibung: `VOL_CAP_FMT_CASE_SENSITIVE`, sonst die URL-Eigenschaft.
        let cs = caps?.caseSensitive ?? werte?.volumeSupportsCaseSensitiveNames ?? false

        // Normalisierung ohne Probe (die würde eine Testdatei schreiben): nur nach Dateisystemtyp.
        let norm: VolumeFaehigkeiten.Normalisierung
        switch typ {
        case "apfs": norm = .unempfindlich
        case "hfs": norm = .speichertNFD
        default: norm = .unbekannt
        }
        var ergebnis = VolumeFaehigkeiten(mountpunkt: mount, dateisystem: typ, geraet: geraet, nurLesen: nurLesen, lokal: lokal,
                                  papierkorb: papierkorb, renameExcl: caps?.renameExcl ?? false,
                                  dauerhafteIDs: caps?.dauerhafteIDs ?? false, volumeUUID: werte?.volumeUUIDString,
                                  grossKleinUnterscheidend: cs, normalisierung: norm,
                                  renameSwap: erweitert?.renameSwap ?? false, klonen: erweitert?.klonen ?? false)
        if ergebnis.volumeUUID == nil && !lokal {
            let quelle = withUnsafePointer(to: fs.f_mntfromname) { $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) } }
            ergebnis.freigabe = Self.ohneBenutzer(quelle)
        }
        return ergebnis
    }

    /// `ATTR_VOL_CAPABILITIES`: Swap und Klon (Block 5). Neben `volumeCaps`, dessen Rückgabe unverändert bleibt.
    /// Ein Bit zählt nur, wenn es auch als „gültig“ gemeldet wird. Fehler = `nil`.
    static func volumeCapsErweitert(_ mountpunkt: String) -> (renameSwap: Bool, klonen: Bool)? {
        var al = attrlist()
        al.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        al.volattr = attrgroup_t(ATTR_VOL_INFO) | attrgroup_t(ATTR_VOL_CAPABILITIES)
        var puffer = [UInt32](repeating: 0, count: 10)
        let ok = puffer.withUnsafeMutableBytes { getattrlist(mountpunkt, &al, $0.baseAddress, $0.count, 0) } == 0
        guard ok else { return nil }
        func bit(_ maske: UInt32) -> Bool {
            let g = Int(VOL_CAPABILITIES_INTERFACES)
            return puffer[1 + 4 + g] & maske != 0 && puffer[1 + g] & maske != 0
        }
        return (bit(UInt32(VOL_CAP_INT_RENAME_SWAP)), bit(UInt32(VOL_CAP_INT_CLONE)))
    }

    /// `ATTR_VOL_CAPABILITIES`: gültige und gesetzte Bits für `RENAME_EXCL`, dauerhafte Objekt-IDs und Groß-/Kleinschreibung.
    /// Ein Bit zählt nur, wenn es auch als „gültig“ gemeldet wird. Fehler = `nil`.
    static func volumeCaps(_ mountpunkt: String) -> (renameExcl: Bool, dauerhafteIDs: Bool, caseSensitive: Bool?)? {
        var al = attrlist()
        al.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        al.volattr = attrgroup_t(ATTR_VOL_INFO) | attrgroup_t(ATTR_VOL_CAPABILITIES)
        // Puffer: Länge (4) + vol_capabilities_attr_t (capabilities[4] + valid[4], je u32).
        var puffer = [UInt32](repeating: 0, count: 10)
        let ok = puffer.withUnsafeMutableBytes { getattrlist(mountpunkt, &al, $0.baseAddress, $0.count, 0) } == 0
        guard ok else { return nil }
        func bit(_ gruppe: Int32, _ maske: UInt32) -> Bool? {
            let g = Int(gruppe)
            guard puffer[1 + 4 + g] & maske != 0 else { return nil }
            return puffer[1 + g] & maske != 0
        }
        return (bit(VOL_CAPABILITIES_INTERFACES, UInt32(VOL_CAP_INT_RENAME_EXCL)) ?? false,
                bit(VOL_CAPABILITIES_FORMAT, UInt32(VOL_CAP_FMT_PERSISTENTOBJECTIDS)) ?? false,
                bit(VOL_CAPABILITIES_FORMAT, UInt32(VOL_CAP_FMT_CASE_SENSITIVE)))
    }
}

extension VolumeAuskunft {
    /// Das heute eingebundene Volume mit dieser UUID (O2: erst über die UUID finden, dann dessen heutiges `st_dev` nehmen).
    /// `nil` = nicht angeschlossen. Nur additiv; bestehende Auskünfte bleiben unverändert.
    func volume(mitUUID uuid: String) -> VolumeFaehigkeiten? {
        for m in mountpunkte() {
            let f = faehigkeiten(fuer: m)
            if f.volumeUUID == uuid { return f }
        }
        return nil
    }
}
