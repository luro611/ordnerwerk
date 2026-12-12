import Testing
import Foundation
@testable import Ordnerwerk

/// 7z und RAR mit dem mitgelieferten 7-Zip. Die RAR-Testarchive sind von Hand gebaut (Format RAR5, unkomprimiert),
/// weil es kein freies Werkzeug zum Erzeugen gibt: a.txt und „sub/b c.txt“; mit Passwort „pw 1“; Link „raus“ nach
/// „../../x“; Datei unterhalb eines Links „l“ nach /tmp.
@Suite(.enabled(if: Komprimieren.siebenZip() != nil)) struct ArchiveSiebenZipTests {
    typealias A = Archive
    static let rarGut = "UmFyIRoHAQDFGjMyAwEAADe4TVEUAgIFBAWkgwLRMXK5AAEFYS50eHRoYWxsbwGPlcEaAgIEBASkgwJ835AHAAELc3ViL2IgYy50eHR3ZWx0GbI6NQMFAAA="
    static let rarPasswort = "UmFyIRoHAQDFGjMyAwEAAGsp4b5GAgMxEAQMpIMCsqxhjwABBWEudHh0MAEAAQ8AAQIDBAUGBwgJCgsMDQ4PEBESExQVFhcYGRobHB0eH+zuk5zCwA+6pRkDbE15S+pnX1B/qDsqRuThgF4Zsjo1AwUAAA=="
    static let rarBoese = "UmFyIRoHAQDFGjMyAwEAAHp5114gAgMMAAQA/8MCAAAAAAABBHJhdXMLBQEABy4uLy4uL3iOwgQiFAICAQQBpIMCgxbcjAABBWEudHh0eBmyOjUDBQAA"
    static let rarDurchLink = "UmFyIRoHAQDFGjMyAwEAAEfxTccaAgMJAAQA/8MCAAAAAAABAWwIBQEABC90bXD3u5MPFgICAQQBpIMCgxbcjAABB2wveC50eHR4GbI6NQMFAAA="

    private func ablegen(_ t: TempOrdner, _ name: String, _ b64: String) throws -> String {
        try t.datei(name, daten: Data(base64Encoded: b64)!)
        return t.pfad(name)
    }

    /// Packt den Ordner „quelle“ mit 7-Zip.
    private func packe7z(_ t: TempOrdner, _ name: String, passwort: String? = nil, namenVerschluesseln: Bool = false) throws -> String {
        try t.datei("quelle/a.txt", "hallo"); try t.datei("quelle/sub/b c.txt", "welt"); try t.datei("quelle/ü/[x].txt", "stern")
        symlink("a.txt", t.pfad("quelle/lnk"))
        let p = Process()
        p.executableURL = URL(fileURLWithPath: try #require(Komprimieren.siebenZip()))
        var a = ["a", "-snl", "-bso0", "-bsp0"]
        if passwort != nil { a.append("-p") }
        if namenVerschluesseln { a.append("-mhe=on") }
        p.arguments = a + [t.pfad(name), "."]
        p.currentDirectoryURL = URL(fileURLWithPath: t.pfad("quelle"))
        let ein = Pipe(); p.standardInput = ein; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        try p.run()
        Komprimieren.sendeUndSchliesse(Data(passwort.map { ($0 + "\n" + $0 + "\n").utf8 } ?? "".utf8), an: ein.fileHandleForWriting)
        p.waitUntilExit()
        #expect(p.terminationStatus == 0)
        return t.pfad(name)
    }

    private func entpacke(_ t: TempOrdner, _ archiv: String, passwort: String? = nil, auswahl: [String]? = nil,
                          lesePasswort: String? = nil) throws -> (A.Vorschau, A.Bericht?) {
        try? t.ordner("ziel")
        let i = try A.lesen(archiv: archiv, passwort: lesePasswort, abbruch: { false })
        let v = A.vorschau(inhalt: i, archiv: archiv, zielBasis: t.pfad("ziel"), auswahl: auswahl)
        guard let ok = v.bestaetigen(angezeigteAnzahl: v.anzahl) else { return (v, nil) }
        let s = A.ProtokollSpeicher(ordner: t.url.appendingPathComponent("p-ablage"))
        return (v, A.entpacken(v, bestaetigung: ok, speicher: s, passwort: passwort))
    }
    private func text(_ p: String) -> String? { try? String(contentsOfFile: p, encoding: .utf8) }
    private func imZiel(_ t: TempOrdner) -> [String] { (try? FileManager.default.contentsOfDirectory(atPath: t.pfad("ziel"))) ?? [] }

    @Test func siebenZipLesenUndEntpacken() throws {
        let t = try TempOrdner(); let a = try packe7z(t, "x.7z")
        let i = try A.lesen(archiv: a, abbruch: { false })
        #expect(!i.verschluesselt && i.abgelehnt == 0)
        #expect(A.ebene(i, pfad: "").map(\.name) == ["sub", "ü", "a.txt", "lnk"])
        #expect(i.eintraege.first { $0.pfad == "lnk" }?.istLink == true)
        let (v, b) = try entpacke(t, a)
        #expect(b?.ausgang == .fertig, Comment(rawValue: "\(b?.hinweise ?? [])"))
        #expect(text(v.zielPfad + "/sub/b c.txt") == "welt" && text(v.zielPfad + "/ü/[x].txt") == "stern")
        let (v2, b2) = try entpacke(t, a, auswahl: ["sub"])
        #expect(b2?.ausgang == .fertig && text(v2.zielPfad + "/sub/b c.txt") == "welt")
        #expect(!FileManager.default.fileExists(atPath: v2.zielPfad + "/a.txt"))
    }

    @Test func siebenZipMitPasswort() throws {
        let t = try TempOrdner(); let a = try packe7z(t, "x.7z", passwort: "pw 1")
        let i = try A.lesen(archiv: a, abbruch: { false })
        #expect(i.verschluesselt)
        let (_, falsch) = try entpacke(t, a, passwort: "nein")
        #expect(falsch?.ausgang == .fehler)
        let (_, ohne) = try entpacke(t, a)
        #expect(ohne?.ausgang == .fehler)
        #expect(imZiel(t).isEmpty)
        let (v, b) = try entpacke(t, a, passwort: "pw 1")
        #expect(b?.ausgang == .fertig && text(v.zielPfad + "/a.txt") == "hallo")
    }

    @Test func siebenZipMitVerschluesseltenNamen() throws {
        let t = try TempOrdner(); let a = try packe7z(t, "x.7z", passwort: "pw 1", namenVerschluesseln: true)
        #expect(throws: A.Fehler.passwortNoetig) { try A.lesen(archiv: a, abbruch: { false }) }
        #expect(throws: A.Fehler.passwortFalsch) { try A.lesen(archiv: a, passwort: "nein", abbruch: { false }) }
        let (v, b) = try entpacke(t, a, passwort: "pw 1", lesePasswort: "pw 1")
        #expect(v.verschluesselt && b?.ausgang == .fertig && text(v.zielPfad + "/a.txt") == "hallo")
    }

    @Test func rarLesenUndEntpacken() throws {
        let t = try TempOrdner(); let a = try ablegen(t, "x.rar", Self.rarGut)
        let (v, b) = try entpacke(t, a)
        #expect(v.anzahl == 2 && v.zielName == "x")
        #expect(b?.ausgang == .fertig && text(v.zielPfad + "/a.txt") == "hallo" && text(v.zielPfad + "/sub/b c.txt") == "welt")
    }

    @Test func rarMitPasswort() throws {
        let t = try TempOrdner(); let a = try ablegen(t, "x.rar", Self.rarPasswort)
        let (_, falsch) = try entpacke(t, a, passwort: "nein")
        #expect(falsch?.ausgang == .fehler && imZiel(t).isEmpty)
        let (v, b) = try entpacke(t, a, passwort: "pw 1")
        #expect(b?.ausgang == .fertig && text(v.zielPfad + "/a.txt") == "geheim hallo")
    }

    @Test func boeseLinksWerdenNichtEntpackt() throws {
        for b64 in [Self.rarBoese, Self.rarDurchLink] {
            let t = try TempOrdner(); let a = try ablegen(t, "x.rar", b64); try t.ordner("ziel")
            let (v, b) = try entpacke(t, a)
            #expect(v.konflikt == .unsicherePfade && b == nil)
            #expect(imZiel(t).isEmpty)
        }
    }

    @Test func ohneSiebenZipKlareMeldung() throws {
        let t = try TempOrdner(); let a = try ablegen(t, "x.rar", Self.rarGut)
        #expect(throws: A.Fehler.siebenZipFehlt) { try A.lesen(archiv: a, siebenZipPfad: nil, abbruch: { false }) }
    }

    @Test func kaputtesRarWirdAbgelehnt() throws {
        let t = try TempOrdner(); try t.datei("k.rar", "kein rar"); try t.datei("k.7z", "auch nicht")
        for n in ["k.rar", "k.7z"] { #expect(throws: A.Fehler.nichtLesbar) { try A.lesen(archiv: t.pfad(n), abbruch: { false }) } }
    }

    @Test func linkZieleWerdenStrengGeprueft() {
        #expect(A.linkBleibtDrin(pfad: "a/b", ziel: "c") && A.linkBleibtDrin(pfad: "a/b", ziel: "../c") && A.linkBleibtDrin(pfad: "l", ziel: "./x/y"))
        for (p, z) in [("a", "/etc"), ("a", "../x"), ("a/b", "../../x"), ("a/b", "c/../../.."), ("z", "y/..")] {
            #expect(!A.linkBleibtDrin(pfad: p, ziel: z), Comment(rawValue: p + " -> " + z))
        }
    }
}
