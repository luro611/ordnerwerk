import Foundation

/// Abbildung: logisches Feld → ExifTool-Tags je Container (Entwurf Abschnitt 5, mit den Berichtigungen aus 17.3).
/// Geschrieben werden einzelne Tags, nicht die zusammengesetzten MWG-Tags von ExifTool.

enum MetadatenContainer: String, Sendable, Equatable, CaseIterable {
    case exif, iptc, xmp
}

enum MetadatenWertArt: Sendable, Equatable {
    case text, zahl, liste, objektivInfo
}

struct MetadatenTagZiel: Sendable, Equatable {
    let feld: String
    let container: MetadatenContainer
    /// Name zum Schreiben, z. B. `ExifIFD:FNumber`, `XMP-dc:Title`.
    let tag: String
    /// So findet man den vorhandenen Wert im Lesen: Gruppe 0, Gruppe 1, Name.
    let g0: String
    let g1: String
    let name: String
    /// IIM-Grenze in Byte, sonst `nil`.
    let maxBytes: Int?
    let art: MetadatenWertArt

    init(_ feld: String, _ c: MetadatenContainer, _ g1: String, _ name: String, max: Int? = nil, art: MetadatenWertArt = .text) {
        self.feld = feld; container = c; self.g1 = g1; self.name = name; maxBytes = max; self.art = art
        switch c {
        case .exif: g0 = "EXIF"
        case .iptc: g0 = "IPTC"
        case .xmp: g0 = "XMP"
        }
        tag = "\(g1):\(name)"
    }
}

enum MetadatenAbbildung {
    /// Logische Felder in fester Reihenfolge.
    static let tabelle: [MetadatenTagZiel] = [
        .init("make", .exif, "IFD0", "Make"), .init("make", .xmp, "XMP-tiff", "Make"),
        .init("model", .exif, "IFD0", "Model"), .init("model", .xmp, "XMP-tiff", "Model"),
        .init("lensMake", .exif, "ExifIFD", "LensMake"), .init("lensMake", .xmp, "XMP-exifEX", "LensMake"),
        .init("lensModel", .exif, "ExifIFD", "LensModel"), .init("lensModel", .xmp, "XMP-exifEX", "LensModel"),
        .init("lensInfo", .exif, "ExifIFD", "LensInfo", art: .objektivInfo), .init("lensInfo", .xmp, "XMP-exifEX", "LensInfo", art: .objektivInfo),
        .init("lensAux", .xmp, "XMP-aux", "Lens"),
        .init("brennweite", .exif, "ExifIFD", "FocalLength", art: .zahl), .init("brennweite", .xmp, "XMP-exif", "FocalLength", art: .zahl),
        .init("brennweite35", .exif, "ExifIFD", "FocalLengthIn35mmFormat", art: .zahl),
        .init("brennweite35", .xmp, "XMP-exif", "FocalLengthIn35mmFormat", art: .zahl),
        .init("blende", .exif, "ExifIFD", "FNumber", art: .zahl), .init("blende", .xmp, "XMP-exif", "FNumber", art: .zahl),
        .init("iso", .exif, "ExifIFD", "ISO", art: .zahl), .init("iso", .xmp, "XMP-exif", "ISO", art: .zahl),
        .init("datum", .exif, "ExifIFD", "DateTimeOriginal"), .init("datum", .iptc, "IPTC", "DateCreated"),
        .init("datum", .xmp, "XMP-photoshop", "DateCreated"),
        .init("titel", .iptc, "IPTC", "ObjectName", max: 64), .init("titel", .xmp, "XMP-dc", "Title"),
        .init("beschreibung", .exif, "IFD0", "ImageDescription"), .init("beschreibung", .iptc, "IPTC", "Caption-Abstract", max: 2000),
        .init("beschreibung", .xmp, "XMP-dc", "Description"),
        .init("stichworte", .iptc, "IPTC", "Keywords", max: 64, art: .liste), .init("stichworte", .xmp, "XMP-dc", "Subject", art: .liste),
        .init("hierarchie", .xmp, "XMP-lr", "HierarchicalSubject", art: .liste),
        .init("ort", .iptc, "IPTC", "Sub-location", max: 32), .init("ort", .xmp, "XMP-iptcCore", "Location"),
        .init("stadt", .iptc, "IPTC", "City", max: 32), .init("stadt", .xmp, "XMP-photoshop", "City"),
        .init("bundesland", .iptc, "IPTC", "Province-State", max: 32), .init("bundesland", .xmp, "XMP-photoshop", "State"),
        .init("land", .iptc, "IPTC", "Country-PrimaryLocationName", max: 64), .init("land", .xmp, "XMP-photoshop", "Country"),
        .init("laenderCode", .iptc, "IPTC", "Country-PrimaryLocationCode", max: 3), .init("laenderCode", .xmp, "XMP-iptcCore", "CountryCode"),
        .init("urheber", .exif, "IFD0", "Artist"), .init("urheber", .iptc, "IPTC", "By-line", max: 32), .init("urheber", .xmp, "XMP-dc", "Creator"),
        .init("copyright", .exif, "IFD0", "Copyright"), .init("copyright", .iptc, "IPTC", "CopyrightNotice", max: 128),
        .init("copyright", .xmp, "XMP-dc", "Rights"),
    ]

    static func ziele(fuer feld: String, in container: Set<MetadatenContainer>) -> [MetadatenTagZiel] {
        tabelle.filter { $0.feld == feld && container.contains($0.container) }
    }

    /// Dateiarten nach `File:FileType`.
    enum Art: Sendable, Equatable {
        case jpeg, tiff, png
        /// RAW und DNG: nie in der Datei, nur Begleitdatei (Entwurf 4).
        case raw
        case nurLesen
    }

    static let rawTypen: Set<String> = ["NEF", "NRW", "CR2", "CR3", "CRW", "ARW", "SR2", "SRF", "RAF", "ORF", "RW2", "RWL", "PEF", "DNG",
                                        "3FR", "ERF", "IIQ", "K25", "KDC", "MEF", "MOS", "MRW", "X3F", "SRW", "DCR", "FFF", "GPR"]
    static let rawEndungen: Set<String> = ["nef", "nrw", "cr2", "cr3", "crw", "arw", "sr2", "srf", "raf", "orf", "rw2", "rwl", "pef", "dng",
                                           "3fr", "erf", "iiq", "k25", "kdc", "mef", "mos", "mrw", "x3f", "srw", "dcr", "fff", "gpr"]

    static func art(fileType: String) -> Art {
        let t = fileType.uppercased()
        switch t {
        case "JPEG": return .jpeg
        case "TIFF": return .tiff
        case "PNG": return .png
        default: return rawTypen.contains(t) ? .raw : .nurLesen
        }
    }

    /// Passt die Endung zum Inhalt? Eine `.jpg`, die etwas anderes ist, wird nicht geschrieben (Entwurf 4).
    static func endungPasst(_ endung: String, zu art: Art) -> Bool {
        let e = endung.lowercased()
        switch art {
        case .jpeg: return ["jpg", "jpeg", "jpe"].contains(e)
        case .tiff: return ["tif", "tiff"].contains(e)
        case .png: return e == "png"
        case .raw: return rawEndungen.contains(e)
        case .nurLesen: return true
        }
    }
}
