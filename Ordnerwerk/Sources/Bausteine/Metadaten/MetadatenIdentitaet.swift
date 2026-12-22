import Foundation
import Darwin

/// Identität einer Datei zum Zeitpunkt des Plans (Block 5, Entwurf 2 und 7 Nr. 2): `Commander.Kennung` plus ctime,
/// Volume-UUID und Identität des Elternordners. `Kennung` selbst bleibt unverändert (Equatable in bestehenden Tests).
struct MetadatenIdentitaet: Sendable, Equatable, Codable {
    var kennung: Commander.Kennung
    var ctimeNs: Int64
    var volumeUUID: String?
    var elternDev: Int32
    var elternIno: UInt64
    var uid: UInt32
    var gid: UInt32
    /// Erstelldatum (ns), für das Wiederherstellen in Schritt 6.2.
    var erstelldatumNs: Int64
    var zugriffNs: Int64

    static func ns(_ t: timespec) -> Int64 { Int64(t.tv_sec) * 1_000_000_000 + Int64(t.tv_nsec) }

    /// `lstat` der Datei und ihres Elternordners. `nil`, wenn die Datei fehlt.
    static func lesen(_ pfad: Commander.Pfad, volumeUUID: String? = nil) -> MetadatenIdentitaet? {
        var s = stat()
        guard pfad.mitC({ lstat($0, &s) }) == 0 else { return nil }
        var e = stat()
        _ = pfad.eltern.mitC { lstat($0, &e) }
        var k = Commander.Kennung(stat: s)
        k.volumeUUID = volumeUUID
        return MetadatenIdentitaet(kennung: k, ctimeNs: ns(s.st_ctimespec), volumeUUID: volumeUUID,
                                   elternDev: Int32(e.st_dev), elternIno: UInt64(e.st_ino), uid: s.st_uid, gid: s.st_gid,
                                   erstelldatumNs: ns(s.st_birthtimespec), zugriffNs: ns(s.st_atimespec))
    }

    /// Volume-UUID eines Pfads (`volumeUUIDStringKey`); `nil` bei Volumes ohne UUID.
    static func volumeUUID(von pfad: Commander.Pfad) -> String? {
        try? URL(fileURLWithPath: pfad.text).resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString
    }

    /// Ist es noch dieselbe Datei im selben Zustand? Auf Volumes ohne verlässliche ctime (`ctimeZaehlt` falsch, Netz) zählen nur
    /// Art, Größe, mtime und (soweit dauerhaft) die Inode.
    func gleich(wie a: MetadatenIdentitaet, ctimeZaehlt: Bool = true, inodeZaehlt: Bool = true) -> Bool {
        guard kennung.gleich(wie: a.kennung, inodeZaehlt: inodeZaehlt) else { return false }
        if ctimeZaehlt && ctimeNs != a.ctimeNs { return false }
        if volumeUUID != a.volumeUUID { return false }
        if inodeZaehlt && (elternIno != a.elternIno || elternDev != a.elternDev) { return false }
        return true
    }
}

/// ACL-Einträge der Datei (nur Lesen): verbietet ein `deny`-Eintrag das Löschen, Schreiben oder Anlegen (Entwurf 7 Nr. 15)?
enum MetadatenACL {
    static func verbietetAustausch(_ pfad: Commander.Pfad) -> Bool {
        guard let acl = pfad.mitC({ acl_get_link_np($0, ACL_TYPE_EXTENDED) }) else { return false }
        defer { acl_free(UnsafeMutableRawPointer(acl)) }
        var eintrag: acl_entry_t?
        var weiter = acl_get_entry(acl, Int32(ACL_FIRST_ENTRY.rawValue), &eintrag)
        let gesperrt: [acl_perm_t] = [ACL_DELETE, ACL_WRITE_DATA, ACL_WRITE_SECURITY, ACL_DELETE_CHILD]
        while weiter == 0, let e = eintrag {
            var tag = ACL_UNDEFINED_TAG
            if acl_get_tag_type(e, &tag) == 0, tag == ACL_EXTENDED_DENY {
                var perms: acl_permset_t?
                if acl_get_permset(e, &perms) == 0, let perms {
                    for p in gesperrt where acl_get_perm_np(perms, p) == 1 { return true }
                }
            }
            weiter = acl_get_entry(acl, Int32(ACL_NEXT_ENTRY.rawValue), &eintrag)
        }
        return false
    }
}
