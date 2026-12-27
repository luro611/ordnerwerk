import Testing
import Foundation
@testable import Ordnerwerk

@Suite struct KomprimierenTests {
    @Test("Netzlaufwerk ohne RENAME_EXCL (SMB): umbenennen gelingt trotzdem und überschreibt nie")
    func umbenennenOhneExklusiv() throws {
        let o = FileManager.default.temporaryDirectory.appendingPathComponent("ow-smb-\(UUID().uuidString)").path
        try FileManager.default.createDirectory(atPath: o, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: o) }
        let ohne: (String, String) -> Int32 = { _, _ in errno = ENOTSUP; return -1 }
        FileManager.default.createFile(atPath: o + "/a", contents: Data("neu".utf8))
        FileManager.default.createFile(atPath: o + "/belegt", contents: Data("alt".utf8))
        let gesperrt = Archive.umbenennen(o + "/a", nach: o + "/belegt", exklusiv: ohne)
        let grund = errno
        #expect(!gesperrt && grund == EEXIST)
        #expect(FileManager.default.contents(atPath: o + "/belegt") == Data("alt".utf8))
        #expect(Archive.umbenennen(o + "/a", nach: o + "/frei", exklusiv: ohne))
        #expect(FileManager.default.contents(atPath: o + "/frei") == Data("neu".utf8))
        // Lässt sich nicht nachsehen (hier: Ordner ohne Suchrecht), wird nicht umbenannt.
        try FileManager.default.createDirectory(atPath: o + "/zu", withIntermediateDirectories: true)
        chmod(o + "/zu", 0o600)
        defer { chmod(o + "/zu", 0o700) }
        #expect(!Archive.umbenennen(o + "/frei", nach: o + "/zu/x", exklusiv: ohne))
        let fehler = errno
        #expect(fehler == EACCES && FileManager.default.fileExists(atPath: o + "/frei"))
    }

    typealias K = Komprimieren

    final class Ort {
        let t: TempOrdner
        init() throws { t = try TempOrdner() }
        var s: K.ProtokollSpeicher { .init(ordner: t.url.appendingPathComponent("p-ablage")) }
        var korb: URL { t.url.appendingPathComponent("korb") }
        var papierkorb: K.Papierkorb {
            let k = korb
            return { u in
                try FileManager.default.createDirectory(at: k, withIntermediateDirectories: true)
                let z = k.appendingPathComponent(UUID().uuidString + "-" + u.lastPathComponent)
                try FileManager.default.moveItem(at: u, to: z)
                return z
            }
        }
        /// Ordner „fotos“ mit zwei Dateien und Mac-Hilfsdateien, leerer Ordner „ziel“.
        func aufbauen() throws {
            try t.ordner("fotos"); try t.ordner("fotos/unter"); try t.ordner("ziel")
            try t.datei("fotos/a.txt", daten: Data("hallo".utf8))
            try t.datei("fotos/unter/b.txt", daten: Data("welt".utf8))
            try t.datei("fotos/.DS_Store", daten: Data("x".utf8))
            try t.datei("fotos/._a.txt", daten: Data("x".utf8))
        }
    }

    private func packen(_ o: Ort, quellen: [String], windows: Bool, teil: Int64? = nil) throws -> (K.Vorschau, K.Bericht) {
        let v = K.vorschau(quellen: quellen, zielBasis: o.t.pfad("ziel"), fuerWindows: windows, teilGroesse: teil)
        let b = K.packen(v, bestaetigung: try #require(v.bestaetigen(angezeigteAnzahl: v.anzahl)), speicher: o.s, papierkorb: o.papierkorb)
        return (v, b)
    }
    private func inhalt(_ zip: String) throws -> Set<String> {
        Set(try Archive.lesen(archiv: zip).eintraege.map(\.pfad))
    }

    @Test func vorschauZaehltUndVeraendertNichts() throws {
        let o = try Ort(); try o.aufbauen()
        let v = K.vorschau(quellen: [o.t.pfad("fotos")], zielBasis: o.t.pfad("ziel"), fuerWindows: false, teilGroesse: nil)
        #expect(v.anzahl == 6); #expect(v.zielName == "fotos.zip"); #expect(v.konflikt == nil)   // Ordner, unter, a, b, .DS_Store, ._a
        let w = K.vorschau(quellen: [o.t.pfad("fotos")], zielBasis: o.t.pfad("ziel"), fuerWindows: true, teilGroesse: nil)
        #expect(w.anzahl == 4)
        #expect(try FileManager.default.contentsOfDirectory(atPath: o.t.pfad("ziel")).isEmpty)
        #expect(v.bestaetigen(angezeigteAnzahl: 6) != nil && v.bestaetigen(angezeigteAnzahl: 5) == nil)
    }

    @Test func konflikte() throws {
        let o = try Ort(); try o.aufbauen()
        #expect(K.vorschau(quellen: [], zielBasis: o.t.pfad("ziel"), fuerWindows: true, teilGroesse: nil).konflikt == .nichtsGewaehlt)
        #expect(K.vorschau(quellen: [o.t.pfad("nix")], zielBasis: o.t.pfad("ziel"), fuerWindows: true, teilGroesse: nil).konflikt == .quelleFehlt)
        #expect(K.vorschau(quellen: [o.t.pfad("fotos")], zielBasis: o.t.pfad("weg"), fuerWindows: true, teilGroesse: nil).konflikt == .zielFehlt)
        #expect(K.vorschau(quellen: [o.t.pfad("fotos")], zielBasis: o.t.pfad("fotos/unter"), fuerWindows: true, teilGroesse: nil).konflikt == .zielInQuelle)
        #expect(K.vorschau(quellen: [o.t.pfad("fotos")], zielBasis: o.t.pfad("ziel"), fuerWindows: true, teilGroesse: nil, freierPlatz: { _ in 10 }).konflikt == .zuWenigPlatz)
    }

    @Test func ohneZielLandetDasZipNebenDenDateien() throws {
        let o = try Ort(); try o.aufbauen()
        let v = K.vorschau(quellen: [o.t.pfad("fotos/a.txt"), o.t.pfad("fotos/unter")], zielBasis: nil, fuerWindows: true, teilGroesse: nil)
        #expect(v.konflikt == nil && v.zielBasis == o.t.pfad("fotos") && v.zielName == "Archiv.zip")
        let b = K.packen(v, bestaetigung: try #require(v.bestaetigen(angezeigteAnzahl: v.anzahl)), speicher: o.s, papierkorb: o.papierkorb)
        #expect(b.ausgang == .fertig && b.zielPfad == o.t.pfad("fotos/Archiv.zip"))
        #expect(K.vorschau(quellen: [o.t.pfad("fotos/a.txt"), o.t.pfad("fotos/unter/b.txt")], zielBasis: nil, fuerWindows: true, teilGroesse: nil).konflikt == .zielNoetig)
        chmod(o.t.pfad("fotos/unter"), 0o500)
        defer { chmod(o.t.pfad("fotos/unter"), 0o700) }
        #expect(K.vorschau(quellen: [o.t.pfad("fotos/unter/b.txt")], zielBasis: nil, fuerWindows: true, teilGroesse: nil).konflikt == .zielNichtBeschreibbar)
    }

    @Test func zipOhneMacHilfsdateienUndOriginaleBleiben() throws {
        let o = try Ort(); try o.aufbauen()
        let (_, b) = try packen(o, quellen: [o.t.pfad("fotos")], windows: true)
        #expect(b.ausgang == .fertig)
        let pfade = try inhalt(o.t.pfad("ziel/fotos.zip"))
        #expect(pfade == ["fotos", "fotos/a.txt", "fotos/unter", "fotos/unter/b.txt"])
        #expect(FileManager.default.fileExists(atPath: o.t.pfad("fotos/.DS_Store")))
        #expect(try FileManager.default.contentsOfDirectory(atPath: o.t.pfad("ziel")) == ["fotos.zip"])   // keine Arbeitsreste
    }

    @Test func mehrereQuellenUndFreierName() throws {
        let o = try Ort(); try o.aufbauen()
        try o.t.datei("lose.txt", daten: Data("l".utf8))
        let (v, b) = try packen(o, quellen: [o.t.pfad("fotos"), o.t.pfad("lose.txt")], windows: true)
        #expect(v.zielName == "Archiv.zip" && b.ausgang == .fertig)
        #expect(try inhalt(o.t.pfad("ziel/Archiv.zip")).contains("lose.txt"))
        let (v2, b2) = try packen(o, quellen: [o.t.pfad("fotos"), o.t.pfad("lose.txt")], windows: true)
        #expect(v2.zielName == "Archiv 2.zip" && b2.ausgang == .fertig)
        #expect(FileManager.default.fileExists(atPath: o.t.pfad("ziel/Archiv.zip")))
    }

    @Test func zerlegenInTeileUndZusammenfuegen() throws {
        let o = try Ort(); try o.t.ordner("ziel")
        let d = Data((0..<600_000).map { _ in UInt8.random(in: 0...255) })   // nicht packbar
        try o.t.datei("gross.bin", daten: d)
        let (_, b) = try packen(o, quellen: [o.t.pfad("gross.bin")], windows: true, teil: 200_000)
        #expect(b.hinweise == []); #expect(b.ausgang == .fertig); #expect(b.protokoll?.istOrdner == true)
        let ordner = b.zielPfad
        #expect(ordner.hasSuffix("gross.bin.zip (geteilt)"))
        let namen = try FileManager.default.contentsOfDirectory(atPath: ordner).sorted()
        #expect(namen.contains { $0.hasSuffix(".part001") } && namen.contains { $0.hasSuffix(".teile.json") })
        #expect(try FileManager.default.contentsOfDirectory(atPath: o.t.pfad("ziel")).filter { $0.hasPrefix(".ordnerwerk-") }.isEmpty)
        // Teile wieder zusammenfügen ergibt ein lesbares ZIP.
        let satz = try Teilen.satzFinden(ausDatei: ordner + "/" + namen.first { $0.hasSuffix(".part001") }!)
        try o.t.ordner("aus")
        let fv = Teilen.fuegenVorschau(satz: satz, zielBasis: o.t.pfad("aus"))
        let fb = Teilen.zusammenfuegen(fv, bestaetigung: try #require(fv.bestaetigen(angezeigteAnzahl: fv.anzahl)), speicher: Teilen.ProtokollSpeicher(ordner: o.t.url.appendingPathComponent("tp")), papierkorb: o.papierkorb)
        #expect(fb.ausgang == .fertig)
        #expect(try inhalt(fb.zielPfad) == ["gross.bin"])
    }

    @Test func kleinesZipWirdNichtZerlegt() throws {
        let o = try Ort(); try o.aufbauen()
        let (_, b) = try packen(o, quellen: [o.t.pfad("fotos")], windows: true, teil: 50_000_000)
        #expect(b.ausgang == .fertig && b.nichtZerlegt && b.protokoll?.istOrdner == false)
    }

    @Test func abbruchHinterlaesstNichts() throws {
        let o = try Ort(); try o.aufbauen()
        let v = K.vorschau(quellen: [o.t.pfad("fotos")], zielBasis: o.t.pfad("ziel"), fuerWindows: true, teilGroesse: nil)
        let b = K.packen(v, bestaetigung: try #require(v.bestaetigen(angezeigteAnzahl: v.anzahl)), speicher: o.s, papierkorb: o.papierkorb, abbruch: { true })
        #expect(b.ausgang == .abgebrochen)
        #expect(try FileManager.default.contentsOfDirectory(atPath: o.t.pfad("ziel")).isEmpty)
    }

    @Test func rueckgaengigNurBeiUnveraendertemErgebnis() throws {
        let o = try Ort(); try o.aufbauen()
        let (_, b) = try packen(o, quellen: [o.t.pfad("fotos")], windows: true)
        let p = try #require(b.protokoll)
        #expect(K.rueckgaengig(p, speicher: o.s, papierkorb: o.papierkorb) == .zurueck)
        #expect(!FileManager.default.fileExists(atPath: p.ziel))
        #expect(K.rueckgaengig(try #require(o.s.alle().first), speicher: o.s, papierkorb: o.papierkorb) == .schonErledigt)
        let (_, b2) = try packen(o, quellen: [o.t.pfad("fotos")], windows: true)
        let p2 = try #require(b2.protokoll)
        try Data("geändert".utf8).write(to: URL(fileURLWithPath: p2.ziel))
        #expect(K.rueckgaengig(p2, speicher: o.s, papierkorb: o.papierkorb) == .geaendert)
        #expect(FileManager.default.fileExists(atPath: p2.ziel))
    }

    @Test(.enabled(if: Komprimieren.siebenZip() != nil)) func passwortZipIstVerschluesseltUndLaesstSichOeffnen() throws {
        let o = try Ort(); try o.aufbauen()
        let v = K.vorschau(quellen: [o.t.pfad("fotos")], zielBasis: o.t.pfad("ziel"), fuerWindows: true, teilGroesse: nil, mitPasswort: true)
        #expect(v.konflikt == nil && v.anzahl == 4)
        let b = K.packen(v, bestaetigung: try #require(v.bestaetigen(angezeigteAnzahl: v.anzahl)), speicher: o.s, papierkorb: o.papierkorb, passwort: "geheim 123")
        #expect(b.ausgang == .fertig)
        let sz = try #require(K.siebenZip())
        func lauf(_ args: [String], eingabe: String) throws -> (Int32, String) {
            let p = Process(); p.executableURL = URL(fileURLWithPath: sz); p.arguments = args
            let ein = Pipe(), aus = Pipe(); p.standardInput = ein; p.standardOutput = aus; p.standardError = FileHandle.nullDevice
            try p.run(); try ein.fileHandleForWriting.write(contentsOf: Data(eingabe.utf8)); try ein.fileHandleForWriting.close()
            let d = aus.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
            return (p.terminationStatus, String(decoding: d, as: UTF8.self))
        }
        let (_, liste) = try lauf(["l", "-slt", b.zielPfad], eingabe: "")
        #expect(liste.contains("Encrypted = +") && liste.contains("AES"))
        #expect(!liste.contains(".DS_Store"))
        #expect(try lauf(["t", "-pgeheim 123", b.zielPfad], eingabe: "").0 == 0)
        #expect(try lauf(["t", "-pfalsch", b.zielPfad], eingabe: "").0 != 0)
        // Der Klartext steht nicht im ZIP.
        #expect(try !Data(contentsOf: URL(fileURLWithPath: b.zielPfad)).contains(Data("hallo".utf8)))
    }

    @Test func passwortOhneSiebenZipOderMitVerschiedenenOrdnernIstKonflikt() throws {
        let o = try Ort(); try o.aufbauen(); try o.t.ordner("anderer"); try o.t.datei("anderer/x.txt", daten: Data("x".utf8))
        #expect(K.vorschau(quellen: [o.t.pfad("fotos")], zielBasis: o.t.pfad("ziel"), fuerWindows: true, teilGroesse: nil, mitPasswort: true, siebenZipPfad: nil).konflikt == .siebenZipFehlt)
        #expect(K.vorschau(quellen: [o.t.pfad("fotos"), o.t.pfad("anderer/x.txt")], zielBasis: o.t.pfad("ziel"), fuerWindows: true, teilGroesse: nil, mitPasswort: true, siebenZipPfad: "/x").konflikt == .verschiedeneOrdner)
    }

    @Test func macMuellErkennung() {
        #expect(K.istMacMuell(".DS_Store") && K.istMacMuell("._x") && K.istMacMuell("__MACOSX"))
        #expect(!K.istMacMuell("Datei.txt") && !K.istMacMuell(".gitignore"))
    }

    @Test func schreibenAnBeendetesProgrammBeendetDieAppNicht() throws {
        let p = Process(); let pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/true"); p.standardInput = pipe
        try p.run(); p.waitUntilExit()
        K.sendeUndSchliesse(Data(repeating: 65, count: 1000), an: pipe.fileHandleForWriting)   // ohne F_SETNOSIGPIPE: SIGPIPE
    }

    @Test func namenMitMinusUndMusterzeichenWerdenNichtZuOptionen() {
        let v = K.Vorschau(quellen: ["/x/-opt", "/x/b*"], zielBasis: "/z", zielName: "A.zip", fuerWindows: false, teilGroesse: nil,
                           mitPasswort: false, anzahl: 2, groesse: 0, konflikt: nil)
        #expect(K.argumente(v, zip: "/t/A.zip").contains("./-opt"))
        #expect(K.argumenteSiebenZip(v, zip: "/t/A.zip").contains("-spd"))
    }
}
