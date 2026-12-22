import Foundation
import Darwin

/// Vorabprüfungen vor dem Schreiben (Block 5, Entwurf 7). Reine Logik über `MetadatenDateiMerkmale`: der Plan ruft sie beim Lesen
/// auf (die Vorschau zeigt den Grund schon), der Lauf wiederholt sie unmittelbar vor jeder Datei mit frisch gelesenen Merkmalen.
/// Flags, Rechte und Besitzer werden **nie** geändert, um doch zu schreiben.
enum MetadatenVorabpruefung {
    /// Dateisysteme, auf denen geschrieben wird; WebDAV, FTP, AFP, NFS und alles andere ist gesperrt (Nr. 6).
    static let erlaubteDateisysteme: Set<String> = ["apfs", "hfs", "exfat", "msdos", "smbfs"]
    /// `UF_IMMUTABLE`, `SF_IMMUTABLE`, `UF_APPEND`, `SF_RESTRICTED` (Nr. 4).
    static let sperrFlags: UInt32 = UInt32(UF_IMMUTABLE) | UInt32(SF_IMMUTABLE) | UInt32(UF_APPEND) | UInt32(SF_RESTRICTED)
    /// `SF_DATALESS`: Platzhalter einer Cloud-Datei (Nr. 7).
    static let datalessFlag: UInt32 = 0x4000_0000

    /// Nr. 3 bis 7, 13 und 15 für die Merkmale einer Datei. `begleitZiel`: Ziel ist eine **neue** Begleitdatei; dann bleibt das Bild
    /// unberührt, es zählen nur der Ordner und das Volume (Nr. 5 und 13: ein beschreibbarer Ordner genügt).
    static func pruefen(_ m: MetadatenDateiMerkmale, begleitZiel: Bool) -> MetadatenUebersprungen? {
        // Nr. 6: Volume
        if m.volumeNurLesen { return .laufwerkNichtUnterstuetzt(m.dateisystem) }
        if !erlaubteDateisysteme.contains(m.dateisystem) { return .laufwerkNichtUnterstuetzt(m.dateisystem) }
        // Nr. 7: Cloud-Platzhalter (nie stillschweigend herunterladen)
        if m.flags & datalessFlag != 0 { return .nurInICloud }
        // Nr. 3: Schutzliste und Pakete
        if m.geschuetzterOrt { return .geschuetzterOrt }
        // Nr. 4: Sperr-Flags am Ziel; am Elternordner `UF_IMMUTABLE`
        if m.elternFlags & UInt32(UF_IMMUTABLE) != 0 { return .schutzflag }
        if begleitZiel {
            if !m.ordnerSchreibbar { return .ordnerNichtBeschreibbar }
        } else {
            if m.flags & sperrFlags != 0 { return .schutzflag }
            // Nr. 13: Besitzer. Die App läuft nie als root und kann den Besitzer der Arbeitskopie nicht setzen.
            if !m.gehoertBenutzer { return .fremderBesitzer }
            // Nr. 5: Schreibschutz ausdrücklich (Rechte und ACL; der Austausch gelingt auch bei `0444`, gemessen)
            if !m.dateiSchreibbar { return .schreibgeschuetzt }
            if !m.ordnerSchreibbar { return .ordnerNichtBeschreibbar }
        }
        // Nr. 15: ACL-Sperren (der Austausch scheitert sonst mit `EACCES`)
        if m.aclVerbietet { return .aclVerbietet }
        return nil
    }

    /// Wiederholung vor dem Lauf (Nr. 1, 2 und alles aus `pruefen`) mit **frisch** gelesenen Merkmalen gegen die Plan-Datei.
    static func pruefen(frisch m: MetadatenDateiMerkmale, gegen plan: MetadatenPlanDatei) -> MetadatenUebersprungen? {
        // Nr. 1
        if !m.vorhanden { return .nichtGefunden }
        if m.istSymlink || m.istAlias { return .verknuepfung }
        if !m.istReguelaer { return .keineDatei }
        if m.linkAnzahl > 1 { return .mehrfachVerlinkt }
        // Nr. 2: Identität gegen den Plan (die Werte in der Vorschau wären sonst veraltet, besonders Listen)
        if let alt = plan.identitaet {
            guard let neu = m.identitaet else { return .hatSichGeaendert }
            let netz = !m.volumeLokal || MetadatenDateiMerkmale.ohnePosixRechte.contains(m.dateisystem)
            let dauerhaft = m.dateisystem == "apfs" || m.dateisystem == "hfs"
            if !neu.gleich(wie: alt, ctimeZaehlt: !netz, inodeZaehlt: dauerhaft) { return .hatSichGeaendert }
        }
        // Nr. 14: eine inzwischen entstandene Begleitdatei
        if plan.neueBegleitdatei, m.begleitdateiVorhanden { return .begleitdateiVorhanden }
        if let r = pruefen(m, begleitZiel: plan.neueBegleitdatei) { return r }
        // Nr. 12: Name des Ziels
        if let z = plan.zielRoh, z.name.count > 255 { return .namenZuLang }
        return nil
    }

    // MARK: Nr. 9: Platz

    /// Reserve: das Größere von 1 % des Volumes und 100 MB (ohne bekannte Größe nur 100 MB).
    static func reserve(gesamt: Int64?) -> Int64 { max(100 * 1_048_576, (gesamt ?? 0) / 100) }

    /// Reicht der freie Platz für die Datei? `nil` (unbekannt) gilt **nicht** als genug.
    static func platzReicht(frei: Int64?, bedarf: Int64, gesamt: Int64? = nil) -> Bool {
        guard let frei else { return false }
        return frei - reserve(gesamt: gesamt) >= bedarf
    }
}
