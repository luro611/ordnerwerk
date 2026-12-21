import Foundation
import Darwin

/// Merkmale einer Datei, die über „darf geschrieben werden“ entscheiden (Entwurf 4, 17.1 H5). Gelesen mit `lstat`, nie über Verknüpfungen.
struct MetadatenDateiMerkmale: Sendable, Equatable {
    var pfad: String
    var vorhanden = true
    var istReguelaer = true
    var istSymlink = false
    var istAlias = false
    var linkAnzahl = 1
    var groesse: Int64 = 0
    var imPaket = false
    var volumeLokal = true
    var begleitdateiVorhanden = false

    init(pfad: String) { self.pfad = pfad }

    /// Liest die Merkmale. Verändert nichts.
    static func lesen(_ url: URL) -> MetadatenDateiMerkmale {
        var m = MetadatenDateiMerkmale(pfad: url.path)
        var st = stat()
        guard lstat(url.path, &st) == 0 else { m.vorhanden = false; return m }
        let art = st.st_mode & S_IFMT
        m.istSymlink = art == S_IFLNK
        m.istReguelaer = art == S_IFREG
        m.linkAnzahl = Int(st.st_nlink)
        m.groesse = Int64(st.st_size)
        let v = try? url.resourceValues(forKeys: [.isAliasFileKey, .volumeIsLocalKey])
        m.istAlias = v?.isAliasFile == true
        m.volumeLokal = v?.volumeIsLocal ?? true
        // Pakete und Mediatheken: liegt ein Elternordner in einem Paket (`.app`, `.photoslibrary`, `.lrlibrary` …)?
        var eltern = url.deletingLastPathComponent()
        while eltern.path != "/" && !eltern.path.isEmpty {
            if (try? eltern.resourceValues(forKeys: [.isPackageKey]))?.isPackage == true { m.imPaket = true; break }
            let n = eltern.deletingLastPathComponent()
            if n.path == eltern.path { break }
            eltern = n
        }
        m.begleitdateiVorhanden = FileManager.default.fileExists(atPath: begleitdatei(url).path)
        return m
    }

    /// `Name.xmp` neben der Datei (ohne die Endung der Datei).
    static func begleitdatei(_ url: URL) -> URL {
        url.deletingPathExtension().appendingPathExtension("xmp")
    }
}

enum MetadatenWarnung: Sendable, Equatable, Hashable {
    case iimGekuerzt(von: Int, auf: Int)
    case iimAusgelassen
    /// Datum auf den 1. Januar gesetzt, weil nur das Jahr bekannt ist.
    case nurJahr
    case exifNichtASCII
    case zeilenumbruchErsetzt
    /// EXIF, IIM und XMP hatten verschiedene Werte; sie werden angeglichen.
    case angeglichen
    case begleitdateiVorhanden
    /// Block 5 schreibt den vorhandenen IIM-Block neu in UTF-8 (vorher Latin-1 geraten).
    case iimUmkodieren
}

enum MetadatenUebersprungen: Sendable, Equatable {
    case nichtLesbar(String)
    case nichtGefunden
    case keineDatei
    case verknuepfung
    case mehrfachVerlinkt
    case paket
    case nurLesen(String)
    case endungPasstNicht
    case iimZeichensatz
}

/// Eine Änderung: ein Tag in einer Datei, alt → neu, mit den Befehlszeilen für ExifTool (Block 5).
struct MetadatenAenderung: Sendable, Equatable, Identifiable {
    var id: String { tag }
    let feld: String
    let container: MetadatenContainer
    let tag: String
    let alt: String?
    /// `nil`: das Feld wird geleert.
    let neu: String?
    let warnungen: [MetadatenWarnung]
    /// Je eine Zeile je ExifTool-Argument für die Argumentdatei (UTF-8, NFC). Leer, wenn das Feld ausgelassen wird.
    let zeilen: [String]
    var ausgelassen: Bool { zeilen.isEmpty }
}

struct MetadatenPlanDatei: Sendable, Equatable, Identifiable {
    enum Ziel: Sendable, Equatable {
        case datei
        case begleitdatei(String)
    }
    var id: String { pfad }
    let pfad: String
    let ziel: Ziel?
    let uebersprungen: MetadatenUebersprungen?
    let aenderungen: [MetadatenAenderung]
    let warnungen: [MetadatenWarnung]
    let groesse: Int64
    let netz: Bool

    /// Wird die Datei verändert (geschrieben)?
    var wirdGeaendert: Bool { uebersprungen == nil && aenderungen.contains { !$0.ausgelassen } }
    var unveraendert: Bool { uebersprungen == nil && !aenderungen.contains { !$0.ausgelassen } }

    /// Alle Argumentzeilen für ExifTool; `IPTC:CodedCharacterSet=UTF8` steht dabei, sobald IIM-Text geschrieben wird.
    var argumentZeilen: [String] {
        guard wirdGeaendert else { return [] }
        var z: [String] = []
        if aenderungen.contains(where: { $0.container == .iptc && !$0.ausgelassen }) { z.append("-IPTC:CodedCharacterSet=UTF8") }
        for a in aenderungen { z += a.zeilen }
        return z
    }
}

struct MetadatenPlan: Sendable, Equatable {
    /// Höchstens so viele Dateien je Lauf (Entwurf 7.1).
    static let obergrenze = 2000

    enum Fehler: Sendable, Equatable { case zuViele(Int), eingabeFehlerhaft, nichtsGewaehlt }

    let eingabe: MetadatenEingabe
    let dateien: [MetadatenPlanDatei]
    let fehler: Fehler?

    var gesamt: Int { dateien.count }
    var zuAendern: Int { dateien.filter(\.wirdGeaendert).count }
    var unveraendert: Int { dateien.filter(\.unveraendert).count }
    var uebersprungen: Int { dateien.filter { $0.uebersprungen != nil }.count }
    var aenderungenAnzahl: Int { dateien.reduce(0) { $0 + $1.aenderungen.filter { !$0.ausgelassen }.count } }
    /// Größe der Dateien, die in der Datei selbst geschrieben werden (nicht Begleitdateien).
    var groesseInDatei: Int64 { dateien.filter { $0.wirdGeaendert && $0.ziel == .datei }.reduce(0) { $0 + $1.groesse } }
    /// Zwischendatei und Sicherung: grob zweimal die Größe (Entwurf 17.2 M2).
    var zusatzPlatz: Int64 { groesseInDatei * 2 }
    var hatNetz: Bool { dateien.contains { $0.wirdGeaendert && $0.netz } }
    var hatWarnungen: Bool {
        dateien.contains { $0.wirdGeaendert && (!$0.warnungen.isEmpty || $0.aenderungen.contains { !$0.warnungen.isEmpty }) }
    }

    /// Wie bei `Zusammenfuehren`: Die Ausführung bekommt nur ein Bestätigungsobjekt, das entsteht, wenn die angezeigte Anzahl
    /// zur Vorschau passt und nichts Fehlerhaftes vorliegt. (Das Schreiben selbst kommt in Block 5.)
    struct Bestaetigung: Sendable { fileprivate init() {} }
    func bestaetigen(angezeigteAnzahl: Int) -> Bestaetigung? {
        guard fehler == nil, zuAendern > 0, angezeigteAnzahl == zuAendern else { return nil }
        return Bestaetigung()
    }
}

/// Rechnet je Datei das fertige Ergebnis aus (alt → neu), ohne etwas zu schreiben. Listen werden hier zusammengesetzt und
/// vollständig gesetzt (Entwurf 8 Nr. 1, M7), nie als „anhängen“.
enum MetadatenPlaner {
    struct Quelle: Sendable {
        let ansicht: MetadatenAnsicht
        let merkmale: MetadatenDateiMerkmale
    }

    static func planen(_ eingabe: MetadatenEingabe, quellen: [Quelle],
                       aktuellesJahr: Int = Calendar.current.component(.year, from: Date())) -> MetadatenPlan {
        if quellen.isEmpty { return MetadatenPlan(eingabe: eingabe, dateien: [], fehler: .nichtsGewaehlt) }
        if quellen.count > MetadatenPlan.obergrenze { return MetadatenPlan(eingabe: eingabe, dateien: [], fehler: .zuViele(quellen.count)) }
        if !eingabe.pruefen(aktuellesJahr: aktuellesJahr).isEmpty { return MetadatenPlan(eingabe: eingabe, dateien: [], fehler: .eingabeFehlerhaft) }
        return MetadatenPlan(eingabe: eingabe, dateien: quellen.map { datei(eingabe, $0) }, fehler: nil)
    }

    // MARK: Eine Datei

    private static func dateiErgebnis(_ q: Quelle, ziel: MetadatenPlanDatei.Ziel? = nil, grund: MetadatenUebersprungen? = nil,
                                      aenderungen: [MetadatenAenderung] = [], warnungen: [MetadatenWarnung] = []) -> MetadatenPlanDatei {
        MetadatenPlanDatei(pfad: q.merkmale.pfad, ziel: ziel, uebersprungen: grund, aenderungen: aenderungen, warnungen: warnungen,
                           groesse: q.merkmale.groesse, netz: !q.merkmale.volumeLokal)
    }

    private static func datei(_ e: MetadatenEingabe, _ q: Quelle) -> MetadatenPlanDatei {
        let m = q.merkmale
        if !m.vorhanden { return dateiErgebnis(q, grund: .nichtGefunden) }
        if m.istSymlink || m.istAlias { return dateiErgebnis(q, grund: .verknuepfung) }
        if !m.istReguelaer { return dateiErgebnis(q, grund: .keineDatei) }
        if m.linkAnzahl > 1 { return dateiErgebnis(q, grund: .mehrfachVerlinkt) }
        if m.imPaket { return dateiErgebnis(q, grund: .paket) }
        if let p = q.ansicht.problem {
            switch p {
            case .exifTool(let t): return dateiErgebnis(q, grund: .nichtLesbar(t))
            default: return dateiErgebnis(q, grund: .nichtLesbar(""))
            }
        }
        let typ = q.ansicht.felder.first { $0.gruppe0 == "File" && $0.name == "FileType" }?.wert ?? ""
        let art = MetadatenAbbildung.art(fileType: typ)
        let url = URL(fileURLWithPath: m.pfad)
        if art == .nurLesen { return dateiErgebnis(q, grund: .nurLesen(typ.isEmpty ? "?" : typ)) }
        guard MetadatenAbbildung.endungPasst(url.pathExtension, zu: art) else { return dateiErgebnis(q, grund: .endungPasstNicht) }

        // Wohin, und in welche Container?
        let begleit = art == .raw || e.optionen.nurBegleitdatei
        let ziel: MetadatenPlanDatei.Ziel = begleit ? .begleitdatei(MetadatenDateiMerkmale.begleitdatei(url).path) : .datei
        var container: Set<MetadatenContainer> = [.exif, .iptc, .xmp]
        if begleit || art == .png || e.optionen.nurXMP { container = [.xmp] }

        // IIM mit geratenem Zeichensatz: ohne Zustimmung wird die Datei nicht angefasst (Entwurf 6.3).
        var dateiWarnungen: [MetadatenWarnung] = []
        let iimRaten = q.ansicht.felder.contains { $0.merker.contains(.charsetGuessed) }
        if container.contains(.iptc), iimRaten {
            if e.optionen.iimAltUmkodieren { dateiWarnungen.append(.iimUmkodieren) } else { return dateiErgebnis(q, ziel: ziel, grund: .iimZeichensatz) }
        }
        if begleit, m.begleitdateiVorhanden { dateiWarnungen.append(.begleitdateiVorhanden) }

        let aend = aenderungen(e, q.ansicht, container: container)
        return dateiErgebnis(q, ziel: ziel, aenderungen: aend, warnungen: dateiWarnungen)
    }

    // MARK: Felder

    /// Sollwerte je logisches Feld; `nil` = Feld nicht berührt, `.some(nil)` = leeren.
    private enum Soll { case text(String?), liste([String]?), zahl(Double?), info([Double]?), datum(MetadatenDatumAngabe?) }

    private static func aenderungen(_ e: MetadatenEingabe, _ a: MetadatenAnsicht, container: Set<MetadatenContainer>) -> [MetadatenAenderung] {
        var soll: [(feld: String, wert: Soll, extra: [MetadatenWarnung])] = []
        func text(_ feld: String, _ akt: MetadatenAktion<String>) {
            switch akt {
            case .nichtAendern: break
            case .leeren: soll.append((feld, .text(nil), []))
            case .setzen(let s):
                let b = MetadatenSchreibText.bereinigen(s)
                soll.append((feld, .text(b.text.isEmpty ? nil : b.text), b.umbruch ? [.zeilenumbruchErsetzt] : []))
            }
        }
        // Kamera
        switch e.kamera {
        case .nichtAendern: break
        case .leeren: soll += [("make", .text(nil), []), ("model", .text(nil), [])]
        case .setzen(let k):
            let h = MetadatenSchreibText.bereinigen(k.hersteller).text
            let mo = MetadatenSchreibText.bereinigen(k.modell.isEmpty ? k.name : k.modell).text
            if !h.isEmpty { soll.append(("make", .text(h), [])) }
            if !mo.isEmpty { soll.append(("model", .text(mo), [])) }
        }
        // Objektiv
        switch e.objektiv {
        case .nichtAendern: break
        case .leeren: soll += [("lensMake", .text(nil), []), ("lensModel", .text(nil), []), ("lensInfo", .info(nil), []), ("lensAux", .text(nil), [])]
        case .setzen(let o):
            let h = MetadatenSchreibText.bereinigen(o.hersteller).text
            let mo = MetadatenSchreibText.bereinigen(o.modell.isEmpty ? o.name : o.modell).text
            if !h.isEmpty { soll.append(("lensMake", .text(h), [])) }
            if !mo.isEmpty { soll += [("lensModel", .text(mo), []), ("lensAux", .text(mo), [])] }
            if let v = o.brennweiteVon, let b = o.brennweiteBis, let k = o.blendeKleinste, let g = o.blendeGroesste {
                soll.append(("lensInfo", .info([v, b, k, g]), []))
            }
        }
        // Zahlen
        switch e.brennweite {
        case .nichtAendern: break
        case .leeren: soll += [("brennweite", .zahl(nil), []), ("brennweite35", .zahl(nil), [])]
        case .setzen(let b):
            soll.append(("brennweite", .zahl(b), []))
            if e.film.wert?.format.contains("35") == true { soll.append(("brennweite35", .zahl(b), [])) }
        }
        switch e.blende {
        case .nichtAendern: break
        case .leeren: soll.append(("blende", .zahl(nil), []))
        case .setzen(let b): soll.append(("blende", .zahl(b), []))
        }
        switch e.film {
        case .nichtAendern: break
        case .leeren: soll.append(("iso", .zahl(nil), []))
        case .setzen(let f): if let i = f.iso { soll.append(("iso", .zahl(Double(i)), [])) }
        }
        // Datum
        switch e.datum {
        case .nichtAendern: break
        case .leeren: soll.append(("datum", .datum(nil), []))
        case .setzen(let d): soll.append(("datum", .datum(d), d.monat == nil ? [.nurJahr] : []))
        }
        text("titel", e.titel)
        // Beschreibung (mit optionaler Zeile zu Film und Entwicklung)
        let vorhandeneBeschreibung = bestehend(a, "beschreibung", container: [.xmp, .exif, .iptc]).first
        let zeile = beschreibungsZeile(e)
        switch e.beschreibung {
        case .leeren: soll.append(("beschreibung", .text(nil), []))
        case .setzen(let s):
            let b = MetadatenSchreibText.bereinigen(s)
            var t = b.text
            if let z = zeile, !t.contains(z) { t = t.isEmpty ? z : t + " " + z }
            soll.append(("beschreibung", .text(t.isEmpty ? nil : t), b.umbruch ? [.zeilenumbruchErsetzt] : []))
        case .nichtAendern:
            if let z = zeile {
                let basis = MetadatenSchreibText.bereinigen(vorhandeneBeschreibung ?? "").text
                if !basis.contains(z) { soll.append(("beschreibung", .text(basis.isEmpty ? z : basis + " " + z), [])) }
            }
        }
        // Stichworte
        let (liste, listeWarn) = stichwortListe(e, a)
        if let l = liste { soll.append(("stichworte", .liste(l), listeWarn)) }
        if let h = hierarchie(e, a) { soll.append(("hierarchie", .liste(h), [])) }
        // Ort, Urheber
        text("ort", e.ort); text("stadt", e.stadt); text("bundesland", e.bundesland); text("land", e.land)
        text("laenderCode", e.laenderCode); text("urheber", e.urheber); text("copyright", e.copyright)

        // Aufteilen auf die Tags der gewählten Container.
        var aus: [MetadatenAenderung] = []
        for s in soll {
            for z in MetadatenAbbildung.ziele(fuer: s.feld, in: container) {
                if let x = aenderung(z, s.wert, s.extra, a, e, container: container) { aus.append(x) }
            }
        }
        return aus
    }

    private static func beschreibungsZeile(_ e: MetadatenEingabe) -> String? {
        guard e.entwicklungInBeschreibung else { return nil }
        var teile: [String] = []
        if let f = e.film.wert { teile.append("Film: \(MetadatenSchreibText.bereinigen(f.name).text)") }
        if let en = e.entwicklung.wert { teile.append("Entwicklung: \(MetadatenSchreibText.bereinigen(en.name).text)") }
        return teile.isEmpty ? nil : teile.joined(separator: " · ")
    }

    /// Vorhandene Werte eines logischen Felds, in der Reihenfolge der Container.
    private static func bestehend(_ a: MetadatenAnsicht, _ feld: String, container: [MetadatenContainer]) -> [String] {
        var aus: [String] = []
        for c in container {
            for z in MetadatenAbbildung.tabelle where z.feld == feld && z.container == c {
                if let f = lesen(a, z) { aus += f.werte }
            }
        }
        return aus
    }

    private static func lesen(_ a: MetadatenAnsicht, _ z: MetadatenTagZiel) -> MetadatenFeld? {
        a.felder.first { $0.gruppe0 == z.g0 && $0.gruppe1 == z.g1 && $0.name == z.name && $0.kopie == nil }
    }

    private static func stichwortListe(_ e: MetadatenEingabe, _ a: MetadatenAnsicht) -> ([String]?, [MetadatenWarnung]) {
        let vorher = eindeutig(bestehend(a, "stichworte", container: [.xmp, .iptc]))
        var neue = (e.stichworte.wert ?? []).map { MetadatenSchreibText.bereinigen($0).text }.filter { !$0.isEmpty }
        var besondere: [String] = []
        if e.filmAlsStichwort, let f = e.film.wert { besondere.append(MetadatenSchreibText.bereinigen(f.name).text) }
        if let en = e.entwicklung.wert { besondere.append(MetadatenSchreibText.bereinigen(en.name).text) }
        if e.jahrAlsStichwort, let d = e.datum.wert { besondere.append(String(d.jahr)) }
        besondere = besondere.filter { !$0.isEmpty }
        switch e.stichworte {
        case .leeren: return ([], [])
        case .nichtAendern:
            if besondere.isEmpty { return (nil, []) }
            return (eindeutig(vorher + besondere), [])
        case .setzen:
            switch e.stichwortModus {
            case .hinzufuegen: neue += besondere; return (eindeutig(vorher + neue), [])
            case .ersetzen: neue += besondere; return (eindeutig(neue), [])
            case .entfernen:
                let weg = Set(neue)
                return (vorher.filter { !weg.contains($0) }, [])
            }
        }
    }

    private static func hierarchie(_ e: MetadatenEingabe, _ a: MetadatenAnsicht) -> [String]? {
        var neu: [String] = []
        if e.filmAlsStichwort, let f = e.film.wert { neu.append("Film|" + MetadatenSchreibText.bereinigen(f.name).text) }
        if let en = e.entwicklung.wert { neu.append("Entwicklung|" + MetadatenSchreibText.bereinigen(en.name).text) }
        if let k = e.kamera.wert { neu.append("Kamera|" + MetadatenSchreibText.bereinigen(k.name).text) }
        if neu.isEmpty { return nil }
        return eindeutig(bestehend(a, "hierarchie", container: [.xmp]) + neu)
    }

    private static func eindeutig(_ l: [String]) -> [String] {
        var gesehen = Set<String>()
        return l.compactMap { s in
            let n = s.precomposedStringWithCanonicalMapping
            return gesehen.insert(n).inserted ? n : nil
        }
    }

    // MARK: Ein Tag

    private static func aenderung(_ z: MetadatenTagZiel, _ wert: Soll, _ extra: [MetadatenWarnung], _ a: MetadatenAnsicht,
                                  _ e: MetadatenEingabe, container: Set<MetadatenContainer>) -> MetadatenAenderung? {
        let feld = lesen(a, z)
        let alt: String? = feld.map { $0.werte.count > 1 ? $0.werte.joined(separator: ", ") : $0.wert }
        var warn = extra
        var neuText: String?
        var zeilen: [String] = []
        var ausgelassen = false

        func zeile(_ w: String) -> String { "-\(z.tag)=\(w)" }

        switch wert {
        case .text(let t):
            guard var t else { neuText = nil; break }
            if z.feld == "laenderCode", z.container == .iptc || z.container == .xmp { t = t.uppercased() }
            if z.tag == "IFD0:ImageDescription" && !MetadatenSchreibText.istASCII(t) { warn.append(.exifNichtASCII) }
            if let max = z.maxBytes {
                let k = MetadatenSchreibText.kuerzen(t, maxBytes: max)
                if k.gekuerzt {
                    if e.optionen.iimZuLangAuslassen { ausgelassen = true; warn.append(.iimAusgelassen) }
                    else { warn.append(.iimGekuerzt(von: t.utf8.count, auf: k.text.utf8.count)); t = k.text }
                }
            }
            neuText = t
            if !ausgelassen { zeilen = [zeile(t)] }
        case .zahl(let d):
            guard let d else { neuText = nil; break }
            neuText = MetadatenSchreibText.zahl(d)
            zeilen = [zeile(neuText!)]
        case .info(let n):
            guard let n else { neuText = nil; break }
            neuText = n.map(MetadatenSchreibText.zahl).joined(separator: " ")
            zeilen = [zeile(neuText!)]
        case .datum(let d):
            guard let d else { neuText = nil; break }
            neuText = datumsText(d, container: z.container)
            zeilen = [zeile(neuText!)]
            if z.container == .xmp { warn.removeAll { $0 == .nurJahr } }
        case .liste(let l):
            guard var l else { neuText = nil; break }
            if let max = z.maxBytes {
                var laengste = 0
                l = eindeutig(l.map { s in
                    let k = MetadatenSchreibText.kuerzen(s, maxBytes: max)
                    if k.gekuerzt { laengste = Swift.max(laengste, s.utf8.count) }
                    return e.optionen.iimZuLangAuslassen ? s : k.text
                })
                if laengste > 0 {
                    if e.optionen.iimZuLangAuslassen { ausgelassen = true; warn.append(.iimAusgelassen) }
                    else { warn.append(.iimGekuerzt(von: laengste, auf: max)) }
                }
            }
            neuText = l.joined(separator: ", ")
            // Erst leeren, dann jeden Eintrag einzeln anhängen: die Liste wird vollständig gesetzt (Entwurf 17.2 M7).
            zeilen = ["-\(z.tag)="] + l.map { "-\(z.tag)+=\($0)" }
            if l.isEmpty { neuText = nil }
        }
        // Gleich geblieben?
        if gleich(alt: feld, neu: neuText, art: z.art, liste: wert) { return nil }
        if neuText == nil { zeilen = ["-\(z.tag)="] }
        if angeglichen(a, z, container) { warn.append(.angeglichen) }
        return MetadatenAenderung(feld: z.feld, container: z.container, tag: z.tag, alt: alt, neu: neuText, warnungen: warn, zeilen: ausgelassen ? [] : zeilen)
    }

    /// Zeigen die Container, in die geschrieben wird, für dasselbe Feld verschiedene Werte? Dann werden sie angeglichen.
    /// Container, die unberührt bleiben, zählen nicht; Aufnahmedaten werden auf Sekunden verglichen (EXIF, IIM und XMP
    /// schreiben sie verschieden genau, das ist kein Widerspruch).
    private static func angeglichen(_ a: MetadatenAnsicht, _ z: MetadatenTagZiel, _ container: Set<MetadatenContainer>) -> Bool {
        let werte = MetadatenAbbildung.tabelle.filter { $0.feld == z.feld && container.contains($0.container) }.compactMap { lesen(a, $0) }
            .map { f in f.werte.map { z.feld == "datum" ? MetadatenText.vergleichbar($0, logisch: "datum") : MetadatenText.vergleichbar($0) }.sorted() }
        return Set(werte.map { $0.joined(separator: "\u{1}") }).count > 1
    }

    private static func datumsText(_ d: MetadatenDatumAngabe, container: MetadatenContainer) -> String {
        let m = String(format: "%02d", d.monat ?? 1), t = String(format: "%02d", d.tag ?? 1)
        switch container {
        case .exif: return "\(d.jahr):\(m):\(t) 12:00:00"
        case .iptc: return "\(d.jahr):\(m):\(t)"
        case .xmp:
            if let mo = d.monat {
                let mm = String(format: "%02d", mo)
                if let ta = d.tag { return "\(d.jahr)-\(mm)-\(String(format: "%02d", ta))" }
                return "\(d.jahr)-\(mm)"
            }
            return "\(d.jahr)"
        }
    }

    private static func gleichText(_ a: String, _ b: String) -> Bool {
        MetadatenText.vergleichbar(a) == MetadatenText.vergleichbar(b)
    }

    private static func zahlen(_ s: String) -> [Double] {
        let r = try! NSRegularExpression(pattern: #"-?\d+(?:\.\d+)?"#)
        return r.matches(in: s, range: NSRange(s.startIndex..., in: s)).compactMap { Double(String(s[Range($0.range, in: s)!])) }
    }

    /// `LensInfo` in vier Zahlen: ExifTool zeigt eine Festbrennweite als `50mm f/1.8` (zwei Zahlen), ein Zoom mit gleicher Blende
    /// als `24-70mm f/2.8` (drei). Die Reihenfolge zählt.
    static func objektivInfo(_ roh: [Double]) -> [Double] {
        let n = roh.map { abs($0) }   // „24-70mm“ liefert 24 und −70
        switch n.count {
        case 2: return [n[0], n[0], n[1], n[1]]
        case 3: return [n[0], n[1], n[2], n[2]]
        default: return n
        }
    }

    private static func gleich(alt: MetadatenFeld?, neu: String?, art: MetadatenWertArt, liste: Soll) -> Bool {
        guard let alt else { return neu == nil }
        guard let neu else { return alt.wert.isEmpty }
        switch art {
        case .text: return gleichText(alt.wert, neu)
        case .zahl:
            guard let x = zahlen(alt.wert).first, let y = zahlen(neu).first else { return false }
            return abs(x - y) < 1e-6
        case .objektivInfo:
            return objektivInfo(zahlen(alt.wert)) == objektivInfo(zahlen(neu))
        case .liste:
            if case .liste(let l?) = liste {
                return Set(alt.werte.map { $0.precomposedStringWithCanonicalMapping }) == Set(l.map { $0.precomposedStringWithCanonicalMapping })
                    && alt.werte.count == l.count
            }
            return false
        }
    }
}
