import Foundation

/// Prüfung durch erneutes Lesen (Block 5, Entwurf 5.2): maßgeblich vor Exit-Code und Meldungen. Gelesen wird die **Arbeitskopie**
/// (nicht das Original); verglichen wird mit „Vorher“ (derselben Arbeitskopie vor dem Schreiben) und mit dem Plan.
enum MetadatenPruefung {
    struct Eingabe: Sendable {
        var vorher: MetadatenAnsicht
        var nachher: MetadatenAnsicht
        var aenderungen: [MetadatenAenderung]
        /// Aus dem Plan, nicht aus „Vorher“: `JPEG`, `TIFF`, `PNG` oder `XMP`.
        var erwarteterTyp: String
        var neueBegleitdatei = false
        var groesseVorher: Int64 = 0
        var groesseNachher: Int64 = 0
        var hashVorher: String?
        var hashNachher: String?
        /// Gründlich (Standard lokal): der Hash ist Pflicht. In „Schnell“ nur bei vorbestehender Warnung oder verschobenen Offset-Tags.
        var hashPflicht = false
    }

    enum Befund: Equatable, Sendable {
        /// Ein Planwert steht nicht so in der Datei (Tag-Name).
        case planwert(String)
        /// Andere Felder haben sich geändert (nur Namen, keine Werte).
        case abweichung([String])
        case hashUngleich
        case hashFehlt
        case offsetOhneHash([String])
        case groesse
        case typ(erwartet: String, gefunden: String)
        case bildGroesse
        case neueWarnung
        /// Neue Begleitdatei: es stehen andere Felder darin als die geplanten (nur Namen).
        case neueDateiFremdeFelder([String])
        case lesen
    }

    /// Offset-Tags als **geschlossene** Namensliste (Prüfbefund M2-3: `FocalLength` und `ImageLength` enden auch auf `Length`).
    static let offsetNamen: Set<String> = ["StripOffsets", "StripByteCounts", "TileOffsets", "TileByteCounts", "ThumbnailOffset",
                                           "ThumbnailLength", "PreviewImageStart", "PreviewImageLength", "JpgFromRawStart",
                                           "JpgFromRawLength", "OtherImageStart", "OtherImageLength"]

    static func istOffsetTag(_ f: MetadatenFeld) -> Bool {
        guard offsetNamen.contains(f.name) else { return false }
        let g1 = f.gruppe1
        // Gemessen (13.69): in mehrseitigen TIFF tragen die weiteren Seiten `IFD2`, `IFD3` …, auch dort verschieben sich die Offsets.
        let weitereSeite = g1.hasPrefix("IFD") && g1.count > 3 && g1.dropFirst(3).allSatisfy(\.isNumber)
        return weitereSeite || g1 == "IFD0" || g1 == "IFD1" || g1.hasPrefix("SubIFD") || g1 == "MakerNotes" || f.gruppe0 == "MakerNotes"
    }

    /// Gruppen, deren Felder sich beim Schreiben ändern dürfen (Positivliste M9, Entwurf 5.2 Nr. 2).
    private static let freieGruppen: Set<String> = ["System", "File", "ExifTool", "Composite", "SourceFile"]
    private static let iimRahmen: Set<String> = ["CodedCharacterSet", "EnvelopeRecordVersion", "ApplicationRecordVersion"]

    /// Schlüssel ohne die Zählung der Kopien (`Copy1`): ein Schreiben kann die Zählung verschieben, die Felder bleiben dieselben.
    static func schluessel(_ f: MetadatenFeld) -> String { "\(f.gruppe0):\(f.gruppe1):\(f.name)" }

    private static func gruppiert(_ a: MetadatenAnsicht) -> [String: [String]] {
        var d: [String: [String]] = [:]
        for f in a.felder where f.name != "ImageDataHash" {
            d[schluessel(f), default: []] += f.werte
        }
        return d.mapValues { $0.sorted() }
    }

    /// `g0:tag` eines Plan-Tags (`IFD0:Make` im Container EXIF ⇒ `EXIF:IFD0:Make`).
    static func planSchluessel(_ a: MetadatenAenderung) -> String {
        let g0: String
        switch a.container { case .exif: g0 = "EXIF"; case .iptc: g0 = "IPTC"; case .xmp: g0 = "XMP" }
        return "\(g0):\(a.tag)"
    }

    static func hash(aus a: MetadatenAnsicht) -> String? {
        a.felder.first { $0.name == "ImageDataHash" }?.wert
    }

    /// Datum so vergleichen, dass `1978-05-17` (XMP) und `1978:05:17` gleich sind.
    private static func datumGleich(_ x: String, _ y: String) -> Bool {
        func n(_ s: String) -> String { MetadatenText.vergleichbar(s, logisch: "datum").replacingOccurrences(of: "-", with: ":") }
        return n(x) == n(y)
    }

    /// Prüft die Planwerte exakt (Nr. 1). `nachher` ist die gelesene Arbeitskopie.
    private static func planwertStimmt(_ a: MetadatenAenderung, nachher: MetadatenAnsicht) -> Bool {
        let werte = nachher.felder.filter { planSchluessel(a) == schluessel($0) }.flatMap(\.werte)
        guard let neu = a.neu else { return werte.allSatisfy { $0.isEmpty } }
        let art = MetadatenAbbildung.tabelle.first { $0.tag == a.tag && $0.container == a.container }?.art ?? .text
        let nfc = neu.precomposedStringWithCanonicalMapping
        switch art {
        case .liste:
            guard let e = a.eintraege else { return false }
            return werte == e.map { $0.precomposedStringWithCanonicalMapping }
        case .zahl, .objektivInfo:
            guard let f = nachher.felder.first(where: { planSchluessel(a) == schluessel($0) }) else { return false }
            return MetadatenPlaner.gleich(alt: f, neu: neu, art: art, liste: .text(nil))
        case .text:
            guard werte.count == 1 else { return false }
            if a.feld == "datum" { return datumGleich(werte[0], nfc) }
            return werte[0].precomposedStringWithCanonicalMapping == nfc
        }
    }

    static func pruefen(_ e: Eingabe) -> [Befund] {
        var b: [Befund] = []
        let geplant = e.aenderungen.filter { !$0.ausgelassen }
        let iimGeschrieben = geplant.contains { $0.container == .iptc }
        let xmpGeschrieben = geplant.contains { $0.container == .xmp }

        // Nr. 1: Planwerte exakt
        for a in geplant where !planwertStimmt(a, nachher: e.nachher) { b.append(.planwert(a.tag)) }

        // Nr. 5: Typ positiv (kein Vergleich gegen eine leere Basis)
        let gefunden = e.nachher.felder.first { $0.gruppe0 == "File" && $0.name == "FileType" }?.wert ?? ""
        if gefunden != e.erwarteterTyp { b.append(.typ(erwartet: e.erwarteterTyp, gefunden: gefunden)) }
        let planSchl = Set(geplant.map(planSchluessel))

        if e.neueBegleitdatei {
            // Neue Datei: nur die geplanten Tags plus der XMP-Rahmen.
            var fremd: [String] = []
            for f in e.nachher.felder {
                if freieGruppen.contains(f.gruppe0) { continue }
                if f.gruppe1 == "XMP-x" && f.name == "XMPToolkit" { continue }
                if planSchl.contains(schluessel(f)) { continue }
                fremd.append(schluessel(f))
            }
            if !fremd.isEmpty { b.append(.neueDateiFremdeFelder(Array(Set(fremd)).sorted())) }
        } else {
            // Nr. 5 (Bild): Breite × Höhe gleich
            let vs = e.vorher.felder.first { $0.gruppe0 == "Composite" && $0.name == "ImageSize" }?.wert
            let ns = e.nachher.felder.first { $0.gruppe0 == "Composite" && $0.name == "ImageSize" }?.wert
            if vs != ns { b.append(.bildGroesse) }

            // Nr. 2: alle anderen Felder gleich „Vorher“, ausgenommen die Positivliste
            let v = gruppiert(e.vorher), n = gruppiert(e.nachher)
            var abweichend: [String] = []
            var offsetGeaendert: [String] = []
            let nachFelder = Dictionary(grouping: e.vorher.felder + e.nachher.felder, by: schluessel)
            for k in Set(v.keys).union(n.keys) where v[k] != n[k] {
                if planSchl.contains(k) { continue }
                guard let f = nachFelder[k]?.first else { continue }
                if freieGruppen.contains(f.gruppe0) { continue }
                // Die errechnete Prüfsumme folgt dem IPTC-Block; die gespeicherte darf sich nur ändern, wenn wir IPTC schreiben.
                if f.name == "CurrentIPTCDigest" || (f.name == "IPTCDigest" && iimGeschrieben) { continue }
                if f.gruppe0 == "IPTC", iimRahmen.contains(f.name), iimGeschrieben { continue }
                // Gemessen (ExifTool 13.69): Wer XMP schreibt, legt den XMP-Rahmen mit `XMP-x:XMPToolkit` an (Erweiterung der Positivliste).
                if f.gruppe0 == "XMP", f.gruppe1 == "XMP-x", f.name == "XMPToolkit", xmpGeschrieben { continue }
                if istOffsetTag(f) { offsetGeaendert.append(k); continue }
                abweichend.append(k)
            }
            if !abweichend.isEmpty { b.append(.abweichung(abweichend.sorted())) }
            let hashGleich = e.hashVorher != nil && e.hashVorher == e.hashNachher
            if !offsetGeaendert.isEmpty && !hashGleich { b.append(.offsetOhneHash(offsetGeaendert.sorted())) }

            // Nr. 3: Bild-Hash
            if e.hashVorher != nil || e.hashNachher != nil {
                if e.hashVorher == nil || e.hashNachher == nil { b.append(.hashFehlt) }
                else if e.hashVorher != e.hashNachher { b.append(.hashUngleich) }
            } else if e.hashPflicht { b.append(.hashFehlt) }

            // Nr. 4: Größe
            if e.groesseVorher < 100_000 { if e.groesseNachher <= 0 { b.append(.groesse) } }
            else if Double(e.groesseNachher) < 0.9 * Double(e.groesseVorher) || e.groesseNachher > e.groesseVorher + 10 * 1_048_576 { b.append(.groesse) }
        }

        // Nr. 6: neue Warnungen beim Lesen (nicht in der Positivliste)
        if !Set(e.nachher.warnungen).isSubset(of: Set(e.vorher.warnungen)) { b.append(.neueWarnung) }
        return b
    }

    // MARK: Lesen der Arbeitskopie

    struct Lesung: Sendable, Equatable {
        var ansicht: MetadatenAnsicht
        var bildHash: String?
    }

    /// Liest `name` im `ordner` (cwd, relativer ASCII-Name: ExifTool sieht nie einen Nutzerpfad, Entwurf 5.4). Mit `hash`: `-ImageDataHash`.
    static func lesen(ordner: String, name: String, mitHash: Bool, zeitgrenze: TimeInterval = ExifToolProzess.zeitgrenzeLokal,
                      abbruch: (@Sendable () -> Bool)? = nil) -> Result<Lesung, ExifToolFehler> {
        var a = MetadatenLesen.argumente(pfade: [name], roh: false)
        // Ohne `-all` zeigt ExifTool nur den Hash.
        if mitHash, let i = a.firstIndex(of: "--") { a.insert(contentsOf: ["-all", "-ImageDataHash"], at: i) }
        switch ExifToolProzess.lauf(a, zeitgrenze: zeitgrenze, arbeitsordner: ordner, abbruch: abbruch) {
        case .failure(let f): return .failure(f)
        case .success(let aus):
            guard var l = MetadatenLesen.ansichten(aus: aus.stdout)?.first else {
                return .failure(.unerwarteteAusgabe(String(aus.stderr.prefix(200))))
            }
            if l.ansicht.warnungen.contains(where: MetadatenLesen.istKuerzungsWarnung) {
                a.insert("-m", at: 0)
                guard case .success(let v) = ExifToolProzess.lauf(a, zeitgrenze: zeitgrenze, arbeitsordner: ordner, abbruch: abbruch),
                      let voll = MetadatenLesen.ansichten(aus: v.stdout)?.first else {
                    return .failure(.unerwarteteAusgabe("Lange Liste ließ sich nicht vollständig lesen"))
                }
                l.ansicht = MetadatenLesen.zusammen(gekuerzt: l.ansicht, voll: voll.ansicht)
            }
            return .success(Lesung(ansicht: l.ansicht, bildHash: hash(aus: l.ansicht)))
        }
    }
}
