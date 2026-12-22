import Testing
import Foundation
import Darwin
@testable import Ordnerwerk

/// Block 5, Teilblock 5a: Plan (Listenform, Identität, Hash, Vorabprüfungen), Schreibaufruf, Prozess und Prüfung. Reine Logik und
/// echte Dateien in Wegwerf-Ordnern; das echte ExifTool kommt in `MetadatenSchreibMessTests`.
@Suite struct MetadatenSchreibenTests {
    private let w = ".ordnerwerk-tmp-" + UUID().uuidString

    // MARK: T-A3 / T-A4: Argumentliste

    @Test func argumentliste() {
        let a = MetadatenSchreibAufruf.argumente(arbeitsname: w)
        #expect(a == ["-@", w + ".args", "-overwrite_original_in_place", "--", w])
        #expect(MetadatenSchreibAufruf.argumenteErlaubt(a))
        // Nie -m, -o, -overwrite_original, -P, nie ein Nutzerpfad, nie ein Name ohne Präfix.
        for verboten in ["-m", "-o", "-overwrite_original", "-P", "-stay_open"] {
            var b = a; b.insert(verboten, at: 2)
            #expect(!MetadatenSchreibAufruf.argumenteErlaubt(b), "\(verboten)")
        }
        #expect(!MetadatenSchreibAufruf.argumenteErlaubt(["-@", "x.args", "-overwrite_original_in_place", "--", "x"]))
        #expect(!MetadatenSchreibAufruf.argumenteErlaubt(["-@", "/Users/x/a.jpg.args", "-overwrite_original_in_place", "--", "/Users/x/a.jpg"]))
        #expect(!MetadatenSchreibAufruf.argumenteErlaubt(["-@", w + ".args", "-overwrite_original", "--", w]))
        #expect(!MetadatenSchreibAufruf.argumenteErlaubt(["-@", w + ".args", "-overwrite_original_in_place", "--", w + "ä"]))
    }

    @Test func argumentlisteNurPraefixNamen() {
        #expect(MetadatenSchreibAufruf.istArbeitsname(w))
        #expect(!MetadatenSchreibAufruf.istArbeitsname("IMG_0001.jpg"))
        #expect(!MetadatenSchreibAufruf.istArbeitsname(".ordnerwerk-tmp-nicht-eine-uuid"))
        #expect(!MetadatenSchreibAufruf.istArbeitsname(w + ".args"))
    }

    // MARK: Argumentdatei (6.1)

    private func datei(_ e: (inout MetadatenEingabe) -> Void, felder: [String: Any] = [:], typ: String = "JPEG") -> MetadatenPlanDatei {
        var eingabe = MetadatenEingabe(); e(&eingabe)
        var obj: [String: Any] = ["File:File:FileType": typ]
        for (k, v) in felder { obj[k] = v }
        var m = MetadatenDateiMerkmale(pfad: typ == "PNG" ? "/t/a.png" : "/t/a.jpg"); m.groesse = 1000
        let q = MetadatenPlaner.Quelle(ansicht: MetadatenLesen.ansicht(pfad: m.pfad, objekt: obj), merkmale: m)
        return MetadatenPlaner.planen(eingabe, quellen: [q], aktuellesJahr: 2026).dateien[0]
    }

    private func text(_ d: Data) -> [String] {
        let s = String(decoding: d, as: UTF8.self)
        return s.hasSuffix("\n") ? String(s.dropLast()).components(separatedBy: "\n") : s.components(separatedBy: "\n")
    }

    @Test func argumentdateiFormat() throws {
        let d = datei { $0.titel = .setzen("Haus"); $0.stichworte = .setzen(["a", "b"]) }
        let z = text(try MetadatenSchreibAufruf.argumentdatei(d, umkodieren: false, quelleName: nil).get())
        #expect(z.prefix(2) == ["-sep", "\u{1F}"])
        #expect(z.contains("-IPTC:CodedCharacterSet=UTF8") && z.contains("-XMP-dc:Title=Haus"))
        #expect(z.allSatisfy { !$0.isEmpty && !$0.hasPrefix("#") })
        #expect(z.contains("-XMP-dc:Subject=a\u{1F}b"))
        // Ohne Listen kein -sep.
        let e = datei { $0.titel = .setzen("Haus") }
        #expect(!text(try MetadatenSchreibAufruf.argumentdatei(e, umkodieren: false, quelleName: nil).get()).contains("-sep"))
    }

    @Test func iimOhneTagWennKeinFeld() throws {
        // PNG und „nur XMP“: kein IIM-Feld, also auch kein IPTC:CodedCharacterSet (Entwurf M9, PNG-Fall).
        let png = datei({ $0.titel = .setzen("Haus") }, typ: "PNG")
        #expect(!png.argumentZeilen.contains { $0.hasPrefix("-IPTC:") })
        let xmp = datei { $0.titel = .setzen("Haus"); $0.optionen.nurXMP = true }
        #expect(!text(try MetadatenSchreibAufruf.argumentdatei(xmp, umkodieren: false, quelleName: nil).get()).contains { $0.hasPrefix("-IPTC:") })
        let iim = datei { $0.titel = .setzen("Haus") }
        #expect(iim.argumentZeilen.first == "-IPTC:CodedCharacterSet=UTF8")
    }

    @Test func umkodierenBlockStehtVorDemZeichensatz() throws {
        let d = datei({ $0.titel = .setzen("Haus"); $0.stichworte = .setzen(["a"]); $0.optionen.iimAltUmkodieren = true },
                      felder: ["IPTC:IPTC:ObjectName": "Mu\u{00FC}ller"])
        let q = w + ".quelle"
        let z = text(try MetadatenSchreibAufruf.argumentdatei(d, umkodieren: true, quelleName: q).get())
        let i = try #require(z.firstIndex(of: "-charset"))
        #expect(Array(z[i...(i + 5)]) == ["-charset", "iptc=latin1", "-tagsFromFile", q, "-IPTC:all", "-IPTC:CodedCharacterSet=UTF8"])
        #expect(z.filter { $0 == "-IPTC:CodedCharacterSet=UTF8" }.count == 1)
        #expect(z.prefix(2) == ["-sep", "\u{1F}"] && i == 2)
        // Ohne gültigen Namen der zweiten Datei keine Argumentdatei.
        #expect(MetadatenSchreibAufruf.argumentdatei(d, umkodieren: true, quelleName: "x.quelle") == .failure(.verweigert("argumente.quelle")))
        #expect(MetadatenSchreibAufruf.argumentdatei(d, umkodieren: true, quelleName: nil) == .failure(.verweigert("argumente.quelle")))
    }

    @Test func wertMitSteuerzeichen() {
        // Ein Wert mit U+001F in einer Textzeile oder ein Eintrag mit dem Trenner wird verweigert (Befund N-4).
        let text = MPlanDatei([MAenderung("XMP-dc:Title", .xmp, neu: "a\u{1F}b")])
        #expect(MetadatenSchreibAufruf.argumentdatei(text, umkodieren: false, quelleName: nil) == .failure(.verweigert("argumente.steuerzeichen")))
        let liste = MPlanDatei([MAenderung("XMP-dc:Subject", .xmp, neu: "a, b, c", zeilen: ["-XMP-dc:Subject=a\u{1F}b\u{1F}c"], eintraege: ["a", "b\u{1F}c"])])
        #expect(MetadatenSchreibAufruf.argumentdatei(liste, umkodieren: false, quelleName: nil) == .failure(.verweigert("argumente.steuerzeichen")))
        // Der Plan selbst lässt das Zeichen nie durch.
        let d = datei { $0.titel = .setzen("a\u{1F}b"); $0.stichworte = .setzen(["x\u{1F}y"]) }
        #expect(d.argumentZeilen.filter { $0.contains("\u{1F}") }.count == 1)   // nur das `-sep`-Argument; die Einzel-Stichwortliste braucht keinen Trenner
        #expect(d.argumentZeilen.contains("-XMP-dc:Title=ab") && d.argumentZeilen.contains("-XMP-dc:Subject=xy"))
    }

    @Test func argumentdateiVerweigertFremdeZeilen() {
        for z in ["-m", "-o", "-execute", "-overwrite_original", "-P", "# Kommentar", "", "Name.jpg", "-TAG=a\nb", "-XMP-dc:Title=Mu\u{0308}ller"] {
            let d = MPlanDatei([MAenderung("XMP-dc:Title", .xmp, neu: "x", zeilen: [z])])
            #expect(MetadatenSchreibAufruf.argumentdatei(d, umkodieren: false, quelleName: nil).isFailure, Comment(rawValue: "Zeile \(z.debugDescription)"))
        }
    }

    // MARK: Werte trimmen (N-1)

    @Test func wertGetrimmt() {
        let d = datei { $0.titel = .setzen("  Rand \t"); $0.copyright = .setzen("\u{00A0}Ende Leer  ") }
        #expect(d.argumentZeilen.contains("-XMP-dc:Title=Rand"))
        #expect(d.argumentZeilen.contains("-XMP-dc:Rights=Ende Leer"))
    }

    @Test func wertMitLeerzeichenAmRand() {
        // Auch die Einträge, die schon in der Datei stehen, werden getrimmt: sonst ginge ein Rand-Leerzeichen durch ExifTool verloren.
        let d = datei({ $0.stichworte = .setzen(["neu"]) }, felder: ["XMP:XMP-dc:Subject": ["alt  ", "  zwei"]])
        let l = d.aenderungen.first { $0.tag == "XMP-dc:Subject" }?.eintraege
        #expect(l == ["alt", "zwei", "neu"])
    }

    @Test func wertMitBackslash() throws {
        let d = datei { $0.titel = .setzen("Pfad C:\\Bilder\\") }
        #expect(d.argumentZeilen.contains("-XMP-dc:Title=Pfad C:\\Bilder\\"))
        let z = text(try MetadatenSchreibAufruf.argumentdatei(d, umkodieren: false, quelleName: nil).get())
        #expect(z.contains("-XMP-dc:Title=Pfad C:\\Bilder\\"))
    }

    // MARK: Auswertung (5.1)

    private func aus(_ stdout: String, _ stderr: String = "", _ status: Int32 = 0) -> ExifToolAusgabe {
        ExifToolAusgabe(stdout: Data(stdout.utf8), stderr: stderr, status: status)
    }

    @Test func auswertungErfolgNurMitGenauEinerZeile() {
        #expect(MetadatenSchreibAufruf.auswerten(aus("    1 image files updated\n")) == .ok)
        func code(_ a: ExifToolAusgabe) -> String? {
            if case .fehlgeschlagen(let c, _) = MetadatenSchreibAufruf.auswerten(a) { return c } else { return nil }
        }
        #expect(code(aus("    1 image files updated\n", "Warning: Not a floating point number for ExifIFD:FNumber")) == "exiftool.warnung")
        #expect(code(aus("Nothing to do.\n", "Warning: Tag 'Foo:Bar' is not defined", 1)) == "exiftool.exit")
        #expect(code(aus("Nothing to do.\n")) == "exiftool.nichtsZuTun")                       // exit1NothingToDo ohne Exit-Code
        #expect(code(aus("    1 image files updated\nzusätzlich\n")) == "exiftool.stdout")    // stdoutZusaetzlicheZeile
        #expect(code(aus("    1 image files unchanged\n")) == "exiftool.unveraendert")
        #expect(code(aus("    1 image files weren't updated due to errors\n", "Error: Not a valid JPG", 1)) == "exiftool.fehler")
        #expect(code(aus("    1 image files updated\n", "Error: x")) == "exiftool.fehler")
        #expect(code(aus("    2 image files updated\n")) == "exiftool.stdout")                // zusammenfassungsZeile
        #expect(code(aus("")) == "exiftool.stdout")
        #expect(code(aus("    1 image files updated\n", "irgendein Text")) == "exiftool.stderr")
        #expect(code(aus("    1 image files updated\n", "", 2)) == "exiftool.exit")
    }

    @Test func meldungAufDreihundertZeichenGekuerzt() {
        guard case .fehlgeschlagen(_, let m) = MetadatenSchreibAufruf.auswerten(aus("x", String(repeating: "Warning: x", count: 100))) else { Issue.record("kein Fehler"); return }
        #expect(m.count <= 300)
    }

    @Test func positivlisteEnthaeltNurDieGemesseneWarnungUndSchalterAus() {
        #expect(MetadatenSchreibAufruf.positivliste.count == 1)
        #expect(MetadatenSchreibAufruf.positivliste.first?.pattern.contains("Excessive number of items") == true)
        #expect(MetadatenSchreibAufruf.vorbestehendeWarnungenZulassen == false)
    }

    @Test func vorbestehendeWarnungNurMitHash() {
        let warn = "Warning: [minor] Bad format (0) for IFD0 entry 5"
        let a = aus("    1 image files updated\n", warn)
        // Schalter aus ⇒ jede Warnung ist ein Fehler, auch eine, die schon beim Lesen stand.
        #expect(MetadatenSchreibAufruf.auswerten(a, vorbestehend: [MetadatenSchreibAufruf.normalisiert(warn)]) ==
                .fehlgeschlagen(code: "exiftool.warnung", meldung: warn))
        // Schalter an (nur im Test): nur dieselbe Meldung wie beim Lesen zählt, sonst weiter Fehler.
        #expect(MetadatenSchreibAufruf.auswerten(a, vorbestehend: [MetadatenSchreibAufruf.normalisiert(warn)], zulassen: true)
                == .okMitVorbestehenderWarnung([warn]))
        #expect(!MetadatenSchreibAufruf.auswerten(a, vorbestehend: ["etwas anderes"], zulassen: true).istOK)
        // Den Hash verlangt die Prüfung: ohne Hash (Pflicht) ist es ein Befund.
        let vorher = MAnsicht(["File:File:FileType": "TIFF"])
        let b = MetadatenPruefung.pruefen(.init(vorher: vorher, nachher: vorher, aenderungen: [], erwarteterTyp: "TIFF", groesseVorher: 10, groesseNachher: 10, hashPflicht: true))
        #expect(b == [.hashFehlt])
        #expect(MetadatenSchreibAufruf.normalisiert("Warning: [Minor] Text") == "Text")
    }

    // MARK: Zeitgrenze (8.3) und Prozess

    @Test func zeitgrenzeFormel() {
        #expect(MetadatenSchreibAufruf.zeitgrenze(groesse: 0, netz: false) == 30)
        #expect(MetadatenSchreibAufruf.zeitgrenze(groesse: 200_000_000, netz: false) == 40)
        #expect(MetadatenSchreibAufruf.zeitgrenze(groesse: 0, netz: true) == 120)
        #expect(MetadatenSchreibAufruf.zeitgrenze(groesse: 20_000_000, netz: true) == 130)
    }

    /// Ein „Perl“, das nur ein Shell-Skript ist: so lassen sich Zeit, Abbruch und Arbeitsordner prüfen.
    private func falschesPerl(_ koerper: String) throws -> (perl: String, aufraeumen: () -> Void) {
        let t = FileManager.default.temporaryDirectory.appendingPathComponent("ow-fp-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: t, withIntermediateDirectories: true)
        let f = t.appendingPathComponent("perl")
        try ("#!/bin/sh\n" + koerper + "\n").write(to: f, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: f.path)
        return (f.path, { try? FileManager.default.removeItem(at: t) })
    }

    @Test func zeitgrenzeBeendetProzess() throws {
        let (perl, weg) = try falschesPerl("sleep 30"); defer { weg() }
        let start = Date()
        let r = ExifToolProzess.lauf([], perl: perl, zeitgrenze: 1)
        #expect(r == .failure(.zeitgrenze))
        #expect(Date().timeIntervalSince(start) < 10)
    }

    @Test func fortschrittVerlaengertFrist() throws {
        // Der Prozess braucht 3 s, die Grundfrist ist 1 s: mit Fortschritt (alle 0,3 s, +1 s, höchstens das Vierfache) gelingt es.
        let (perl, weg) = try falschesPerl("sleep 3; echo fertig"); defer { weg() }
        let ohne = ExifToolProzess.lauf([], perl: perl, zeitgrenze: 1)
        #expect(ohne == .failure(.zeitgrenze))
        let mit = ExifToolProzess.lauf([], perl: perl, zeitgrenze: 1, fortschritt: { true }, fortschrittIntervall: 0.3, fortschrittPlus: 1)
        guard case .success(let a) = mit else { Issue.record("\(mit)"); return }
        #expect(String(decoding: a.stdout, as: UTF8.self).contains("fertig"))
        // Höchstens das Vierfache: ein Prozess, der 30 s hängt, wird auch mit Fortschritt nach 4 s beendet.
        let (perl2, weg2) = try falschesPerl("sleep 30"); defer { weg2() }
        let start = Date()
        let h = ExifToolProzess.lauf([], perl: perl2, zeitgrenze: 1, fortschritt: { true }, fortschrittIntervall: 0.2, fortschrittPlus: 1)
        #expect(h == .failure(.zeitgrenze))
        #expect(Date().timeIntervalSince(start) < 12)
    }

    @Test func fortschrittVerlaengertFristOhneWachstumNicht() throws {
        let (perl, weg) = try falschesPerl("sleep 3"); defer { weg() }
        let r = ExifToolProzess.lauf([], perl: perl, zeitgrenze: 1, fortschritt: { false }, fortschrittIntervall: 0.2)
        #expect(r == .failure(.zeitgrenze))
    }

    @Test func abbruchBeendetProzess() throws {
        let (perl, weg) = try falschesPerl("sleep 30"); defer { weg() }
        let start = Date()
        let r = ExifToolProzess.lauf([], perl: perl, zeitgrenze: 60, abbruch: { Date().timeIntervalSince(start) > 0.5 })
        #expect(r == .failure(.abgebrochen))
        #expect(Date().timeIntervalSince(start) < 10)
        // Ein Prozess, der SIGTERM ignoriert, wird hart beendet.
        let (perl2, weg2) = try falschesPerl("trap '' TERM\nwhile :; do :; done"); defer { weg2() }
        let s2 = Date()
        let r2 = ExifToolProzess.lauf([], perl: perl2, zeitgrenze: 60, abbruch: { Date().timeIntervalSince(s2) > 0.5 })
        #expect(r2 == .failure(.abgebrochen))
        #expect(Date().timeIntervalSince(s2) < 12)
    }

    @Test func prozessLaeuftImArbeitsordner() throws {
        let (perl, weg) = try falschesPerl("pwd -P"); defer { weg() }
        let b = try TestBaum()
        let r = ExifToolProzess.lauf([], perl: perl, arbeitsordner: b.pfad)
        guard case .success(let a) = r else { Issue.record("\(r)"); return }
        #expect(String(decoding: a.stdout, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) == b.pfad)
    }

    @Test func wacheVerlaengertBisZumHoechstwert() {
        let w = ExifToolWache(frist: 10, hoechstens: 25) {}
        #expect(w.verlaengern(um: 10) && w.aktuelleFrist == 20)
        #expect(w.verlaengern(um: 10) && w.aktuelleFrist == 25)
        #expect(!w.verlaengern(um: 10) && w.aktuelleFrist == 25)
        w.abbrechen()
    }

    @Test func schreibenVerweigertNutzerdateien() throws {
        let b = try TestBaum()
        let original = try b.datei("a.jpg", "x")
        let d = MPlanDatei([MAenderung("XMP-dc:Title", .xmp, neu: "x")])
        // Name ohne Präfix: ExifTool wird nicht gestartet.
        let r = MetadatenSchreibAufruf.schreiben(.init(arbeitsordner: b.pfad, arbeitsname: "a.jpg", datei: d, originalInode: nil))
        #expect(r == .failure(.verweigert("name.praefix")))
        #expect(String(data: try Data(contentsOf: URL(fileURLWithPath: original)), encoding: .utf8) == "x")
    }

    @Test func hartlinkAlsArbeitsnameAbgelehnt() throws {
        let b = try TestBaum()
        let original = try b.datei("a.jpg", "x")
        let name = String(decoding: Commander.neuerZwischenname(), as: UTF8.self)
        try b.ordner("A")
        #expect(link(original, b.p("A/" + name)) == 0)   // ein hartes Link auf das Original
        var st = stat(); lstat(original, &st)
        let d = MPlanDatei([MAenderung("XMP-dc:Title", .xmp, neu: "x")])
        let r = MetadatenSchreibAufruf.schreiben(.init(arbeitsordner: b.p("A"), arbeitsname: name, datei: d, originalInode: UInt64(st.st_ino)))
        #expect(r == .failure(.verweigert("arbeitskopie.ungeeignet")))
        // Auch ohne bekannte Inode scheitert es an `st_nlink == 1`.
        #expect(!MetadatenSchreibAufruf.arbeitskopieGeeignet(ordner: b.p("A"), name: name, originalInode: nil))
        // Eine gleiche Inode wie das Original ist nie geeignet (auch wenn nlink 1 wäre).
        unlink(original)
        #expect(!MetadatenSchreibAufruf.arbeitskopieGeeignet(ordner: b.p("A"), name: name, originalInode: UInt64(st.st_ino)))
        #expect(MetadatenSchreibAufruf.arbeitskopieGeeignet(ordner: b.p("A"), name: name, originalInode: nil))
    }

    @Test func minimalXMPPaketHatDieGemesseneGroesse() {
        #expect(MetadatenSchreibAufruf.minimalXMPPaket.count == 229)   // Entwurf nennt 233; der Text darunter ergibt 229 Byte
        #expect(!MetadatenSchreibAufruf.minimalXMPPaket.isEmpty)
    }

    // MARK: Prüfung (5.2) ohne Datei

    private func felder(_ extra: [String: Any] = [:], typ: String = "JPEG") -> [String: Any] {
        var f: [String: Any] = ["File:File:FileType": typ, "Composite:Composite:ImageSize": "48x32", "EXIF:IFD0:Make": "Testkamera A",
                                "EXIF:ExifIFD:FocalLength": "50.0 mm", "EXIF:IFD0:ImageLength": "32", "System:System:FileSize": "1000"]
        for (k, v) in extra { f[k] = v }
        return f
    }

    private func pruefe(vorher: [String: Any], nachher: [String: Any], aenderungen: [MetadatenAenderung] = [], typ: String = "JPEG",
                        hv: String? = "h", hn: String? = "h", vw: [String] = [], nw: [String] = [], neu: Bool = false,
                        gv: Int64 = 1000, gn: Int64 = 1000) -> [MetadatenPruefung.Befund] {
        MetadatenPruefung.pruefen(.init(vorher: MAnsicht(vorher, warnungen: vw), nachher: MAnsicht(nachher, warnungen: nw), aenderungen: aenderungen,
                                        erwarteterTyp: typ, neueBegleitdatei: neu, groesseVorher: gv, groesseNachher: gn,
                                        hashVorher: hv, hashNachher: hn, hashPflicht: true))
    }

    @Test func restFelderGleichBisAufPositivliste() {
        let titel = MAenderung("XMP-dc:Title", .xmp, neu: "Haus")
        let nachher = felder(["XMP:XMP-dc:Title": "Haus", "File:File:CurrentIPTCDigest": "abc", "Composite:Composite:Aperture": "2.8",
                              "System:System:FileSize": "1200", "System:System:FileModifyDate": "2026:12:22 10:00:00",
                              "File:File:FileTypeExtension": "jpg"])
        #expect(pruefe(vorher: felder(), nachher: nachher, aenderungen: [titel]).isEmpty)
    }

    @Test func gespeichertePruefsummeNurMitIPTC() {
        let v = felder(["Photoshop:Photoshop:IPTCDigest": "aaa"])
        let xmp = MAenderung("XMP-dc:Title", .xmp, neu: "Haus")
        let n = felder(["Photoshop:Photoshop:IPTCDigest": "bbb", "XMP:XMP-dc:Title": "Haus"])
        #expect(pruefe(vorher: v, nachher: n, aenderungen: [xmp]) == [.abweichung(["Photoshop:Photoshop:IPTCDigest"])])
        let iim = MAenderung("IPTC:ObjectName", .iptc, neu: "Haus")
        let m = felder(["Photoshop:Photoshop:IPTCDigest": "bbb", "IPTC:IPTC:ObjectName": "Haus"])
        #expect(pruefe(vorher: v, nachher: m, aenderungen: [iim]).isEmpty)
    }

    @Test func zusaetzlicherSchluesselIstFehler() {
        let titel = MAenderung("XMP-dc:Title", .xmp, neu: "Haus")
        let b = pruefe(vorher: felder(), nachher: felder(["XMP:XMP-dc:Title": "Haus", "EXIF:IFD0:Software": "Fremd", "EXIF:IFD0:Make": "Anders"]),
                       aenderungen: [titel])
        #expect(b == [.abweichung(["EXIF:IFD0:Make", "EXIF:IFD0:Software"])])
    }

    @Test func focalLengthAenderungIstFehler() {
        // `FocalLength` und `ImageLength` enden auf „Length“, sind aber keine Offset-Tags (Prüfbefund M2-3).
        let titel = MAenderung("XMP-dc:Title", .xmp, neu: "Haus")
        let n = felder(["XMP:XMP-dc:Title": "Haus", "EXIF:ExifIFD:FocalLength": "85.0 mm", "EXIF:IFD0:ImageLength": "99"])
        #expect(pruefe(vorher: felder(), nachher: n, aenderungen: [titel]) == [.abweichung(["EXIF:ExifIFD:FocalLength", "EXIF:IFD0:ImageLength"])])
    }

    @Test func offsetTagsNurMitHash() {
        let titel = MAenderung("XMP-dc:Title", .xmp, neu: "Haus")
        let v = felder(["EXIF:IFD0:StripOffsets": "8", "EXIF:IFD1:ThumbnailOffset": "100"])
        let n = felder(["XMP:XMP-dc:Title": "Haus", "EXIF:IFD0:StripOffsets": "5000", "EXIF:IFD1:ThumbnailOffset": "5100"])
        #expect(pruefe(vorher: v, nachher: n, aenderungen: [titel]).isEmpty)                                   // gleicher Hash
        #expect(pruefe(vorher: v, nachher: n, aenderungen: [titel], hv: "a", hn: "b").contains(.hashUngleich))
        #expect(pruefe(vorher: v, nachher: n, aenderungen: [titel], hv: nil, hn: nil)
            == [.offsetOhneHash(["EXIF:IFD0:StripOffsets", "EXIF:IFD1:ThumbnailOffset"]), .hashFehlt])
        // Eine Offset-Namensliste gilt nur in den genannten Gruppen: derselbe Name woanders ist eine gewöhnliche Abweichung.
        let n2 = felder(["XMP:XMP-dc:Title": "Haus", "XMP:XMP-x:StripOffsets": "1"])
        #expect(pruefe(vorher: felder(), nachher: n2, aenderungen: [titel]) == [.abweichung(["XMP:XMP-x:StripOffsets"])])
    }

    @Test func iimRahmenNurWennIIMGeschriebenWurde() {
        let iim = MAenderung("IPTC:ObjectName", .iptc, neu: "Haus")
        let rahmen: [String: Any] = ["IPTC:IPTC:ObjectName": "Haus", "IPTC:IPTC:CodedCharacterSet": "UTF8", "IPTC:IPTC:EnvelopeRecordVersion": "4",
                                     "IPTC:IPTC:ApplicationRecordVersion": "4"]
        #expect(pruefe(vorher: felder(), nachher: felder(rahmen), aenderungen: [iim]).isEmpty)
        // Nur XMP geplant, aber ein IIM-Rahmen entstanden: das ist ein Fehler (PNG-Fall).
        let xmp = MAenderung("XMP-dc:Title", .xmp, neu: "Haus")
        var n = rahmen; n["XMP:XMP-dc:Title"] = "Haus"; n["IPTC:IPTC:ObjectName"] = nil
        #expect(pruefe(vorher: felder(), nachher: felder(n), aenderungen: [xmp]).contains {
            if case .abweichung(let k) = $0 { return k.contains("IPTC:IPTC:CodedCharacterSet") } else { return false } })
    }

    @Test func planwerteExakt() {
        let t = MAenderung("XMP-dc:Title", .xmp, neu: "Mu\u{00FC}ller")
        #expect(pruefe(vorher: felder(), nachher: felder(["XMP:XMP-dc:Title": "Mu\u{00FC}ller"]), aenderungen: [t]).isEmpty)
        // NFD in der Datei ist NFC-gleich, andere Buchstaben nicht; Großschreibung zählt.
        #expect(pruefe(vorher: felder(), nachher: felder(["XMP:XMP-dc:Title": "mu\u{00FC}ller"]), aenderungen: [t]) == [.planwert("XMP-dc:Title")])
        #expect(pruefe(vorher: felder(), nachher: felder([:]), aenderungen: [t]) == [.planwert("XMP-dc:Title")])
        // Leeren: das Feld darf nicht mehr da sein.
        let leer = MAenderung("XMP-dc:Title", .xmp, neu: nil)
        #expect(pruefe(vorher: felder(["XMP:XMP-dc:Title": "alt"]), nachher: felder(), aenderungen: [leer]).isEmpty)
        #expect(pruefe(vorher: felder(["XMP:XMP-dc:Title": "alt"]), nachher: felder(["XMP:XMP-dc:Title": "alt"]), aenderungen: [leer]) == [.planwert("XMP-dc:Title")])
        // Liste: Reihenfolge zählt.
        let l = MAenderung("XMP-dc:Subject", .xmp, neu: "a, b", zeilen: ["-XMP-dc:Subject=a\u{1F}b"], eintraege: ["a", "b"])
        #expect(pruefe(vorher: felder(), nachher: felder(["XMP:XMP-dc:Subject": ["a", "b"]]), aenderungen: [l]).isEmpty)
        #expect(pruefe(vorher: felder(), nachher: felder(["XMP:XMP-dc:Subject": ["b", "a"]]), aenderungen: [l]) == [.planwert("XMP-dc:Subject")])
        #expect(pruefe(vorher: felder(), nachher: felder(["XMP:XMP-dc:Subject": ["a", "a", "b"]]), aenderungen: [l]) == [.planwert("XMP-dc:Subject")])
        // Zahlen wie im Plan („2.8“ gleich „2.80“).
        let z = MAenderung("ExifIFD:FNumber", .exif, neu: "2.8")
        #expect(pruefe(vorher: felder(), nachher: felder(["EXIF:ExifIFD:FNumber": "2.8"]), aenderungen: [z]).isEmpty)
        #expect(pruefe(vorher: felder(), nachher: felder(["EXIF:ExifIFD:FNumber": "4"]), aenderungen: [z]) == [.planwert("ExifIFD:FNumber")])
        // Ausgelassene Änderungen werden nicht verlangt.
        var aus = MAenderung("IPTC:ObjectName", .iptc, neu: "x"); aus = MetadatenAenderung(feld: "x", container: .iptc, tag: aus.tag, alt: nil, neu: "x", warnungen: [], zeilen: [])
        #expect(pruefe(vorher: felder(), nachher: felder(), aenderungen: [aus]).isEmpty)
    }

    @Test func typPositivJPEGTIFFPNGXMP() {
        for t in ["JPEG", "TIFF", "PNG"] {
            #expect(pruefe(vorher: felder(typ: t), nachher: felder(typ: t), typ: t).isEmpty)
        }
        // Die Erwartung kommt aus dem Plan, nicht aus „Vorher“: wurde aus der Arbeitskopie etwas anderes (EXV), ist es ein Fehler.
        #expect(pruefe(vorher: felder(typ: "JPEG"), nachher: felder(typ: "EXV"), typ: "JPEG") == [.typ(erwartet: "JPEG", gefunden: "EXV")])
        #expect(pruefe(vorher: felder(typ: "JPEG"), nachher: felder(typ: "JPEG"), typ: "TIFF") == [.typ(erwartet: "TIFF", gefunden: "JPEG")])
        let xmp: [String: Any] = ["File:File:FileType": "XMP", "XMP:XMP-dc:Title": "Haus", "XMP:XMP-x:XMPToolkit": "Image::ExifTool 13.69"]
        let t = MAenderung("XMP-dc:Title", .xmp, neu: "Haus")
        #expect(pruefe(vorher: ["File:File:FileType": "XMP"], nachher: xmp, aenderungen: [t], typ: "XMP", hv: nil, hn: nil, neu: true).isEmpty)
        #expect(pruefe(vorher: ["File:File:FileType": "XMP"], nachher: ["File:File:FileType": "EXV", "XMP:XMP-dc:Title": "Haus"], aenderungen: [t],
                       typ: "XMP", hv: nil, hn: nil, neu: true) == [.typ(erwartet: "XMP", gefunden: "EXV")])
    }

    @Test func neueDateiNurPlanfelder() {
        let t = MAenderung("XMP-dc:Title", .xmp, neu: "Haus")
        let nachher: [String: Any] = ["File:File:FileType": "XMP", "XMP:XMP-dc:Title": "Haus", "XMP:XMP-x:XMPToolkit": "Image::ExifTool 13.69",
                                      "EXIF:IFD0:Make": "Fremd", "XMP:XMP-exif:ExposureTime": "1/100"]
        #expect(pruefe(vorher: ["File:File:FileType": "XMP"], nachher: nachher, aenderungen: [t], typ: "XMP", hv: nil, hn: nil, neu: true)
            == [.neueDateiFremdeFelder(["EXIF:IFD0:Make", "XMP:XMP-exif:ExposureTime"])])
    }

    @Test func bildGroesseGleich() {
        let t = MAenderung("XMP-dc:Title", .xmp, neu: "Haus")
        #expect(pruefe(vorher: felder(), nachher: felder(["XMP:XMP-dc:Title": "Haus", "Composite:Composite:ImageSize": "10x10"]), aenderungen: [t]) == [.bildGroesse])
    }

    @Test func hashUndGroesse() {
        #expect(pruefe(vorher: felder(), nachher: felder(), hv: "a", hn: "b") == [.hashUngleich])
        #expect(pruefe(vorher: felder(), nachher: felder(), hv: "a", hn: nil) == [.hashFehlt])
        #expect(pruefe(vorher: felder(), nachher: felder(), hv: nil, hn: nil) == [.hashFehlt])          // Pflicht in „Gründlich“
        // Größe: nicht unter 90 %, nicht über Original + 10 MiB; kleine Dateien nur „größer als 0“.
        #expect(pruefe(vorher: felder(), nachher: felder(), gv: 1_000_000, gn: 899_999) == [.groesse])
        #expect(pruefe(vorher: felder(), nachher: felder(), gv: 1_000_000, gn: 900_000).isEmpty)
        #expect(pruefe(vorher: felder(), nachher: felder(), gv: 1_000_000, gn: 1_000_000 + 10 * 1_048_576 + 1) == [.groesse])
        #expect(pruefe(vorher: felder(), nachher: felder(), gv: 50_000, gn: 1).isEmpty)
        #expect(pruefe(vorher: felder(), nachher: felder(), gv: 50_000, gn: 0) == [.groesse])
    }

    @Test func exiftoolWarningNeuIstFehler() {
        #expect(pruefe(vorher: felder(), nachher: felder(), vw: [], nw: ["Bad IFD"]) == [.neueWarnung])
        #expect(pruefe(vorher: felder(), nachher: felder(), vw: ["Bad IFD"], nw: ["Bad IFD"]).isEmpty)
        #expect(pruefe(vorher: felder(), nachher: felder(), vw: ["Bad IFD"], nw: ["Bad IFD", "Neu"]) == [.neueWarnung])
    }

    // MARK: Plan: Identität, Hash, Token, Vorabprüfungen

    @Test func planTraegtRohbytes() throws {
        let m = try MBaum()
        // NFD-Name (e + kombinierender Akut): die Rohbytes bleiben, wie das Dateisystem sie liefert.
        let name = "Cafe\u{0301}.jpg"
        let url = try m.bild(name)
        let p = try m.plan({ var e = MetadatenEingabe(); e.titel = .setzen("T"); return e }(), [url])
        let d = p.dateien[0]
        let erwartet: [UInt8] = url.withUnsafeFileSystemRepresentation { f in (0..<strlen(f!)).map { UInt8(bitPattern: f![$0]) } }
        #expect(d.pfadRoh?.bytes == erwartet && d.zielRoh?.bytes == erwartet)
        #expect(d.identitaet != nil && d.identitaet?.kennung.inode != 0)
        // Begleitdatei: Name.xmp als Rohbytes, Endung ersetzt.
        let r = MetadatenPlaner.begleitPfad(Commander.Pfad("/x/Bild.v2.NEF"))
        #expect(r.text == "/x/Bild.v2.xmp")
        #expect(MetadatenPlaner.begleitPfad(Commander.Pfad("/x/ohne")).text == "/x/ohne.xmp")
        #expect(MetadatenPlaner.begleitPfad(Commander.Pfad("/x/.versteckt")).text == "/x/.versteckt.xmp")
    }

    @Test func identitaetHatCtimeUUIDUndElternordner() throws {
        let m = try MBaum()
        let url = try m.bild("a.jpg")
        let pfad = Commander.Pfad(url.path)
        let i = try #require(MetadatenIdentitaet.lesen(pfad, volumeUUID: MetadatenIdentitaet.volumeUUID(von: pfad)))
        #expect(i.ctimeNs > 0 && i.elternIno != 0 && i.kennung.inode != 0 && i.volumeUUID != nil)
        #expect(i.gleich(wie: i))
        // `touch`/xattr ändern die ctime: die Datei ist nicht mehr „dieselbe“.
        usleep(20_000)
        _ = setxattr(url.path, "de.test", "x", 1, 0, 0)
        let j = try #require(MetadatenIdentitaet.lesen(pfad, volumeUUID: i.volumeUUID))
        #expect(j.ctimeNs != i.ctimeNs && !j.gleich(wie: i))
        #expect(j.gleich(wie: i, ctimeZaehlt: false))                // Netz: ctime zählt nicht
        // `Kennung` selbst bleibt ohne ctime (Equatable in bestehenden Tests).
        #expect(i.kennung == j.kennung || i.kennung.mtimeNs == j.kennung.mtimeNs)
    }

    @Test func planHashUndBestaetigungNurUeberBestaetigen() throws {
        let m = try MBaum()
        let url = try m.bild("a.jpg")
        var e = MetadatenEingabe(); e.titel = .setzen("T")
        let p = try m.plan(e, [url])
        let h = p.planHash
        let h2 = try m.plan(e, [url]).planHash
        #expect(h.count == 64 && h == h2)
        // Das Token entsteht nur über `bestaetigen` und trägt den Hash.
        #expect(p.bestaetigen(angezeigteAnzahl: 5) == nil)
        let t = try #require(p.bestaetigen(angezeigteAnzahl: 1))
        #expect(t.planHash == h && t.zuAendern == 1 && p.passt(t))
        // Andere Optionen, andere Werte, andere Datei ⇒ anderer Hash, das alte Token passt nicht mehr.
        var e2 = e; e2.optionen.iimZuLangAuslassen = true
        let p2 = try m.plan(e2, [url])
        #expect(p2.planHash != h && !p2.passt(t))
        var e3 = e; e3.titel = .setzen("Anders")
        #expect(try m.plan(e3, [url]).planHash != h)
        _ = setxattr(url.path, "de.test", "x", 1, 0, 0)   // ctime ändert sich
        #expect(try m.plan(e, [url]).planHash != h)
    }

    @Test func doppelteZiele() {
        var e = MetadatenEingabe(); e.titel = .setzen("T")
        func q(_ pfad: String, typ: String, ino: UInt64 = 0) -> MetadatenPlaner.Quelle {
            var m = MetadatenDateiMerkmale(pfad: pfad); m.groesse = 10
            if ino != 0 {
                var k = Commander.Kennung(art: Commander.Art.datei.rawValue, groesse: 10, mtimeNs: 1, inode: ino, geraet: 1)
                k.volumeUUID = "U"
                m.identitaet = MetadatenIdentitaet(kennung: k, ctimeNs: 1, volumeUUID: "U", elternDev: 1, elternIno: 2, uid: 0, gid: 0, erstelldatumNs: 0, zugriffNs: 0)
                m.volumeSchluessel = "U"
            }
            return .init(ansicht: MetadatenLesen.ansicht(pfad: pfad, objekt: ["File:File:FileType": typ]), merkmale: m)
        }
        // IMG_1.NEF und IMG_1.DNG wollen beide IMG_1.xmp (auch mit anderer Schreibweise).
        let p = MetadatenPlaner.planen(e, quellen: [q("/t/IMG_1.nef", typ: "NEF"), q("/t/IMG_1.dng", typ: "DNG"), q("/t/img_1.cr2", typ: "CR2"),
                                                    q("/t/IMG_2.nef", typ: "NEF")], aktuellesJahr: 2026)
        #expect(p.dateien.map(\.uebersprungen) == [nil, .begleitdateiDoppelt, .begleitdateiDoppelt, nil])
        #expect(p.zuAendern == 2)
        // Dieselbe Datei zweimal (gleiche Inode).
        let q2 = MetadatenPlaner.planen(e, quellen: [q("/t/a.jpg", typ: "JPEG", ino: 7), q("/t/link/a.jpg", typ: "JPEG", ino: 7)], aktuellesJahr: 2026)
        #expect(q2.dateien.map(\.uebersprungen) == [nil, .dateiDoppelt])
    }

    @Test func sicherungBelegtPlatzNachLauf() {
        var e = MetadatenEingabe(); e.titel = .setzen("T")
        func q(_ pfad: String, fs: String, groesse: Int64, typ: String = "JPEG") -> MetadatenPlaner.Quelle {
            var m = MetadatenDateiMerkmale(pfad: pfad); m.groesse = groesse; m.dateisystem = fs; m.volumeSchluessel = fs
            return .init(ansicht: MetadatenLesen.ansicht(pfad: pfad, objekt: ["File:File:FileType": typ]), merkmale: m)
        }
        let p = MetadatenPlaner.planen(e, quellen: [q("/t/a.jpg", fs: "apfs", groesse: 1000), q("/t/b.jpg", fs: "smbfs", groesse: 3000),
                                                    q("/t/c.nef", fs: "apfs", groesse: 9000, typ: "NEF")], aktuellesJahr: 2026)
        #expect(p.zusatzPlatz == 2000 + 9000)                     // APFS (Klon) 2×, sonst 3×; Begleitdateien nicht
        #expect(p.sicherungBelegt == 4000)                        // die Sicherung belegt nach dem Lauf den vollen Platz der Dateien
        let platz = p.platzJeVolume
        let apfs: Int64 = platz["apfs"] ?? -1, smb: Int64 = platz["smbfs"] ?? -1
        #expect(apfs == 1_048_576 + 1000)      // Spitze (1 MiB Begleitdatei) plus dauerhafte Sicherung der JPEG-Datei
        #expect(smb == 9000 + 3000)
    }

    // MARK: Vorabprüfungen (Entwurf 7)

    private func merkmal(_ f: (inout MetadatenDateiMerkmale) -> Void = { _ in }) -> MetadatenDateiMerkmale {
        var m = MetadatenDateiMerkmale(pfad: "/t/a.jpg"); m.groesse = 1000; f(&m); return m
    }

    @Test func vorabpruefungNr3Bis7und13und15() {
        func g(_ f: (inout MetadatenDateiMerkmale) -> Void, begleit: Bool = false) -> MetadatenUebersprungen? {
            MetadatenVorabpruefung.pruefen(merkmal(f), begleitZiel: begleit)
        }
        #expect(g({ _ in }) == nil)
        #expect(g({ $0.dateisystem = "webdav" }) == .laufwerkNichtUnterstuetzt("webdav"))
        #expect(g({ $0.dateisystem = "afpfs" }) == .laufwerkNichtUnterstuetzt("afpfs"))
        #expect(g({ $0.dateisystem = "nfs" }) == .laufwerkNichtUnterstuetzt("nfs"))
        for fs in ["apfs", "hfs", "exfat", "msdos", "smbfs"] { #expect(g({ $0.dateisystem = fs }) == nil, "\(fs)") }
        #expect(g({ $0.volumeNurLesen = true }) == .laufwerkNichtUnterstuetzt("apfs"))
        #expect(g({ $0.flags = MetadatenVorabpruefung.datalessFlag }) == .nurInICloud)
        #expect(g({ $0.geschuetzterOrt = true }) == .geschuetzterOrt)
        for f in [UInt32(UF_IMMUTABLE), UInt32(SF_IMMUTABLE), UInt32(UF_APPEND), UInt32(SF_RESTRICTED)] {
            #expect(g({ $0.flags = f }) == .schutzflag, "Flag \(f)")
        }
        #expect(g({ $0.flags = UInt32(UF_HIDDEN) }) == nil)                    // harmlose Flags
        #expect(g({ $0.elternFlags = UInt32(UF_IMMUTABLE) }) == .schutzflag)
        #expect(g({ $0.gehoertBenutzer = false }) == .fremderBesitzer)
        #expect(g({ $0.dateiSchreibbar = false }) == .schreibgeschuetzt)
        #expect(g({ $0.ordnerSchreibbar = false }) == .ordnerNichtBeschreibbar)
        #expect(g({ $0.aclVerbietet = true }) == .aclVerbietet)
        // Neue Begleitdatei: das Bild bleibt unberührt, nur Ordner und Volume zählen.
        #expect(g({ $0.dateiSchreibbar = false; $0.gehoertBenutzer = false; $0.flags = UInt32(UF_IMMUTABLE) }, begleit: true) == nil)
        #expect(g({ $0.ordnerSchreibbar = false }, begleit: true) == .ordnerNichtBeschreibbar)
        #expect(g({ $0.elternFlags = UInt32(UF_IMMUTABLE) }, begleit: true) == .schutzflag)
        // Ohne POSIX-Besitzer (SMB, exFAT, FAT) entfällt die Besitzerprüfung schon beim Lesen.
        #expect(MetadatenDateiMerkmale.ohnePosixRechte == ["smbfs", "exfat", "msdos"])
    }

    @Test func vorabpruefungImPlan() {
        var e = MetadatenEingabe(); e.titel = .setzen("T")
        func grund(_ f: @escaping (inout MetadatenDateiMerkmale) -> Void, typ: String = "JPEG", pfad: String = "/t/a.jpg") -> MetadatenUebersprungen? {
            var m = MetadatenDateiMerkmale(pfad: pfad); m.groesse = 10; f(&m)
            let q = MetadatenPlaner.Quelle(ansicht: MetadatenLesen.ansicht(pfad: pfad, objekt: ["File:File:FileType": typ]), merkmale: m)
            return MetadatenPlaner.planen(e, quellen: [q], aktuellesJahr: 2026).dateien[0].uebersprungen
        }
        #expect(grund({ $0.flags = UInt32(UF_IMMUTABLE) }) == .schutzflag)
        #expect(grund({ $0.dateiSchreibbar = false }) == .schreibgeschuetzt)
        #expect(grund({ $0.dateisystem = "ftp" }) == .laufwerkNichtUnterstuetzt("ftp"))
        #expect(grund({ $0.flags = MetadatenVorabpruefung.datalessFlag }) == .nurInICloud)
        #expect(grund({ $0.gehoertBenutzer = false }) == .fremderBesitzer)
        #expect(grund({ $0.aclVerbietet = true }) == .aclVerbietet)
        #expect(grund({ $0.begleitdateiVorhanden = true }, typ: "NEF", pfad: "/t/a.nef") == .begleitdateiVorhanden)
        #expect(grund({ _ in }, typ: "BTF", pfad: "/t/a.tif") == .bigTIFF)
        #expect(grund({ _ in }, typ: "HEIC", pfad: "/t/a.heic") == .nurLesen("HEIC"))
        // Eine RAW-Datei mit gesperrten Flags geht trotzdem: das Bild bleibt unberührt, nur eine neue Begleitdatei entsteht.
        #expect(grund({ $0.flags = UInt32(UF_IMMUTABLE) }, typ: "NEF", pfad: "/t/a.nef") == nil)
        // Der Name der Begleitdatei darf 255 Byte nicht überschreiten.
        let lang = "/t/" + String(repeating: "x", count: 252) + ".nef"   // Begleitname 256 Zeichen
        #expect(grund({ _ in }, typ: "NEF", pfad: lang) == .namenZuLang)
    }

    @Test func vorabpruefungFrischNr1Nr2() throws {
        let m = try MBaum()
        let url = try m.bild("a.jpg")
        var e = MetadatenEingabe(); e.titel = .setzen("T")
        let plan = try m.plan(e, [url])
        let d = plan.dateien[0]
        func frisch() -> MetadatenDateiMerkmale { MetadatenDateiMerkmale.lesen(url, umgebung: m.umgebung) }
        #expect(MetadatenVorabpruefung.pruefen(frisch: frisch(), gegen: d) == nil)
        // Nr. 2: die Datei wurde angefasst (xattr ⇒ ctime), geändert, ersetzt.
        usleep(20_000); _ = setxattr(url.path, "de.test", "x", 1, 0, 0)
        #expect(MetadatenVorabpruefung.pruefen(frisch: frisch(), gegen: d) == .hatSichGeaendert)
        // Nr. 1: Verknüpfung, mehrfach verlinkt, fehlt.
        let l = URL(fileURLWithPath: m.baum.p("l.jpg"))
        try FileManager.default.createSymbolicLink(at: l, withDestinationURL: url)
        #expect(MetadatenVorabpruefung.pruefen(frisch: MetadatenDateiMerkmale.lesen(l, umgebung: m.umgebung), gegen: d) == .verknuepfung)
        #expect(link(url.path, m.baum.p("h.jpg")) == 0)
        #expect(MetadatenVorabpruefung.pruefen(frisch: frisch(), gegen: d) == .mehrfachVerlinkt)
        unlink(url.path)
        #expect(MetadatenVorabpruefung.pruefen(frisch: frisch(), gegen: d) == .nichtGefunden)
    }

    @Test func vorabpruefungEchteDateien() throws {
        let m = try MBaum()
        func grund(_ u: URL, nurBegleit: Bool = false) throws -> MetadatenUebersprungen? {
            var e = MetadatenEingabe(); e.titel = .setzen("T"); e.optionen.nurBegleitdatei = nurBegleit
            return try m.plan(e, [u]).dateien[0].uebersprungen
        }
        // Schutzflag uchg
        let a = try m.bild("uchg.jpg")
        #expect(chflags(a.path, UInt32(UF_IMMUTABLE)) == 0)
        defer { chflags(a.path, 0) }
        #expect(try grund(a) == .schutzflag)
        chflags(a.path, 0)
        // Schreibgeschützt 0444
        let b = try m.bild("ro.jpg")
        chmod(b.path, 0o444)
        #expect(try grund(b) == .schreibgeschuetzt)
        // ACL „deny delete“ am Original
        let c = try m.bild("acl.jpg")
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/chmod"); p.arguments = ["+a", "everyone deny delete", c.path]
        try p.run(); p.waitUntilExit()
        defer { let q = Process(); q.executableURL = URL(fileURLWithPath: "/bin/chmod"); q.arguments = ["-N", c.path]; try? q.run(); q.waitUntilExit() }
        #expect(try grund(c) == .aclVerbietet)
        // Ordner nicht beschreibbar (nur Begleitdatei-Ziel prüft das Bild nicht, aber den Ordner)
        let ordner = try m.baum.ordner("zu")
        let d = try m.bild("in.jpg", unterordner: "zu")
        chmod(ordner, 0o555)
        defer { chmod(ordner, 0o755) }
        #expect(try grund(d) == .ordnerNichtBeschreibbar)
        #expect(try grund(d, nurBegleit: true) == .ordnerNichtBeschreibbar)
        chmod(ordner, 0o755)
        // Begleitdatei vorhanden in allen drei Namensformen: seit 5d liest der Plan sie und aktualisiert **sie** (Entwurf 7 Nr. 14, F6).
        for (i, form) in ["x.xmp", "x.jpg.xmp", "x.XMP"].enumerated() {
            let j = try m.bild("x\(i).jpg", unterordner: "f\(i)")
            let neuName = "x\(i)" + form.dropFirst()
            let sidecar = m.baum.p("f\(i)/\(neuName)")
            try MetadatenSchreibAufruf.minimalXMPPaket.write(to: URL(fileURLWithPath: sidecar))
            let d = try m.plan({ var e = MetadatenEingabe(); e.titel = .setzen("T"); e.optionen.nurBegleitdatei = true; return e }(), [j]).dateien[0]
            #expect(d.uebersprungen == nil && d.begleitVorhanden && d.ziel != .datei, Comment(rawValue: form))
            // Ziel ist die vorhandene Datei (gleiche Inode), nicht eine neue `Name.xmp`.
            var sa = stat(), sb = stat()
            #expect(lstat(sidecar, &sa) == 0 && lstat(d.zielRoh?.text ?? "", &sb) == 0 && sa.st_ino == sb.st_ino, Comment(rawValue: form))
            #expect(try grund(j) == nil, "Bilddatei als Ziel stört die Begleitdatei nicht")
        }
        // Weder Paket noch geschützter Ort in einem normalen Wegwerf-Ordner.
        let g = try m.bild("gut.jpg")
        #expect(try grund(g) == nil)
    }

    @Test func schutzlisteGiltAuchFuersSchreiben() throws {
        let m = try MBaum()
        // Ein Bild in `~/Library/…` (hier das Test-Home) ist Stufe C (Warnung) und wird fürs Schreiben gesperrt.
        let ordner = try m.baum.ordner("home/Library/Foo")
        let u = URL(fileURLWithPath: ordner).appendingPathComponent("a.jpg")
        try FileManager.default.copyItem(at: try m.bild("v.jpg"), to: u)
        var e = MetadatenEingabe(); e.titel = .setzen("T")
        #expect(try m.plan(e, [u]).dateien[0].uebersprungen == .geschuetzterOrt)
    }

    // MARK: Commander-Protokoll (additiv)

    @Test func journalZeileExtraIstAdditiv() throws {
        var z = Commander.JournalZeile(t: "absicht")
        z.extra = ["ctime": "123", "hash": "abc"]
        let d = try JSONEncoder().encode(z)
        #expect(try JSONDecoder().decode(Commander.JournalZeile.self, from: d).extra?["hash"] == "abc")
        // Eine alte Zeile ohne `extra` bleibt lesbar.
        let alt = try JSONDecoder().decode(Commander.JournalZeile.self, from: Data(#"{"t":"fertig","nr":1}"#.utf8))
        #expect(alt.extra == nil && alt.nr == 1)
    }

    @Test func volumeFaehigkeitenSwapUndKlon() throws {
        let m = try MBaum()
        let f = SystemVolumeAuskunft().faehigkeiten(fuer: m.pfad)
        if f.dateisystem == "apfs" { #expect(f.renameSwap && f.klonen) }      // gemessen: APFS kann beides
        #expect(VolumeFaehigkeiten.unbekannt().renameSwap == false && VolumeFaehigkeiten.unbekannt().klonen == false)
        #expect(SimVolumes.standard(mount: "/x").renameSwap == false)          // Test-Doppel: Standard aus
    }

    /// Jeder Typ, der `CommanderDateisystem` erfüllt (Quelltext und Tests), delegiert die neuen Methoden an das echte Dateisystem.
    @Test func wrapperDelegiertAlleMethoden() throws {
        let m = try MBaum()
        let inner = SystemDateisystem()
        let kandidaten: [(String, CommanderDateisystem)] = [
            ("System", inner), ("TestDS", TestDS(papierkorb: m.baum.p("trash"))), ("ZaehlDS", ZaehlDS(inner)),
            ("FlagDS", FlagDS(inner, flag: 0, bei: [])),
        ]
        for (name, fs) in kandidaten {
            let a = Commander.Pfad(try m.baum.datei("\(name)-a", "AAA")), b = Commander.Pfad(try m.baum.datei("\(name)-b", "BBB"))
            // tauschen
            try fs.tauschen(a: a, b: b, elternA: nil, elternB: nil)
            #expect(try String(contentsOfFile: a.text, encoding: .utf8) == "BBB" && String(contentsOfFile: b.text, encoding: .utf8) == "AAA", "tauschen \(name)")
            // zeitenSetzen
            try fs.zeitenSetzen(a, zugriffNs: 1_000_000_000_000_000_000, aenderungNs: 1_100_000_000_123_000_000)
            var s = stat(); lstat(a.text, &s)
            #expect(Int64(s.st_mtimespec.tv_sec) == 1_100_000_000 && s.st_mtimespec.tv_nsec == 123_000_000, "zeiten \(name)")
            // erstelldatumSetzen
            try fs.erstelldatumSetzen(a, ns: 900_000_000_000_000_000)
            lstat(a.text, &s)
            #expect(Int64(s.st_birthtimespec.tv_sec) == 900_000_000, "erstelldatum \(name)")
            // rechteUebernehmen
            chmod(b.text, 0o640)
            #expect(try fs.rechteUebernehmen(von: b, auf: a) == 0)
            lstat(a.text, &s)
            #expect(s.st_mode & 0o777 == 0o640, "rechte \(name)")
            // attributeUebertragen(zeiten:): ohne Zeiten bleibt das Änderungsdatum
            lstat(a.text, &s); let vorher = s.st_mtimespec
            _ = try fs.attributeUebertragen(von: b, auf: a, zeiten: false)
            lstat(a.text, &s)
            #expect(s.st_mtimespec.tv_sec == vorher.tv_sec && s.st_mtimespec.tv_nsec == vorher.tv_nsec, "attribute ohne zeiten \(name)")
        }
        // Der Test-Wrapper zählt die Aufrufe als Kill-Punkte.
        let t = TestDS(papierkorb: m.baum.p("trash2"))
        let a = Commander.Pfad(try m.baum.datei("k-a")), b = Commander.Pfad(try m.baum.datei("k-b"))
        try t.tauschen(a: a, b: b, elternA: nil, elternB: nil)
        try t.zeitenSetzen(a, zugriffNs: 0, aenderungNs: 0)
        #expect(t.namen == ["tauschen", "zeiten"])
        t.absturzVor = 3
        #expect(throws: Commander.SimulierterAbsturz.self) { try t.erstelldatumSetzen(a, ns: 1) }
    }

    @Test func tauschenVerweigertUngleicheEltern() throws {
        let m = try MBaum()
        let a = Commander.Pfad(try m.baum.datei("a")), b = Commander.Pfad(try m.baum.datei("b"))
        let fs0 = SystemDateisystem()
        var falsch = try #require(try fs0.kennung(a.eltern))
        falsch.inode &+= 1
        #expect(throws: Commander.DateiFehler.self) { try SystemDateisystem().tauschen(a: a, b: b, elternA: falsch, elternB: nil) }
    }

    @Test func schreibenFreigegebenAusImRelease() {
        #expect(MetadatenSchalter.schreibenFreigegeben == false)
    }
}

private extension Result {
    var isFailure: Bool { if case .failure = self { return true } else { return false } }
}
