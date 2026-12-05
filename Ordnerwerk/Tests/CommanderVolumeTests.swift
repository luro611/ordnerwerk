import Testing
import Foundation
@testable import Ordnerwerk

/// Volume-Fähigkeiten lesen (nur lesend; keine Probedatei).
@Suite struct CommanderVolumeTests {
    @Test func systemvolumeFaehigkeiten() throws {
        let b = try TestBaum()
        let f = SystemVolumeAuskunft().faehigkeiten(fuer: b.pfad)
        #expect(f.dateisystem == "apfs")
        #expect(f.papierkorb == .ja)
        #expect(f.renameExcl, "APFS kennt RENAME_EXCL")
        #expect(f.dauerhafteIDs)
        #expect(f.lokal && !f.nurLesen)
        #expect(f.normalisierung == .unempfindlich)
        #expect(f.geraet != nil)
        #expect(f.volumeUUID != nil)
        #expect(!f.mountpunkt.isEmpty)
    }

    @Test func groessKleinschreibungPasstZumVolume() throws {
        let b = try TestBaum()
        let f = SystemVolumeAuskunft().faehigkeiten(fuer: b.pfad)
        // Probe nur lesend: existiert der Pfad auch in anderer Schreibweise, ist das Volume nicht unterscheidend.
        let anders = b.pfad.uppercased()
        let gleich = FileManager.default.fileExists(atPath: anders) && DateiStat.lese(anders)?.inode == DateiStat.lese(b.pfad)?.inode
        #expect(f.grossKleinUnterscheidend == !gleich)
    }

    @Test func mountpunkteEnthaltenDieWurzelUndDasDatenvolume() {
        let m = SystemVolumeAuskunft().mountpunkte()
        #expect(m.contains("/"))
        #expect(m.contains("/System/Volumes/Data"))
    }

    @Test func unbekanntesIstVorsichtig() {
        let f = SystemVolumeAuskunft().faehigkeiten(fuer: "/gibt/es/nicht")
        #expect(f.papierkorb == .nein && !f.renameExcl && !f.dauerhafteIDs && f.normalisierung == .unbekannt)
    }

    @Test func volumeCapsEinesNichtVorhandenenMountpunktsIstNil() {
        #expect(SystemVolumeAuskunft.volumeCaps("/gibt/es/nicht") == nil)
    }

    @Test func fakeAuskunftSimuliertFremdesVolume() {
        var f = VolumeFaehigkeiten.unbekannt(mountpunkt: "/Volumes/Stick")
        f.dateisystem = "exfat"; f.papierkorb = .nein
        let v = TestVolumes(mounts: ["/Volumes/Stick"], f: f)
        #expect(v.faehigkeiten(fuer: "/Volumes/Stick/x").papierkorb == .nein)
        #expect(v.mountpunkte().contains("/Volumes/Stick"))
    }
}
