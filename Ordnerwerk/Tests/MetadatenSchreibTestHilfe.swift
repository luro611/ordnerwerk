import Foundation
import Darwin
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
@testable import Ordnerwerk

/// Werkzeug für die Tests von Block 5 (Teilblock 5a): erfundene Bilder, ein Arbeitsordner wie in Entwurf 4 und der Weg
/// „Vorher lesen → ExifTool schreibt in der Arbeitskopie → Nachher lesen → Prüfung“ mit dem echten ExifTool aus dem App-Paket.
/// Nichts davon schreibt in eine Nutzerdatei; alles liegt in einem Wegwerf-Ordner, den `TestBaum` am Ende entfernt.
final class MBaum {
    enum Art { case jpeg, tiff, png }

    let baum: TestBaum
    let umgebung: CommanderSchutz.Umgebung

    init() throws {
        baum = try TestBaum()
        _ = try baum.ordner("home")
        umgebung = CommanderSchutz.Umgebung(home: baum.p("home"), datenordner: baum.p("home/Library/Application Support/Ordnerwerk"), mountpunkte: [])
    }

    var pfad: String { baum.pfad }

    /// Ein erfundenes Bild (Streifen und Verlauf, keine Personen, keine Orte).
    static func cgBild(_ breite: Int, _ hoehe: Int, bits: Int = 8, grau: Bool = false) -> CGImage {
        let farbraum = grau ? CGColorSpaceCreateDeviceGray() : CGColorSpaceCreateDeviceRGB()
        let info: UInt32 = grau ? CGImageAlphaInfo.none.rawValue : CGImageAlphaInfo.noneSkipLast.rawValue
        let ctx = CGContext(data: nil, width: breite, height: hoehe, bitsPerComponent: bits, bytesPerRow: 0, space: farbraum, bitmapInfo: info)!
        for i in 0..<hoehe {
            let w = CGFloat(i) / CGFloat(max(1, hoehe - 1))
            if grau { ctx.setFillColor(gray: w, alpha: 1) } else { ctx.setFillColor(red: w, green: 1 - w, blue: CGFloat(i % 7) / 7, alpha: 1) }
            ctx.fill(CGRect(x: 0, y: i, width: breite, height: 1))
        }
        ctx.setFillColor(gray: 0.5, alpha: 1)
        ctx.fill(CGRect(x: breite / 4, y: hoehe / 4, width: breite / 2, height: hoehe / 2))
        return ctx.makeImage()!
    }

    /// Legt ein Bild an und schreibt mit dem echten ExifTool (`-overwrite_original`, nur im Test) die Ausgangs-Tags dazu.
    @discardableResult
    func bild(_ name: String, art: Art = .jpeg, tags: [String] = [], breite: Int = 48, hoehe: Int = 32, seiten: Int = 1,
              sechzehnBit: Bool = false, unterordner: String? = nil) throws -> URL {
        if let u = unterordner { try baum.ordner(u) }
        let url = URL(fileURLWithPath: baum.p((unterordner.map { $0 + "/" } ?? "") + name))
        let typ: UTType = art == .jpeg ? .jpeg : (art == .tiff ? .tiff : .png)
        let ziel = CGImageDestinationCreateWithURL(url as CFURL, typ.identifier as CFString, seiten, nil)!
        for _ in 0..<seiten {
            CGImageDestinationAddImage(ziel, MBaum.cgBild(breite, hoehe, bits: sechzehnBit ? 16 : 8, grau: sechzehnBit), nil)
        }
        guard CGImageDestinationFinalize(ziel) else { throw TestFehler("Bild nicht geschrieben") }
        if !tags.isEmpty { try exif(["-overwrite_original"] + tags + ["--", url.path]) }
        return url
    }

    /// ExifTool mit absoluten Pfaden, nur zum Vorbereiten der Testbilder.
    @discardableResult
    func exif(_ args: [String]) throws -> ExifToolAusgabe {
        switch ExifToolProzess.lauf(args) {
        case .success(let a): return a
        case .failure(let f): throw TestFehler("ExifTool: \(f)")
        }
    }

    /// Alle Felder einer Datei als Ansicht (absoluter Pfad, nur zum Nachsehen im Test).
    func lies(_ url: URL) throws -> MetadatenAnsicht {
        switch MetadatenLeser.lesenSynchron([url]) {
        case .success(let a): return a[0]
        case .failure(let f): throw TestFehler("Lesen: \(f)")
        }
    }

    // MARK: Plan

    func plan(_ eingabe: MetadatenEingabe, _ urls: [URL]) throws -> MetadatenPlan {
        let ansichten = try MetadatenLeser.lesenSynchron(urls).get()
        var q: [MetadatenPlaner.Quelle] = []
        for (i, u) in urls.enumerated() { q.append(.init(ansicht: ansichten[i], merkmale: MetadatenDateiMerkmale.lesen(u, umgebung: umgebung))) }
        // 5d (F6): vorhandene Begleitdateien lesen, wie es die Oberfläche tut.
        q = MetadatenBegleitQuellen.ergaenzen(q, nurBegleitdatei: eingabe.optionen.nurBegleitdatei, umgebung: umgebung)
        return MetadatenPlaner.planen(eingabe, quellen: q)
    }

    // MARK: Ein Lauf auf der Arbeitskopie (ohne Austausch)

    struct Lauf {
        var plan: MetadatenPlan
        var datei: MetadatenPlanDatei
        var arbeitsordner: String
        var arbeitsname: String
        var original: URL
        var vorher: MetadatenPruefung.Lesung?
        var nachher: MetadatenPruefung.Lesung?
        var schreiben: Result<MetadatenSchreibAufruf.Ergebnis, MetadatenSchreibAufruf.Fehler>?
        var befunde: [MetadatenPruefung.Befund] = []
        var arbeitskopie: String { arbeitsordner + "/" + arbeitsname }
    }

    /// Kopie des Bilds im Arbeitsordner `.ordnerwerk-tmp` (Klon), Vorher lesen, ExifTool schreibt, Nachher lesen, prüfen.
    func lauf(_ bild: URL, _ eingabe: MetadatenEingabe, umkodieren: Bool = false, hashPflicht: Bool = true,
              mutiereArbeitskopie: ((String) throws -> Void)? = nil) throws -> Lauf {
        let p = try plan(eingabe, [bild])
        let d = p.dateien[0]
        let a = bild.deletingLastPathComponent().appendingPathComponent(".ordnerwerk-tmp").path
        if !FileManager.default.fileExists(atPath: a) { mkdir(a, 0o700) }
        let w = String(decoding: Commander.neuerZwischenname(), as: UTF8.self)
        try FileManager.default.copyItem(atPath: bild.path, toPath: a + "/" + w)
        var l = Lauf(plan: p, datei: d, arbeitsordner: a, arbeitsname: w, original: bild)
        try mutiereArbeitskopie?(a + "/" + w)
        guard d.wirdGeaendert else { return l }
        var st = stat(); lstat(bild.path, &st)
        l.vorher = try MetadatenPruefung.lesen(ordner: a, name: w, mitHash: true).get()
        var auftrag = MetadatenSchreibAufruf.Auftrag(arbeitsordner: a, arbeitsname: w, datei: d, originalInode: UInt64(st.st_ino))
        auftrag.umkodieren = umkodieren
        auftrag.groesse = d.groesse
        l.schreiben = MetadatenSchreibAufruf.schreiben(auftrag)
        l.nachher = try MetadatenPruefung.lesen(ordner: a, name: w, mitHash: true).get()
        var s2 = stat(); lstat(a + "/" + w, &s2)
        let typ = l.vorher?.ansicht.felder.first { $0.gruppe0 == "File" && $0.name == "FileType" }?.wert ?? ""
        l.befunde = MetadatenPruefung.pruefen(.init(
            vorher: l.vorher!.ansicht, nachher: l.nachher!.ansicht, aenderungen: d.aenderungen, erwarteterTyp: typ,
            neueBegleitdatei: false, groesseVorher: d.groesse, groesseNachher: Int64(s2.st_size),
            hashVorher: l.vorher?.bildHash, hashNachher: l.nachher?.bildHash, hashPflicht: hashPflicht))
        return l
    }

    func werte(_ a: MetadatenAnsicht, _ schluessel: String) -> [String] {
        a.felder.filter { "\($0.gruppe0):\($0.gruppe1):\($0.name)" == schluessel }.flatMap(\.werte)
    }

    func bytes(_ pfad: String) -> Data { (try? Data(contentsOf: URL(fileURLWithPath: pfad))) ?? Data() }
}

/// Gestaltung von Ansichten ohne Datei (Felder wie in `MetadatenLesen.ansicht`: `Gruppe0:Gruppe1:Name`).
func MAnsicht(_ felder: [String: Any], warnungen: [String] = []) -> MetadatenAnsicht {
    var a = MetadatenLesen.ansicht(pfad: "x", objekt: felder)
    a.warnungen = warnungen
    return a
}

/// Eine Änderung von Hand (für Fälle, die der Plan nie erzeugt).
func MAenderung(_ tag: String, _ container: MetadatenContainer, neu: String?, zeilen: [String]? = nil, eintraege: [String]? = nil,
                feld: String = "x") -> MetadatenAenderung {
    MetadatenAenderung(feld: feld, container: container, tag: tag, alt: nil, neu: neu, warnungen: [],
                       zeilen: zeilen ?? ["-\(tag)=\(neu ?? "")"], eintraege: eintraege)
}

func MPlanDatei(_ aenderungen: [MetadatenAenderung], pfad: String = "/t/a.jpg", ziel: MetadatenPlanDatei.Ziel? = .datei) -> MetadatenPlanDatei {
    MetadatenPlanDatei(pfad: pfad, ziel: ziel, uebersprungen: nil, aenderungen: aenderungen, warnungen: [], groesse: 1000, netz: false)
}
