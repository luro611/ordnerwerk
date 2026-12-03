import Testing
import Foundation
@testable import rsync_Backup_Manager

@Suite struct RsyncArgumentsTests {
    @Test func probelaufHatDryRunUndKeinDelete() {
        let a = RsyncArguments.probelauf(quelle: "/a b", ziel: "/c")
        #expect(a.contains("--dry-run"))
        #expect(!a.contains("--delete"))
        #expect(!a.contains("--inplace"))
    }
    @Test func pfadeBleibenEinzelneArgumente() {
        let a = RsyncArguments.probelauf(quelle: "/Users/x/Mein Ordner", ziel: "/Volumes/Platte")
        #expect(a.suffix(2) == ["/Users/x/Mein Ordner/", "/Volumes/Platte/"])
        #expect(a[a.count - 3] == "--")
    }
    @Test func schraegstrichNurEinmal() {
        #expect(RsyncArguments.mitSchrägstrich("/a/") == "/a/")
        #expect(RsyncArguments.mitSchrägstrich("/a") == "/a/")
    }
    @Test func eintragszeilen() {
        #expect(RsyncArguments.istEintragsZeile(">f+++++++++ datei.txt"))
        #expect(RsyncArguments.istEintragsZeile("cd+++++++++ ordner/"))
        #expect(RsyncArguments.istEintragsZeile(">f+++++++ x.txt"))  // openrsync
        #expect(!RsyncArguments.istEintragsZeile("Number of files: 3"))
        #expect(!RsyncArguments.istEintragsZeile(""))
    }
    @Test func openrsyncErkennen() {
        #expect(RsyncInfo.art(fuerVersionsAusgabe: "openrsync: protocol version 29") == .openrsync)
        #expect(RsyncInfo.art(fuerVersionsAusgabe: "rsync  version 3.4.1  protocol version 32") == .rsync)
    }
    @Test func bevorzugtHomebrew() {
        let p = RsyncLocator.bevorzugterPfad { _ in true }
        #expect(p == "/opt/homebrew/bin/rsync")
        let q = RsyncLocator.bevorzugterPfad { $0 == "/usr/bin/rsync" }
        #expect(q == "/usr/bin/rsync")
    }
}

@MainActor @Suite struct AuftragsSpeicherTests {
    @Test func speichernUndLaden() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("rbm-\(UUID().uuidString)/auftraege.json")
        let s = AuftragsSpeicher(datei: url)
        var a = s.neuerAuftrag(name: "Test")
        a.quelle = "/q"
        s.auftraege[0] = a
        let s2 = AuftragsSpeicher(datei: url)
        #expect(s2.auftraege.count == 1)
        #expect(s2.auftraege[0].quelle == "/q")
        s2.loeschen(a.id)
        #expect(AuftragsSpeicher(datei: url).auftraege.isEmpty)
    }
}
