import Testing
import Foundation
@testable import rsync_Backup_Manager

private func eingabe(_ q: String = "/q", _ z: String = "/z", _ a: [String] = []) -> RsyncArguments.Eingabe {
    .init(quelle: q, ziel: z, ausnahmen: a, papierkorbStempel: "T")
}

@Suite struct RsyncArgumentsTests {
    @Test func vergleichIstTrockenUndOhneInplace() throws {
        let a = try RsyncArguments.bauen(.vergleich, eingabe())
        #expect(a.contains("--dry-run"))
        #expect(a.contains("--delete"))
        #expect(!a.contains("--inplace"))
        #expect(!a.contains("--delete-excluded"))
    }
    @Test func kopieHatKeinDelete() throws {
        let a = try RsyncArguments.bauen(.kopie, eingabe())
        #expect(!a.contains("--delete"))
        #expect(!a.contains("--dry-run"))
        #expect(a.contains("--backup"))
    }
    @Test func exakteKopieMitMaxDelete() throws {
        let a = try RsyncArguments.bauen(.exakteKopie(maxLoeschungen: 7), eingabe())
        #expect(a.contains("--delete") && a.contains("--max-delete=7") && a.contains("--delete-delay"))
        #expect(!a.contains("--dry-run"))
    }
    @Test func exakteKopieOhneLoeschungenHatKeinDelete() throws {
        let a = try RsyncArguments.bauen(.exakteKopie(maxLoeschungen: 0), eingabe())
        #expect(!a.contains("--delete"))
        #expect(!a.contains { $0.hasPrefix("--max-delete") })
    }
    @Test func pfadeBleibenEinzelneArgumente() throws {
        let a = try RsyncArguments.bauen(.vergleich, eingabe("/Users/x/Mein Ordner", "/Volumes/Platte"))
        #expect(a.suffix(2) == ["/Users/x/Mein Ordner/", "/Volumes/Platte/"])
        #expect(a[a.count - 3] == "--")
    }
    @Test func leereUndRelativePfadeAbgelehnt() {
        #expect(throws: RsyncArguments.Fehler.leererPfad) { try RsyncArguments.bauen(.vergleich, eingabe("", "/z")) }
        #expect(throws: RsyncArguments.Fehler.leererPfad) { try RsyncArguments.bauen(.kopie, eingabe("/q", "  ")) }
        #expect(throws: RsyncArguments.Fehler.nichtAbsolut("~/x")) { try RsyncArguments.bauen(.kopie, eingabe("~/x", "/z")) }
        #expect(throws: RsyncArguments.Fehler.nichtAbsolut("host:/x")) { try RsyncArguments.bauen(.kopie, eingabe("/q", "host:/x")) }
    }
    @Test func internesIstAusgenommen() throws {
        let a = try RsyncArguments.bauen(.kopie, eingabe("/q", "/z", ["*.tmp"]))
        #expect(a.contains("--exclude=/.rbm-ziel") && a.contains("--exclude=/.rbm-papierkorb/") && a.contains("--exclude=*.tmp"))
        #expect(a.contains("--backup-dir=/z/.rbm-papierkorb/T"))
    }
}

@Suite struct AusnahmenTests {
    @Test func gueltigeUndLeereZeilen() throws {
        #expect(try Ausnahmen.lesen("a\n\n  b  \n") == ["a", "b"])
    }
    @Test func gefaehrlicheVorsilbenAbgelehnt() {
        for z in ["+ x", "- x", "!", "P x", "R x", "H x", "S x", ":x", "+", "-"] {
            #expect(throws: Ausnahmen.Fehler.ungueltig(z)) { try Ausnahmen.lesen(z) }
        }
    }
    @Test func muster() {
        #expect(Ausnahmen.istAusgenommen(name: ".DS_Store", muster: [".DS_Store"]))
        #expect(Ausnahmen.istAusgenommen(name: "x.tmp", muster: ["*.tmp"]))
        #expect(Ausnahmen.istAusgenommen(name: ".rbm-ziel", muster: []))
        #expect(!Ausnahmen.istAusgenommen(name: "a.txt", muster: ["*.tmp"]))
    }
}

@Suite struct ItemizeParserTests {
    private func p(_ z: String, _ art: RsyncInfo.Art = .rsync) -> VergleichsEintrag? {
        ItemizeParser.lesen(zeile: z, art: art, nummer: 0)
    }
    @Test func neuUndGeaendertBeideFormate() {
        #expect(p(">f+++++++++|12|a.txt")?.zustand == .neu)
        #expect(p(">f+++++++|12|a.txt", .openrsync)?.zustand == .neu)
        #expect(p(">f.s.......|2|ge.txt")?.zustand == .geaendert)
        #expect(p(">f.s.....|2|ge.txt", .openrsync)?.zustand == .geaendert)
        #expect(p(">f.s.......|2|ge.txt")?.groesse == 2)
    }
    @Test func ordnerUndLinks() {
        #expect(p("cd+++++++++|0|neu/")?.art == .ordner)
        #expect(p("cd+++++++++|0|neu/")?.pfad == "neu")
        #expect(p("cL+++++++++|6|lnk")?.art == .link)
    }
    @Test func nurEigenschaften() {
        #expect(p(".d..t......|0|ordner/")?.zustand == .nurEigenschaften)
        #expect(p(".f...p.....|1|datei")?.zustand == .nurEigenschaften)
    }
    @Test func loeschzeilenBeideFormate() {
        let a = p("*deleting  |0|alt/o.txt")
        #expect(a?.zustand == .nurImZiel && a?.pfad == "alt/o.txt" && a?.art == .datei)
        #expect(p("*deleting  |0|alt/")?.art == .ordner)
        #expect(p("*deleting alt/o.txt", .openrsync)?.pfad == "alt/o.txt")
        // führendes Leerzeichen im Namen darf nicht verschwinden
        #expect(p("*deleting  Leer.txt", .openrsync)?.pfad == " Leer.txt")
        #expect(p("*deleting  | 0| Leer.txt")?.pfad == " Leer.txt")
    }
    @Test func sonderzeichenInNamen() {
        #expect(p(">f+++++++++|1|a\\#012b")?.pfad == "a\nb")
        #expect(p(">f+++++++++|1|a\\#134b")?.pfad == "a\\b")
        #expect(p(">f+++++++++|1|pfeil -> x")?.pfad == "pfeil -> x")
        #expect(p(">f+++++++++|1|a|b|c")?.pfad == "a|b|c")
        #expect(p(">f+++++++++|1| Leer ü.txt")?.pfad == " Leer ü.txt")
    }
    @Test func fremdeZeilenWerdenIgnoriert() {
        for z in ["Number of files: 3", "", "cannot delete non-empty directory: x",
                  "Deletions stopped due to --max-delete limit", "created directory /z",
                  "rsync error: some files/attrs were not transferred (code 23)", "IO error encountered -- skipping file deletion"] {
            #expect(p(z) == nil)
        }
    }
    @Test func zeilenTeilerTrenntAnCR() {
        var t = ZeilenTeiler()
        #expect(t.fuettern(Data("ab\ncd\r  1%".utf8)) == ["ab", "cd"])
        #expect(t.fuettern(Data("2\n".utf8)) == ["  1%2"])
        #expect(t.ende() == nil)
    }
}

@Suite struct NotbremseTests {
    let home = "/Users/tester"
    private func temp() throws -> URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("rbm-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    @Test func gesperrteZiele() {
        for z in ["/", "/Users/tester", "/Users/tester/Documents", "/users/TESTER", "/System/Volumes/Data/Users/tester",
                  "/usr/local", "/System/Library", "/Volumes/Backup", "/Volumes", "/Users", "/Applications", "/Library/x"] {
            #expect(Notbremse.istZielGesperrt(z, home: home), "\(z)")
        }
    }
    @Test func erlaubteZiele() {
        for z in ["/Volumes/Backup/Fotos", "/Users/tester/Documents/Backup", "/private/var/folders/x/T/rbm-1"] {
            #expect(!Notbremse.istZielGesperrt(z, home: home), "\(z)")
        }
    }
    @Test func symlinkAufHomeWirdErkannt() throws {
        let t = try temp()
        let h = t.appendingPathComponent("home"); try FileManager.default.createDirectory(at: h, withIntermediateDirectories: true)
        let l = t.appendingPathComponent("link"); try FileManager.default.createSymbolicLink(at: l, withDestinationURL: h)
        #expect(Notbremse.istZielGesperrt(l.path, home: h.path))
    }
    @Test func gleicheUndVerschachtelteOrdner() throws {
        let t = try temp(); let id = UUID()
        let q = t.appendingPathComponent("q"), z = t.appendingPathComponent("q/z")
        try FileManager.default.createDirectory(at: z, withIntermediateDirectories: true)
        try "x".write(to: q.appendingPathComponent("f"), atomically: true, encoding: .utf8)
        #expect(Notbremse.pruefeExakteKopie(quelle: q.path, ziel: q.path, ausnahmen: [], auftragsID: id, home: home).contains(.gleicherOrdner))
        #expect(Notbremse.pruefeExakteKopie(quelle: q.path, ziel: z.path, ausnahmen: [], auftragsID: id, home: home).contains(.ineinander))
        #expect(Notbremse.pruefeExakteKopie(quelle: z.path, ziel: q.path, ausnahmen: [], auftragsID: id, home: home).contains(.ineinander))
    }
    @Test func quelleLeerNachAusnahmen() throws {
        let t = try temp(); let id = UUID()
        let q = t.appendingPathComponent("q"), z = t.appendingPathComponent("z")
        try FileManager.default.createDirectory(at: q, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: z, withIntermediateDirectories: true)
        try "x".write(to: q.appendingPathComponent(".DS_Store"), atomically: true, encoding: .utf8)
        let v = Notbremse.pruefeExakteKopie(quelle: q.path, ziel: z.path, ausnahmen: [".DS_Store"], auftragsID: id, home: home)
        #expect(v.contains(.quelleLeer))
        let v2 = Notbremse.pruefeExakteKopie(quelle: q.path, ziel: z.path, ausnahmen: [], auftragsID: id, home: home)
        #expect(!v2.contains(.quelleLeer))
    }
    @Test func nichtLesbareUndUngueltigeQuelle() throws {
        let t = try temp()
        #expect(Notbremse.pruefeExakteKopie(quelle: "", ziel: t.path, ausnahmen: [], auftragsID: UUID(), home: home) == [.pfadUngueltig])
        #expect(Notbremse.pruefeExakteKopie(quelle: "relativ", ziel: t.path, ausnahmen: [], auftragsID: UUID(), home: home) == [.pfadUngueltig])
        #expect(Notbremse.pruefeExakteKopie(quelle: t.path + "/gibtesnicht", ziel: t.path, ausnahmen: [], auftragsID: UUID(), home: home).contains(.quelleNichtLesbar))
    }
    @Test func markierung() throws {
        let t = try temp(); let id = UUID()
        let q = t.appendingPathComponent("q"), z = t.appendingPathComponent("z")
        try FileManager.default.createDirectory(at: q, withIntermediateDirectories: true)
        try "x".write(to: q.appendingPathComponent("f"), atomically: true, encoding: .utf8)
        #expect(Notbremse.pruefeExakteKopie(quelle: q.path, ziel: z.path, ausnahmen: [], auftragsID: id, home: home).contains(.markierungFehlt))
        try Notbremse.markiere(ziel: z.path, auftragsID: id)
        #expect(Notbremse.pruefeExakteKopie(quelle: q.path, ziel: z.path, ausnahmen: [], auftragsID: id, home: home).isEmpty)
        // anderer Auftrag oder anderes Laufwerk mit gleichem Namen: keine passende Markierung
        #expect(Notbremse.pruefeExakteKopie(quelle: q.path, ziel: z.path, ausnahmen: [], auftragsID: UUID(), home: home).contains(.markierungFehlt))
    }
    @Test func tippenSchwelle() {
        #expect(!Notbremse.erfordertTippen(loeschungen: 0, zielEintraege: 10))
        #expect(!Notbremse.erfordertTippen(loeschungen: 5, zielEintraege: 10))
        #expect(Notbremse.erfordertTippen(loeschungen: 6, zielEintraege: 10))
        #expect(Notbremse.erfordertTippen(loeschungen: 10, zielEintraege: 10))
    }
    @Test func fingerabdruck() {
        let s = VergleichsSchluessel(auftragsID: UUID(), quelle: "/a", ziel: "/b", ausnahmen: ["x"], rsyncPfad: "/r", rsyncArt: .rsync, quelleVolume: "U1", zielVolume: "U2")
        let jetzt = Date()
        let stand = VergleichsStand(schluessel: s, zeitpunkt: jetzt, exitCode: 0, loeschPfade: ["x"])
        #expect(stand.istGueltig(fuer: s, jetzt: jetzt))
        var andere = s; andere.ausnahmen = []
        #expect(!stand.istGueltig(fuer: andere, jetzt: jetzt))
        var anderesLW = s; anderesLW.zielVolume = "U3"
        #expect(!stand.istGueltig(fuer: anderesLW, jetzt: jetzt))
        #expect(!stand.istGueltig(fuer: s, jetzt: jetzt.addingTimeInterval(16 * 60)))
        #expect(!VergleichsStand(schluessel: s, zeitpunkt: jetzt, exitCode: 23, loeschPfade: []).istGueltig(fuer: s, jetzt: jetzt))
    }
}

@Suite struct RsyncInfoTests {
    @Test func openrsyncErkennen() {
        #expect(RsyncInfo.art(fuerVersionsAusgabe: "openrsync: protocol version 29") == .openrsync)
        #expect(RsyncInfo.art(fuerVersionsAusgabe: "rsync  version 3.4.1  protocol version 32") == .rsync)
    }
    @Test func reihenfolgeMitgeliefertHomebrewSystem() {
        let paket = "/App/Contents/Resources/rsync"
        // Alles da: das mitgelieferte gewinnt.
        #expect(RsyncLocator.bevorzugterPfad(mitgeliefert: paket, existiert: { _ in true }, istRsync3: { _ in true }) == paket)
        // Ohne mitgeliefertes: Homebrew, wenn es rsync 3.x ist.
        #expect(RsyncLocator.bevorzugterPfad(mitgeliefert: nil, existiert: { _ in true }, istRsync3: { _ in true }) == "/opt/homebrew/bin/rsync")
        // Mitgeliefertes nicht ausführbar: Homebrew.
        #expect(RsyncLocator.bevorzugterPfad(mitgeliefert: paket, existiert: { $0 != paket }, istRsync3: { _ in true }) == "/opt/homebrew/bin/rsync")
        // Homebrew-Ort mit altem rsync wird übersprungen.
        #expect(RsyncLocator.bevorzugterPfad(mitgeliefert: nil, existiert: { _ in true }, istRsync3: { _ in false }) == "/usr/bin/rsync")
        #expect(RsyncLocator.bevorzugterPfad(mitgeliefert: nil, existiert: { $0 == "/usr/bin/rsync" }, istRsync3: { _ in false }) == "/usr/bin/rsync")
        #expect(RsyncLocator.bevorzugterPfad(mitgeliefert: nil, existiert: { _ in false }, istRsync3: { _ in true }) == nil)
    }
}

@MainActor @Suite struct AuftragsSpeicherTests {
    private func tempDatei() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("rbm-\(UUID().uuidString)/auftraege.json")
    }
    @Test func speichernUndLaden() {
        let url = tempDatei()
        let s = AuftragsSpeicher(datei: url)
        var a = s.neuerAuftrag(name: "Test")
        a.quelle = "/q"
        s.auftraege[0] = a
        let s2 = AuftragsSpeicher(datei: url)
        #expect(s2.auftraege.count == 1 && s2.auftraege[0].quelle == "/q")
        s2.loeschen(a.id)
        #expect(AuftragsSpeicher(datei: url).auftraege.isEmpty)
    }
    @Test func auftraegeAus010LadenWeiter() throws {
        let url = tempDatei()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let alt = #"[{"id":"E621E1F8-C36C-495A-93FC-0C247A3E6E5F","name":"Alt","quelle":"/q","ziel":"/z"}]"#
        try alt.write(to: url, atomically: true, encoding: .utf8)
        let s = AuftragsSpeicher(datei: url)
        #expect(s.auftraege.count == 1)
        #expect(s.auftraege[0].name == "Alt")
        #expect(s.auftraege[0].ausnahmen == Ausnahmen.standardText)
    }
    @Test func kaputteDateiWirdGesichertUndNichtUeberschrieben() throws {
        let url = tempDatei()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "kaputt".write(to: url, atomically: true, encoding: .utf8)
        let s = AuftragsSpeicher(datei: url)
        _ = s.neuerAuftrag(name: "Neu")
        #expect(try String(contentsOf: url, encoding: .utf8) == "kaputt")
        #expect(FileManager.default.fileExists(atPath: url.appendingPathExtension("bak").path))
    }
}

@Suite struct NotbremseNachPruefungTests {
    private func temp() throws -> URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("rbm-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    @Test func zaehlungZiehtAusnahmenInDerTiefeAbUndFolgtKeinenLinks() throws {
        let t = try temp(), fm = FileManager.default
        let z = t.appendingPathComponent("z"), fremd = t.appendingPathComponent("fremd")
        try fm.createDirectory(at: z.appendingPathComponent("a/Caches"), withIntermediateDirectories: true)
        try fm.createDirectory(at: fremd, withIntermediateDirectories: true)
        for i in 0..<5 { try "x".write(to: fremd.appendingPathComponent("f\(i)"), atomically: true, encoding: .utf8) }
        try "x".write(to: z.appendingPathComponent("a/Caches/c1"), atomically: true, encoding: .utf8)
        try "x".write(to: z.appendingPathComponent("a/.DS_Store"), atomically: true, encoding: .utf8)
        try "x".write(to: z.appendingPathComponent("a/echt.txt"), atomically: true, encoding: .utf8)
        try fm.createSymbolicLink(at: z.appendingPathComponent("link"), withDestinationURL: fremd)
        // Zählt: a, a/echt.txt, link = 3 (Caches, c1, .DS_Store ausgenommen; Link nicht gefolgt)
        #expect(Notbremse.zaehleZielEintraege(ziel: z.path, ausnahmen: ["Caches", ".DS_Store"]) == 3)
    }
    @Test func weitereGesperrteZiele() {
        for z in ["/var", "/private", "/tmp", "/opt/homebrew", "/Users/Shared", "/Users/anderer", "/Users/anderer/Documents"] {
            #expect(Notbremse.istZielGesperrt(z, home: "/Users/tester"), "\(z)")
        }
    }
    @Test func kopiePruefung() throws {
        let t = try temp()
        let z = t.appendingPathComponent("q/z")
        try FileManager.default.createDirectory(at: z, withIntermediateDirectories: true)
        #expect(Notbremse.pruefeKopie(quelle: t.appendingPathComponent("q").path, ziel: z.path) == [.ineinander])
        #expect(Notbremse.pruefeKopie(quelle: z.path, ziel: z.path) == [.gleicherOrdner])
        #expect(Notbremse.pruefeKopie(quelle: "", ziel: z.path) == [.pfadUngueltig])
        #expect(Notbremse.pruefeKopie(quelle: z.path, ziel: t.appendingPathComponent("anders").path).isEmpty)
    }
    @Test func andererAuftragMachtVergleichUngueltig() {
        let a = VergleichsSchluessel(auftragsID: UUID(), quelle: "/a", ziel: "/b", ausnahmen: [], rsyncPfad: "/r", rsyncArt: .rsync, quelleVolume: nil, zielVolume: nil)
        var b = a; b.auftragsID = UUID()
        let stand = VergleichsStand(schluessel: a, zeitpunkt: Date(), exitCode: 0, loeschPfade: [])
        #expect(stand.istGueltig(fuer: a))
        #expect(!stand.istGueltig(fuer: b))
    }
    @Test func keinPartialImmer() throws {
        for m in [RsyncArguments.Modus.vergleich, .kopie, .exakteKopie(maxLoeschungen: 1)] {
            let a = try RsyncArguments.bauen(m, .init(quelle: "/q", ziel: "/z", ausnahmen: [], papierkorbStempel: "T"))
            #expect(!a.contains { $0.hasPrefix("--partial") })
        }
    }
}

@Suite struct AusnahmenMusterMitSchraegstrich {
    @Test func letzterTeilWirdGeprueft() {
        #expect(Ausnahmen.istAusgenommen(name: "build", muster: ["Projekt/build"]))
        #expect(!Ausnahmen.istAusgenommen(name: "src", muster: ["Projekt/build"]))
    }
}
