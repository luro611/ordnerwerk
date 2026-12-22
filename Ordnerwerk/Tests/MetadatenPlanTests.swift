import Testing
import Foundation
@testable import Ordnerwerk

/// Block 4: Eingabe, Abbildung, Plan und Vorschau (reine Logik, ohne Schreiben).
@Suite struct MetadatenPlanTests {
    private func quelle(_ pfad: String = "/t/a.jpg", typ: String = "JPEG", felder: [String: Any] = [:],
                        merkmale: ((inout MetadatenDateiMerkmale) -> Void)? = nil) -> MetadatenPlaner.Quelle {
        var obj: [String: Any] = ["File:File:FileType": typ]
        for (k, v) in felder { obj[k] = v }
        var m = MetadatenDateiMerkmale(pfad: pfad)
        m.groesse = 1000
        merkmale?(&m)
        return .init(ansicht: MetadatenLesen.ansicht(pfad: pfad, objekt: obj), merkmale: m)
    }

    private func plan(_ e: MetadatenEingabe, _ q: MetadatenPlaner.Quelle...) -> MetadatenPlan {
        MetadatenPlaner.planen(e, quellen: q, aktuellesJahr: 2026)
    }

    private func zeilen(_ p: MetadatenPlan, _ i: Int = 0) -> [String] { p.dateien[i].argumentZeilen }

    /// Einträge einer Liste: eine Zeile `-TAG=a<U+001F>b` (Block 5, Entwurf 6.2); `nil`, wenn es die Zeile nicht gibt.
    private func eintraege(_ z: [String], _ tag: String) -> [String]? {
        guard let l = z.first(where: { $0.hasPrefix(tag + "=") }) else { return nil }
        let r = String(l.dropFirst(tag.count + 1))
        return r.isEmpty ? [] : r.components(separatedBy: "\u{1F}")
    }

    // MARK: Eingabe

    @Test func grenzenDerZahlenUndDesDatums() {
        var e = MetadatenEingabe()
        e.blende = .setzen(0.5); e.brennweite = .setzen(6000)
        e.datum = .setzen(MetadatenDatumAngabe(jahr: 1800))
        e.laenderCode = .setzen("DE")
        let f = Set(e.pruefen(aktuellesJahr: 2026).map(\.feld))
        #expect(f == ["blende", "brennweite", "datum", "laenderCode"])
        e.blende = .setzen(2.8); e.brennweite = .setzen(50)
        e.datum = .setzen(MetadatenDatumAngabe(jahr: 1978, monat: 2, tag: 30))
        e.laenderCode = .setzen("DEU")
        #expect(e.pruefen(aktuellesJahr: 2026).map(\.feld) == ["datum"])
        e.datum = .setzen(MetadatenDatumAngabe(jahr: 1980, monat: 2, tag: 29))
        #expect(e.pruefen(aktuellesJahr: 2026).isEmpty)
        e.datum = .setzen(MetadatenDatumAngabe(jahr: 1980, monat: nil, tag: 3))
        #expect(e.pruefen(aktuellesJahr: 2026).count == 1)
    }

    @Test func satzFuelltEingabeUndFestbrennweiteLiefertBrennweite() {
        var v = MetadatenVoreinstellungen()
        v.kameras = [MetadatenKamera(id: "k", name: "F2", hersteller: "NIKON", modell: "NIKON F2")]
        v.objektive = [MetadatenObjektiv(id: "o", name: "50", brennweiteVon: 50, brennweiteBis: 50, blendeKleinste: 1.4, blendeGroesste: 16)]
        var f = MetadatenSatzFelder(); f.jahr = 1978; f.urheber = "X"; f.filmAlsStichwort = false
        let s = MetadatenSatz(name: "S", kamera: "k", objektiv: "o", film: "weg", felder: f)
        let (e, fehlend) = MetadatenEingabe.aus(satz: s, vorrat: v)
        #expect(e.kamera.aktiv && e.objektiv.aktiv && e.brennweite.wert == 50)
        #expect(e.datum.wert?.jahr == 1978 && e.urheber.wert == "X" && !e.filmAlsStichwort)
        #expect(!e.film.aktiv)
        #expect(fehlend == [.film])
        #expect(e.titel == .nichtAendern)
    }

    // MARK: Text

    @Test func textWirdBereinigtUndAnZeichengrenzeGekuerzt() {
        let b = MetadatenSchreibText.bereinigen("  Mu\u{0308}ller\u{0001}\nTest  ")
        #expect(b.text == "Müller Test" && b.umbruch)
        #expect(Array(b.text.unicodeScalars).contains("ü"))
        let k = MetadatenSchreibText.kuerzen(String(repeating: "Ä", count: 40), maxBytes: 64)
        #expect(k.gekuerzt && k.text.utf8.count == 64 && k.text.count == 32)
        let emoji = MetadatenSchreibText.kuerzen("ab" + "👍🏽" + "cd", maxBytes: 5)
        #expect(emoji.text == "ab" && emoji.gekuerzt)
        let e2 = MetadatenSchreibText.kuerzen("e\u{0301}e\u{0301}e\u{0301}", maxBytes: 3)
        #expect(e2.text.unicodeScalars.count % 2 == 0)
        #expect(!MetadatenSchreibText.kuerzen("kurz", maxBytes: 10).gekuerzt)
    }

    // MARK: Abbildung und Plan

    @Test func kameraUndObjektivInAlleContainer() {
        var e = MetadatenEingabe()
        e.kamera = .setzen(MetadatenKamera(name: "Nikon F2", hersteller: "NIKON CORPORATION", modell: "NIKON F2"))
        e.objektiv = .setzen(MetadatenObjektiv(name: "Nikkor 50", hersteller: "Nikon", modell: "Nikkor-S Auto 50mm f/1.4",
                                               brennweiteVon: 50, brennweiteBis: 50, blendeKleinste: 1.4, blendeGroesste: 16))
        let z = zeilen(plan(e, quelle()))
        #expect(z.contains("-IFD0:Make=NIKON CORPORATION") && z.contains("-XMP-tiff:Make=NIKON CORPORATION"))
        #expect(z.contains("-IFD0:Model=NIKON F2") && z.contains("-XMP-tiff:Model=NIKON F2"))
        #expect(z.contains("-ExifIFD:LensModel=Nikkor-S Auto 50mm f/1.4") && z.contains("-XMP-aux:Lens=Nikkor-S Auto 50mm f/1.4"))
        #expect(z.contains("-ExifIFD:LensInfo=50 50 1.4 16") && z.contains("-XMP-exifEX:LensInfo=50 50 1.4 16"))
        #expect(z.first == "-IPTC:CodedCharacterSet=UTF8" ? true : !z.contains { $0.hasPrefix("-IPTC:") })
        #expect(!z.contains { $0.contains("LensSpecification") })
    }

    @Test func nichtsAendernSchreibtNichts() {
        let p = plan(MetadatenEingabe(), quelle())
        #expect(p.dateien[0].argumentZeilen.isEmpty && p.zuAendern == 0)
    }

    @Test func gleicheWerteSindUnveraendert() {
        var e = MetadatenEingabe()
        e.blende = .setzen(2.8); e.brennweite = .setzen(50)
        e.titel = .setzen("Haus")
        let p = plan(e, quelle(felder: ["EXIF:ExifIFD:FNumber": "2.8", "EXIF:ExifIFD:FocalLength": "50.0 mm",
                                         "IPTC:IPTC:ObjectName": "Haus", "XMP:XMP-dc:Title": "Haus",
                                         "XMP:XMP-exif:FNumber": "2.8", "XMP:XMP-exif:FocalLength": "50.0 mm"]))
        #expect(p.dateien[0].unveraendert && p.unveraendert == 1 && p.zuAendern == 0)
    }

    @Test func leerenLoeschtNurWasDaIst() {
        var e = MetadatenEingabe()
        e.titel = .leeren
        let p = plan(e, quelle(felder: ["IPTC:IPTC:ObjectName": "Alt"]))
        let a = p.dateien[0].aenderungen
        #expect(a.count == 1 && a[0].tag == "IPTC:ObjectName" && a[0].neu == nil && a[0].alt == "Alt")
        #expect(a[0].zeilen == ["-IPTC:ObjectName="])
    }

    @Test func jahrNurSchreibtErsten1Januar() {
        var e = MetadatenEingabe()
        e.datum = .setzen(MetadatenDatumAngabe(jahr: 1978))
        let p = plan(e, quelle())
        let z = zeilen(p)
        #expect(z.contains("-ExifIFD:DateTimeOriginal=1978:01:01 12:00:00"))
        #expect(z.contains("-IPTC:DateCreated=1978:01:01"))
        #expect(z.contains("-XMP-photoshop:DateCreated=1978"))
        let w = p.dateien[0].aenderungen
        #expect(w.first { $0.tag == "ExifIFD:DateTimeOriginal" }?.warnungen.contains(.nurJahr) == true)
        #expect(w.first { $0.tag == "XMP-photoshop:DateCreated" }?.warnungen.contains(.nurJahr) == false)
        #expect(eintraege(z, "-IPTC:Keywords") == ["1978"] && eintraege(z, "-XMP-dc:Subject") == ["1978"])
    }

    @Test func volleresDatumUndMonat() {
        var e = MetadatenEingabe()
        e.jahrAlsStichwort = false
        e.datum = .setzen(MetadatenDatumAngabe(jahr: 1978, monat: 5))
        #expect(zeilen(plan(e, quelle())).contains("-XMP-photoshop:DateCreated=1978-05"))
        e.datum = .setzen(MetadatenDatumAngabe(jahr: 1978, monat: 5, tag: 17))
        let z = zeilen(plan(e, quelle()))
        #expect(z.contains("-XMP-photoshop:DateCreated=1978-05-17") && z.contains("-IPTC:DateCreated=1978:05:17"))
        #expect(z.contains("-ExifIFD:DateTimeOriginal=1978:05:17 12:00:00"))
    }

    @Test func stichworteHinzufuegenOhneDubletteAlsVollstaendigeListe() {
        var e = MetadatenEingabe()
        e.stichworte = .setzen(["Rodinal 1+50", "-minus", "@at", "=eq", "Köln"])
        let p = plan(e, quelle(felder: ["XMP:XMP-dc:Subject": ["Köln", "Alt"], "IPTC:IPTC:Keywords": ["Alt", "Nur IIM"]]))
        let z = zeilen(p)
        // Eine Zeile je Liste, Einträge durch U+001F getrennt, davor `-sep` (Block 5: `-TAG=` plus `+=` ersetzt nichts).
        #expect(eintraege(z, "-XMP-dc:Subject") == ["Köln", "Alt", "Nur IIM", "Rodinal 1+50", "-minus", "@at", "=eq"])
        #expect(!z.contains { $0.contains("+=") && $0.hasPrefix("-XMP-dc:Subject") })
        #expect(Array(z.prefix(2)) == ["-sep", "\u{1F}"])
    }

    @Test func stichworteErsetzenUndEntfernen() {
        var e = MetadatenEingabe()
        e.stichworte = .setzen(["Neu"]); e.stichwortModus = .ersetzen
        let q = quelle(felder: ["XMP:XMP-dc:Subject": ["A", "B"]])
        #expect(eintraege(zeilen(plan(e, q)), "-XMP-dc:Subject") == ["Neu"])
        e.stichwortModus = .entfernen; e.stichworte = .setzen(["A"])
        #expect(eintraege(zeilen(plan(e, q)), "-XMP-dc:Subject") == ["B"])
        e.stichworte = .leeren
        let leer = zeilen(plan(e, q))
        #expect(leer.contains("-XMP-dc:Subject=") && !leer.contains("-sep"))
    }

    @Test func filmUndEntwicklungAlsStichwortHierarchieUndBeschreibung() {
        var e = MetadatenEingabe()
        e.film = .setzen(MetadatenFilm(name: "Ilford HP5 Plus 400", iso: 400, format: "35 mm"))
        e.entwicklung = .setzen(MetadatenEntwicklung(name: "Rodinal 1+50"))
        e.kamera = .setzen(MetadatenKamera(name: "Nikon F2", hersteller: "N", modell: "F2"))
        e.entwicklungInBeschreibung = true
        e.brennweite = .setzen(50)
        let z = zeilen(plan(e, quelle()))
        #expect(z.contains("-ExifIFD:ISO=400") && z.contains("-XMP-exif:ISO=400"))
        #expect(eintraege(z, "-XMP-dc:Subject")?.contains("Ilford HP5 Plus 400") == true && eintraege(z, "-IPTC:Keywords")?.contains("Rodinal 1+50") == true)
        #expect(eintraege(z, "-XMP-lr:HierarchicalSubject") == ["Film|Ilford HP5 Plus 400", "Entwicklung|Rodinal 1+50", "Kamera|Nikon F2"])
        #expect(z.contains("-XMP-dc:Description=Film: Ilford HP5 Plus 400 · Entwicklung: Rodinal 1+50"))
        #expect(z.contains("-ExifIFD:FocalLengthIn35mmFormat=50"))
        #expect(!z.contains { $0.hasPrefix("-IPTC:HierarchicalSubject") })
    }

    @Test func beschreibungszeileWirdNichtDoppeltAngehaengt() {
        var e = MetadatenEingabe()
        e.film = .setzen(MetadatenFilm(name: "HP5"))
        e.entwicklungInBeschreibung = true
        e.filmAlsStichwort = false
        let schon = quelle(felder: ["XMP:XMP-dc:Description": "Haus Film: HP5"])
        #expect(!zeilen(plan(e, schon)).contains { $0.contains("Description=") })
        let neu = quelle(felder: ["XMP:XMP-dc:Description": "Haus"])
        #expect(zeilen(plan(e, neu)).contains("-XMP-dc:Description=Haus Film: HP5"))
    }

    @Test func iimGrenzenKuerzenOderAuslassen() {
        var e = MetadatenEingabe()
        let lang = String(repeating: "Ä", count: 40)
        e.titel = .setzen(lang)
        var p = plan(e, quelle())
        var t = p.dateien[0].aenderungen.first { $0.tag == "IPTC:ObjectName" }!
        #expect(t.warnungen == [.iimGekuerzt(von: 80, auf: 64)] && t.neu!.utf8.count == 64)
        #expect(p.dateien[0].aenderungen.first { $0.tag == "XMP-dc:Title" }!.neu == lang)
        e.optionen.iimZuLangAuslassen = true
        p = plan(e, quelle())
        t = p.dateien[0].aenderungen.first { $0.tag == "IPTC:ObjectName" }!
        #expect(t.ausgelassen && t.warnungen == [.iimAusgelassen])
        #expect(!zeilen(p).contains { $0.hasPrefix("-IPTC:ObjectName") })
    }

    @Test func laenderCodeWirdGrossUndNurAlpha3() {
        var e = MetadatenEingabe()
        e.laenderCode = .setzen("deu")
        #expect(e.pruefen().count == 1)
        e.laenderCode = .setzen("DEU")
        let z = zeilen(plan(e, quelle()))
        #expect(z.contains("-IPTC:Country-PrimaryLocationCode=DEU") && z.contains("-XMP-iptcCore:CountryCode=DEU"))
    }

    @Test func zeilenumbruchWirdErsetztUndGemeldet() {
        var e = MetadatenEingabe()
        e.beschreibung = .setzen("a\nb")
        let a = plan(e, quelle()).dateien[0].aenderungen
        #expect(a.allSatisfy { $0.neu == "a b" && $0.warnungen.contains(.zeilenumbruchErsetzt) })
    }

    @Test func exifBeschreibungMitUmlautWarnt() {
        var e = MetadatenEingabe()
        e.beschreibung = .setzen("Müller")
        let a = plan(e, quelle()).dateien[0].aenderungen
        #expect(a.first { $0.tag == "IFD0:ImageDescription" }?.warnungen.contains(.exifNichtASCII) == true)
        #expect(a.first { $0.tag == "XMP-dc:Description" }?.warnungen.isEmpty == true)
    }

    // MARK: Ziele und Überspringen

    @Test func rawGehtInDieBegleitdateiNurXMP() {
        var e = MetadatenEingabe()
        e.titel = .setzen("T")
        let q = quelle("/t/b.NEF", typ: "NEF")
        let d = plan(e, q).dateien[0]
        #expect(d.ziel == .begleitdatei("/t/b.xmp"))
        #expect(d.aenderungen.map(\.container) == [.xmp])
        #expect(!d.argumentZeilen.contains("-IPTC:CodedCharacterSet=UTF8"))
    }

    @Test func pngNurXMPUndOptionenNurXMPUndBegleitdatei() {
        var e = MetadatenEingabe()
        e.titel = .setzen("T")
        #expect(plan(e, quelle("/t/c.png", typ: "PNG")).dateien[0].aenderungen.map(\.container) == [.xmp])
        e.optionen.nurXMP = true
        let j = plan(e, quelle()).dateien[0]
        #expect(j.ziel == .datei && j.aenderungen.map(\.container) == [.xmp])
        e.optionen.nurXMP = false; e.optionen.nurBegleitdatei = true
        let b = plan(e, quelle("/t/d.tif", typ: "TIFF")).dateien[0]
        #expect(b.ziel == .begleitdatei("/t/d.xmp") && b.aenderungen.map(\.container) == [.xmp])
    }

    @Test func uebersprungeneDateienMitGrund() {
        var e = MetadatenEingabe(); e.titel = .setzen("T")
        func grund(_ q: MetadatenPlaner.Quelle) -> MetadatenUebersprungen? { plan(e, q).dateien[0].uebersprungen }
        #expect(grund(quelle("/t/x.heic", typ: "HEIC")) == .nurLesen("HEIC"))
        #expect(grund(quelle("/t/x.jpg", typ: "PNG")) == .endungPasstNicht)
        #expect(grund(quelle(merkmale: { $0.istSymlink = true })) == .verknuepfung)
        #expect(grund(quelle(merkmale: { $0.istAlias = true })) == .verknuepfung)
        #expect(grund(quelle(merkmale: { $0.linkAnzahl = 2 })) == .mehrfachVerlinkt)
        #expect(grund(quelle(merkmale: { $0.imPaket = true })) == .paket)
        #expect(grund(quelle(merkmale: { $0.vorhanden = false })) == .nichtGefunden)
        #expect(grund(quelle(merkmale: { $0.istReguelaer = false })) == .keineDatei)
        var m = MetadatenDateiMerkmale(pfad: "/t/k.jpg")
        m.groesse = 1
        let kaputt = MetadatenPlaner.Quelle(
            ansicht: MetadatenLesen.ansicht(pfad: "/t/k.jpg", objekt: ["ExifTool:ExifTool:Error": "File format error"]), merkmale: m)
        #expect(grund(kaputt) == .nichtLesbar("File format error"))
    }

    @Test func iimOhneZeichensatzOhneZustimmungUebersprungen() {
        var e = MetadatenEingabe(); e.titel = .setzen("T")
        let q = quelle(felder: ["IPTC:IPTC:ObjectName": "Mu\u{00FC}ller"])
        #expect(plan(e, q).dateien[0].uebersprungen == .iimZeichensatz)
        e.optionen.iimAltUmkodieren = true
        let d = plan(e, q).dateien[0]
        #expect(d.uebersprungen == nil && d.warnungen.contains(.iimUmkodieren))
        // Nur XMP schreiben berührt das IIM nicht: kein Hindernis.
        e.optionen = MetadatenSchreibOptionen(nurXMP: true)
        #expect(plan(e, q).dateien[0].uebersprungen == nil)
    }

    @Test func widerspruechlicheWerteWerdenAlsAngeglichenGemeldet() {
        var e = MetadatenEingabe(); e.titel = .setzen("Neu")
        let q = quelle(felder: ["IPTC:IPTC:ObjectName": "A", "XMP:XMP-dc:Title": "B"])
        let a = plan(e, q).dateien[0].aenderungen
        #expect(a.allSatisfy { $0.warnungen.contains(.angeglichen) })
    }

    /// Ohne gelesene Begleitdatei kennt der Plan ihre Werte nicht: ein Ziel mit vorhandener Begleitdatei wird übersprungen (Entwurf 7 Nr. 14).
    @Test func begleitdateiOhneGeleseneWerteWirdUebersprungen() {
        var e = MetadatenEingabe(); e.titel = .setzen("T")
        let d = plan(e, quelle("/t/e.dng", typ: "DNG", merkmale: { $0.begleitdateiVorhanden = true })).dateien[0]
        #expect(d.uebersprungen == .begleitdateiVorhanden && !d.wirdGeaendert)
        // Eine Bilddatei als Ziel (JPEG) stört die vorhandene Begleitdatei nicht.
        #expect(plan(e, quelle("/t/e.jpg", merkmale: { $0.begleitdateiVorhanden = true })).dateien[0].uebersprungen == nil)
    }

    private func begleit(_ pfad: String = "/t/e.xmp", typ: String = "XMP", felder: [String: Any] = [:],
                         merkmale: ((inout MetadatenDateiMerkmale) -> Void)? = nil) -> MetadatenPlaner.Quelle.Begleit {
        var obj: [String: Any] = ["File:File:FileType": typ]
        for (k, v) in felder { obj[k] = v }
        var m = MetadatenDateiMerkmale(pfad: pfad); m.groesse = 700
        merkmale?(&m)
        return .init(ansicht: MetadatenLesen.ansicht(pfad: pfad, objekt: obj), merkmale: m)
    }

    private func mitBegleit(_ q: MetadatenPlaner.Quelle, _ b: [MetadatenPlaner.Quelle.Begleit]) -> MetadatenPlaner.Quelle {
        var x = q; x.begleit = b; return x
    }

    @Test("5d/F6: Der Plan liest die vorhandene Begleitdatei für „alt → neu“ und Listen, nicht das RAW")
    func planLiestDieBegleitdatei() {
        var e = MetadatenEingabe(); e.titel = .setzen("Neu"); e.stichworte = .setzen(["N1"]); e.stichwortModus = .hinzufuegen
        // Das RAW trägt eigene Stichworte, die Lightroom in der `.xmp` bewusst nicht hat.
        let raw = quelle("/t/e.nef", typ: "NEF", felder: ["IPTC:IPTC:Keywords": ["nur-im-raw"], "XMP:XMP-dc:Title": "RAW-Titel"],
                         merkmale: { $0.begleitdateiVorhanden = true; $0.begleitdateiAnzahl = 1 })
        let b = begleit(felder: ["XMP:XMP-dc:Subject": ["lr1", "lr2"], "XMP:XMP-dc:Title": "Alter Titel"])
        let d = plan(e, mitBegleit(raw, [b])).dateien[0]
        #expect(d.uebersprungen == nil && d.wirdGeaendert && d.begleitVorhanden && !d.neueBegleitdatei && d.istBegleit)
        #expect(d.ziel == .begleitdatei("/t/e.xmp") && d.erwarteterTyp == "XMP")
        #expect(d.zielRoh == Commander.Pfad("/t/e.xmp"))
        let titel = d.aenderungen.first { $0.tag == "XMP-dc:Title" }
        #expect(titel?.alt == "Alter Titel" && titel?.neu == "Neu")
        let l = d.aenderungen.first { $0.tag == "XMP-dc:Subject" }
        #expect(l?.eintraege == ["lr1", "lr2", "N1"], "Hinzufügen setzt die Liste der Begleitdatei fort, nicht die des RAW")
        #expect(d.argumentZeilen.first == "-sep")
        // Ersetzen: die Liste der Begleitdatei wird ganz ersetzt (ein Argument mit -sep).
        e.stichwortModus = .ersetzen; e.stichworte = .setzen(["A", "B"])
        let r = plan(e, mitBegleit(raw, [b])).dateien[0]
        #expect(r.aenderungen.first { $0.tag == "XMP-dc:Subject" }?.zeilen == ["-XMP-dc:Subject=A\u{1F}B"])
    }

    @Test("5d: Ziel, Identität und Größe sind die der Begleitdatei; das Bild bleibt unberührt")
    func zielIdentitaetGehoertDerBegleitdatei() throws {
        var e = MetadatenEingabe(); e.titel = .setzen("T")
        let raw = quelle("/t/e.nef", typ: "NEF", merkmale: { $0.begleitdateiVorhanden = true; $0.begleitdateiAnzahl = 1; $0.groesse = 5_000_000_000 })
        let b = begleit("/t/e.NEF.xmp", merkmale: { $0.groesse = 900 })
        let d = plan(e, mitBegleit(raw, [b])).dateien[0]
        #expect(d.pfad == "/t/e.nef" && d.zielRoh == Commander.Pfad("/t/e.NEF.xmp") && d.groesse == 900)
        #expect(d.ziel == .begleitdatei("/t/e.NEF.xmp"))
        #expect(d.spitzenBedarf < 10_000_000, "Platz für die Begleitdatei, nicht für das RAW")
    }

    @Test("5d: Mehrere verschiedene Namensformen sind mehrdeutig, nichts wird angefasst")
    func begleitdateiMehrdeutig() {
        var e = MetadatenEingabe(); e.titel = .setzen("T")
        let raw = quelle("/t/e.nef", typ: "NEF", merkmale: { $0.begleitdateiVorhanden = true; $0.begleitdateiAnzahl = 2 })
        let d = plan(e, mitBegleit(raw, [begleit("/t/e.xmp"), begleit("/t/e.nef.xmp")])).dateien[0]
        #expect(d.uebersprungen == .begleitdateiMehrdeutig && !d.wirdGeaendert)
        // Auch ohne gelesene Begleitdateien (nur die Merkmale kennen die Zahl).
        #expect(plan(e, raw).dateien[0].uebersprungen == .begleitdateiMehrdeutig)
        // „Nur Begleitdatei“ bei einem JPEG ebenso.
        e.optionen.nurBegleitdatei = true
        let jpg = quelle("/t/e.jpg", merkmale: { $0.begleitdateiVorhanden = true; $0.begleitdateiAnzahl = 2 })
        #expect(plan(e, jpg).dateien[0].uebersprungen == .begleitdateiMehrdeutig)
    }

    @Test("5d: Die vorhandene Begleitdatei wird wie ein Ziel geprüft (Schreibschutz, Schutzflag, Besitzer, ACL, Typ, Verknüpfung)")
    func begleitdateiWirdGeprueft() {
        var e = MetadatenEingabe(); e.titel = .setzen("T")
        let raw = quelle("/t/e.nef", typ: "NEF", merkmale: { $0.begleitdateiVorhanden = true; $0.begleitdateiAnzahl = 1 })
        func grund(_ typ: String = "XMP", _ f: ((inout MetadatenDateiMerkmale) -> Void)? = nil) -> MetadatenUebersprungen? {
            plan(e, mitBegleit(raw, [begleit(typ: typ, merkmale: f)])).dateien[0].uebersprungen
        }
        #expect(grund() == nil)
        #expect(grund("XMP") { $0.dateiSchreibbar = false } == .schreibgeschuetzt)
        #expect(grund("XMP") { $0.flags = UInt32(UF_IMMUTABLE) } == .schutzflag)
        #expect(grund("XMP") { $0.gehoertBenutzer = false } == .fremderBesitzer)
        #expect(grund("XMP") { $0.aclVerbietet = true } == .aclVerbietet)
        #expect(grund("XMP") { $0.istSymlink = true } == .verknuepfung)
        #expect(grund("XMP") { $0.linkAnzahl = 2 } == .mehrfachVerlinkt)
        #expect(grund("XMP") { $0.ordnerSchreibbar = false } == .ordnerNichtBeschreibbar)
        #expect(grund("EXV") == .begleitdateiKeinXMP)
        #expect(grund("TXT") == .begleitdateiKeinXMP)
    }

    @Test("5d: Zwei RAW mit derselben Begleitdatei: das zweite wird übersprungen (Begleitdatei doppelt)")
    func zweiRawEineBegleitdatei() {
        var e = MetadatenEingabe(); e.titel = .setzen("T")
        func q(_ p: String) -> MetadatenPlaner.Quelle {
            var m = MetadatenDateiMerkmale(pfad: p); m.groesse = 10; m.begleitdateiVorhanden = true; m.begleitdateiAnzahl = 1
            var x = MetadatenPlaner.Quelle(ansicht: MetadatenLesen.ansicht(pfad: p, objekt: ["File:File:FileType": "NEF"]), merkmale: m)
            var bm = MetadatenDateiMerkmale(pfad: "/t/i.xmp"); bm.groesse = 700
            x.begleit = [.init(ansicht: MetadatenLesen.ansicht(pfad: "/t/i.xmp", objekt: ["File:File:FileType": "XMP"]), merkmale: bm)]
            return x
        }
        let p = plan(e, q("/t/i.nef"), q("/t/i.nrw"))
        #expect(p.dateien[0].uebersprungen == nil && p.dateien[1].uebersprungen == .begleitdateiDoppelt)
    }

    @Test("5d: Die Vorschau führt den Fotos-Hinweis, sobald eine Begleitdatei geschrieben wird")
    func fotosHinweisBeiBegleitdateien() {
        var e = MetadatenEingabe(); e.titel = .setzen("T")
        #expect(plan(e, quelle("/t/e.nef", typ: "NEF")).hatBegleitdateien)
        #expect(!plan(e, quelle("/t/e.jpg")).hatBegleitdateien)
    }

    // MARK: Plan und Bestätigung

    @Test func zusammenfassungUndBestaetigung() {
        var e = MetadatenEingabe(); e.titel = .setzen("T")
        let p = MetadatenPlaner.planen(e, quellen: [
            quelle("/t/1.jpg"), quelle("/t/2.jpg", felder: ["XMP:XMP-dc:Title": "T", "IPTC:IPTC:ObjectName": "T"]),
            quelle("/t/3.heic", typ: "HEIC"), quelle("/t/4.nef", typ: "NEF"),
        ], aktuellesJahr: 2026)
        #expect(p.gesamt == 4 && p.zuAendern == 2 && p.unveraendert == 1 && p.uebersprungen == 1)
        #expect(p.groesseInDatei == 1000 && p.zusatzPlatz == 2000)
        #expect(p.bestaetigen(angezeigteAnzahl: 3) == nil)
        #expect(p.bestaetigen(angezeigteAnzahl: 2) != nil)
    }

    @Test func fehlerFuehrenZuKeinemPlan() {
        var e = MetadatenEingabe(); e.blende = .setzen(0.1)
        #expect(MetadatenPlaner.planen(e, quellen: [quelle()], aktuellesJahr: 2026).fehler == .eingabeFehlerhaft)
        #expect(MetadatenPlaner.planen(MetadatenEingabe(), quellen: [], aktuellesJahr: 2026).fehler == .nichtsGewaehlt)
        let viele = (0...MetadatenPlan.obergrenze).map { quelle("/t/\($0).jpg") }
        let p = MetadatenPlaner.planen(MetadatenEingabe(), quellen: viele, aktuellesJahr: 2026)
        #expect(p.fehler == .zuViele(MetadatenPlan.obergrenze + 1) && p.dateien.isEmpty)
        #expect(p.bestaetigen(angezeigteAnzahl: 0) == nil)
    }

    // MARK: Merkmale einer echten Datei

    @Test func merkmaleErkennenSymlinkUndHardlink() throws {
        let o = FileManager.default.temporaryDirectory.appendingPathComponent("ow-mm-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: o, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: o) }
        let d = o.appendingPathComponent("a.jpg")
        try Data("x".utf8).write(to: d)
        let l = o.appendingPathComponent("link.jpg")
        try FileManager.default.createSymbolicLink(at: l, withDestinationURL: d)
        let h = o.appendingPathComponent("hart.jpg")
        try FileManager.default.linkItem(at: d, to: h)
        try Data("<x/>".utf8).write(to: o.appendingPathComponent("a.xmp"))
        #expect(MetadatenDateiMerkmale.lesen(l).istSymlink)
        #expect(MetadatenDateiMerkmale.lesen(d).linkAnzahl == 2 && MetadatenDateiMerkmale.lesen(h).linkAnzahl == 2)
        let m = MetadatenDateiMerkmale.lesen(d)
        #expect(m.istReguelaer && m.begleitdateiVorhanden && m.groesse == 1 && !m.imPaket)
        #expect(!MetadatenDateiMerkmale.lesen(o.appendingPathComponent("fehlt.jpg")).vorhanden)
    }

    @Test func dateiInPaketWirdErkannt() throws {
        let o = FileManager.default.temporaryDirectory.appendingPathComponent("ow-pk-\(UUID().uuidString)")
        let paket = o.appendingPathComponent("Bilder.photoslibrary/originals")
        try FileManager.default.createDirectory(at: paket, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: o) }
        let d = paket.appendingPathComponent("a.jpg")
        try Data("x".utf8).write(to: d)
        #expect(MetadatenDateiMerkmale.lesen(d).imPaket)
    }

    // MARK: Prüfung Block 4

    @Test func lensInfoVergleichInAnzeigeform() {
        var e = MetadatenEingabe()
        var o = MetadatenObjektiv(name: "Zoom")
        o.brennweiteVon = 24; o.brennweiteBis = 70; o.blendeKleinste = 2.8; o.blendeGroesste = 2.8
        e.objektiv = .setzen(o)
        // „24-70mm f/2.8“ ist schon so geschrieben (kein negatives „-70“, drei Zahlen statt vier): kein Eintrag für LensInfo
        let p = plan(e, quelle(felder: ["EXIF:ExifIFD:LensInfo": "24-70mm f/2.8"]))
        #expect(!p.dateien[0].aenderungen.contains { $0.tag == "ExifIFD:LensInfo" })
        // andere Reihenfolge ist ein anderer Wert
        let q = plan(e, quelle(felder: ["EXIF:ExifIFD:LensInfo": "70-24mm f/2.8"]))
        #expect(q.dateien[0].aenderungen.contains { $0.tag == "ExifIFD:LensInfo" })
    }

    @Test func iimAuslassenGiltAuchFuerStichworte() {
        var e = MetadatenEingabe()
        e.stichworte = .setzen([String(repeating: "x", count: 70), "kurz"])
        e.optionen.iimZuLangAuslassen = true
        var p = plan(e, quelle())
        var k = p.dateien[0].aenderungen.first { $0.tag == "IPTC:Keywords" }!
        #expect(k.ausgelassen && k.warnungen.contains(.iimAusgelassen))
        #expect(!zeilen(p).contains { $0.hasPrefix("-IPTC:Keywords") })
        #expect(eintraege(zeilen(p), "-XMP-dc:Subject")?.contains("kurz") == true)
        e.optionen.iimZuLangAuslassen = false
        p = plan(e, quelle())
        k = p.dateien[0].aenderungen.first { $0.tag == "IPTC:Keywords" }!
        #expect(!k.ausgelassen && k.warnungen.contains(.iimGekuerzt(von: 70, auf: 64)))
    }

    @Test func angeglichenNurInDenGeschriebenenContainern() {
        var e = MetadatenEingabe()
        e.titel = .setzen("Neu")
        let felder = ["IPTC:IPTC:ObjectName": "A", "XMP:XMP-dc:Title": "B"]
        // IIM und XMP werden geschrieben und weichen ab: angeglichen
        var p = plan(e, quelle(felder: felder))
        #expect(p.dateien[0].aenderungen.allSatisfy { $0.warnungen.contains(.angeglichen) })
        // nur XMP: das IIM bleibt, wie es ist, nichts wird angeglichen
        e.optionen.nurXMP = true
        p = plan(e, quelle(felder: felder))
        #expect(p.dateien[0].aenderungen.count == 1 && !p.dateien[0].aenderungen[0].warnungen.contains(.angeglichen))
    }

    @Test func datumInVerschiedenerGenauigkeitIstKeinWiderspruch() {
        var e = MetadatenEingabe()
        e.datum = .setzen(MetadatenDatumAngabe(jahr: 1990))
        let p = plan(e, quelle(felder: ["EXIF:ExifIFD:DateTimeOriginal": "2020:05:01 10:00:00",
                                         "XMP:XMP-photoshop:DateCreated": "2020:05:01 10:00:00+02:00"]))
        #expect(p.dateien[0].aenderungen.allSatisfy { !$0.warnungen.contains(.angeglichen) })
    }

    @Test func tabulatorWirdLeerzeichen() {
        #expect(MetadatenSchreibText.bereinigen("a\tb").text == "a b")
    }
}
