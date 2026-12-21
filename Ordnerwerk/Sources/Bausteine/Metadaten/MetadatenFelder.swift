import Foundation

/// Woher ein Feld stammt (Entwurf Bild-Metadaten, 3.3).
enum MetadatenQuelle: String, Sendable, CaseIterable {
    case exif, iptc, xmp, maker, icc, file, composite, other
}

enum MetadatenMerker: String, Sendable {
    /// Tag, den ExifTool nicht kennt (`-u`).
    case unknown
    /// Derselbe Tag kommt mehrfach vor (`Copy1` …).
    case duplicate
    /// IPTC-Text ohne `CodedCharacterSet`: der Zeichensatz ist geraten.
    case charsetGuessed
    case composite
}

enum MetadatenDatenschutz: String, Sendable, Hashable {
    case location, deviceID, person
}

/// Ein Feld aus einer Datei. Werte sind Text und werden nie als Befehl, Markdown oder Link behandelt.
struct MetadatenFeld: Identifiable, Sendable, Equatable {
    /// Eindeutig innerhalb einer Datei: `EXIF:IFD0:Make` (auch `…:Copy1:…`).
    let schluessel: String
    let gruppe0: String
    let gruppe1: String
    let kopie: String?
    let name: String
    /// Anzeigewert mit sichtbar gemachten Steuerzeichen, Listen mit „, “ verbunden.
    let wert: String
    /// Die einzelnen Werte bei Listen (Stichwörter), sonst ein Eintrag.
    let werte: [String]
    let quelle: MetadatenQuelle
    let merker: Set<MetadatenMerker>
    let datenschutz: Set<MetadatenDatenschutz>
    /// Gemeinsamer Schlüssel über EXIF, IPTC und XMP hinweg („title“, „keywords“ …), sonst `nil`.
    let logisch: String?
    /// Technisches Feld (Prüfsummen, Aufbau der Datei), standardmäßig ausgeblendet.
    let technisch: Bool

    var id: String { schluessel }
    /// Werte über dieser Länge zeigt die Oberfläche gekürzt mit „Mehr anzeigen“.
    static let kuerzeGrenze = 2000
    var istLang: Bool { wert.count > Self.kuerzeGrenze }
}

enum MetadatenText {
    /// Macht Steuerzeichen sichtbar: C0 als Symbol aus „Control Pictures“ (U+2400…), DEL als ␡, C1, Zeilen-/Absatztrenner
    /// und Umschalter der Schreibrichtung als „�“. Zeilenumbruch und Tabulator bleiben.
    static func sichtbar(_ s: String) -> String {
        var aus = String.UnicodeScalarView()
        for u in s.unicodeScalars {
            switch u.value {
            case 0x0A, 0x09: aus.append(u)
            case 0x00...0x1F: aus.append(Unicode.Scalar(0x2400 + u.value)!)
            case 0x7F: aus.append(Unicode.Scalar(0x2421)!)
            case 0x80...0x9F, 0x2028, 0x2029, 0x202A...0x202E, 0x2066...0x2069, 0x200E, 0x200F, 0x061C:
                aus.append(Unicode.Scalar(0xFFFD)!)
            default: aus.append(u)
            }
        }
        return String(aus)
    }

    /// Für den Vergleich in „Unstimmigkeiten“: NFC, Ränder abgeschnitten.
    static func vergleichbar(_ s: String) -> String {
        s.precomposedStringWithCanonicalMapping.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Wie `vergleichbar`; Aufnahmedaten werden auf Sekunden verglichen, in einheitlicher Schreibweise: EXIF kennt weder Zeitzone noch
    /// Sekundenbruchteile, XMP schreibt sie dazu (`2024:05:01 10:00:00.45+02:00`), das ist kein Widerspruch.
    static func vergleichbar(_ s: String, logisch: String) -> String {
        let n = vergleichbar(s)
        guard logisch == "datum",
              let r = n.range(of: #"^\d{4}[:-]\d{2}[:-]\d{2}[ T]\d{2}:\d{2}:\d{2}"#, options: .regularExpression) else { return n }
        var t = Array(n[r])
        t[4] = ":"; t[7] = ":"; t[10] = " "
        return String(t)
    }
}

/// Einordnung der Felder: Quelle, Datenschutz, gemeinsame Schlüssel, technische Felder.
enum MetadatenKatalog {
    static func quelle(gruppe0 g: String) -> MetadatenQuelle {
        switch g {
        case "EXIF": return .exif
        case "IPTC": return .iptc
        case "XMP": return .xmp
        case "MakerNotes": return .maker
        case "ICC_Profile": return .icc
        case "File", "System": return .file
        case "Composite": return .composite
        default: return .other
        }
    }

    /// (Quelle, Tagname) → gemeinsamer Schlüssel. Nur Felder, die wir später auch schreiben (Entwurf 5).
    private static let logischeSchluessel: [MetadatenQuelle: [String: String]] = [
        .exif: ["Make": "make", "Model": "model", "LensModel": "lens", "Artist": "creator", "Copyright": "copyright",
                "ImageDescription": "description", "DateTimeOriginal": "datum", "FocalLength": "focal",
                "FNumber": "fnumber", "ISO": "iso"],
        .iptc: ["ObjectName": "title", "Caption-Abstract": "description", "Keywords": "keywords", "By-line": "creator",
                "CopyrightNotice": "copyright", "City": "city", "Country-PrimaryLocationName": "country",
                "Sub-location": "sublocation", "Province-State": "state"],
        .xmp: ["Title": "title", "Description": "description", "Subject": "keywords", "Creator": "creator",
               "Rights": "copyright", "City": "city", "Country": "country", "Location": "sublocation", "State": "state",
               "Make": "make", "Model": "model", "LensModel": "lens", "DateTimeOriginal": "datum",
               "FNumber": "fnumber", "FocalLength": "focal", "ISO": "iso"],
    ]

    static func logisch(quelle: MetadatenQuelle, name: String) -> String? { logischeSchluessel[quelle]?[name] }

    /// Reihenfolge der gemeinsamen Schlüssel in Kopf und Unstimmigkeiten.
    static let logischeReihenfolge = ["make", "model", "lens", "focal", "fnumber", "iso", "datum", "title", "description",
                                      "keywords", "creator", "copyright", "city", "sublocation", "state", "country"]

    static func datenschutz(gruppe1: String, name: String) -> Set<MetadatenDatenschutz> {
        var s = Set<MetadatenDatenschutz>()
        if istGPSName(gruppe1: gruppe1, name: name) || name == "Sub-location" || name == "City" || name == "Location" {
            s.insert(.location)
        }
        if name.contains("SerialNumber") || name == "ImageUniqueID" { s.insert(.deviceID) }
        if ["Artist", "By-line", "Creator", "CameraOwnerName", "OwnerName", "PersonInImage", "RegionName", "Writer-Editor"].contains(name) {
            s.insert(.person)
        }
        return s
    }

    /// Nur die GPS-Daten zählen für den Hinweis „GPS und Seriennummern vorhanden“.
    static func istGPS(_ f: MetadatenFeld) -> Bool { istGPSName(gruppe1: f.gruppe1, name: f.name) }

    /// GPS-Felder, die keinen Ort verraten (Kameras schreiben oft nur `GPSVersionID` ohne Empfang): kein Hinweis „Ort vorhanden“.
    private static let gpsOhneOrt: Set<String> = ["GPSVersionID", "GPSStatus", "GPSMeasureMode", "GPSMapDatum", "GPSDOP", "GPSSatellites"]
    static func istGPSName(gruppe1: String, name: String) -> Bool {
        (gruppe1 == "GPS" || name.hasPrefix("GPS")) && !gpsOhneOrt.contains(name)
    }

    /// ExifTool nennt unbekannte Tags `<Tabelle>_0x<Nummer>` (`Exif_0xc999`, `Canon_0x00a0`); `-u` liefert sie. Dazu Tags namens „Unknown…“.
    static func istUnbekannt(name: String) -> Bool {
        name.hasPrefix("Unknown") || name.range(of: "_0x[0-9A-Fa-f]{2,}$", options: .regularExpression) != nil
    }

    static func technisch(gruppe0: String, name: String) -> Bool {
        if ["ExifTool", "JFIF", "ICC_Profile", "MPF", "Photoshop", "Adobe", "APP14", "APP5", "JPEG"].contains(gruppe0) { return true }
        if name.hasSuffix("Digest") || name.hasSuffix("Version") && gruppe0 != "EXIF" { return true }
        return ["ExifByteOrder", "EncodingProcess", "YCbCrSubSampling", "BitsPerSample", "ColorComponents", "TileWidth",
                "TileLength", "FilePermissions", "FileInodeChangeDate", "FileAccessDate", "FileTypeExtension", "MIMEType",
                "ThumbnailOffset", "ThumbnailLength", "ThumbnailImage", "PreviewImage"].contains(name)
    }
}
