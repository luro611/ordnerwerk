import Foundation
import UniformTypeIdentifiers
import ImageIO
import CoreGraphics

/// Baustein „Betrachter“: Ordnerbaum links, Bilder und Videos als „Wasserfall“ rechts, Doppelklick zeigt groß.
/// Aussehen und Bedienung nach dem Vorbild FlowVision (github.com/netdcy/FlowVision); eigener Code. Nur Lesen.
/// Hier steht die Logik ohne Oberfläche (testbar).
enum Betrachter {
    /// Was die Übersicht zeigt. `andere` kommt nur vor, wenn der Commander eine solche Datei unter dem Cursor hat.
    enum Art: Equatable { case bild, video, pdf, andere }

    struct Datei: Equatable, Sendable {
        let url: URL
        let art: Art
        /// Liegt nur in der Cloud (SF_DATALESS): keine Vorschau, sonst würde sie geladen.
        let nurCloud: Bool
    }

    /// Art nach der Dateiendung; liest nichts von der Platte (wichtig bei Netzlaufwerken).
    static func art(_ name: String) -> Art {
        let ext = (name as NSString).pathExtension
        guard !ext.isEmpty, let t = UTType(filenameExtension: ext) else { return .andere }
        if t.conforms(to: .image) { return .bild }
        if t.conforms(to: .movie) || t.conforms(to: .video) { return .video }
        if t.conforms(to: .pdf) { return .pdf }
        return .andere
    }

    /// Liegt der Inhalt nur in iCloud (SF_DATALESS)? Bei Links zählt das Ziel. Dann zeigt der Betrachter nichts an, damit nichts heruntergeladen wird.
    static func liegtNurInICloud(_ url: URL) -> Bool {
        var s = stat()
        guard stat(url.path, &s) == 0 else { return false }
        return s.st_flags & UInt32(SF_DATALESS) != 0
    }

    static func datei(_ url: URL) -> Datei { Datei(url: url, art: art(url.lastPathComponent), nurCloud: liegtNurInICloud(url)) }

    // MARK: Ordner lesen (blockiert, nur im Hintergrund aufrufen)

    struct Ergebnis: Equatable { var anzahl = 0; var abgeschnitten = false; var fehler = false }

    static let hoechstens = 30_000

    private static func nachName(_ a: URL, _ b: URL) -> Bool {
        a.lastPathComponent.localizedStandardCompare(b.lastPathComponent) == .orderedAscending
    }

    /// Liest Bilder, Videos und PDFs. Reihenfolge: erst die Dateien eines Ordners (wie im Finder nach Name), dann seine Unterordner.
    /// Die Liste wächst dabei nur hinten an (`teil`), damit in der Übersicht nichts springt.
    /// Versteckte Einträge, Pakete (z. B. die Foto-Mediathek) und Verknüpfungen auf Ordner werden nicht betreten.
    @discardableResult
    static func lesen(_ ordner: URL, unterordner: Bool, limit: Int = hoechstens, abbruch: () -> Bool = { false },
                      teil: ([Datei]) -> Void) -> Ergebnis {
        var r = Ergebnis()
        var stapel: [URL] = [ordner]
        var puffer: [Datei] = []
        var zuletzt = Date()
        let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey]
        var erster = true

        func abliefern() {
            guard !puffer.isEmpty else { return }
            teil(puffer); puffer = []; zuletzt = Date()
        }

        while let o = stapel.popLast() {
            if abbruch() { return r }
            guard let inhalt = try? FileManager.default.contentsOfDirectory(at: o, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else {
                if erster { r.fehler = true }
                erster = false
                continue
            }
            erster = false
            var dateien: [URL] = [], ordnerHier: [URL] = []
            for u in inhalt {
                let v = try? u.resourceValues(forKeys: Set(keys))
                if v?.isSymbolicLink == true {
                    var d: ObjCBool = false
                    if FileManager.default.fileExists(atPath: u.path, isDirectory: &d), d.boolValue { continue }
                    dateien.append(u)
                } else if v?.isDirectory == true {
                    if v?.isPackage != true { ordnerHier.append(u) }
                } else {
                    dateien.append(u)
                }
            }
            for u in dateien.filter({ art($0.lastPathComponent) != .andere }).sorted(by: nachName) {
                if abbruch() { return r }
                if r.anzahl >= limit { r.abgeschnitten = true; abliefern(); return r }
                puffer.append(datei(u))
                r.anzahl += 1
                if puffer.count >= 500 || Date().timeIntervalSince(zuletzt) > 0.4 { abliefern() }
            }
            if Date().timeIntervalSince(zuletzt) > 0.4 { abliefern() }
            if unterordner { stapel.append(contentsOf: ordnerHier.sorted(by: nachName).reversed()) }
        }
        abliefern()
        return r
    }

    /// Unterordner für den Baum (ohne versteckte und Pakete), in Finder-Reihenfolge. `nil`: nicht lesbar.
    static func unterordner(_ ordner: URL) -> [URL]? {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey]
        guard let inhalt = try? FileManager.default.contentsOfDirectory(at: ordner, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else { return nil }
        return inhalt.filter { u in
            let v = try? u.resourceValues(forKeys: Set(keys))
            return v?.isDirectory == true && v?.isPackage != true
        }.sorted(by: nachName)
    }

    /// Alle Ordner vom Ausgangspunkt `wurzel` bis zum Elternordner von `ziel` (zum Aufklappen im Baum). Leer, wenn `ziel` nicht darunter liegt.
    static func vorfahren(von ziel: String, ab wurzel: String) -> [String] {
        let w = wurzel == "/" ? "" : wurzel
        guard ziel.hasPrefix(w + "/"), ziel != wurzel else { return [] }
        var pfade = [wurzel]
        var p = w
        for teil in ziel.dropFirst(w.count + 1).split(separator: "/").dropLast() {
            p += "/" + teil
            pfade.append(p)
        }
        return pfade
    }

    // MARK: Seitenverhältnis (nur der Kopf der Datei wird gelesen)

    /// Breite durch Höhe, wie das Bild angezeigt wird (mit Drehung). `nil`, wenn nicht schnell feststellbar.
    static func verhaeltnis(_ d: Datei) -> Double? {
        guard !d.nurCloud else { return nil }
        switch d.art {
        case .bild:
            guard let q = CGImageSourceCreateWithURL(d.url as CFURL, nil),
                  let p = CGImageSourceCopyPropertiesAtIndex(q, 0, nil) as? [CFString: Any],
                  let b = p[kCGImagePropertyPixelWidth] as? Double, let h = p[kCGImagePropertyPixelHeight] as? Double, b > 0, h > 0 else { return nil }
            let lage = p[kCGImagePropertyOrientation] as? Int ?? 1
            return lage >= 5 ? h / b : b / h
        case .pdf:
            guard let dok = CGPDFDocument(d.url as CFURL), let seite = dok.page(at: 1) else { return nil }
            let r = seite.getBoxRect(.cropBox)
            guard r.width > 0, r.height > 0 else { return nil }
            return seite.rotationAngle % 180 == 0 ? r.width / r.height : r.height / r.width
        case .video, .andere:
            return nil
        }
    }

    /// Bis das echte Verhältnis bekannt ist.
    static func angenommen(_ art: Art) -> Double {
        switch art {
        case .bild: 1.33
        case .video: 16.0 / 9.0
        case .pdf: 0.707
        case .andere: 1
        }
    }

    // MARK: Wasserfall

    struct Wasserfall: Equatable {
        var rahmen: [CGRect] = []
        var hoehe: CGFloat = 0
        /// Je Spalte die Nummern der Bilder von oben nach unten.
        var spalten: [[Int]] = []

        /// Nummern, deren Rahmen den Ausschnitt berühren (je Spalte mit Halbierungssuche, auch bei Tausenden schnell).
        func sichtbar(_ ausschnitt: CGRect) -> [Int] {
            var out: [Int] = []
            for s in spalten {
                var lo = 0, hi = s.count
                while lo < hi { let m = (lo + hi) / 2; if rahmen[s[m]].maxY < ausschnitt.minY { lo = m + 1 } else { hi = m } }
                while lo < s.count, rahmen[s[lo]].minY <= ausschnitt.maxY { out.append(s[lo]); lo += 1 }
            }
            return out.sorted()
        }

        /// Nachbar für die Pfeiltasten hoch und runter: in derselben Spalte.
        func oberUnter(_ i: Int, schritt: Int) -> Int {
            for s in spalten {
                if let p = s.firstIndex(of: i) { return s[min(max(p + schritt, 0), s.count - 1)] }
            }
            return i
        }
    }

    /// Gleich breite Spalten; jedes Bild kommt in die bisher kürzeste. Höhe nach dem echten Seitenverhältnis
    /// (sehr lange oder sehr breite Bilder werden begrenzt, damit die Übersicht brauchbar bleibt).
    static func wasserfall(verhaeltnisse: [Double], breite: CGFloat, spaltenBreite: CGFloat, abstand: CGFloat) -> Wasserfall {
        var w = Wasserfall()
        let anzahl = max(1, Int((breite - abstand) / (spaltenBreite + abstand)))
        let b = max(1, (breite - abstand * CGFloat(anzahl + 1)) / CGFloat(anzahl))
        var hoehen = Array(repeating: abstand, count: anzahl)
        w.spalten = Array(repeating: [], count: anzahl)
        w.rahmen.reserveCapacity(verhaeltnisse.count)
        for (i, v) in verhaeltnisse.enumerated() {
            let sp = hoehen.indices.min { hoehen[$0] < hoehen[$1] }!
            let h = (b / CGFloat(min(max(v, 0.3), 4))).rounded()
            w.rahmen.append(CGRect(x: abstand + CGFloat(sp) * (b + abstand), y: hoehen[sp], width: b, height: h))
            w.spalten[sp].append(i)
            hoehen[sp] += h + abstand
        }
        w.hoehe = hoehen.max() ?? abstand
        return w
    }

    // MARK: Blättern

    /// Dateien (und Links, Pakete) des Panels in Anzeigereihenfolge; Ordner werden übersprungen.
    @MainActor static func dateien(in panel: CommanderPanel) -> [URL] {
        guard panel.zustand == .fertig, !panel.pfad.isEmpty else { return [] }
        let basis = panel.pfad == "/" ? "" : panel.pfad
        return panel.sichtbar
            .filter { $0.art == .datei || $0.art == .symlink || $0.istPaket }
            .map { URL(fileURLWithPath: basis + "/" + $0.name, isDirectory: $0.istPaket) }
    }

    /// Nächste oder vorige Datei; am Rand bleibt es bei der letzten (kein Umbruch). Ohne bekannte aktuelle Datei: die erste.
    static func nachbar(in liste: [URL], von aktuell: URL?, schritt: Int) -> URL? {
        guard !liste.isEmpty else { return nil }
        guard let a = aktuell, let i = liste.firstIndex(where: { $0.path == a.path }) else { return liste.first }
        return liste[min(max(i + schritt, 0), liste.count - 1)]
    }

    /// „3 von 24“; `nil`, wenn die Datei nicht in der Liste steht.
    static func position(in liste: [URL], von aktuell: URL?) -> (nummer: Int, von: Int)? {
        guard let a = aktuell, let i = liste.firstIndex(where: { $0.path == a.path }) else { return nil }
        return (i + 1, liste.count)
    }
}
