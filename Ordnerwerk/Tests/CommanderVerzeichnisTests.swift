import Testing
import Foundation
import Darwin
@testable import Ordnerwerk

@Suite struct CommanderVerzeichnisTests {
    private func lese(_ b: TestBaum, mounts: Set<String> = []) throws -> [String: Commander.Eintrag] {
        let r = try CommanderVerzeichnis.lese(b.pfad, mountpunkte: mounts)
        return Dictionary(uniqueKeysWithValues: r.eintraege.map { ($0.name, $0) })
    }

    @Test func liestArtGroesseZeitInodeUndVersteckte() throws {
        let b = try TestBaum()
        try b.datei("a.txt", "12345")
        try b.datei(".versteckt")
        try b.ordner("Ordner")
        let m = try lese(b)
        #expect(Set(m.keys) == ["a.txt", ".versteckt", "Ordner"])
        #expect(m["a.txt"]?.art == .datei)
        #expect(m["a.txt"]?.groesse == 5)
        #expect(m["Ordner"]?.art == .ordner)
        #expect(m[".versteckt"]?.istVersteckt == true)
        #expect(m["a.txt"]?.istVersteckt == false)
        let st = try #require(DateiStat.lese(b.p("a.txt")))
        #expect(m["a.txt"]?.inode == st.inode)
        #expect(m["a.txt"]?.geaendertNs == st.geaendertNs)
        #expect(m["a.txt"]?.kannLesen == true)
    }

    @Test func symlinkWirdNichtVerfolgt() throws {
        let b = try TestBaum()
        try b.ordner("Ziel")
        try b.link("Link", auf: "Ziel")
        try b.link("Kaputt", auf: "/gibt/es/nicht")
        let m = try lese(b)
        #expect(m["Link"]?.art == .symlink)
        #expect(m["Kaputt"]?.art == .symlink)
        #expect(m["Link"]?.istOrdner == false)
    }

    @Test func paketeSindEintraegeKeineOrdner() throws {
        let b = try TestBaum()
        try b.ordner("Demo.app/Contents")
        try b.ordner("Bilder.photoslibrary")
        try b.ordner("Normal.ordner")
        let m = try lese(b)
        #expect(m["Demo.app"]?.istPaket == true)
        #expect(m["Demo.app"]?.istOrdner == false)
        #expect(m["Bilder.photoslibrary"]?.istPaket == true)
        #expect(m["Normal.ordner"]?.istPaket == false)
        #expect(m["Normal.ordner"]?.istOrdner == true)
    }

    @Test func unlesbarerOrdnerHatKeinenZugriff() throws {
        let b = try TestBaum()
        try b.ordner("zu")
        chmod(b.p("zu"), 0)
        let m = try lese(b)
        #expect(m["zu"]?.kannLesen == false)
        #expect(throws: Commander.LeseFehler.keinZugriff) { _ = try CommanderVerzeichnis.lese(b.p("zu")) }
    }

    @Test func fehlerArten() throws {
        let b = try TestBaum()
        try b.datei("datei")
        #expect(throws: Commander.LeseFehler.nichtGefunden) { _ = try CommanderVerzeichnis.lese(b.p("gibtsnicht")) }
        #expect(throws: Commander.LeseFehler.keinOrdner) { _ = try CommanderVerzeichnis.lese(b.p("datei")) }
    }

    @Test func nameMitZerlegtemUmlautBleibtBytegenau() throws {
        let b = try TestBaum()
        let nfd = "Ä".decomposedStringWithCanonicalMapping + ".txt"      // A + ¨
        let nfc = "e\u{301}".precomposedStringWithCanonicalMapping + "2.txt"
        try b.datei(nfd)
        try b.datei(nfc)
        let r = try CommanderVerzeichnis.lese(b.pfad).eintraege
        #expect(r.count == 2)
        // Rohbytes sind das, was das Dateisystem meldet; APFS lässt NFD unverändert.
        let erwartet = Commander.rohbytes(nfd)
        #expect(r.contains { $0.bytes == erwartet })
    }

    @Test func mountpunktWirdErkanntUeberDieAuskunft() throws {
        let b = try TestBaum()
        try b.ordner("Netz")
        try b.ordner("Normal")
        let m = try lese(b, mounts: [b.p("Netz")])
        #expect(m["Netz"]?.istMountpunkt == true)
        #expect(m["Normal"]?.istMountpunkt == false)
    }

    @Test func leererOrdner() throws {
        let b = try TestBaum()
        #expect(try CommanderVerzeichnis.lese(b.pfad).eintraege.isEmpty)
    }

    @Test func abbruchWirdBeachtet() throws {
        let b = try TestBaum()
        try b.datei("a")
        #expect(throws: Commander.LeseFehler.abgebrochen) { _ = try CommanderVerzeichnis.lese(b.pfad, abbruch: { true }) }
    }

    @Test func mitMehrAlsEinemPufferVollstaendig() throws {
        let b = try TestBaum()
        for i in 0..<3000 { close(open(b.p("datei-mit-langem-namen-\(i).txt"), O_CREAT | O_WRONLY, 0o644)) }
        #expect(try CommanderVerzeichnis.lese(b.pfad).eintraege.count == 3000)
    }

    @Test func liestNichtsSchreibendes() throws {
        // Die Quelltexte der Schritte 1–2 enthalten keinen schreibenden Aufruf auf Nutzerdateien.
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../Sources/Bausteine/Commander").standardized
        let verboten = ["trashItem", "moveItem", "copyItem", "removeItem", "createFile", "createDirectory", "unlink(", "rename(",
                        "renamex_np", "mkdir(", "write(", "copyfile", "clonefile", "setAttributes", "chmod(", "symlink("]
        // Schritt S bringt die ausführende Schicht mit (Dateisystem, Ausführer, Papierkorb, Rückgängig, Wiederanlauf, Journal);
        // nur sie darf schreiben. Alle übrigen Dateien (Lesen, Ansicht, Auswahl, Schutz) bleiben schreibfrei.
        let ausfuehrend: Set<String> = ["CommanderDateisystem.swift", "CommanderAusfuehrer.swift", "CommanderPapierkorb.swift",
                                        "CommanderRueckgaengig.swift", "CommanderWiederanlauf.swift", "CommanderJournal.swift",
                                        "CommanderSperre.swift", "CommanderGrundtypen.swift", "CommanderPlan.swift",
                                        "CommanderIdentitaet.swift"]
        for f in try FileManager.default.contentsOfDirectory(atPath: dir.path) where f.hasSuffix(".swift") && !ausfuehrend.contains(f) {
            let text = try String(contentsOf: dir.appendingPathComponent(f), encoding: .utf8)
            let code = text.split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }.joined(separator: "\n")
            for v in verboten { #expect(!code.contains(v), "\(f) enthält \(v)") }
        }
    }
}
