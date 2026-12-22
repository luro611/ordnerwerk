import Testing
import Foundation
import Darwin
@testable import Ordnerwerk

/// Block 5, Teilblock 5a: Messungen mit dem echten ExifTool aus dem App-Paket (13.69) an erfundenen Bildern in Wegwerf-Ordnern.
/// Geschrieben wird nur in Arbeitskopien (`.ordnerwerk-tmp-<UUID>`), nie in ein „Original“ und nie außerhalb des Wegwerf-Ordners.
@Suite struct MetadatenSchreibMessTests {

    private func ok(_ l: MBaum.Lauf, _ ort: SourceLocation = #_sourceLocation) {
        #expect(l.schreiben != nil, "kein Schreiblauf", sourceLocation: ort)
        if case .success(let e)? = l.schreiben { #expect(e == .ok, Comment(rawValue: "\(e)"), sourceLocation: ort) } else {
            Issue.record("Schreiben: \(String(describing: l.schreiben))", sourceLocation: ort)
        }
        #expect(l.befunde.isEmpty, Comment(rawValue: "Befunde \(l.befunde) \(l.datei.argumentZeilen)"), sourceLocation: ort)
    }

    private func eingabe(_ f: (inout MetadatenEingabe) -> Void) -> MetadatenEingabe { var e = MetadatenEingabe(); f(&e); return e }

    /// Eine Arbeitskopie von `bild` ohne Plan (für Aufrufe mit handgemachten Zeilen).
    private func arbeitskopie(_ m: MBaum, _ bild: URL) throws -> (ordner: String, name: String, inode: UInt64) {
        let a = bild.deletingLastPathComponent().appendingPathComponent(".ordnerwerk-tmp").path
        if !FileManager.default.fileExists(atPath: a) { mkdir(a, 0o700) }
        let w = String(decoding: Commander.neuerZwischenname(), as: UTF8.self)
        try FileManager.default.copyItem(atPath: bild.path, toPath: a + "/" + w)
        var st = stat(); lstat(bild.path, &st)
        return (a, w, UInt64(st.st_ino))
    }

    private func schreibe(_ m: MBaum, _ k: (ordner: String, name: String, inode: UInt64), _ zeilen: [String], container: MetadatenContainer = .xmp)
        -> Result<MetadatenSchreibAufruf.Ergebnis, MetadatenSchreibAufruf.Fehler> {
        let d = MPlanDatei([MAenderung("X:Y", container, neu: "x", zeilen: zeilen)])
        return MetadatenSchreibAufruf.schreiben(.init(arbeitsordner: k.ordner, arbeitsname: k.name, datei: d, originalInode: k.inode))
    }

    // MARK: Hash und Positivliste

    @Test func hashGleichJPEGTIFFPNG() throws {
        let m = try MBaum()
        let bilder: [(String, URL)] = [
            ("jpeg", try m.bild("a.jpg")),
            ("tiff", try m.bild("a.tif", art: .tiff)),
            ("png", try m.bild("a.png", art: .png)),
            ("tiff16", try m.bild("g.tif", art: .tiff, sechzehnBit: true)),
            ("tiffMehrseitig", try m.bild("s.tif", art: .tiff, seiten: 3)),
        ]
        for (name, url) in bilder {
            let l = try m.lauf(url, eingabe { $0.titel = .setzen("Haus \(name)"); $0.stichworte = .setzen(["a", "b"]) })
            ok(l)
            #expect(l.vorher?.bildHash != nil && l.vorher?.bildHash == l.nachher?.bildHash, Comment(rawValue: name))
        }
    }

    @Test func positivlisteJPEG() throws { try positivliste(.jpeg, "a.jpg") }
    @Test func positivlisteTIFF() throws { try positivliste(.tiff, "a.tif") }
    @Test func positivlistePNG() throws { try positivliste(.png, "a.png") }

    private func positivliste(_ art: MBaum.Art, _ name: String) throws {
        let m = try MBaum()
        let url = try m.bild(name, art: art, tags: ["-EXIF:Make=Testkamera A", "-EXIF:Model=Modell 1"].filter { _ in art != .png })
        let l = try m.lauf(url, eingabe {
            $0.titel = .setzen("Ein Haus"); $0.beschreibung = .setzen("Beschreibung mit Umlauten äöü")
            $0.copyright = .setzen("© Test"); $0.urheber = .setzen("Erfinder"); $0.stichworte = .setzen(["eins", "zwei"])
        })
        ok(l)
        // Der Plan ist wirklich in der Arbeitskopie angekommen.
        #expect(m.werte(l.nachher!.ansicht, "XMP:XMP-dc:Title") == ["Ein Haus"])
        #expect(m.werte(l.nachher!.ansicht, "XMP:XMP-dc:Subject") == ["eins", "zwei"])
        // Das Original ist unberührt.
        #expect(try m.lies(url).felder.first { $0.name == "Title" } == nil)
    }

    // MARK: Listen (6.2)

    @Test func listeErsetzenMitAltliste() throws {
        let m = try MBaum()
        let url = try m.bild("a.jpg", tags: ["-sep", "|", "-XMP-dc:Subject=a|a|b"])
        #expect(m.werte(try m.lies(url), "XMP:XMP-dc:Subject") == ["a", "a", "b"])
        var e = MetadatenEingabe(); e.stichworte = .setzen(["N1", "N2"]); e.stichwortModus = .ersetzen
        let l = try m.lauf(url, e)
        ok(l)
        #expect(m.werte(l.nachher!.ansicht, "XMP:XMP-dc:Subject") == ["N1", "N2"])
        // Gegenprobe: `=` und `+=` getrennt im selben Lauf lassen die Alt-Liste stehen; darum gibt es das eine Argument je Liste.
        let k = try arbeitskopie(m, url)
        let r = try m.exif(["-overwrite_original_in_place", "-XMP-dc:Subject=N1", "-XMP-dc:Subject+=N2", "--", k.ordner + "/" + k.name])
        _ = r
        let gegen = try m.lies(URL(fileURLWithPath: k.ordner + "/" + k.name))
        #expect(m.werte(gegen, "XMP:XMP-dc:Subject") != ["N1", "N2"], Comment(rawValue: "\(m.werte(gegen, "XMP:XMP-dc:Subject"))"))
    }

    @Test func listeMitSonderzeichen() throws {
        let m = try MBaum()
        let url = try m.bild("a.jpg")
        let liste = ["x y", "ä/ö", "100%", "a|b", "e\\f", "#tag", "=gleich", "\"zitat\"", "'apo'", "Straße", "日本"]
        var e = MetadatenEingabe(); e.stichworte = .setzen(liste)
        let l = try m.lauf(url, e)
        ok(l)
        #expect(m.werte(l.nachher!.ansicht, "XMP:XMP-dc:Subject") == liste)
    }

    @Test func listeLeeren() throws {
        let m = try MBaum()
        let url = try m.bild("a.jpg", tags: ["-sep", "|", "-XMP-dc:Subject=a|b", "-IPTC:Keywords=a", "-IPTC:Keywords+=b"])
        var e = MetadatenEingabe(); e.stichworte = .leeren
        let l = try m.lauf(url, e)
        ok(l)
        #expect(m.werte(l.nachher!.ansicht, "XMP:XMP-dc:Subject").isEmpty)
    }

    // MARK: IIM-Zeichensatz (6.3)

    @Test func iimUTF8() throws {
        let m = try MBaum()
        let url = try m.bild("a.jpg")
        let l = try m.lauf(url, eingabe { $0.titel = .setzen("Müller Käse Zoë") })
        ok(l)
        #expect(m.werte(l.nachher!.ansicht, "IPTC:IPTC:ObjectName") == ["Müller Käse Zoë"])
        #expect(m.werte(l.nachher!.ansicht, "IPTC:IPTC:CodedCharacterSet") == ["UTF8"])
        #expect(m.bytes(l.arbeitskopie).range(of: Data("Müller Käse Zoë".utf8)) != nil)
    }

    @Test func iimLatin1Umkodieren() throws {
        let m = try MBaum()
        // IIM ohne Zeichensatz-Tag mit Latin-1-Bytes: erst ASCII mit Platzhalter `#`, dann die Bytes im Bild ersetzen (gleiche Länge).
        let url = try m.bild("a.jpg", tags: ["-IPTC:ObjectName=M#ller", "-IPTC:Keywords=K#se", "-IPTC:Keywords+=Zo#"])
        var roh = m.bytes(url.path)
        for (platz, latin) in [("M#ller", [UInt8]([0x4D, 0xFC, 0x6C, 0x6C, 0x65, 0x72])), ("K#se", [0x4B, 0xE4, 0x73, 0x65]), ("Zo#", [0x5A, 0x6F, 0xEB])] {
            let r = try #require(roh.range(of: Data(platz.utf8)))
            roh.replaceSubrange(r, with: latin)
        }
        try roh.write(to: url)
        #expect(m.werte(try m.lies(url), "IPTC:IPTC:CodedCharacterSet").isEmpty)
        // Vorbedingung: Latin-1-Bytes im Bild, kein Zeichensatz-Tag.
        #expect(m.bytes(url.path).range(of: Data([0x4D, 0xFC, 0x6C, 0x6C, 0x65, 0x72])) != nil)
        let l = try m.lauf(url, eingabe { $0.beschreibung = .setzen("Neu"); $0.optionen.iimAltUmkodieren = true }, umkodieren: true)
        ok(l)
        #expect(m.werte(l.nachher!.ansicht, "IPTC:IPTC:CodedCharacterSet") == ["UTF8"])
        #expect(m.werte(l.nachher!.ansicht, "IPTC:IPTC:ObjectName") == ["Müller"])
        #expect(m.werte(l.nachher!.ansicht, "IPTC:IPTC:Keywords") == ["Käse", "Zoë"])
        let b = m.bytes(l.arbeitskopie)
        #expect(b.range(of: Data("Müller".utf8)) != nil && b.range(of: Data("Käse".utf8)) != nil && b.range(of: Data("Zoë".utf8)) != nil)
        // Hilfsdateien sind weg.
        let rest = try FileManager.default.contentsOfDirectory(atPath: l.arbeitsordner)
        #expect(rest == [l.arbeitsname], Comment(rawValue: "\(rest)"))
    }

    @Test func iimOhneTagWennKeinFeld() throws {
        // PNG kennt IIM nicht: der Plan schreibt nur XMP, und es entsteht weder IPTC noch ein Zeichensatz-Tag.
        let m = try MBaum()
        let url = try m.bild("a.png", art: .png)
        let l = try m.lauf(url, eingabe { $0.titel = .setzen("Haus") })
        ok(l)
        #expect(!l.nachher!.ansicht.felder.contains { $0.gruppe0 == "IPTC" })
        #expect(m.werte(l.nachher!.ansicht, "XMP:XMP-dc:Title") == ["Haus"])
    }

    // MARK: Warnungen sind Fehler (5.1)

    @Test func warnungIstFehler() throws {
        let m = try MBaum()
        let jpg = try m.bild("a.jpg"), png = try m.bild("a.png", art: .png)
        func code(_ r: Result<MetadatenSchreibAufruf.Ergebnis, MetadatenSchreibAufruf.Fehler>) -> String? {
            if case .success(.fehlgeschlagen(let c, _)) = r { return c } else { return nil }
        }
        let k1 = try arbeitskopie(m, jpg)
        #expect(code(schreibe(m, k1, ["-ExifIFD:FNumber=abc"], container: .exif)) != nil)
        let k2 = try arbeitskopie(m, jpg)
        #expect(code(schreibe(m, k2, ["-Foo:Bar=1"])) != nil)
        // Zu langer IIM-Wert (ObjectName höchstens 64 Byte) wird sonst stillschweigend gekürzt: das ist hier ein Fehler.
        let k3 = try arbeitskopie(m, jpg)
        #expect(code(schreibe(m, k3, ["-IPTC:CodedCharacterSet=UTF8", "-IPTC:ObjectName=" + String(repeating: "ä", count: 40)], container: .iptc)) != nil)
        // IIM in PNG
        let k4 = try arbeitskopie(m, png)
        #expect(code(schreibe(m, k4, ["-IPTC:ObjectName=x"], container: .iptc)) != nil)
        // Kaputte Datei
        let kaputt = URL(fileURLWithPath: m.baum.p("kaputt.jpg"))
        try Data("das ist kein Bild".utf8).write(to: kaputt)
        let k5 = try arbeitskopie(m, kaputt)
        #expect(code(schreibe(m, k5, ["-XMP-dc:Title=x"])) != nil)
        // Zu langer Wert, der passt (kurz): Gegenprobe, dass ein gültiger Lauf nicht fälschlich scheitert.
        let k6 = try arbeitskopie(m, jpg)
        #expect(code(schreibe(m, k6, ["-XMP-dc:Title=x"])) == nil)
    }

    @Test func keinOriginalImOrdner() throws {
        let m = try MBaum()
        let url = try m.bild("a.jpg")
        let l = try m.lauf(url, eingabe { $0.titel = .setzen("Haus"); $0.stichworte = .setzen(["a", "b"]) })
        ok(l)
        // Nur die Arbeitskopie liegt im Arbeitsordner: kein `_original`, keine Argumentdatei, keine zweite Datei.
        #expect(try FileManager.default.contentsOfDirectory(atPath: l.arbeitsordner) == [l.arbeitsname])
        // Auch neben dem Bild liegt nichts Neues.
        let neben = Set(try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path))
        #expect(neben == ["a.jpg", ".ordnerwerk-tmp", "home"])
    }

    @Test func ctimeNachKlonUnveraendert() throws {
        let m = try MBaum()
        let url = try m.bild("a.jpg")
        var vor = stat(); lstat(url.path, &vor)
        let bytesVor = m.bytes(url.path)
        let l = try m.lauf(url, eingabe { $0.titel = .setzen("Haus") })
        ok(l)
        var nach = stat(); lstat(url.path, &nach)
        #expect(vor.st_ctimespec.tv_sec == nach.st_ctimespec.tv_sec && vor.st_ctimespec.tv_nsec == nach.st_ctimespec.tv_nsec)
        #expect(vor.st_ino == nach.st_ino && m.bytes(url.path) == bytesVor)
    }

    // MARK: Neue Begleitdatei (H-A)

    @Test func neueBegleitdateiIstXMP() throws {
        let m = try MBaum()
        let paket = MetadatenSchreibAufruf.minimalXMPPaket
        func fileType(_ pfad: String) throws -> String {
            m.werte(try m.lies(URL(fileURLWithPath: pfad)), "File:File:FileType").first ?? ""
        }
        // Das feste Minimal-Paket ist für ExifTool eine XMP-Datei, auch ohne `.xmp`-Endung.
        let ordner = try m.baum.ordner("A")
        let w = String(decoding: Commander.neuerZwischenname(), as: UTF8.self)
        let p = ordner + "/" + w
        try paket.write(to: URL(fileURLWithPath: p))
        #expect(try fileType(p) == "XMP")
        let r = MetadatenSchreibAufruf.schreiben(.init(arbeitsordner: ordner, arbeitsname: w,
                                                       datei: MPlanDatei([MAenderung("XMP-dc:Title", .xmp, neu: "Haus")], ziel: .begleitdatei("/t/a.xmp")),
                                                       originalInode: nil))
        guard case .success(.ok) = r else { Issue.record("\(r)"); return }
        let a = try m.lies(URL(fileURLWithPath: p))
        #expect(m.werte(a, "File:File:FileType") == ["XMP"] && m.werte(a, "XMP:XMP-dc:Title") == ["Haus"])
        // Gegenprobe: eine leere Datei wird von ExifTool als EXV angelegt, nicht als XMP; darum nie 0 Byte.
        let w2 = String(decoding: Commander.neuerZwischenname(), as: UTF8.self)
        try Data().write(to: URL(fileURLWithPath: ordner + "/" + w2))
        _ = MetadatenSchreibAufruf.schreiben(.init(arbeitsordner: ordner, arbeitsname: w2,
                                                   datei: MPlanDatei([MAenderung("XMP-dc:Title", .xmp, neu: "Haus")], ziel: .begleitdatei("/t/a.xmp")),
                                                   originalInode: nil))
        #expect(try fileType(ordner + "/" + w2) != "XMP")
    }

    @Test func mehrfachVerlinkteArbeitskopieWirdNichtGeschrieben() throws {
        let m = try MBaum()
        let url = try m.bild("a.jpg")
        let k = try arbeitskopie(m, url)
        #expect(link(k.ordner + "/" + k.name, m.baum.p("zweiter-name.jpg")) == 0)
        let r = schreibe(m, k, ["-XMP-dc:Title=x"])
        #expect(r == .failure(.verweigert("arbeitskopie.ungeeignet")))
        #expect(!m.werte(try m.lies(URL(fileURLWithPath: m.baum.p("zweiter-name.jpg"))), "XMP:XMP-dc:Title").contains("x"))
    }
}
