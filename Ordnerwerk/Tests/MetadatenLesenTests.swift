import Testing
import Foundation
import AppKit
@testable import Ordnerwerk

/// Testbilder entstehen zur Testzeit mit erfundenen Werten; die Metadaten schreibt ExifTool (nur hier im Test mit `-overwrite_original`).
enum MetadatenTestBilder {
    static func ordner() throws -> URL {
        let t = FileManager.default.temporaryDirectory.appendingPathComponent("meta-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: t, withIntermediateDirectories: true)
        return t
    }

    static func jpeg(_ u: URL) throws {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 16, pixelsHigh: 8, bitsPerSample: 8, samplesPerPixel: 3,
                                   hasAlpha: false, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        try rep.representation(using: .jpeg, properties: [:])!.write(to: u)
    }

    /// JPEG mit Tags (ExifTool-Argumente). Wirft, wenn ExifTool meldet, dass nichts geschrieben wurde.
    @discardableResult
    static func jpeg(_ u: URL, _ tags: [String]) throws -> URL {
        try jpeg(u)
        // Werte gehen über eine Argumentdatei (UTF-8, eine Zeile je Argument): `Process.arguments` wandelt Text in NFD um
        // (gemessen: „ü“ kommt als u + U+0308 an), das würde Latin-1 und den Vergleich verfälschen.
        let arg = u.deletingLastPathComponent().appendingPathComponent(".\(u.lastPathComponent).args")
        try (tags.joined(separator: "\n") + "\n").write(to: arg, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: arg) }
        guard case .success(let a) = ExifToolProzess.lauf(["-overwrite_original", "-@", arg.path, "--", u.path]) else {
            throw NSError(domain: "meta", code: 1)
        }
        guard a.stderr.isEmpty, String(decoding: a.stdout, as: UTF8.self).contains("1 image files updated") else {
            throw NSError(domain: "meta", code: 2, userInfo: [NSLocalizedDescriptionKey: a.stderr + String(decoding: a.stdout, as: UTF8.self)])
        }
        return u
    }

    static func lesen(_ u: URL) throws -> MetadatenAnsicht {
        let r = try MetadatenLeser.lesenSynchron([u]).get()
        return try #require(r.first)
    }
}

@Suite struct MetadatenLesenTests {
    @Test func liestFelderMitGruppenUndListen() throws {
        let t = try MetadatenTestBilder.ordner(); defer { try? FileManager.default.removeItem(at: t) }
        let u = try MetadatenTestBilder.jpeg(t.appendingPathComponent("a.jpg"), [
            "-Make=Testkamera A", "-Model=Test 1", "-LensModel=Testobjektiv 50 mm f/1,8", "-IPTC:CodedCharacterSet=UTF8",
            "-IPTC:Keywords+=eins", "-IPTC:Keywords+=zwei", "-XMP-dc:Subject+=eins", "-XMP-dc:Title=Müller"])
        let a = try MetadatenTestBilder.lesen(u)
        #expect(a.problem == nil)
        #expect(a.feld("EXIF:IFD0:Make")?.wert == "Testkamera A")
        #expect(a.feld("EXIF:IFD0:Make")?.quelle == .exif)
        #expect(a.feld("IPTC:Keywords")?.werte == ["eins", "zwei"])
        #expect(a.feld("XMP:XMP-dc:Title")?.wert == "Müller")
        #expect(a.wert(logisch: "lens") == "Testobjektiv 50 mm f/1,8")
        #expect(a.wert(logisch: "make") == "Testkamera A")
        #expect(a.felder.contains { $0.quelle == .file })
        // Warnungen und Fehler sind keine Felder.
        #expect(!a.felder.contains { $0.gruppe0 == "ExifTool" && ($0.name == "Warning" || $0.name == "Error") })
    }

    @Test func doppelteTagsBleibenErhalten() throws {
        let t = try MetadatenTestBilder.ordner(); defer { try? FileManager.default.removeItem(at: t) }
        let u = try MetadatenTestBilder.jpeg(t.appendingPathComponent("d.jpg"), ["-IFD0:Make=A", "-IFD1:Make=B"])
        let a = try MetadatenTestBilder.lesen(u)
        let makes = a.felder.filter { $0.name == "Make" && $0.quelle == .exif }
        #expect(makes.count == 2)
        #expect(Set(makes.map(\.wert)) == ["A", "B"])
        #expect(makes.allSatisfy { $0.merker.contains(.duplicate) })
        #expect(makes.contains { $0.kopie == "Copy1" })
    }

    @Test func kaputteDateiIstNichtLesbarMitMeldung() throws {
        let t = try MetadatenTestBilder.ordner(); defer { try? FileManager.default.removeItem(at: t) }
        let u = t.appendingPathComponent("z.jpg")
        try Data((0..<3000).map { _ in UInt8.random(in: 0...255) }.map { $0 == 0xFF ? 0x00 : $0 }).write(to: u)
        let a = try MetadatenTestBilder.lesen(u)
        guard case .exifTool(let m)? = a.problem else { Issue.record("kein Problem gemeldet"); return }
        #expect(!m.isEmpty)
    }

    @Test func ordnerFehlendeDateiUndReihenfolge() throws {
        let t = try MetadatenTestBilder.ordner(); defer { try? FileManager.default.removeItem(at: t) }
        let g = try MetadatenTestBilder.jpeg(t.appendingPathComponent("g.jpg"), ["-Make=Eins"])
        let h = try MetadatenTestBilder.jpeg(t.appendingPathComponent("h.jpg"), ["-Make=Zwei"])
        let sub = t.appendingPathComponent("ordner"); try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        let r = try MetadatenLeser.lesenSynchron([h, sub, t.appendingPathComponent("weg.jpg"), g]).get()
        #expect(r.count == 4)
        #expect(r[0].wert(logisch: "make") == "Zwei")
        #expect(r[1].problem == .ordner)
        #expect(r[2].problem == .fehlt)
        #expect(r[3].wert(logisch: "make") == "Eins")
    }

    @Test func dateinameMitBindestrichUndSonderzeichen() throws {
        let t = try MetadatenTestBilder.ordner(); defer { try? FileManager.default.removeItem(at: t) }
        // Pfad beginnt mit „-“ (kein Optionstext) und ist NFD mit Leerzeichen.
        let name = "-Bi\u{0308}ld 1 (Ä).jpg"
        let u = try MetadatenTestBilder.jpeg(t.appendingPathComponent(name), ["-Make=Sonder"])
        #expect(try MetadatenTestBilder.lesen(u).wert(logisch: "make") == "Sonder")
        // Auch relativ „-x.jpg“ im Befehl: die Argumente haben „--“ vor den Pfaden.
        let a = MetadatenLesen.argumente(pfade: ["-x.jpg"], roh: false)
        #expect(a.firstIndex(of: "--")! < a.firstIndex(of: "-x.jpg")!)
    }

    @Test func latin1IIMOhneZeichensatzIstMarkiert() throws {
        let t = try MetadatenTestBilder.ordner(); defer { try? FileManager.default.removeItem(at: t) }
        let u = try MetadatenTestBilder.jpeg(t.appendingPathComponent("l.jpg"), ["-charset", "iptc=Latin1", "-IPTC:ObjectName=Müller"])
        let a = try MetadatenTestBilder.lesen(u)
        #expect(a.feld("IPTC:CodedCharacterSet") == nil)
        #expect(a.feld("IPTC:ObjectName")?.merker.contains(.charsetGuessed) == true)
        // Mit Angabe: keine Marke.
        let u2 = try MetadatenTestBilder.jpeg(t.appendingPathComponent("u.jpg"), ["-IPTC:CodedCharacterSet=UTF8", "-IPTC:ObjectName=Müller"])
        #expect(try MetadatenTestBilder.lesen(u2).feld("IPTC:ObjectName")?.merker.contains(.charsetGuessed) == false)
    }

    @Test func warnungenKommenAnUndSindGetrennt() throws {
        let t = try MetadatenTestBilder.ordner(); defer { try? FileManager.default.removeItem(at: t) }
        _ = t
        // Warnung und Fehler von ExifTool sind keine Felder: Warnung → Hinweiszeile, Fehler → „nicht lesbar“.
        let w = MetadatenLesen.ansicht(pfad: "x", objekt: ["SourceFile": "x", "ExifTool:Warning": ["Eins", "Zwei"], "EXIF:IFD0:Make": "A"])
        #expect(w.problem == nil)
        #expect(w.warnungen == ["Eins", "Zwei"])
        #expect(w.felder.map(\.name) == ["Make"])
        let f = MetadatenLesen.ansicht(pfad: "x", objekt: ["SourceFile": "x", "ExifTool:Error": "File format error"])
        #expect(f.problem == .exifTool("File format error"))
        #expect(f.felder.isEmpty)
    }

    @Test func werteSindTextMitSichtbarenSteuerzeichen() throws {
        let t = try MetadatenTestBilder.ordner(); defer { try? FileManager.default.removeItem(at: t) }
        _ = t
        // Aus echter Datei: <, Markdown und Zeilenumbruch bleiben Text.
        let u = try MetadatenTestBilder.jpeg(t.appendingPathComponent("s.jpg"), ["-XMP-dc:Description=<b>fett</b> [Link](http://x.de) & mehr"])
        let echt = try #require(try MetadatenTestBilder.lesen(u).feld("XMP:XMP-dc:Description"))
        #expect(echt.wert == "<b>fett</b> [Link](http://x.de) & mehr")
        // Steuerzeichen schreibt ExifTool nicht; darum die Auswertung mit künstlicher Ausgabe prüfen.
        let a = MetadatenLesen.ansicht(pfad: "x", objekt: ["XMP:XMP-dc:Description": "a\u{1}b\u{202E}c\nd", "SourceFile": "x"])
        let f = try #require(a.feld("XMP:XMP-dc:Description"))
        #expect(f.wert == "a\u{2401}b\u{FFFD}c\nd")
    }

    @Test func sichtbarMachen() {
        #expect(MetadatenText.sichtbar("a\u{0}b") == "a\u{2400}b")
        #expect(MetadatenText.sichtbar("a\u{7F}") == "a\u{2421}")
        #expect(MetadatenText.sichtbar("a\u{202E}b") == "a\u{FFFD}b")
        #expect(MetadatenText.sichtbar("a\tb\nc") == "a\tb\nc")
        #expect(MetadatenText.sichtbar("Müller 🙂") == "Müller 🙂")
    }

    @Test func datenschutzMarkenFuerGPSUndSeriennummer() throws {
        let t = try MetadatenTestBilder.ordner(); defer { try? FileManager.default.removeItem(at: t) }
        let u = try MetadatenTestBilder.jpeg(t.appendingPathComponent("p.jpg"), [
            "-GPSLatitude=10", "-GPSLatitudeRef=N", "-GPSLongitude=20", "-GPSLongitudeRef=E", "-SerialNumber=TEST123", "-Artist=Muster"])
        let a = try MetadatenTestBilder.lesen(u)
        #expect(a.hatGPS)
        #expect(a.hatGeraeteKennung)
        #expect(a.felder.first { $0.name == "SerialNumber" }?.datenschutz.contains(.deviceID) == true)
        #expect(a.felder.first { $0.name == "GPSLatitude" && $0.quelle == .exif }?.datenschutz.contains(.location) == true)
        #expect(a.felder.first { $0.name == "Artist" }?.datenschutz.contains(.person) == true)
        // Ohne diese Felder keine Hinweise.
        let u2 = try MetadatenTestBilder.jpeg(t.appendingPathComponent("q.jpg"), ["-Make=Nur"])
        let b = try MetadatenTestBilder.lesen(u2)
        #expect(!b.hatGPS && !b.hatGeraeteKennung)
    }

    @Test func unstimmigkeitenZwischenIPTCUndXMP() throws {
        let t = try MetadatenTestBilder.ordner(); defer { try? FileManager.default.removeItem(at: t) }
        let u = try MetadatenTestBilder.jpeg(t.appendingPathComponent("u.jpg"), [
            "-IPTC:CodedCharacterSet=UTF8", "-IPTC:ObjectName=Titel A", "-XMP-dc:Title=Titel B",
            "-IPTC:Keywords+=x", "-IPTC:Keywords+=y", "-XMP-dc:Subject+=y", "-XMP-dc:Subject+=x",   // gleiche Menge, andere Reihenfolge
            "-IPTC:City=Ort", "-XMP-photoshop:City=Ort"])
        let a = try MetadatenTestBilder.lesen(u)
        #expect(a.unstimmigkeiten.map(\.logisch) == ["title"])
        let e = try #require(a.unstimmigkeiten.first).eintraege
        #expect(Set(e.map(\.wert)) == ["Titel A", "Titel B"])
        #expect(Set(e.map(\.quelle)) == [.iptc, .xmp])
    }

    @Test func mehrereDateienGemeinsameFelder() throws {
        let t = try MetadatenTestBilder.ordner(); defer { try? FileManager.default.removeItem(at: t) }
        let a = try MetadatenTestBilder.jpeg(t.appendingPathComponent("1.jpg"), ["-Make=Gleich", "-Model=A", "-Artist=Nur eins"])
        let b = try MetadatenTestBilder.jpeg(t.appendingPathComponent("2.jpg"), ["-Make=Gleich", "-Model=B"])
        let r = try MetadatenLeser.lesenSynchron([a, b]).get()
        let g = MetadatenGemeinsam.bilden(r)
        func f(_ k: String) -> MetadatenGemeinsamesFeld? { g.first { $0.schluessel == k } }
        #expect(f("EXIF:IFD0:Make")?.wert == "Gleich")
        #expect(f("EXIF:IFD0:Make")?.verschieden == false)
        #expect(f("EXIF:IFD0:Model")?.verschieden == true)
        #expect(f("EXIF:IFD0:Model")?.wert == nil)
        #expect(f("EXIF:IFD0:Artist")?.verschieden == true)   // nur in einer Datei
        #expect(f("EXIF:IFD0:Artist")?.anzahlMit == 1)
        #expect(!g.contains { $0.quelle == .file })
    }

    @Test func rohwerteAufAbruf() async throws {
        let t = try MetadatenTestBilder.ordner(); defer { try? FileManager.default.removeItem(at: t) }
        let u = try MetadatenTestBilder.jpeg(t.appendingPathComponent("r.jpg"), ["-Orientation#=6"])
        let a = try MetadatenTestBilder.lesen(u)
        #expect(a.feld("EXIF:IFD0:Orientation")?.wert == "Rotate 90 CW")
        let roh = try #require(await MetadatenLeser.rohwerte(u))
        #expect(roh["EXIF:IFD0:Orientation"]?.wert == "6")
        #expect(roh["EXIF:IFD0:Orientation"]?.id == "274")
    }


    // MARK: Prüfung Block 2 (Opus, 21.12.2026)

    @Test func zahlenBehaltenIhreSchreibweise() throws {
        // ExifTool schreibt `1.10` und `1e3` ohne Anführungszeichen ins JSON; die Anzeige darf daraus nicht `1.1` und `1000` machen.
        let t = try MetadatenTestBilder.ordner(); defer { try? FileManager.default.removeItem(at: t) }
        let u = try MetadatenTestBilder.jpeg(t.appendingPathComponent("z.jpg"), ["-IFD0:Model=1.10", "-XMP-dc:Title=1e3"])
        let a = try MetadatenTestBilder.lesen(u)
        #expect(a.feld("EXIF:IFD0:Model")?.wert == "1.10")
        #expect(a.feld("XMP:XMP-dc:Title")?.wert == "1e3")
        let json = Data(#"[{"a": 1.10, "b": "x 1.5 \"2\" \\", "c": [1, -2e3, "q"], "d": true, "e": {"f": 0.50}}]"#.utf8)
        let o = try #require(JSONSerialization.jsonObject(with: MetadatenLesen.zahlenAlsText(json)) as? [[String: Any]])
        #expect(o[0]["a"] as? String == "1.10")
        #expect(o[0]["b"] as? String == "x 1.5 \"2\" \\")
        #expect(MetadatenLesen.werteListe(o[0]["c"]!) == ["1", "-2e3", "q"])
        #expect(MetadatenLesen.werteListe(o[0]["d"]!) == ["True"])
        #expect(MetadatenLesen.werteListe(o[0]["e"]!) == [#"{"f":"0.50"}"#])
    }

    @Test func gleichnamigeFelderAusAndererQuelleSindKeinDoppelUndZaehlenBeiUnstimmigkeiten() throws {
        // ExifTool zählt `Copy1` je Tagname über alle Gruppen: `XMP-tiff:Make` kommt als `XMP:XMP-tiff:Copy1:Make` an.
        let t = try MetadatenTestBilder.ordner(); defer { try? FileManager.default.removeItem(at: t) }
        let u = try MetadatenTestBilder.jpeg(t.appendingPathComponent("g.jpg"), [
            "-EXIF:Make=Kamera A", "-XMP-tiff:Make=Kamera B", "-IPTC:CodedCharacterSet=UTF8", "-IPTC:City=Ort A", "-XMP-photoshop:City=Ort B",
            "-EXIF:DateTimeOriginal=2024:05:01 10:00:00", "-XMP-exif:DateTimeOriginal=2024:05:01 10:00:00.45+02:00"])
        let a = try MetadatenTestBilder.lesen(u)
        let xmpMake = try #require(a.felder.first { $0.name == "Make" && $0.quelle == .xmp })
        #expect(xmpMake.kopie == nil && !xmpMake.merker.contains(.duplicate))
        #expect(xmpMake.logisch == "make")
        // Datum nur durch Zeitzone und Sekundenbruchteile verschieden: kein Widerspruch.
        #expect(a.unstimmigkeiten.map(\.logisch) == ["make", "city"])
        let u2 = try MetadatenTestBilder.jpeg(t.appendingPathComponent("h.jpg"), [
            "-EXIF:DateTimeOriginal=2024:05:01 10:00:00", "-XMP-exif:DateTimeOriginal=2024:05:02 10:00:00"])
        #expect(try MetadatenTestBilder.lesen(u2).unstimmigkeiten.map(\.logisch) == ["datum"])
    }

    @Test func unbekannteTagsSindMarkiert() throws {
        let t = try MetadatenTestBilder.ordner(); defer { try? FileManager.default.removeItem(at: t) }
        // TIFF mit einem Tag 0xC999, den ExifTool nicht kennt (`-u` nennt ihn `Exif_0xc999`).
        var d = Data([0x49, 0x49, 0x2A, 0x00, 8, 0, 0, 0, 1, 0, 0x99, 0xC9, 2, 0, 4, 0, 0, 0])
        d.append(contentsOf: Array("abc".utf8) + [0, 0, 0, 0, 0])
        let u = t.appendingPathComponent("u.tif"); try d.write(to: u)
        let f = try #require(try MetadatenTestBilder.lesen(u).felder.first { $0.name == "Exif_0xc999" })
        #expect(f.merker.contains(.unknown))
        #expect(f.wert == "abc")
        #expect(MetadatenKatalog.istUnbekannt(name: "Canon_0x00a0") && !MetadatenKatalog.istUnbekannt(name: "Make"))
    }

    @Test func nurGPSVersionVerratKeinenOrt() throws {
        let t = try MetadatenTestBilder.ordner(); defer { try? FileManager.default.removeItem(at: t) }
        let u = try MetadatenTestBilder.jpeg(t.appendingPathComponent("v.jpg"), ["-GPSVersionID=2.3.0.0"])
        let a = try MetadatenTestBilder.lesen(u)
        #expect(a.feld("EXIF:GPS:GPSVersionID") != nil)
        #expect(!a.hatGPS)
        #expect(a.feld("EXIF:GPS:GPSVersionID")?.datenschutz.isEmpty == true)
    }

    @Test func abbruchEndetZwischenDenStapeln() async throws {
        let t = try MetadatenTestBilder.ordner(); defer { try? FileManager.default.removeItem(at: t) }
        let urls = try (0..<3).map { try MetadatenTestBilder.jpeg(t.appendingPathComponent("\($0).jpg"), ["-Make=M\($0)"]) }
        let aufgabe = Task { await MetadatenLeser.lesen(urls, stapel: 1) }
        aufgabe.cancel()
        let r = try #require(try await aufgabe.value.get())
        #expect(r.count == 3)
        // Der dritte Stapel beginnt frühestens nach zwei ExifTool-Läufen; der Abbruch kam davor.
        #expect(r[2].felder.isEmpty && r[2].problem == nil)
    }

    @Test func stapelBegrenztDieDateizahlJeLauf() {
        #expect(MetadatenLeser.stapelGroesse == 200)
    }
}

@Suite struct MetadatenProzessTests {
    private func falschesPerl(_ inhalt: String) throws -> (URL, URL) {
        let t = try MetadatenTestBilder.ordner()
        let p = t.appendingPathComponent("perl")
        try "#!/bin/sh\n\(inhalt)\n".write(to: p, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: p.path)
        return (t, p)
    }

    @Test func zeitgrenzeBeendetDenLauf() throws {
        let (t, p) = try falschesPerl("sleep 30"); defer { try? FileManager.default.removeItem(at: t) }
        let start = Date()
        let r = ExifToolProzess.lauf(["-ver"], perl: p.path, zeitgrenze: 1)
        #expect(r == .failure(.zeitgrenze))
        #expect(Date().timeIntervalSince(start) < 10)
    }

    @Test func ausgabegrenzeBeendetDenLauf() throws {
        let (t, p) = try falschesPerl("yes aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"); defer { try? FileManager.default.removeItem(at: t) }
        let start = Date()
        let r = ExifToolProzess.lauf(["-ver"], perl: p.path, zeitgrenze: 20, ausgabeGrenze: 100_000)
        #expect(r == .failure(.ausgabeZuGross))
        #expect(Date().timeIntervalSince(start) < 10)
    }

    @Test func sigtermIgnorierenHilftNicht() throws {
        let (t, p) = try falschesPerl("trap '' TERM; while true; do sleep 1; done"); defer { try? FileManager.default.removeItem(at: t) }
        let start = Date()
        let r = ExifToolProzess.lauf(["-ver"], perl: p.path, zeitgrenze: 1)
        #expect(r == .failure(.zeitgrenze))
        #expect(Date().timeIntervalSince(start) < 10)
    }

    @Test func standardAusgabeUndFehlerGetrennt() throws {
        let (t, p) = try falschesPerl("echo aus; echo fehler >&2; exit 3"); defer { try? FileManager.default.removeItem(at: t) }
        let a = try ExifToolProzess.lauf(["-ver"], perl: p.path).get()
        #expect(String(decoding: a.stdout, as: UTF8.self) == "aus\n")
        #expect(a.stderr == "fehler\n")
        #expect(a.status == 3)
    }


    /// Fremdes Perl, das seine Prozessnummer ablegt; danach darf es nicht mehr leben (kein Rest nach Zeitgrenze oder Ausgabegrenze).
    private func laeuftNoch(_ t: URL) throws -> Bool {
        let pid = try #require(Int32(String(contentsOf: t.appendingPathComponent("pid"), encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)))
        return kill(pid, 0) == 0 || errno != ESRCH
    }

    @Test func nachZeitgrenzeIstDerProzessWeg() throws {
        for inhalt in ["echo $$ > \"$(dirname \"$0\")/pid\"; exec sleep 30",
                       "echo $$ > \"$(dirname \"$0\")/pid\"; trap '' TERM; while true; do sleep 1; done"] {
            let (t, p) = try falschesPerl(inhalt); defer { try? FileManager.default.removeItem(at: t) }
            #expect(ExifToolProzess.lauf(["-ver"], perl: p.path, zeitgrenze: 1) == .failure(.zeitgrenze))
            #expect(try !laeuftNoch(t))
        }
    }

    @Test func nachAusgabegrenzeIstDerProzessWeg() throws {
        let (t, p) = try falschesPerl("echo $$ > \"$(dirname \"$0\")/pid\"; exec yes aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"); defer { try? FileManager.default.removeItem(at: t) }
        #expect(ExifToolProzess.lauf(["-ver"], perl: p.path, zeitgrenze: 20, ausgabeGrenze: 100_000) == .failure(.ausgabeZuGross))
        #expect(try !laeuftNoch(t))
    }

    @Test func benutzerKonfigurationWirdNieGelesen() throws {
        // `~/.ExifTool_config` mit `die` würde jeden Lauf scheitern lassen, wenn `-config <leer>` nicht zuerst käme.
        let h = try MetadatenTestBilder.ordner(); defer { try? FileManager.default.removeItem(at: h) }
        try "die \"KONFIG GELADEN\\n\"; 1;\n".write(to: h.appendingPathComponent(".ExifTool_config"), atomically: true, encoding: .utf8)
        let a = try ExifToolProzess.lauf(["-ver"], home: h.path).get()
        #expect(a.stderr.isEmpty)
        #expect(String(decoding: a.stdout, as: UTF8.self).hasPrefix("13."))
        #expect(ExifToolLocator.grundArgumente(skript: "s", lib: "l", konfig: "k").prefix(5) == ["-I", "l", "s", "-config", "k"])
    }

    @Test func perlFehltWirdGemeldet() {
        #expect(ExifToolProzess.lauf(["-ver"], perl: "/nicht/da") == .failure(.perlFehlt))
    }

    @Test func leseArgumenteEnthaltenNieSchreibschalter() {
        let a = MetadatenLesen.argumente(pfade: ["/x.jpg"], roh: true)
        #expect(a.contains("-json") && a.contains("-G0:1:4") && a.contains("-a") && a.contains("-u") && a.contains("-struct"))
        #expect(a.contains("-n") && a.contains("-D"))
        #expect(!a.contains { $0.contains("overwrite") || $0.contains("=") || $0 == "-o" })
    }
}

@Suite struct MetadatenAnzeigeTests {
    private func feld(_ name: String, _ wert: String, quelle: MetadatenQuelle = .exif, technisch: Bool = false) -> MetadatenFeld {
        MetadatenFeld(schluessel: "\(quelle.rawValue):\(name)", gruppe0: quelle.rawValue.uppercased(), gruppe1: "IFD0", kopie: nil, name: name,
                      wert: wert, werte: [wert], quelle: quelle, merker: [], datenschutz: [], logisch: nil, technisch: technisch)
    }

    @Test func sucheFindetNameWertUndGruppeOhneGrossUndAkzent() {
        let fs = [feld("Make", "Müller Kamera"), feld("Model", "X"), feld("Digest", "abc", technisch: true)]
        #expect(MetadatenAnzeige.sichtbar(fs, suche: "muller", technisch: false).map(\.name) == ["Make"])
        #expect(MetadatenAnzeige.sichtbar(fs, suche: "MODEL", technisch: false).map(\.name) == ["Model"])
        #expect(MetadatenAnzeige.sichtbar(fs, suche: "", technisch: false).map(\.name) == ["Make", "Model"])
        #expect(MetadatenAnzeige.sichtbar(fs, suche: "", technisch: true).count == 3)
        // Ein Treffer in einem technischen Feld zeigt es auch ohne den Schalter.
        #expect(MetadatenAnzeige.sichtbar(fs, suche: "abc", technisch: false).map(\.name) == ["Digest"])
    }

    @Test func gruppierenNachQuelle() {
        let fs = [feld("A", "1", quelle: .xmp), feld("B", "2", quelle: .exif), feld("C", "3", quelle: .composite), feld("D", "4", quelle: .file)]
        let g = MetadatenAnzeige.gruppiert(fs)
        #expect(g.map(\.gruppe) == [.exif, .xmp, .weitere, .datei])
    }

    @Test func langeWerteWerdenGekuerztAngeboten() {
        #expect(feld("N", String(repeating: "x", count: 2001)).istLang)
        #expect(!feld("N", "kurz").istLang)
    }
}

@MainActor @Suite struct MetadatenSteuerungTests {
    @Test func folgtDerDateiUndLeertSich() async throws {
        let t = try MetadatenTestBilder.ordner(); defer { try? FileManager.default.removeItem(at: t) }
        let u = try MetadatenTestBilder.jpeg(t.appendingPathComponent("s.jpg"), ["-Make=Testkamera A"])
        let s = MetadatenSteuerung()
        #expect(s.zustand == .leer)
        s.folge(u)
        #expect(s.zustand == .laedt)
        await s.warten()
        #expect(s.zustand == .fertig)
        #expect(s.ansicht?.wert(logisch: "make") == "Testkamera A")
        s.aus()
        #expect(s.zustand == .leer && s.ansicht == nil)
    }

    @Test func schnellesBlaetternLiestNurDieLetzteDatei() async throws {
        let t = try MetadatenTestBilder.ordner(); defer { try? FileManager.default.removeItem(at: t) }
        let a = try MetadatenTestBilder.jpeg(t.appendingPathComponent("a.jpg"), ["-Make=Eins"])
        let b = try MetadatenTestBilder.jpeg(t.appendingPathComponent("b.jpg"), ["-Make=Zwei"])
        let s = MetadatenSteuerung()
        s.folge(a); s.folge(b)
        await s.warten()
        #expect(s.url == b)
        #expect(s.ansicht?.wert(logisch: "make") == "Zwei")
    }

    @Test func rohwerteNurAufWunsch() async throws {
        let t = try MetadatenTestBilder.ordner(); defer { try? FileManager.default.removeItem(at: t) }
        let u = try MetadatenTestBilder.jpeg(t.appendingPathComponent("r.jpg"), ["-Orientation#=6"])
        let s = MetadatenSteuerung()
        s.folge(u); await s.warten()
        #expect(s.roh.isEmpty)
        s.rohZeigen = true
        for _ in 0..<100 where s.roh.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        #expect(s.roh["EXIF:IFD0:Orientation"]?.wert == "6")
    }
}
