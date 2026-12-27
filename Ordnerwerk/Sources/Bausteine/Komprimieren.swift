import Foundation
import Darwin

/// Baustein „Komprimieren“: Dateien und Ordner zu einer ZIP-Datei packen (mit `bsdtar`), auf Wunsch ohne Mac-Hilfsdateien
/// (für Windows) und auf Wunsch gleich in Teile zerlegt (Baustein „Teilen“). Die Quellen bleiben unverändert. Das Ergebnis
/// bekommt immer einen freien Namen (nie überschreiben): erst Vorschau, dann Bestätigung, Protokoll, Rückgängig nur bei
/// unverändertem Ergebnis (Papierkorb).
enum Komprimieren {
    struct Bestaetigung: Sendable { fileprivate init() {} }

    static let maxEintraege = 2_000_000
    static let bsdtar = Archive.bsdtar

    typealias Papierkorb = Zusammenfuehren.Papierkorb

    /// Hilfsdateien, die nur auf dem Mac Sinn haben.
    static func istMacMuell(_ name: String) -> Bool {
        name == ".DS_Store" || name.hasPrefix("._") || [".Spotlight-V100", ".Trashes", ".fseventsd", ".TemporaryItems", "__MACOSX"].contains(name)
    }

    enum Konflikt: String, Sendable, Equatable { case nichtsGewaehlt, quelleFehlt, zielFehlt, zuWenigPlatz, zielInQuelle, zuViele, siebenZipFehlt, verschiedeneOrdner, zielNoetig, zielNichtBeschreibbar, nameUngueltig }

    struct Vorschau: Sendable, Equatable {
        let quellen: [String]
        let zielBasis: String
        /// Name der ZIP-Datei (bzw. des Ordners mit den Teilen, siehe `teilGroesse`).
        let zielName: String
        let fuerWindows: Bool
        /// `nil` = nicht zerlegen.
        let teilGroesse: Int64?
        /// Mit Passwort (AES-256, braucht 7-Zip).
        let mitPasswort: Bool
        /// Dateien und Ordner, die ins ZIP kommen.
        let anzahl: Int
        let groesse: Int64
        let konflikt: Konflikt?
        /// Größe je Datei unter ihrem Namen im ZIP (für die Fortschrittsanzeige).
        var groessen: [String: Int64] = [:]
        var zielPfad: String { zielBasis + "/" + zielName }
        func bestaetigen(angezeigteAnzahl: Int) -> Bestaetigung? {
            guard konflikt == nil, anzahl > 0, angezeigteAnzahl == anzahl else { return nil }
            return Bestaetigung()
        }
    }

    /// Freier ZIP-Name: „Name.zip“, sonst „Name 2.zip“ …
    static func freierZipName(_ basis: String, in ordner: String) -> String {
        let belegt = Set(((try? FileManager.default.contentsOfDirectory(atPath: ordner)) ?? []).map(Zusammenfuehren.namensSchluessel))
        var name = basis + ".zip"
        var n = 2
        while belegt.contains(Zusammenfuehren.namensSchluessel(name)) { name = basis + " \(n).zip"; n += 1 }
        return name
    }

    /// Alle Namen in einem Ordner, auch „._“-Dateien (die `FileManager` verschweigt).
    static func namenIn(_ ordner: String) -> [String] {
        guard let d = opendir(ordner) else { return [] }
        defer { closedir(d) }
        var r: [String] = []
        while let e = readdir(d) {
            let name = withUnsafePointer(to: &e.pointee.d_name) { $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXNAMLEN) + 1) { String(cString: $0) } }
            if name != "." && name != ".." { r.append(name) }
        }
        return r
    }

    struct Zaehlung: Sendable, Equatable {
        var anzahl = 0
        var groesse: Int64 = 0
        var zuViele = false
        var groessen: [String: Int64] = [:]
    }

    /// Zählt Einträge und Bytes der Quellen (ohne Mac-Hilfsdateien, wenn `fuerWindows`).
    static func zaehlen(_ quellen: [String], fuerWindows: Bool, abbruch: () -> Bool = { false }, gezaehlt: (Int) -> Void = { _ in }) -> Zaehlung {
        var z = Zaehlung()
        func datei(_ st: DateiStat, _ name: String) {
            guard st.art == .datei else { z.groessen[name] = 0; return }
            z.groesse += st.groesse
            z.groessen[name] = st.groesse
        }
        for q in quellen {
            guard let st = DateiStat.lese(q) else { continue }
            let basis = (q as NSString).lastPathComponent
            if fuerWindows && istMacMuell(basis) { continue }
            z.anzahl += 1
            if st.art == .ordner {
                // Eigene Runde über `readdir`: Foundation lässt „._“-Dateien aus, die ins ZIP kämen.
                var offen = [(q, basis)]
                datei(st, basis)
                while let (ordner, imZip) = offen.popLast() {
                    if abbruch() { return z }
                    for name in namenIn(ordner) {
                        if fuerWindows && istMacMuell(name) { continue }
                        z.anzahl += 1
                        if z.anzahl % 500 == 0 { gezaehlt(z.anzahl); if abbruch() { return z } }
                        let pfad = ordner + "/" + name
                        if let s = DateiStat.lese(pfad) {
                            datei(s, imZip + "/" + name)
                            if s.art == .ordner { offen.append((pfad, imZip + "/" + name)) }
                        }
                        if z.anzahl > maxEintraege { z.zuViele = true; return z }
                    }
                }
            } else { datei(st, basis) }
            if z.anzahl > maxEintraege { z.zuViele = true; return z }
        }
        return z
    }

    /// Ordner, in dem alle Quellen liegen; `nil`, wenn es mehrere sind.
    static func gemeinsamerOrdner(_ quellen: [String]) -> String? {
        let eltern = Set(quellen.map { Array(($0 as NSString).deletingLastPathComponent.utf8) })
        guard eltern.count == 1, let e = eltern.first else { return nil }
        return String(decoding: e, as: UTF8.self)
    }

    /// Name ohne „.zip“, den das Archiv ohne eigene Angabe bekommt.
    static func standardName(_ quellen: [String]) -> String {
        let basis = quellen.count == 1 ? (quellen[0] as NSString).lastPathComponent : "Archiv"
        return basis.isEmpty ? "Archiv" : basis
    }

    /// Eingegebener Name: ohne Leerraum am Rand und ohne „.zip“ (das kommt von selbst). Leer = Standardname.
    static func bereinigterName(_ eingabe: String) -> String {
        var n = eingabe.trimmingCharacters(in: .whitespacesAndNewlines)
        if n.lowercased().hasSuffix(".zip") { n = String(n.dropLast(4)).trimmingCharacters(in: .whitespaces) }
        return n
    }

    /// Kein Ordnertrenner (auch nicht „:“, das der Finder als „/“ zeigt), nicht versteckt, keine Steuerzeichen und so kurz,
    /// dass auch „Name 999.zip (geteilt) 999“ noch passt. „Für Windows“ sperrt zusätzlich die dort verbotenen Zeichen.
    static func nameGueltig(_ n: String, fuerWindows: Bool) -> Bool {
        let verboten = fuerWindows ? "/:\\*?\"<>|" : "/:"
        return !n.contains(where: { verboten.contains($0) }) && !n.unicodeScalars.contains(where: { $0.value < 32 })
            && !n.hasPrefix(".") && n.utf8.count <= 220
    }

    /// `zielBasis` `nil` = am selben Ort, neben den gewählten Dateien.
    static func vorschau(quellen: [String], zielBasis gewaehltesZiel: String?, fuerWindows: Bool, teilGroesse: Int64?, mitPasswort: Bool = false,
                         siebenZipPfad: String? = siebenZip(), freierPlatz: (String) -> Int64? = Archive.freierPlatz,
                         gezaehlt: Zaehlung? = nil, name: String = "") -> Vorschau {
        let zielBasis = gewaehltesZiel ?? gemeinsamerOrdner(quellen) ?? ""
        let z = gezaehlt ?? zaehlen(quellen, fuerWindows: fuerWindows)
        let eigener = bereinigterName(name)
        let gueltig = nameGueltig(eigener, fuerWindows: fuerWindows)
        let zielName = freierZipName(eigener.isEmpty || !gueltig ? standardName(quellen) : eigener, in: zielBasis)
        let basisEcht = echterPfad(URL(fileURLWithPath: zielBasis))
        let inQuelle = quellen.contains { let q = echterPfad(URL(fileURLWithPath: $0)); return basisEcht == q || basisEcht.hasPrefix(q + "/") }
        var k: Konflikt?
        if quellen.isEmpty { k = .nichtsGewaehlt }
        else if !gueltig { k = .nameUngueltig }
        else if mitPasswort && siebenZipPfad == nil { k = .siebenZipFehlt }
        else if mitPasswort && Set(quellen.map { ($0 as NSString).deletingLastPathComponent }).count > 1 { k = .verschiedeneOrdner }
        else if quellen.contains(where: { DateiStat.lese($0) == nil }) { k = .quelleFehlt }
        else if zielBasis.isEmpty { k = .zielNoetig }
        else if DateiStat.lese(zielBasis)?.art != .ordner { k = .zielFehlt }
        else if inQuelle { k = .zielInQuelle }
        else if access(zielBasis, W_OK) != 0 { k = .zielNichtBeschreibbar }
        else if z.zuViele { k = .zuViele }
        else if z.anzahl == 0 { k = .nichtsGewaehlt }
        else if let frei = freierPlatz(zielBasis), frei < z.groesse + z.groesse / 10 + 1_000_000 { k = .zuWenigPlatz }
        return Vorschau(quellen: quellen, zielBasis: zielBasis, zielName: zielName, fuerWindows: fuerWindows,
                        teilGroesse: teilGroesse, mitPasswort: mitPasswort, anzahl: z.anzahl, groesse: z.groesse, konflikt: k, groessen: z.groessen)
    }

    /// 7-Zip (`7zz`): im Programmpaket; zum Entwickeln auch aus Homebrew.
    static func siebenZip() -> String? {
        var kandidaten: [String] = []
        #if arch(arm64)
        if let r = Bundle.main.resourcePath { kandidaten.append(r + "/7zz") }   // das mitgelieferte 7zz gibt es nur für Apple Silicon
        #endif
        kandidaten += ["/opt/homebrew/bin/7zz", "/usr/local/bin/7zz"]
        return kandidaten.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    // MARK: Protokoll

    struct Protokoll: Codable, Sendable, Equatable, Identifiable {
        var id: UUID
        var datum: Date
        var quellen: [String]
        /// ZIP-Datei oder Ordner mit den Teilen.
        var ziel: String
        var istOrdner: Bool
        var anzahl: Int
        /// ZIP-Datei: „Größe|Zeit“. Ordner mit Teilen: Fingerabdruck wie beim Entpacken.
        var fingerabdruck: String
        var rueckgaengigAm: Date?
        /// Die Originale wurden gelöscht: Die ZIP-Datei ist die einzige Kopie, „Rückgängig“ gibt es dann nicht.
        var originaleGeloescht: Bool? = nil
    }

    struct ProtokollSpeicher: Sendable {
        let ordner: URL
        static var standard: ProtokollSpeicher {
            ProtokollSpeicher(ordner: AppOrdner.basis.appendingPathComponent("Komprimieren", isDirectory: true))
        }
        /// Eigene Ablage für das Zerlegen, damit „Teilen“ diese Läufe nicht als eigene anzeigt.
        var teileSpeicher: Teilen.ProtokollSpeicher { .init(ordner: ordner.appendingPathComponent("Teile", isDirectory: true)) }
        private func datei(_ id: UUID) -> URL { ordner.appendingPathComponent("\(id.uuidString).json") }
        private var encoder: JSONEncoder { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return e }
        private var decoder: JSONDecoder { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }
        func speichern(_ p: Protokoll) throws {
            try FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
            try encoder.encode(p).write(to: datei(p.id), options: .atomic)
        }
        func alle() -> [Protokoll] {
            let urls = (try? FileManager.default.contentsOfDirectory(at: ordner, includingPropertiesForKeys: nil)) ?? []
            return urls.filter { $0.pathExtension == "json" }
                .compactMap { try? decoder.decode(Protokoll.self, from: Data(contentsOf: $0)) }
                .sorted { $0.datum > $1.datum }
        }
    }

    static func dateiAbdruck(_ pfad: String) -> String? {
        DateiStat.lese(pfad).map { "\($0.groesse)|\($0.geaendertNs)" }
    }

    struct Bericht: Sendable, Equatable {
        enum Ausgang: Sendable, Equatable { case fertig, abgebrochen, fehler }
        var ausgang: Ausgang
        var protokoll: Protokoll?
        var hinweise: [String] = []
        var zielPfad: String
        /// Zerlegen war gewünscht, das ZIP war aber nicht größer als ein Teil.
        var nichtZerlegt = false
        var zipGroesse: Int64 = 0
    }

    // MARK: Ausführen

    static func argumente(_ v: Vorschau, zip: String) -> [String] {
        var a = ["--format", "zip", "-v", "-c", "-f", zip]   // -v: Liste für die Fortschrittsanzeige
        if v.fuerWindows {
            a += ["--no-mac-metadata"]
            for m in [".DS_Store", "._*", "__MACOSX", ".Spotlight-V100", ".Trashes", ".fseventsd", ".TemporaryItems"] { a += ["--exclude", m] }
        }
        for q in v.quellen {
            let ns = q as NSString
            // Ein Name mit „-“ vorn würde bsdtar als Option lesen („./“ davor macht ihn zum Namen).
            let name = ns.lastPathComponent
            a += ["-C", ns.deletingLastPathComponent.isEmpty ? "/" : ns.deletingLastPathComponent, name.hasPrefix("-") ? "./" + name : name]
        }
        return a
    }

    /// 7-Zip: AES-256, Passwort kommt über die Standardeingabe (nie in der Befehlszeile). Läuft im gemeinsamen Ordner der Quellen.
    static func argumenteSiebenZip(_ v: Vorschau, zip: String) -> [String] {
        // -spd: Namen sind keine Muster (sonst packt „b*“ auch „bx“ mit).
        var a = ["a", "-tzip", "-mem=AES256", "-p", "-spd", "-mmt=on", "-bso0", "-bse2", "-bsp1", "-y"]
        if v.fuerWindows { for m in [".DS_Store", "._*", "__MACOSX", ".Spotlight-V100", ".Trashes", ".fseventsd", ".TemporaryItems"] { a.append("-xr!" + m) } }
        a += ["--", zip] + v.quellen.map { ($0 as NSString).lastPathComponent }
        return a
    }

    /// Schreibt in die Leitung eines Programms und schließt sie. Beendet sich das Programm früh, gibt es einen Fehler statt SIGPIPE
    /// (das würde die ganze App beenden).
    static func sendeUndSchliesse(_ daten: Data, an h: FileHandle) {
        _ = fcntl(h.fileDescriptor, F_SETNOSIGPIPE, 1)
        try? h.write(contentsOf: daten)
        try? h.close()
    }

    static func packen(_ v: Vorschau, bestaetigung: Bestaetigung, speicher: ProtokollSpeicher,
                       papierkorb: Papierkorb = Zusammenfuehren.systemPapierkorb, passwort: String? = nil,
                       abbruch: () -> Bool = { false }, fortschritt: (Stand) -> Void = { _ in }) -> Bericht {
        let fm = FileManager.default
        let tmp = v.zielBasis + "/.ordnerwerk-" + UUID().uuidString
        let basisName = String(v.zielName.dropLast(4))
        guard mkdir(tmp, 0o700) == 0 else {
            return Bericht(ausgang: .fehler, protokoll: nil, hinweise: [String(cString: strerror(errno))], zielPfad: v.zielPfad)
        }
        func weg(_ a: Bericht.Ausgang, _ h: [String] = []) -> Bericht {
            try? fm.removeItem(atPath: tmp)   // nur unsere eigene Arbeitsdatei
            return Bericht(ausgang: a, protokoll: nil, hinweise: h, zielPfad: v.zielPfad)
        }
        let zipTmp = tmp + "/" + v.zielName
        let logURL = fm.temporaryDirectory.appendingPathComponent("ordnerwerk-bsdtar-\(UUID().uuidString).log")
        fm.createFile(atPath: logURL.path, contents: nil)
        defer { try? fm.removeItem(at: logURL) }
        let p = Process()
        let eingabe = Pipe()
        if v.mitPasswort {
            guard let pw = passwort, !pw.isEmpty, let sz = siebenZip(), let erster = v.quellen.first else { return weg(.fehler, [tr("kmp.err.password")]) }
            p.executableURL = URL(fileURLWithPath: sz)
            p.arguments = argumenteSiebenZip(v, zip: zipTmp)
            p.currentDirectoryURL = URL(fileURLWithPath: (erster as NSString).deletingLastPathComponent)
            p.standardInput = eingabe
        } else {
            p.executableURL = URL(fileURLWithPath: bsdtar)
            p.arguments = argumente(v, zip: zipTmp)
            p.standardInput = FileHandle.nullDevice
        }
        p.environment = ["LC_ALL": "en_US.UTF-8", "PATH": "/usr/bin:/bin"]
        // Fortschritt: 7-Zip nennt Prozente (Ausgabe), bsdtar die Dateien (Fehlerausgabe, zusammen mit den Meldungen).
        let leitung = Pipe()
        let prozent = Archive.Prozent()
        let liste = BsdtarListe(groessen: v.groessen)
        let log = try? FileHandle(forWritingTo: logURL)
        if v.mitPasswort {
            p.standardOutput = leitung
            p.standardError = log ?? FileHandle.nullDevice
        } else {
            p.standardOutput = FileHandle.nullDevice
            p.standardError = leitung
        }
        fortschritt(Stand(phase: .packen, fertig: 0, gesamt: v.groesse))
        do { try p.run() } catch { return weg(.fehler, [error.localizedDescription]) }
        if v.mitPasswort, let pw = passwort {
            // Zweimal (Eingabe und Wiederholung), nur über die Leitung.
            sendeUndSchliesse(Data((pw + "\n" + pw + "\n").utf8), an: eingabe.fileHandleForWriting)
        }
        let mitPasswort = v.mitPasswort
        let leser = AusgabeLeser(leitung.fileHandleForReading) { d in
            if mitPasswort { prozent.lies(d) } else { liste.lies(d) }
        }
        var runde = 0
        var weiteste: Int64 = 0
        while p.isRunning {
            if abbruch() { p.terminate(); p.waitUntilExit(); leser.warte(); try? log?.close(); return weg(.abgebrochen) }
            usleep(100_000)
            runde += 1
            guard runde % 5 == 0, p.isRunning else { continue }
            let fertig = mitPasswort ? Int64(Double(v.groesse) * Double(prozent.wert ?? 0) / 100) : liste.gepackt(pid: p.processIdentifier)
            weiteste = max(weiteste, min(fertig, v.groesse))
            fortschritt(Stand(phase: v.groesse > 0 && weiteste >= v.groesse ? .abschliessen : .packen, fertig: weiteste, gesamt: v.groesse))
        }
        leser.warte()
        try? log?.close()
        let meldungen = mitPasswort ? ((try? String(contentsOf: logURL, encoding: .utf8)) ?? "").split(separator: "\n").prefix(5).map(String.init) : liste.meldungen
        guard p.terminationStatus == 0, let zipGroesse = DateiStat.lese(zipTmp)?.groesse else { return weg(.fehler, meldungen) }

        // Zerlegen, wenn gewünscht und das ZIP größer als ein Teil ist.
        if let teil = v.teilGroesse, zipGroesse > teil {
            let tv = Teilen.teilenVorschau(quelle: zipTmp, teilGroesse: teil, zielBasis: v.zielBasis)
            guard let ok = tv.bestaetigen(angezeigteAnzahl: tv.anzahl) else { return weg(.fehler, [tr("kmp.err.split")]) }
            fortschritt(Stand(phase: .zerlegen, fertig: 0, gesamt: zipGroesse))
            var gemeldet = Date.distantPast
            let r = Teilen.teilen(tv, bestaetigung: ok, speicher: speicher.teileSpeicher, papierkorb: papierkorb, abbruch: abbruch) { n in
                guard Date().timeIntervalSince(gemeldet) >= 0.5 else { return }
                gemeldet = Date()
                fortschritt(Stand(phase: .zerlegen, fertig: n, gesamt: zipGroesse))
            }
            try? fm.removeItem(atPath: tmp)
            switch r.ausgang {
            case .fertig:
                guard let fp = Archive.fingerabdruck(r.zielPfad) else { return Bericht(ausgang: .fehler, protokoll: nil, hinweise: meldungen, zielPfad: r.zielPfad) }
                let proto = Protokoll(id: UUID(), datum: Date(), quellen: v.quellen, ziel: r.zielPfad, istOrdner: true, anzahl: v.anzahl, fingerabdruck: fp, rueckgaengigAm: nil)
                try? speicher.speichern(proto)
                return Bericht(ausgang: .fertig, protokoll: proto, hinweise: meldungen, zielPfad: r.zielPfad, zipGroesse: zipGroesse)
            case .abgebrochen: return Bericht(ausgang: .abgebrochen, protokoll: nil, zielPfad: v.zielPfad)
            default: return Bericht(ausgang: .fehler, protokoll: nil, hinweise: r.hinweise + meldungen, zielPfad: v.zielPfad)
            }
        }

        // ZIP an den freien Namen verschieben, nie überschreiben.
        var ziel = v.zielPfad
        var n = 2
        while renamex_np(zipTmp, ziel, UInt32(RENAME_EXCL)) != 0 {
            if errno == EEXIST && n < 1000 { ziel = v.zielBasis + "/" + basisName + " \(n).zip"; n += 1; continue }
            return weg(.fehler, [String(cString: strerror(errno))])
        }
        try? fm.removeItem(atPath: tmp)
        guard let fp = dateiAbdruck(ziel) else { return Bericht(ausgang: .fehler, protokoll: nil, zielPfad: ziel) }
        let proto = Protokoll(id: UUID(), datum: Date(), quellen: v.quellen, ziel: ziel, istOrdner: false, anzahl: v.anzahl, fingerabdruck: fp, rueckgaengigAm: nil)
        try? speicher.speichern(proto)
        return Bericht(ausgang: .fertig, protokoll: proto, hinweise: meldungen, zielPfad: ziel,
                       nichtZerlegt: v.teilGroesse != nil, zipGroesse: zipGroesse)
    }

    // MARK: Rückgängig

    enum RueckgaengigErgebnis: Sendable, Equatable { case zurueck, fehlt, geaendert, fehler, schonErledigt, einzigeKopie }

    static func rueckgaengig(_ p: Protokoll, speicher: ProtokollSpeicher, papierkorb: Papierkorb = Zusammenfuehren.systemPapierkorb) -> RueckgaengigErgebnis {
        guard p.originaleGeloescht != true else { return .einzigeKopie }
        guard p.rueckgaengigAm == nil else { return .schonErledigt }
        guard let st = DateiStat.lese(p.ziel) else { return .fehlt }
        let aktuell = p.istOrdner ? Archive.fingerabdruck(p.ziel) : dateiAbdruck(p.ziel)
        guard (p.istOrdner ? st.art == .ordner : st.art == .datei), aktuell == p.fingerabdruck else { return .geaendert }
        do { guard try papierkorb(URL(fileURLWithPath: p.ziel)) != nil else { return .fehler } } catch { return .fehler }
        var neu = p
        neu.rueckgaengigAm = Date()
        try? speicher.speichern(neu)
        return .zurueck
    }
}
