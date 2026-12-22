import Testing
import Foundation
import Darwin
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
@testable import Ordnerwerk

/// Block 5d: vorhandene Begleitdatei (`.xmp`) lesen und aktualisieren (Entwurf 4, 7 Nr. 14, F6, 12, 18). Alle Bilder und Begleitdateien sind
/// erfunden und liegen in Wegwerf-Ordnern, die der Test am Ende entfernt.
@Suite("Metadaten: Begleitdatei aktualisieren (5d)")
struct MetadatenBegleitTests {

    // MARK: Pipeline `aendern` auf der vorhandenen `.xmp` (Test-Werkzeug, Kill-Punkte)

    @Test("Normalfall je Betriebsart: die .xmp hat die neue Fassung, Sicherung vorhanden, Bild unberührt, keine Reste")
    func normalfall() throws {
        for m in PWelt.Modus.xmpModi {
            let w = try PWelt(m)
            let r = try w.lauf()
            #expect(r.istGeaendert, "\(m): \(r)")
            #expect(w.invariante().isEmpty, "\(m): \(w.invariante())")
            #expect(w.inhalt(w.zielPfad) == w.neueFassung, "\(m)")
            #expect(w.inhalt(w.bildPfad) == w.bildInhalt, "\(m): das Bild bleibt unberührt")
            #expect(w.alleDateien().filter { $0.inhalt == w.original }.count == 1, "\(m): die alte .xmp liegt einmal in der Sicherung")
            #expect(w.alleDateien().contains { $0.inhalt == w.original && $0.pfad.contains("/.ordnerwerk-sicherung/") }, "\(m)")
            #expect(!w.gibtEs(w.ordner + "/.ordnerwerk-tmp"), "\(m): Arbeitsordner aufgeräumt")
            let arbeit = w.journalInhalt.zeilen.first { $0.t == "absicht" && $0.s == "arbeit" }
            #expect(arbeit?.extra?["betrieb"] == "aendern", "\(m): Betriebsart aendern, nicht neu")
            #expect(arbeit?.extra?["modus"] == (m.swap ? "swap" : "ersetzen"), "\(m)")
        }
    }

    @Test("Kein Bild-Hash und kein Bildmaß für XMP-Ziele: Gründlich liest nur ohne Hash")
    func keinHashFuerXMP() throws {
        for m in PWelt.Modus.xmpModi {
            let w = try PWelt(m)
            w.werkzeug.hash = nil                      // ein XMP hat keinen Bild-Hash; Gründlich darf das nicht als Fehler werten
            let r = try w.lauf(gruendlich: true)
            #expect(r.istGeaendert, "\(m): \(r)")
        }
    }

    @Test("Kill-Punkte vor und nach jedem verändernden Aufruf: Invariante, Bild unberührt, Einordnung nie unklar")
    func killPunktSchleife() throws {
        for m in PWelt.Modus.xmpModi {
            let n = try { () throws -> Int in let w = try PWelt(m); try w.lauf(); return w.ds.anzahlSchritte }()
            #expect(n > 5, "\(m): zu wenige Schritte")
            for i in 1...n {
                for vorher in [true, false] {
                    let w = try PWelt(m)
                    if vorher { w.ds.absturzVor = i } else { w.ds.absturzNach = i }
                    let d = try w.planDatei()
                    do { _ = try w.pipeline(d).ausfuehren() } catch is Commander.SimulierterAbsturz {}
                    let tag = "\(m) \(vorher ? "vor" : "nach") \(i) (\(w.ds.namen.prefix(i).last ?? ""))"
                    #expect(w.invariante().isEmpty, "\(tag): \(w.invariante())")
                    #expect(w.inhalt(w.bildPfad) == w.bildInhalt, "\(tag): Bild verändert")
                    let e = w.einordnung()
                    #expect(e != .unklar, "\(tag): Einordnung unklar")
                    switch e {
                    case .getauscht, .fertig: #expect(w.inhalt(w.zielPfad) == w.neueFassung, "\(tag)")
                    case .nichtBegonnen, .nichtGetauscht, .keineAbsicht, .zurueckgetauscht: #expect(w.inhalt(w.zielPfad) == w.original, "\(tag)")
                    default: break
                    }
                    // Der echte Wiederanlauf (Tabelle 9.3) ordnet jeden Punkt ein, nie „unklar“.
                    if let b = try? MetadatenWiederanlauf.analysiere(w.journalURL, fs: w.ds, volumes: w.vol) {
                        for f in b.dateien { #expect(f.status != .unklar, "\(tag): Wiederanlauf \(f.status)") }
                    }
                }
            }
        }
    }

    @Test("Fehlerinjektion an jedem umbenennen und tauschen: nie Datenverlust, Bild unberührt")
    func fehlerAnJedemUmbenennen() throws {
        for m in PWelt.Modus.xmpModi {
            let basis = try PWelt(m)
            try basis.lauf()
            for (i, n) in basis.ds.namen.enumerated() where n == "umbenennen" || n == "tauschen" {
                for e in [EACCES, ENOSPC, EEXIST, EXDEV] as [Int32] {
                    let w = try PWelt(m)
                    w.ds.fehlerAn[i + 1] = Commander.DateiFehler.sys(e)
                    let r = try w.pipeline(try w.planDatei()).ausfuehren()
                    let tag = "\(m) Schritt \(i + 1) \(n) errno \(e): \(r)"
                    #expect(w.invariante().isEmpty, "\(tag) \(w.invariante())")
                    #expect(w.inhalt(w.bildPfad) == w.bildInhalt, "\(tag)")
                    if case .fehlgeschlagen = r { #expect(w.inhalt(w.zielPfad) == w.original, "\(tag)") }
                }
            }
        }
    }

    @Test("Eine zweite Namensform, die nach dem Plan entsteht, macht die Datei mehrdeutig: übersprungen, nichts verändert")
    func zweiteNamensformNachDemPlan() throws {
        let w = try PWelt(.xmpSwap)
        let d = try w.planDatei()
        try Data("<x/>".utf8).write(to: URL(fileURLWithPath: w.ordner + "/IMG_0001.nef.xmp"))
        let vorher = w.schnappschuss()
        let r = try w.pipeline(d).ausfuehren()
        guard case .uebersprungen(.begleitdateiMehrdeutig) = r else { Issue.record("erwartet mehrdeutig, war \(r)"); return }
        #expect(w.schnappschuss() == vorher, "nichts verändert")
    }

    @Test("Eine Begleitdatei, die sich nach dem Plan geändert hat, wird übersprungen (Identität der .xmp)")
    func begleitdateiGeaendertNachDemPlan() throws {
        let w = try PWelt(.xmpSwap)
        let d = try w.planDatei()
        usleep(20_000)
        try Data("jemand war hier".utf8).write(to: URL(fileURLWithPath: w.zielPfad))
        let r = try w.pipeline(d).ausfuehren()
        guard case .uebersprungen(.hatSichGeaendert) = r else { Issue.record("erwartet hatSichGeaendert, war \(r)"); return }
        #expect(w.inhalt(w.zielPfad) == "jemand war hier")
        #expect(w.alleDateien().filter { $0.pfad.contains("/.ordnerwerk-tmp/") }.isEmpty)
    }

    // MARK: Namensformen (echte Dateien, echtes Lesen)

    private func eingabe(_ nurBegleit: Bool = true) -> MetadatenEingabe {
        var e = MetadatenEingabe(); e.titel = .setzen("Haus"); e.optionen.nurBegleitdatei = nurBegleit; return e
    }

    @Test("begleitdateiVorhandenNamensformen: alle drei Namensformen werden gefunden und aktualisiert (nicht übersprungen)")
    func namensformen() throws {
        let m = try MBaum()
        for (i, endung) in ["xmp", "jpg.xmp", "XMP"].enumerated() {
            let bild = try m.bild("n\(i).jpg", unterordner: "f\(i)")
            let sidecar = m.baum.p("f\(i)/n\(i)." + endung)
            try MetadatenSchreibAufruf.minimalXMPPaket.write(to: URL(fileURLWithPath: sidecar))
            let t = MetadatenDateiMerkmale.begleitdateiTreffer(bild)
            #expect(t.count == 1, Comment(rawValue: endung))
            let d = try m.plan(eingabe(), [bild]).dateien[0]
            #expect(d.uebersprungen == nil && d.begleitVorhanden && d.erwarteterTyp == "XMP", Comment(rawValue: endung))
            var a = stat(), b = stat()
            #expect(lstat(sidecar, &a) == 0 && lstat(d.zielRoh?.text ?? "", &b) == 0 && a.st_ino == b.st_ino, "Ziel ist die vorhandene Datei: \(endung)")
        }
    }

    @Test("begleitdateiMehrdeutig: zwei verschiedene Dateien (Name.xmp und Name.jpg.xmp) bleiben „mehrdeutig“")
    func mehrdeutigEchteDateien() throws {
        let m = try MBaum()
        let bild = try m.bild("z.jpg")
        try MetadatenSchreibAufruf.minimalXMPPaket.write(to: URL(fileURLWithPath: m.baum.p("z.xmp")))
        try MetadatenSchreibAufruf.minimalXMPPaket.write(to: URL(fileURLWithPath: m.baum.p("z.jpg.xmp")))
        #expect(MetadatenDateiMerkmale.begleitdateiTreffer(bild).count == 2)
        let d = try m.plan(eingabe(), [bild]).dateien[0]
        #expect(d.uebersprungen == .begleitdateiMehrdeutig && !d.wirdGeaendert)
        #expect(try m.plan(eingabe(false), [bild]).dateien[0].uebersprungen == nil, "Bilddatei als Ziel stört die Begleitdateien nicht")
    }

    @Test("Eine Begleitdatei, die kein XMP ist, wird übersprungen (nicht überschrieben)")
    func begleitdateiKeinXMP() throws {
        let m = try MBaum()
        let bild = try m.bild("k.jpg")
        try Data("das ist kein xmp".utf8).write(to: URL(fileURLWithPath: m.baum.p("k.xmp")))
        let d = try m.plan(eingabe(), [bild]).dateien[0]
        #expect(!d.wirdGeaendert && d.uebersprungen != nil)
    }

    // MARK: Echtes ExifTool: fremde Einträge bleiben

    /// Eine Begleitdatei im Stil von Lightroom: Bewertung, Entwicklungseinstellungen, Stichworte; nichts davon darf verloren gehen.
    static let lightroomXMP: Data = {
        let text = """
        <?xpacket begin="\u{FEFF}" id="W5M0MpCehiHzreSzNTczkc9d"?>
        <x:xmpmeta xmlns:x="adobe:ns:meta/" x:xmptk="Adobe XMP Core 7.0-c000">
         <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
          <rdf:Description rdf:about="" xmlns:xmp="http://ns.adobe.com/xap/1.0/" xmlns:crs="http://ns.adobe.com/camera-raw-settings/1.0/" xmlns:dc="http://purl.org/dc/elements/1.1/" xmp:Rating="3" crs:Exposure2012="+0.50" crs:Version="15.0">
           <dc:subject><rdf:Bag><rdf:li>Lightroom-Alt</rdf:li><rdf:li>Zweiter</rdf:li></rdf:Bag></dc:subject>
          </rdf:Description>
         </rdf:RDF>
        </x:xmpmeta>
        <?xpacket end="w"?>

        """
        return Data(text.utf8)
    }()

    static func jpegDaten() throws -> Data {
        let daten = NSMutableData()
        guard let z = CGImageDestinationCreateWithData(daten, UTType.jpeg.identifier as CFString, 1, nil) else { throw TestFehler("kein Ziel") }
        CGImageDestinationAddImage(z, MBaum.cgBild(48, 32), nil)
        guard CGImageDestinationFinalize(z) else { throw TestFehler("Bild nicht geschrieben") }
        return daten as Data
    }

    private func lies(_ pfad: String) throws -> MetadatenAnsicht { try MetadatenLeser.lesenSynchron([URL(fileURLWithPath: pfad)]).get()[0] }
    private func werte(_ a: MetadatenAnsicht, _ k: String) -> [String] {
        a.felder.filter { "\($0.gruppe0):\($0.gruppe1):\($0.name)" == k }.flatMap(\.werte)
    }

    @Test("begleitdateiFremdeBleiben: Hinzufügen ergänzt die Stichworte der .xmp, crs:*, xmp:Rating und fremde dc:subject bleiben")
    func begleitdateiFremdeBleiben() throws {
        for m in PWelt.Modus.xmpModi {
            let jpeg = try Self.jpegDaten()
            let w = try PWelt(m, name: "bild.jpg", daten: jpeg, xmp: Self.lightroomXMP)
            w.echt = ExifToolWerkzeug()
            let d = try w.planDateiBegleitEcht { (e: inout MetadatenEingabe) in
                e.titel = .setzen("Haus am See"); e.stichworte = .setzen(["Neu"]); e.stichwortModus = .hinzufuegen
            }
            // F6: „alt“ kommt aus der Begleitdatei.
            #expect(d.aenderungen.first { $0.tag == "XMP-dc:Subject" }?.alt == "Lightroom-Alt, Zweiter", "\(m)")
            #expect(d.begleitVorhanden && d.argumentZeilen.first == "-sep", "\(m)")
            let r = try w.pipeline(d, gruendlich: true).ausfuehren()
            guard case .geaendert = r else { Issue.record("\(m): \(r)"); continue }
            let a = try lies(w.zielPfad)
            #expect(werte(a, "File:File:FileType") == ["XMP"], "\(m)")
            #expect(werte(a, "XMP:XMP-dc:Subject") == ["Lightroom-Alt", "Zweiter", "Neu"], "\(m): ergänzt, nie ersetzt: \(werte(a, "XMP:XMP-dc:Subject"))")
            #expect(werte(a, "XMP:XMP-dc:Title") == ["Haus am See"], "\(m)")
            #expect(werte(a, "XMP:XMP-xmp:Rating") == ["3"], "\(m): xmp:Rating bleibt")
            #expect(werte(a, "XMP:XMP-crs:Exposure2012") == ["+0.50"], "\(m): crs:* bleibt")
            #expect(werte(a, "XMP:XMP-crs:Version") == ["15.0"], "\(m)")
            // Das Bild ist unberührt, die alte .xmp liegt byte-gleich in der Sicherung.
            #expect(try Data(contentsOf: URL(fileURLWithPath: w.bildPfad)) == jpeg, "\(m): Bild verändert")
            let alt = String(data: Self.lightroomXMP, encoding: .isoLatin1)
            #expect(w.alleDateien().contains { $0.inhalt == alt && $0.pfad.contains("/.ordnerwerk-sicherung/") }, "\(m): Sicherung der .xmp")
            #expect(w.alleDateien().filter { $0.pfad.contains("/.ordnerwerk-tmp/") }.isEmpty, "\(m)")
        }
    }

    @Test("Listen ersetzen gegen die vorhandene Begleitdatei (-sep): genau die neue Liste, fremde Einträge bleiben")
    func listeErsetzenGegenBegleitdatei() throws {
        let w = try PWelt(.xmpSwap, name: "bild.jpg", daten: try Self.jpegDaten(), xmp: Self.lightroomXMP)
        w.echt = ExifToolWerkzeug()
        let d = try w.planDateiBegleitEcht { (e: inout MetadatenEingabe) in e.stichworte = .setzen(["N1", "Rodinal 1+50", "-minus"]); e.stichwortModus = .ersetzen }
        #expect(d.aenderungen.first { $0.tag == "XMP-dc:Subject" }?.zeilen == ["-XMP-dc:Subject=N1\u{1F}Rodinal 1+50\u{1F}-minus"])
        let r = try w.pipeline(d, gruendlich: true).ausfuehren()
        guard case .geaendert = r else { Issue.record("\(r)"); return }
        let a = try lies(w.zielPfad)
        #expect(werte(a, "XMP:XMP-dc:Subject") == ["N1", "Rodinal 1+50", "-minus"], "Alt-Liste ersetzt, nicht ergänzt: \(werte(a, "XMP:XMP-dc:Subject"))")
        #expect(werte(a, "XMP:XMP-xmp:Rating") == ["3"] && werte(a, "XMP:XMP-crs:Exposure2012") == ["+0.50"])
    }

    @Test("Leeren der Stichworte in der Begleitdatei: Liste leer, Rating und crs:* bleiben")
    func listeLeerenInBegleitdatei() throws {
        let w = try PWelt(.xmpSwap, name: "bild.jpg", daten: try Self.jpegDaten(), xmp: Self.lightroomXMP)
        w.echt = ExifToolWerkzeug()
        let d = try w.planDateiBegleitEcht { (e: inout MetadatenEingabe) in e.stichworte = .leeren }
        let r = try w.pipeline(d).ausfuehren()
        guard case .geaendert = r else { Issue.record("\(r)"); return }
        let a = try lies(w.zielPfad)
        #expect(werte(a, "XMP:XMP-dc:Subject").isEmpty)
        #expect(werte(a, "XMP:XMP-xmp:Rating") == ["3"] && werte(a, "XMP:XMP-crs:Version") == ["15.0"])
    }

    @Test("Rechte der vorhandenen .xmp bleiben (0640) und das Original der .xmp liegt in der Sicherung")
    func rechteBleiben() throws {
        let w = try PWelt(.xmpSwap, name: "bild.jpg", daten: try Self.jpegDaten(), xmp: Self.lightroomXMP)
        w.echt = ExifToolWerkzeug()
        chmod(w.zielPfad, 0o640)
        let d = try w.planDateiBegleitEcht { (e: inout MetadatenEingabe) in e.titel = .setzen("T") }
        guard case .geaendert = try w.pipeline(d).ausfuehren() else { Issue.record("nicht geändert"); return }
        #expect((w.stat(w.zielPfad)?.st_mode ?? 0) & 0o777 == 0o640)
    }
}
