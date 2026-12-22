import Foundation
import Darwin

/// Der Schreibaufruf (Block 5, Entwurf 4 Schritt 4, 5 und 6): Argumentdatei schreiben, ExifTool in der **Arbeitskopie** starten
/// (`currentDirectoryURL` = Arbeitsordner, nur ASCII-Namen, nie ein Nutzerpfad), Ausgabe und Exit-Code auswerten.
/// Schreibt nie in eine Nutzerdatei: der Name, den ExifTool bekommt, muss mit `.ordnerwerk-tmp-` beginnen.
enum MetadatenSchreibAufruf {
    // MARK: Auswertung (5.1)

    enum Ergebnis: Equatable, Sendable {
        case ok
        /// Nur vorbestehende Warnungen (Schalter an): gilt nur zusammen mit gleichem Bild-Hash, nie bei XMP-Zielen.
        case okMitVorbestehenderWarnung([String])
        /// `code` kommt ins Journal (kein Metadaten-Text); `meldung` ist der Text von ExifTool (Englisch, auf 300 Zeichen gekürzt).
        case fehlgeschlagen(code: String, meldung: String)
        var istOK: Bool { if case .fehlgeschlagen = self { return false } else { return true } }
    }

    enum Fehler: Error, Equatable, Sendable {
        /// Der Aufruf wurde gar nicht gestartet (Code, kein Metadaten-Text).
        case verweigert(String)
        case prozess(ExifToolFehler)
    }

    /// Das ExifTool-Meldung „1 image files updated“, gemessen für `-overwrite_original_in_place` (Entwurf 1, H2-b).
    static let erfolgsZeile = "1 image files updated"

    /// Positivliste harmloser Meldungen: **zunächst leer** (Entwurf 5.1). Muster auf die ganze Zeile. Einträge nur nach Messung an
    /// echten Dateien (Frage F7), mit je einem Test.
    /// Gemessen (13.69): Listen über 1000 Einträge (z. B. Lightroom-Pinselmasken `crs:Dabs`) schreibt ExifTool vollständig und meldet nur diese
    /// Warnung; die Prüfung liest solche Dateien mit `-m` vollständig nach (`MetadatenLesen.listeGekuerzt`).
    static let positivliste: [NSRegularExpression] = [
        try! NSRegularExpression(pattern: #"^Warning: \[[Mm]inor\] Excessive number of items for [A-Za-z0-9:_-]+\. Processing may be slow - .+$"#)
    ]

    /// Schalter für vorbestehende Warnungen (Entwurf 5.1, M-2): aus, bis F7 an echten Scans gemessen ist. Dann ist **jede** Warnung ein Fehler.
    static let vorbestehendeWarnungenZulassen = false

    /// Text einer Warnung ohne Präfix (`Warning:`, `[minor]`), für den Vergleich mit „Vorher“.
    static func normalisiert(_ zeile: String) -> String {
        var t = zeile.trimmingCharacters(in: .whitespaces)
        if t.lowercased().hasPrefix("warning:") { t = String(t.dropFirst(8)).trimmingCharacters(in: .whitespaces) }
        if t.lowercased().hasPrefix("[minor]") { t = String(t.dropFirst(7)).trimmingCharacters(in: .whitespaces) }
        return t
    }

    static func auswerten(_ a: ExifToolAusgabe, vorbestehend: Set<String> = [], zulassen: Bool = vorbestehendeWarnungenZulassen) -> Ergebnis {
        func kurz(_ s: String) -> String { String(s.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300)) }
        let aus = String(decoding: a.stdout, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        let meldung = kurz(a.stderr.isEmpty ? aus : a.stderr)
        var warnungen: [String] = []
        for roh in a.stderr.split(whereSeparator: \.isNewline) {
            let z = roh.trimmingCharacters(in: .whitespaces)
            if z.isEmpty { continue }
            if positivliste.contains(where: { $0.firstMatch(in: z, range: NSRange(z.startIndex..., in: z)) != nil }) { continue }
            if z.lowercased().hasPrefix("warning:") { warnungen.append(z); continue }
            if z.lowercased().hasPrefix("error:") { return .fehlgeschlagen(code: "exiftool.fehler", meldung: meldung) }
            return .fehlgeschlagen(code: "exiftool.stderr", meldung: meldung)
        }
        if a.status != 0 { return .fehlgeschlagen(code: "exiftool.exit", meldung: meldung) }
        if aus != erfolgsZeile {
            if aus.contains("Nothing to do") { return .fehlgeschlagen(code: "exiftool.nichtsZuTun", meldung: meldung) }
            if aus.contains("weren't updated due to errors") { return .fehlgeschlagen(code: "exiftool.fehler", meldung: meldung) }
            if aus.contains("unchanged") { return .fehlgeschlagen(code: "exiftool.unveraendert", meldung: meldung) }
            return .fehlgeschlagen(code: "exiftool.stdout", meldung: meldung)
        }
        if warnungen.isEmpty { return .ok }
        if zulassen, warnungen.allSatisfy({ vorbestehend.contains(normalisiert($0)) }) { return .okMitVorbestehenderWarnung(warnungen) }
        return .fehlgeschlagen(code: "exiftool.warnung", meldung: kurz(warnungen.joined(separator: "\n")))
    }

    /// Das feste Minimal-XMP-Paket für eine **neue** Begleitdatei (Entwurf 4 Schritt 2.3, 233 Byte). Nie eine leere Datei: ExifTool macht
    /// eine leere Arbeitskopie ohne `.xmp`-Endung zu einer EXV-Datei (Befund H-A, gemessen).
    static let minimalXMPPaket: Data = Data(("<?xpacket begin=\"\u{FEFF}\" id=\"W5M0MpCehiHzreSzNTczkc9d\"?>\n"
        + "<x:xmpmeta xmlns:x=\"adobe:ns:meta/\"><rdf:RDF xmlns:rdf=\"http://www.w3.org/1999/02/22-rdf-syntax-ns#\">"
        + "<rdf:Description rdf:about=\"\"/></rdf:RDF></x:xmpmeta>\n<?xpacket end=\"w\"?>\n").utf8)

    // MARK: Zeitgrenze (8.3)

    /// Lokal 30 s + Größe / 20 MB/s; Netz 120 s + Größe / 2 MB/s.
    static func zeitgrenze(groesse: Int64, netz: Bool) -> TimeInterval {
        netz ? 120 + Double(groesse) / 2_000_000 : 30 + Double(groesse) / 20_000_000
    }

    // MARK: Argumente (T-A3)

    /// Name einer Arbeitskopie: `.ordnerwerk-tmp-<UUID>`, nur ASCII.
    static func istArbeitsname(_ n: String) -> Bool {
        n.unicodeScalars.allSatisfy(\.isASCII) && Commander.istZwischenname(Commander.rohbytes(n))
    }

    /// Die Argumente nach `-config <leer>`: `-@ <W>.args -overwrite_original_in_place -- <W>`. Nie `-m`, `-o`, `-overwrite_original`,
    /// `-P`, `-stay_open`; die Namen sind relativ zum Arbeitsordner.
    static func argumente(arbeitsname w: String) -> [String] {
        ["-@", w + ".args", "-overwrite_original_in_place", "--", w]
    }

    /// Schutz davor, dass ein Programmierfehler ExifTool auf ein Original richtet: jede Option aus der Verbotsliste, jedes Argument
    /// außer den erlaubten Optionen und den Namen mit dem Präfix.
    static func argumenteErlaubt(_ a: [String]) -> Bool {
        let verboten: Set<String> = ["-m", "-o", "-P", "-overwrite_original", "-stay_open", "-execute", "-ignoreMinorErrors", "-preserve"]
        guard a.count == 5, a[0] == "-@", a[2] == "-overwrite_original_in_place", a[3] == "--" else { return false }
        if a.contains(where: { verboten.contains($0) }) { return false }
        guard istArbeitsname(a[4]), a[1] == a[4] + ".args" else { return false }
        return a.allSatisfy { $0.unicodeScalars.allSatisfy(\.isASCII) && !$0.contains("/") }
    }

    /// Hat die Datei eine IPTC-Prüfsumme (`Photoshop:IPTCDigest`), die zum IPTC-Block passt? Dann muss ein Schreiben in IPTC sie
    /// nachführen, sonst meldet ExifTool „IPTCDigest is not current“ (Kontrolle schlägt fehl, andere Programme halten XMP für veraltet).
    /// War sie schon veraltet, bleibt sie, wie sie ist: Das Nachführen erklärte XMP und IPTC sonst für abgeglichen.
    /// Prüfsumme ohne IPTC-Block (Photoshop legt sie auch dann an, als MD5 von nichts oder als Nullen): Der ganze Block entsteht erst durch
    /// uns, sie wird also mit geschrieben. Sonst scheiterte jede solche Datei an derselben Warnung.
    static func digestAktuell(_ a: MetadatenAnsicht) -> Bool {
        func wert(_ name: String) -> String? { a.felder.first { $0.name == name }?.wert }
        guard let gespeichert = wert("IPTCDigest") else { return false }
        if !a.felder.contains(where: { $0.gruppe0 == "IPTC" }) { return true }
        return gespeichert == wert("CurrentIPTCDigest")
    }

    // MARK: Argumentdatei (6.1, 6.3)

    /// `-TAG=` mit Gruppe und Name (Tag-Namen sind ASCII mit Bindestrich und Unterstrich).
    private static let tagZuweisung = try! NSRegularExpression(pattern: #"^-[A-Za-z0-9_-]+:[A-Za-z0-9_-]+="#)

    /// Baut die Argumentdatei aus den Zeilen des Plans. UTF-8, NFC, ein Argument je Zeile, keine Zeile beginnt mit `#`, keine leere Zeile.
    /// Mit `umkodieren` (6.3) kommt vor dem Zeichensatz-Tag der Block `-charset iptc=latin1 -tagsFromFile <Quelle> -IPTC:all`.
    /// Jede Zeile muss eine bekannte Option oder eine Tag-Zuweisung sein; sonst wird verweigert (kein Wert kann so eine Option einschleusen).
    /// Mit `digestNachfuehren` wird nach einer IPTC-Änderung die IPTC-Prüfsumme im Photoshop-Block neu berechnet (siehe `digestAktuell`).
    static func argumentdatei(_ d: MetadatenPlanDatei, umkodieren: Bool, quelleName: String?, digestNachfuehren: Bool = false) -> Result<Data, Fehler> {
        var zeilen = d.argumentZeilen
        guard !zeilen.isEmpty else { return .failure(.verweigert("argumente.leer")) }
        if digestNachfuehren, d.aenderungen.contains(where: { $0.container == .iptc && !$0.ausgelassen }) {
            zeilen.append("-Photoshop:IPTCDigest=new")
        }
        let zeichensatz = "-IPTC:CodedCharacterSet=UTF8"
        if umkodieren {
            guard let q = quelleName, istArbeitsname(String(q.dropLast(".quelle".count))), q.hasSuffix(".quelle") else {
                return .failure(.verweigert("argumente.quelle"))
            }
            zeilen.removeAll { $0 == zeichensatz }
            let block = ["-charset", "iptc=latin1", "-tagsFromFile", q, "-IPTC:all", zeichensatz]
            let nachSep = (zeilen.first == "-sep") ? 2 : 0
            zeilen.insert(contentsOf: block, at: nachSep)
        }
        // Listenzeilen: genau so viele Einträge, wie der Plan meldet; nur dort darf U+001F vorkommen.
        var listen: [String: Int] = [:]
        for a in d.aenderungen where !a.ausgelassen { if let e = a.eintraege, !e.isEmpty, let z = a.zeilen.first { listen[z] = e.count } }
        let trenner = MetadatenSchreibText.listenTrenner
        var i = 0
        while i < zeilen.count {
            let z = zeilen[i]
            defer { i += 1 }
            if z.isEmpty || z.hasPrefix("#") || z.contains("\n") || z.contains("\r") { return .failure(.verweigert("argumente.zeile")) }
            // Swift vergleicht Strings kanonisch äquivalent: NFC-Prüfung darum über die Skalare.
            if !z.unicodeScalars.elementsEqual(z.precomposedStringWithCanonicalMapping.unicodeScalars) { return .failure(.verweigert("argumente.nfc")) }
            if z == "-sep" {
                guard i + 1 < zeilen.count, zeilen[i + 1] == trenner else { return .failure(.verweigert("argumente.sep")) }
                continue
            }
            if z == trenner { guard i > 0, zeilen[i - 1] == "-sep" else { return .failure(.verweigert("argumente.steuerzeichen")) }; continue }
            if let n = listen[z] {
                guard z.components(separatedBy: trenner).count == n, !z.contains("\n") else { return .failure(.verweigert("argumente.steuerzeichen")) }
                continue
            }
            if z.contains(trenner) { return .failure(.verweigert("argumente.steuerzeichen")) }
            if ["-charset", "iptc=latin1", "-tagsFromFile", "-IPTC:all", zeichensatz].contains(z) { continue }
            if let q = quelleName, z == q, umkodieren { continue }
            if tagZuweisung.firstMatch(in: z, range: NSRange(z.startIndex..., in: z)) != nil { continue }
            return .failure(.verweigert("argumente.unbekannt"))
        }
        return .success(Data((zeilen.joined(separator: "\n") + "\n").utf8))
    }

    // MARK: Arbeitskopie prüfen (Laufzeitschutz, 2.4 und 5.4)

    /// Vor jedem ExifTool-Aufruf auf W: reguläre Datei in A, `st_nlink == 1`, Name mit Präfix, Inode ungleich der des Originals.
    static func arbeitskopieGeeignet(ordner: String, name: String, originalInode: UInt64?) -> Bool {
        guard istArbeitsname(name) else { return false }
        var s = stat()
        guard lstat(ordner + "/" + name, &s) == 0 else { return false }
        guard s.st_mode & S_IFMT == S_IFREG, s.st_nlink == 1 else { return false }
        if let o = originalInode, UInt64(s.st_ino) == o { return false }
        return true
    }

    // MARK: Aufruf

    struct Auftrag: Sendable {
        /// A: Arbeitsordner (absoluter Pfad, ASCII oder nicht; er wird nur als cwd gesetzt).
        var arbeitsordner: String
        /// W: Name der Arbeitskopie (ASCII, `.ordnerwerk-tmp-<UUID>`).
        var arbeitsname: String
        var datei: MetadatenPlanDatei
        /// Inode des Originals (Laufzeitschutz); `nil` nur in Tests ohne Original.
        var originalInode: UInt64?
        var umkodieren = false
        var digestNachfuehren = false
        var groesse: Int64 = 0
        var netz = false
    }

    /// Technik, nur für Tests ersetzbar.
    struct Technik: Sendable {
        var perl = ExifToolLocator.perlPfad
        var skript = ExifToolLocator.skriptPfad
        var lib = ExifToolLocator.libPfad
        var konfig = ExifToolLocator.konfigPfad
        var zeitgrenze: TimeInterval?
        var fortschrittIntervall: TimeInterval = 5
        var fortschrittPlus: TimeInterval = 30
        init() {}
    }

    /// Ändert die Arbeitskopie. Legt `<W>.args` (und bei `umkodieren` `<W>.quelle`) an und entfernt beide danach wieder; eine
    /// `<W>_exiftool_tmp` nach einem Abbruch bleibt für das Aufräumen des Aufrufers liegen. Schreibt nie außerhalb des Arbeitsordners.
    static func schreiben(_ a: Auftrag, technik: Technik = Technik(), abbruch: (@Sendable () -> Bool)? = nil) -> Result<Ergebnis, Fehler> {
        let w = a.arbeitsname
        guard istArbeitsname(w) else { return .failure(.verweigert("name.praefix")) }
        guard arbeitskopieGeeignet(ordner: a.arbeitsordner, name: w, originalInode: a.originalInode) else {
            return .failure(.verweigert("arbeitskopie.ungeeignet"))
        }
        let args = argumente(arbeitsname: w)
        guard argumenteErlaubt(args) else { return .failure(.verweigert("argumente.verboten")) }

        let quelle = w + ".quelle"
        let datei: Data
        switch argumentdatei(a.datei, umkodieren: a.umkodieren, quelleName: a.umkodieren ? quelle : nil, digestNachfuehren: a.digestNachfuehren) {
        case .failure(let f): return .failure(f)
        case .success(let d): datei = d
        }
        var angelegt: [String] = []
        defer { for n in angelegt { unlink(a.arbeitsordner + "/" + n) } }
        do {
            try neueDatei(a.arbeitsordner + "/" + w + ".args", daten: datei)
            angelegt.append(w + ".args")
            if a.umkodieren {
                // Kopie von W (andere Quelle als Ziel, Entwurf 6.3): Klon oder Kopie, `0600`.
                guard copyfile(a.arbeitsordner + "/" + w, a.arbeitsordner + "/" + quelle, nil, copyfile_flags_t(COPYFILE_DATA | COPYFILE_CLONE | COPYFILE_EXCL)) == 0 else {
                    return .failure(.verweigert("quelle.kopie"))
                }
                angelegt.append(quelle)
                chmod(a.arbeitsordner + "/" + quelle, 0o600)
            }
        } catch { return .failure(.verweigert("argumentdatei.anlegen")) }

        let wachstum = Wachstum(ordner: a.arbeitsordner, namen: [w, w + "_exiftool_tmp"])
        let grenze = technik.zeitgrenze ?? zeitgrenze(groesse: a.groesse, netz: a.netz)
        let r = ExifToolProzess.lauf(args, perl: technik.perl, skript: technik.skript, lib: technik.lib, konfig: technik.konfig,
                                     zeitgrenze: grenze, arbeitsordner: a.arbeitsordner,
                                     fortschritt: { wachstum.gewachsen() }, fortschrittIntervall: technik.fortschrittIntervall,
                                     fortschrittPlus: technik.fortschrittPlus, abbruch: abbruch)
        switch r {
        case .failure(.abgebrochen): return .success(.fehlgeschlagen(code: "exiftool.abbruch", meldung: ""))
        case .failure(.zeitgrenze): return .success(.fehlgeschlagen(code: "exiftool.zeit", meldung: ""))
        case .failure(let f): return .failure(.prozess(f))
        // Bei XMP-Zielen (Begleitdateien) gibt es keinen Bild-Hash: dort zählt jede Warnung als Fehler, auch bei eingeschaltetem Schalter (N2-5).
        case .success(let aus): return .success(auswerten(aus, zulassen: vorbestehendeWarnungenZulassen && a.datei.erwarteterTyp != "XMP"))
        }
    }

    /// `O_CREAT | O_EXCL | O_NOFOLLOW`, `0600`.
    private static func neueDatei(_ pfad: String, daten: Data) throws {
        let fd = open(pfad, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        if fd < 0 { throw Commander.DateiFehler.sys(errno) }
        defer { close(fd) }
        try daten.withUnsafeBytes { roh in
            var rest = roh.count
            var p = roh.baseAddress
            while rest > 0 {
                let n = write(fd, p, rest)
                if n < 0 { if errno == EINTR { continue }; throw Commander.DateiFehler.sys(errno) }
                rest -= n; p = p.map { $0 + n }
            }
        }
    }

    /// Wächst eine der beobachteten Dateien seit der letzten Frage? (Für die Zeitgrenze, Entwurf 8.3.) Die erste Frage vergleicht mit der
    /// Größe bei der Anlage; eine Datei, die erst entsteht (`_exiftool_tmp`), zählt als gewachsen.
    final class Wachstum: @unchecked Sendable {
        private let ordner: String
        private let namen: [String]
        private let sperre = NSLock()
        private var letzte: [Int64] = []
        init(ordner: String, namen: [String]) {
            self.ordner = ordner; self.namen = namen
            letzte = namen.map { Self.groesse(ordner, $0) }
        }
        private static func groesse(_ ordner: String, _ n: String) -> Int64 {
            var s = stat()
            return lstat(ordner + "/" + n, &s) == 0 ? Int64(s.st_size) : -1
        }
        func gewachsen() -> Bool {
            sperre.lock(); defer { sperre.unlock() }
            var ja = false
            for (i, n) in namen.enumerated() {
                let g = Self.groesse(ordner, n)
                if g > letzte[i] { ja = true }
                letzte[i] = g
            }
            return ja
        }
    }
}
