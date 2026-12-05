import Testing
import Foundation
@testable import Ordnerwerk

@Suite struct ZusammenfuehrenTests {
    typealias Z = Zusammenfuehren

    /// Test-Papierkorb: verschiebt in einen Temp-Ordner statt in den echten Papierkorb.
    final class FalscherKorb: @unchecked Sendable {
        let ziel: TempOrdner
        init() throws { ziel = try TempOrdner() }
        var papierkorb: Z.Papierkorb {
            { [korbURL = ziel.url] u in
                let neu = korbURL.appendingPathComponent(UUID().uuidString + "-" + u.lastPathComponent)
                try FileManager.default.moveItem(at: u, to: neu)
                return neu
            }
        }
    }

    private func inhalt(_ t: TempOrdner, _ p: String) -> String? {
        (try? String(contentsOfFile: t.pfad(p), encoding: .utf8))
    }
    private func lauf(_ t: TempOrdner, ziel: URL? = nil, _ o: Z.Optionen = .init(), korb: FalscherKorb? = nil,
                      speicher: TempOrdner? = nil) throws -> (Z.Vorschau, Z.Bericht, Z.ProtokollSpeicher) {
        let sp = Z.ProtokollSpeicher(ordner: try (speicher ?? TempOrdner()).url.appendingPathComponent("p"))
        let v = try Z.vorschau(wurzel: t.url, ziel: ziel, optionen: o, abbruch: { false })
        let k = try korb ?? FalscherKorb()
        let b = Z.ausfuehren(v, bestaetigung: try #require(v.bestaetigen(angezeigteAnzahl: v.zuege.count)), speicher: sp, papierkorb: k.papierkorb)
        return (v, b, sp)
    }

    @Test func verschachteltInBeliebigerTiefe() throws {
        let t = try TempOrdner()
        try t.datei("a/1.txt", "1"); try t.datei("a/b/c/d/2.txt", "2"); try t.datei("lose.txt", "L")
        let v = try Z.vorschau(wurzel: t.url, abbruch: { false })
        #expect(Set(v.zuege.map(\.nach)) == [t.pfad("1.txt"), t.pfad("2.txt")])
        #expect(v.umbenennungen == 0)
        // Die Vorschau verändert nichts.
        #expect(t.existiert("a/1.txt") && t.existiert("a/b/c/d/2.txt"))
        let (_, b, _) = try lauf(t)
        #expect(b.verschoben == 2)
        #expect(inhalt(t, "1.txt") == "1" && inhalt(t, "2.txt") == "2" && inhalt(t, "lose.txt") == "L")
    }

    @Test func konflikteWerdenUmbenanntNieUeberschrieben() throws {
        let t = try TempOrdner()
        try t.datei("a.txt", "WURZEL"); try t.datei("B.TXT", "ROOT-B")
        try t.datei("x/a.txt", "x"); try t.datei("y/a.txt", "y"); try t.datei("y/z/a.txt", "z")
        try t.datei("x/ohne", "o1"); try t.datei("y/ohne", "o2")
        try t.datei("x/b.txt", "klein")                       // Groß/Klein zählt als gleicher Name
        let (v, b, _) = try lauf(t)
        #expect(v.umbenennungen == 5)   // a 2, a 3, a 4, ohne 2, b 2
        #expect(b.verschoben == 6)
        #expect(inhalt(t, "a.txt") == "WURZEL")
        let inhalte = Set(["a 2.txt", "a 3.txt", "a 4.txt", "b 2.txt"].compactMap { inhalt(t, $0) })
        #expect(inhalte == ["x", "y", "z", "klein"])
        #expect(inhalt(t, "B.TXT") == "ROOT-B")
        #expect(inhalt(t, "ohne") != nil && inhalt(t, "ohne 2") != nil)
        #expect(Set([inhalt(t, "ohne"), inhalt(t, "ohne 2")]) == ["o1", "o2"])
    }

    @Test func ueberspringenLaesstKonfliktDateienLiegen() throws {
        let t = try TempOrdner()
        try t.datei("a.txt", "WURZEL"); try t.datei("x/a.txt", "x"); try t.datei("x/b.txt", "b")
        let (v, b, _) = try lauf(t, .init(regel: .ueberspringen))
        #expect(v.anzahl(.nameVorhanden) == 1)
        #expect(b.verschoben == 1)
        #expect(inhalt(t, "a.txt") == "WURZEL" && inhalt(t, "x/a.txt") == "x" && inhalt(t, "b.txt") == "b")
    }

    @Test func paketeVersteckteUndLinksBleibenUnberuehrt() throws {
        let t = try TempOrdner()
        try t.datei("sub/Prog.app/Contents/Info.plist", "p")
        try t.datei("sub/.versteckt", "v")
        try t.datei("sub/normal.txt", "n")
        try FileManager.default.createSymbolicLink(at: t.url.appendingPathComponent("sub/link"),
                                                   withDestinationURL: t.url.appendingPathComponent("sub/normal.txt"))
        let (v, b, _) = try lauf(t)
        #expect(b.verschoben == 1)
        #expect(v.anzahl(.paket) == 1 && v.anzahl(.symlink) == 1)
        #expect(t.existiert("normal.txt"))
        #expect(t.existiert("sub/Prog.app/Contents/Info.plist") && t.existiert("sub/.versteckt"))
        #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: t.pfad("sub/link"))) != nil)
        // Mit der Option werden versteckte Dateien mitgenommen, Paketinhalt weiter nicht.
        let t2 = try TempOrdner()
        try t2.datei("sub/Prog.app/Contents/Info.plist", "p"); try t2.datei("sub/.versteckt", "v")
        let (_, b2, _) = try lauf(t2, .init(versteckte: true))
        #expect(b2.verschoben == 1)
        #expect(t2.existiert(".versteckt") && t2.existiert("sub/Prog.app/Contents/Info.plist"))
    }

    @Test func anderesZielNimmtNurDateienAusUnterordnern() throws {
        let t = try TempOrdner(), z = try TempOrdner()
        try z.datei("a.txt", "ZIEL")
        try t.datei("lose.txt", "L"); try t.datei("x/a.txt", "x"); try t.datei("x/y/b.txt", "b")
        let (_, b, _) = try lauf(t, ziel: z.url)
        #expect(b.verschoben == 2)
        #expect(inhalt(z, "a.txt") == "ZIEL" && inhalt(z, "a 2.txt") == "x" && inhalt(z, "b.txt") == "b")
        #expect(t.existiert("lose.txt"))
    }

    @Test func zielInEinemUnterordnerLaesstDortLiegendesStehen() throws {
        let t = try TempOrdner()
        try t.datei("ziel/schon.txt", "s"); try t.datei("ziel/tief/x.txt", "x"); try t.datei("anderer/y.txt", "y")
        let (_, b, _) = try lauf(t, ziel: t.url.appendingPathComponent("ziel"))
        #expect(b.verschoben == 2)
        #expect(t.existiert("ziel/schon.txt") && t.existiert("ziel/x.txt") && t.existiert("ziel/y.txt"))
        #expect(t.existiert("ziel"), "Das Ziel selbst darf nie in den Papierkorb")
    }

    @Test func leereOrdnerNurInDenPapierkorbUndNieWurzelOderZiel() throws {
        let t = try TempOrdner()
        try t.datei("a/b/1.txt", "1"); try t.datei("a/b/.DS_Store", "x"); try t.datei("a/b/.DS_Store", "x")
        try t.ordner("leer"); try t.datei("voll/.versteckt", "bleibt"); try t.datei("voll/x.txt", "x")
        let korb = try FalscherKorb()
        let (v, b, _) = try lauf(t, korb: korb)
        #expect(v.unterordner.count == 4)
        // a/b hat nur noch .DS_Store, a nur noch b, leer ist leer → alle drei weg; voll behält .versteckt.
        #expect(!t.existiert("a") && !t.existiert("leer"))
        #expect(t.existiert("voll/.versteckt"))
        #expect(b.ordnerImPapierkorb == 3)
        #expect(t.existiert(""), "Der gewählte Ordner bleibt")
        #expect(t.existiert("1.txt"))
        // Im Papierkorb (hier: Ersatz) liegt der Inhalt weiter, nichts ist weg.
        let imKorb = try FileManager.default.contentsOfDirectory(atPath: korb.ziel.url.path)
        #expect(imKorb.count == 3)
    }

    @Test func ohneOptionBleibenLeereOrdnerStehen() throws {
        let t = try TempOrdner()
        try t.datei("a/1.txt", "1")
        let (_, b, _) = try lauf(t, .init(leereOrdnerInPapierkorb: false))
        #expect(t.existiert("a"))
        #expect(b.ordnerImPapierkorb == 0)
    }

    @Test func ohneBestaetigungKeinObjektUndNichtsPassiert() throws {
        let t = try TempOrdner()
        try t.datei("a/1.txt", "1")
        let v = try Z.vorschau(wurzel: t.url, abbruch: { false })
        #expect(v.bestaetigen(angezeigteAnzahl: 0) == nil)
        #expect(v.bestaetigen(angezeigteAnzahl: 5) == nil)
        #expect(v.bestaetigen(angezeigteAnzahl: 1) != nil)
        let leer = try TempOrdner()
        let v2 = try Z.vorschau(wurzel: leer.url, abbruch: { false })
        #expect(v2.zuege.isEmpty && v2.bestaetigen(angezeigteAnzahl: 0) == nil)
        #expect(t.existiert("a/1.txt"))
    }

    @Test func geaenderteOderBelegteDateienWerdenVorDemVerschiebenAbgefangen() throws {
        let t = try TempOrdner()
        try t.datei("a/1.txt", "1"); try t.datei("a/2.txt", "2"); try t.datei("a/3.txt", "3")
        let v = try Z.vorschau(wurzel: t.url, abbruch: { false })
        try t.datei("a/1.txt", "verändert!")                  // Größe anders
        try t.datei("2.txt", "inzwischen belegt")             // Ziel inzwischen vergeben
        let sp = Z.ProtokollSpeicher(ordner: try TempOrdner().url)
        let b = Z.ausfuehren(v, bestaetigung: try #require(v.bestaetigen(angezeigteAnzahl: 3)), speicher: sp, papierkorb: try FalscherKorb().papierkorb)
        #expect(b.verschoben == 1)
        #expect(Set(b.uebersprungen.map(\.grund)) == [.geaendert, .nameVorhanden])
        #expect(inhalt(t, "2.txt") == "inzwischen belegt" && inhalt(t, "a/2.txt") == "2")
        #expect(inhalt(t, "a/1.txt") == "verändert!")
        #expect(t.existiert("a"), "Nicht leer, bleibt")
    }

    @Test func rueckgaengigStelltDateienUndOrdnerWiederHer() throws {
        let t = try TempOrdner()
        try t.datei("a/b/1.txt", "1"); try t.datei("x/1.txt", "x1"); try t.datei("a/2.txt", "2"); try t.ordner("leer")
        let korb = try FalscherKorb()      // muss bis zum Rückgängig leben, sonst ist der „Papierkorb“ weg
        defer { withExtendedLifetime(korb) {} }
        let (_, b, sp) = try lauf(t, korb: korb)
        #expect(!t.existiert("a") && !t.existiert("x"))
        let p = try #require(sp.alle().first)
        #expect(p.zuege.count == 3 && p.rueckgaengigAm == nil)
        #expect(p.id == b.protokoll.id && p.zuege == b.protokoll.zuege && p.ordner == b.protokoll.ordner)
        let r = Z.rueckgaengig(p, speicher: sp)
        #expect(r.zurueck == 3 && r.uebersprungen.isEmpty, "\(r)")
        #expect(r.ordnerZurueck == 4, "\(r) \(p.ordner)")
        #expect(inhalt(t, "a/b/1.txt") == "1" && inhalt(t, "x/1.txt") == "x1" && inhalt(t, "a/2.txt") == "2")
        #expect(t.existiert("leer"))
        #expect(!t.existiert("1.txt") && !t.existiert("1 2.txt") && !t.existiert("2.txt"))
        // Zweimal geht nicht: Das Protokoll ist abgehakt.
        let abgehakt = try #require(sp.alle().first)
        #expect(abgehakt.rueckgaengigAm != nil)
        #expect(Z.rueckgaengig(abgehakt, speicher: sp).zurueck == 0)
    }

    @Test func rueckgaengigBleibtWiederholbarWennPlatzBelegt() throws {
        let t = try TempOrdner()
        try t.datei("a/1.txt", "1"); try t.datei("a/3.txt", "3")
        let (_, _, sp) = try lauf(t, .init(leereOrdnerInPapierkorb: false))
        try t.datei("a/3.txt", "Besetzer")
        let r1 = Z.rueckgaengig(try #require(sp.alle().first), speicher: sp)
        #expect(r1.zurueck == 1 && r1.uebersprungen.map(\.grund) == [.nameVorhanden])
        let rest = try #require(sp.alle().first)
        #expect(rest.rueckgaengigAm == nil && rest.zuege.count == 1)
        try FileManager.default.removeItem(atPath: t.pfad("a/3.txt"))
        let r2 = Z.rueckgaengig(rest, speicher: sp)
        #expect(r2.zurueck == 1)
        #expect(inhalt(t, "a/3.txt") == "3")
        #expect(try #require(sp.alle().first).rueckgaengigAm != nil)
    }

    @Test func rueckgaengigLaesstGeaenderteFehlendeUndBelegteStehen() throws {
        let t = try TempOrdner()
        try t.datei("a/1.txt", "1"); try t.datei("a/2.txt", "2"); try t.datei("a/3.txt", "3"); try t.datei("a/4.txt", "4")
        let (_, _, sp) = try lauf(t, .init(leereOrdnerInPapierkorb: false))
        try t.datei("1.txt", "inzwischen geändert")                 // geändert
        try FileManager.default.removeItem(atPath: t.pfad("2.txt")) // weg
        try t.datei("a/3.txt", "neuer Besetzer")                    // alter Platz belegt
        let r = Z.rueckgaengig(try #require(sp.alle().first), speicher: sp)
        #expect(r.zurueck == 1)
        #expect(Set(r.uebersprungen.map(\.grund)) == [.geaendert, .fehlt, .nameVorhanden])
        #expect(inhalt(t, "a/4.txt") == "4" && inhalt(t, "1.txt") == "inzwischen geändert")
        #expect(inhalt(t, "a/3.txt") == "neuer Besetzer" && inhalt(t, "3.txt") == "3")
    }

    @Test func protokollIstJSONImDatenordner() throws {
        let t = try TempOrdner()
        try t.datei("a/1.txt", "1")
        let (_, b, sp) = try lauf(t)
        let datei = sp.ordner.appendingPathComponent("\(b.protokoll.id.uuidString).json")
        let obj = try JSONSerialization.jsonObject(with: Data(contentsOf: datei)) as! [String: Any]
        #expect((obj["zuege"] as! [Any]).count == 1)
        #expect(obj["wurzel"] as? String == t.url.path)
    }

    @Test func ungueltigeOrdnerWerdenAbgelehnt() throws {
        let t = try TempOrdner()
        try t.datei("datei.txt", "x")
        #expect(throws: Z.Fehler.ordnerUngueltig) { _ = try Z.vorschau(wurzel: URL(fileURLWithPath: "/"), abbruch: { false }) }
        #expect(throws: Z.Fehler.ordnerUngueltig) { _ = try Z.vorschau(wurzel: t.url.appendingPathComponent("datei.txt"), abbruch: { false }) }
        #expect(throws: Z.Fehler.zielUngueltig) {
            _ = try Z.vorschau(wurzel: t.url, ziel: t.url.appendingPathComponent("gibtesnicht"), abbruch: { false })
        }
    }

    @Test func freierNameZaehltHoch() {
        #expect(Z.freierName("a.txt", belegt: []) == "a 2.txt")
        #expect(Z.freierName("a.txt", belegt: ["a 2.txt"]) == "a 3.txt")
        #expect(Z.freierName("README", belegt: []) == "README 2")
        #expect(Z.freierName("x.tar.gz", belegt: []) == "x.tar 2.gz")
    }

    @Test func anderesVolumeWirdNichtVerschoben() throws {
        // Echtes zweites Volume per Disk-Image; ohne hdiutil (z. B. Sandbox) wird der Test übersprungen.
        let t = try TempOrdner()
        let dmg = t.url.appendingPathComponent("v.dmg").path
        let mount = t.url.appendingPathComponent("mnt")
        try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)
        func hdiutil(_ args: [String]) -> Bool {
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil"); p.arguments = args
            p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
            guard (try? p.run()) != nil else { return false }
            p.waitUntilExit(); return p.terminationStatus == 0
        }
        guard hdiutil(["create", "-size", "8m", "-fs", "HFS+", "-volname", "OWTest", dmg]),
              hdiutil(["attach", dmg, "-mountpoint", mount.path, "-nobrowse"]) else { return }
        defer { _ = hdiutil(["detach", mount.path, "-force"]) }
        try t.datei("sub/lokal.txt", "l")
        try "extern".write(toFile: mount.appendingPathComponent("sub-extern.txt").path, atomically: true, encoding: .utf8)
        try FileManager.default.createDirectory(at: mount.appendingPathComponent("tief"), withIntermediateDirectories: true)
        try "extern2".write(toFile: mount.appendingPathComponent("tief/e.txt").path, atomically: true, encoding: .utf8)
        // Ziel auf dem anderen Volume: nichts darf verschoben werden.
        let v = try Z.vorschau(wurzel: t.url, ziel: mount, abbruch: { false })
        #expect(v.zuege.isEmpty)
        #expect(v.anzahl(.anderesVolume) == 1)
        #expect(t.existiert("sub/lokal.txt"))
        // Wurzel auf dem anderen Volume, Ziel lokal: ebenso.
        let v2 = try Z.vorschau(wurzel: mount, ziel: t.url, abbruch: { false })
        #expect(v2.zuege.isEmpty && v2.anzahl(.anderesVolume) == 1)
    }

    @Test func vorschauMit20000DateienIstFlott() throws {
        let t = try TempOrdner()
        for a in 0..<40 {
            for b in 0..<500 {
                let ordner = t.url.appendingPathComponent("o\(a)/u\(b % 5)")
                if b < 5 { try FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true) }
                FileManager.default.createFile(atPath: ordner.appendingPathComponent("datei \(b).txt").path, contents: Data("x".utf8))
            }
        }
        let start = ContinuousClock.now
        let v = try Z.vorschau(wurzel: t.url, abbruch: { false })
        let dauer = start.duration(to: .now)
        #expect(v.zuege.count == 20_000)
        #expect(Set(v.zuege.map(\.nach)).count == 20_000, "Keine zwei Dateien mit demselben Zielnamen")
        #expect(dauer < .seconds(20), "Vorschau dauerte \(dauer)")
    }
}

@MainActor @Suite struct ZusammenfuehrenSteuerungTests {
    @Test func nichtsPassiertOhneNachfrageUndBestaetigung() async throws {
        let t = try TempOrdner(), d = try TempOrdner()
        try t.datei("a/1.txt", "1")
        let s = ZusammenfuehrenSteuerung(speicher: .init(ordner: d.url), papierkorb: try ZusammenfuehrenTests.FalscherKorb().papierkorb, sperreOrdner: d.url)
        s.waehleOrdner(t.url)
        s.bestaetigen()                         // ohne Vorschau und Nachfrage: wirkungslos
        s.nachfragen()
        s.bestaetigen()
        #expect(t.existiert("a/1.txt"))
        s.vorschauErstellen()
        while s.vorschau == nil { try await Task.sleep(for: .milliseconds(20)) }
        s.bestaetigen()                         // Vorschau da, aber nicht nachgefragt: wirkungslos
        try await Task.sleep(for: .milliseconds(100))
        #expect(t.existiert("a/1.txt") && s.bericht == nil)
        s.nachfragen()
        #expect(s.fragtNach)
        s.nachfrageVerwerfen()
        s.bestaetigen()                         // Nachfrage verworfen: wirkungslos
        try await Task.sleep(for: .milliseconds(100))
        #expect(t.existiert("a/1.txt") && s.bericht == nil)
        s.nachfragen(); s.bestaetigen()
        while s.bericht == nil { try await Task.sleep(for: .milliseconds(20)) }
        #expect(t.existiert("1.txt") && !t.existiert("a/1.txt"))
        #expect(s.letztes != nil)
        s.rueckgaengig()
        while s.rueckgaengigBericht == nil { try await Task.sleep(for: .milliseconds(20)) }
        #expect(t.existiert("a/1.txt") && !t.existiert("1.txt"))
        #expect(s.letztes == nil)
    }

    @Test func aenderungDerEinstellungenVerwirftDieVorschau() async throws {
        let t = try TempOrdner(), d = try TempOrdner()
        try t.datei("a/1.txt", "1")
        let s = ZusammenfuehrenSteuerung(speicher: .init(ordner: d.url), sperreOrdner: d.url)
        s.waehleOrdner(t.url)
        s.vorschauErstellen()
        while s.vorschau == nil { try await Task.sleep(for: .milliseconds(20)) }
        s.regel = .ueberspringen
        #expect(s.vorschau == nil)
    }
}
