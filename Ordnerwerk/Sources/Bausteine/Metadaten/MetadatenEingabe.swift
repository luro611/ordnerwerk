import Foundation

/// Eingabe des Blatts „Metadaten bearbeiten“ (Entwurf Abschnitt 7): je Feld drei Zustände.
/// Reine Daten und Regeln, ohne Oberfläche und ohne Schreiben.

enum MetadatenAktion<T: Sendable & Equatable>: Sendable, Equatable {
    /// Standard: das Feld bleibt in allen Dateien, wie es ist.
    case nichtAendern
    case setzen(T)
    case leeren

    var aktiv: Bool { if case .nichtAendern = self { return false } else { return true } }
    var wert: T? { if case .setzen(let w) = self { return w } else { return nil } }
    var istLeeren: Bool { if case .leeren = self { return true } else { return false } }
}

enum MetadatenListenModus: String, Sendable, CaseIterable {
    case hinzufuegen, entfernen, ersetzen
}

/// Aufnahmedatum: Jahr genügt (Entwurf 5.2). Fehlen Monat und Tag, steht in EXIF und IIM der 1. Januar.
struct MetadatenDatumAngabe: Sendable, Equatable {
    var jahr: Int
    var monat: Int?
    var tag: Int?
}

struct MetadatenSchreibOptionen: Sendable, Equatable {
    /// „Immer nur Begleitdatei“: auch JPEG, TIFF und PNG bleiben unberührt, die Werte gehen in `Name.xmp`.
    var nurBegleitdatei = false
    /// „Nur XMP schreiben“: kein EXIF, kein IPTC-IIM.
    var nurXMP = false
    /// Passt ein Wert nicht ins IIM-Feld: Feld auslassen statt kürzen (Entwurf 6.2).
    var iimZuLangAuslassen = false
    /// Hat die Datei IIM-Text ohne Zeichensatzangabe, darf Block 5 den IIM-Block neu in UTF-8 schreiben. Ohne Zustimmung wird die Datei übersprungen.
    var iimAltUmkodieren = false
}

struct MetadatenEingabe: Sendable, Equatable {
    var kamera: MetadatenAktion<MetadatenKamera> = .nichtAendern
    var objektiv: MetadatenAktion<MetadatenObjektiv> = .nichtAendern
    var brennweite: MetadatenAktion<Double> = .nichtAendern
    var blende: MetadatenAktion<Double> = .nichtAendern
    var film: MetadatenAktion<MetadatenFilm> = .nichtAendern
    var entwicklung: MetadatenAktion<MetadatenEntwicklung> = .nichtAendern
    var datum: MetadatenAktion<MetadatenDatumAngabe> = .nichtAendern
    var titel: MetadatenAktion<String> = .nichtAendern
    var beschreibung: MetadatenAktion<String> = .nichtAendern
    var stichworte: MetadatenAktion<[String]> = .nichtAendern
    var stichwortModus: MetadatenListenModus = .hinzufuegen
    var ort: MetadatenAktion<String> = .nichtAendern
    var stadt: MetadatenAktion<String> = .nichtAendern
    var bundesland: MetadatenAktion<String> = .nichtAendern
    var land: MetadatenAktion<String> = .nichtAendern
    /// ISO-3166-Alpha-3 (Entwurf 17.2 M6), z. B. „DEU“.
    var laenderCode: MetadatenAktion<String> = .nichtAendern
    var urheber: MetadatenAktion<String> = .nichtAendern
    var copyright: MetadatenAktion<String> = .nichtAendern
    var filmAlsStichwort = true
    var entwicklungInBeschreibung = false
    var jahrAlsStichwort = true
    var optionen = MetadatenSchreibOptionen()
    /// Block 6: Werte je Datei aus der Tabelle (Schlüssel: Pfad) und das Titelmuster, siehe `MetadatenEinzelwerte`.
    var einzelwerte: [String: MetadatenEinzelwerte] = [:]
    var titelmuster = MetadatenTitelmuster()

    /// Wie viele Felder (im Sinn der Oberfläche) geändert werden sollen.
    var feldAnzahl: Int {
        var n = 0
        if kamera.aktiv { n += 1 }
        if objektiv.aktiv { n += 1 }
        let zellen = Array(einzelwerte.values)
        func inTabelle(_ s: MetadatenSpalte) -> Bool { zellen.contains { !$0.leer(s) } }
        if brennweite.aktiv || inTabelle(.brennweite) { n += 1 }
        if blende.aktiv || inTabelle(.blende) { n += 1 }
        if film.aktiv { n += 1 }
        if entwicklung.aktiv { n += 1 }
        if datum.aktiv { n += 1 }
        if titel.aktiv || titelmuster.aktiv || inTabelle(.titel) { n += 1 }
        if beschreibung.aktiv || inTabelle(.beschreibung) { n += 1 }
        if stichworte.aktiv { n += 1 }
        for a in [ort, stadt, bundesland, land, laenderCode, urheber, copyright] where a.aktiv { n += 1 }
        return n
    }
    var istLeer: Bool { feldAnzahl == 0 }
}

/// Ein Fehler in der Eingabe: das Feld ist rot, die Vorschau bleibt gesperrt (Entwurf 7.4).
struct MetadatenEingabeFehler: Sendable, Equatable {
    enum Grund: Sendable, Equatable {
        case ausserhalb(von: Double, bis: Double)
        case ungueltigesDatum
        case laenderCode
        case leer
        case keineZahl
        /// Titelmuster: Startwert oder Stellen außerhalb.
        case muster
    }
    let feld: String
    let grund: Grund
    /// Block 6: Pfad der Datei bei einem Fehler in der Tabelle, sonst `nil`.
    var datei: String? = nil
}

extension MetadatenEingabe {
    static let blendeBereich = 0.7...128.0
    static let brennweiteBereich = 1.0...5000.0
    static let jahrAnfang = 1826

    func pruefen(aktuellesJahr: Int = Calendar.current.component(.year, from: Date())) -> [MetadatenEingabeFehler] {
        var f: [MetadatenEingabeFehler] = []
        if let b = blende.wert, !Self.blendeBereich.contains(b) {
            f.append(.init(feld: "blende", grund: .ausserhalb(von: Self.blendeBereich.lowerBound, bis: Self.blendeBereich.upperBound)))
        }
        if let b = brennweite.wert, !Self.brennweiteBereich.contains(b) {
            f.append(.init(feld: "brennweite", grund: .ausserhalb(von: Self.brennweiteBereich.lowerBound, bis: Self.brennweiteBereich.upperBound)))
        }
        if let d = datum.wert {
            if d.jahr < Self.jahrAnfang || d.jahr > aktuellesJahr + 1 {
                f.append(.init(feld: "datum", grund: .ausserhalb(von: Double(Self.jahrAnfang), bis: Double(aktuellesJahr + 1))))
            } else if !Self.datumGueltig(d) {
                f.append(.init(feld: "datum", grund: .ungueltigesDatum))
            }
        }
        if let c = laenderCode.wert {
            let t = c.trimmingCharacters(in: .whitespaces)
            if !(t.count == 3 && t.unicodeScalars.allSatisfy { $0.isASCII && ("A"..."Z").contains(Character($0)) }) {
                f.append(.init(feld: "laenderCode", grund: .laenderCode))
            }
        }
        if let k = objektiv.wert, k.name.trimmingCharacters(in: .whitespaces).isEmpty { f.append(.init(feld: "objektiv", grund: .leer)) }
        return f + einzelwertFehler()
    }

    static func datumGueltig(_ d: MetadatenDatumAngabe) -> Bool {
        if d.tag != nil && d.monat == nil { return false }
        if let m = d.monat, !(1...12).contains(m) { return false }
        if let t = d.tag {
            var c = DateComponents(); c.year = d.jahr; c.month = d.monat; c.day = 1
            let cal = Calendar(identifier: .gregorian)
            guard let start = cal.date(from: c), let tage = cal.range(of: .day, in: .month, for: start) else { return false }
            return tage.contains(t)
        }
        return true
    }
}

extension MetadatenEingabe {
    /// Füllt die Eingabe aus einem Satz. Leere Felder des Satzes bleiben „nicht ändern“. Verweise auf gelöschte Einträge
    /// tragen nichts ein und werden in `fehlend` gemeldet. Eine Festbrennweite liefert die Brennweite des Objektivs.
    static func aus(satz: MetadatenSatz, vorrat: MetadatenVoreinstellungen) -> (eingabe: MetadatenEingabe, fehlend: [MetadatenSatzAufloesung.Bereich]) {
        let a = vorrat.aufloesen(satz)
        var e = MetadatenEingabe()
        if let k = a.kamera { e.kamera = .setzen(k) }
        if let o = a.objektiv {
            e.objektiv = .setzen(o)
            if !o.istZoom, let v = o.brennweiteVon { e.brennweite = .setzen(v) }
        }
        if let f = a.film { e.film = .setzen(f) }
        if let en = a.entwicklung { e.entwicklung = .setzen(en) }
        let f = satz.felder
        if let t = f.titel, !t.isEmpty { e.titel = .setzen(t) }
        if let b = f.beschreibung, !b.isEmpty { e.beschreibung = .setzen(b) }
        if let s = f.stichworte, !s.isEmpty { e.stichworte = .setzen(s); e.stichwortModus = f.stichwortModus.map { $0 == .ersetzen ? .ersetzen : .hinzufuegen } ?? .hinzufuegen }
        if let j = f.jahr { e.datum = .setzen(MetadatenDatumAngabe(jahr: j)) }
        if let o = f.ort {
            if !o.ort.isEmpty { e.ort = .setzen(o.ort) }
            if !o.stadt.isEmpty { e.stadt = .setzen(o.stadt) }
            if !o.bundesland.isEmpty { e.bundesland = .setzen(o.bundesland) }
            if !o.land.isEmpty { e.land = .setzen(o.land) }
            if !o.laenderCode.isEmpty { e.laenderCode = .setzen(o.laenderCode) }
        }
        if let u = f.urheber, !u.isEmpty { e.urheber = .setzen(u) }
        if let c = f.copyright, !c.isEmpty { e.copyright = .setzen(c) }
        e.filmAlsStichwort = f.filmAlsStichwort
        e.entwicklungInBeschreibung = f.entwicklungInBeschreibung
        return (e, a.fehlend)
    }
}

/// Regeln für Text, der geschrieben wird (Entwurf 6.1, 17.2 M8).
enum MetadatenSchreibText {
    /// Trenner der Listeneinträge in einer Zeile (`-sep`). Steuerzeichen: `bereinigen` entfernt es aus jedem Wert.
    static let listenTrenner = "\u{1F}"

    /// NFC, Steuerzeichen und Zeilenumbrüche weg (Umbruch wird zum Leerzeichen, `umbruch` meldet das), Ränder gekürzt.
    static func bereinigen(_ s: String) -> (text: String, umbruch: Bool) {
        var aus = String.UnicodeScalarView()
        var umbruch = false
        for u in s.precomposedStringWithCanonicalMapping.unicodeScalars {
            switch u.value {
            case 0x0A, 0x0D, 0x2028, 0x2029: umbruch = true; aus.append(" ")
            case 0x09: aus.append(" ")
            case 0x00...0x1F, 0x7F, 0x80...0x9F, 0x202A...0x202E, 0x2066...0x2069, 0x200E, 0x200F, 0x061C: continue
            default: aus.append(u)
            }
        }
        return (String(aus).trimmingCharacters(in: .whitespaces), umbruch)
    }

    /// Kürzt nach Bytes (UTF-8) und nie mitten in einem Zeichen (auch nicht in einer Zeichenfolge wie einem Emoji mit Hauttönung).
    static func kuerzen(_ s: String, maxBytes: Int) -> (text: String, gekuerzt: Bool) {
        if s.utf8.count <= maxBytes { return (s, false) }
        var aus = ""
        var n = 0
        for c in s {
            let b = String(c).utf8.count
            if n + b > maxBytes { break }
            aus.append(c); n += b
        }
        return (aus.trimmingCharacters(in: .whitespaces), true)
    }

    static func istASCII(_ s: String) -> Bool { s.unicodeScalars.allSatisfy(\.isASCII) }

    /// Zahl ohne Gebietsschema: `2.8`, `50`.
    static func zahl(_ d: Double) -> String {
        d == d.rounded() && abs(d) < 1e12 ? String(Int(d)) : String(d)
    }
}
