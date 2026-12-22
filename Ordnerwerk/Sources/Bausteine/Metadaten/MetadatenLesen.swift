import Foundation

/// Warum zu einer Datei keine Felder da sind.
enum MetadatenProblem: Equatable, Sendable {
    case fehlt
    case ordner
    /// Liegt nur in iCloud, wird nicht geladen.
    case nurCloud
    /// Meldung von ExifTool (`ExifTool:Error`, Englisch).
    case exifTool(String)
}

/// Eine Abweichung: gleicher gemeinsamer Schlüssel, verschiedene Werte in EXIF, IPTC und XMP. Die App wählt nie still einen aus.
struct MetadatenUnstimmigkeit: Equatable, Sendable, Identifiable {
    struct Eintrag: Equatable, Sendable { let quelle: MetadatenQuelle; let feld: String; let wert: String }
    let logisch: String
    let eintraege: [Eintrag]
    var id: String { logisch }
}

/// Alles, was zu einer Datei gelesen wurde.
struct MetadatenAnsicht: Equatable, Sendable {
    var pfad: String
    var felder: [MetadatenFeld] = []
    var warnungen: [String] = []
    var problem: MetadatenProblem?
    var unstimmigkeiten: [MetadatenUnstimmigkeit] = []

    var hatGPS: Bool { felder.contains(where: MetadatenKatalog.istGPS) }
    var hatGeraeteKennung: Bool { felder.contains { $0.datenschutz.contains(.deviceID) } }

    /// Erster nicht leerer Wert zu einem gemeinsamen Schlüssel (EXIF vor XMP vor IPTC).
    func wert(logisch: String) -> String? {
        for q in [MetadatenQuelle.exif, .xmp, .iptc] {
            if let f = felder.first(where: { $0.logisch == logisch && $0.quelle == q && !$0.wert.isEmpty }) { return f.wert }
        }
        return nil
    }

    func feld(_ schluessel: String) -> MetadatenFeld? { felder.first { $0.schluessel == schluessel } }
}

enum MetadatenLesen {
    /// Argumente nach `-config`: Felder mit Gruppen und Zählung der Kopien, Listen und Strukturen als JSON.
    /// `-a` doppelte Tags, `-u` unbekannte Tags, `-G0:1:4` Gruppen und `Copy1`, `-struct` Strukturen. Pfade immer nach `--`.
    static func argumente(pfade: [String], roh: Bool, vollstaendig: Bool = false) -> [String] {
        var a = ["-json", "-G0:1:4", "-a", "-u", "-struct"]
        if vollstaendig { a.append("-m") }      // nur zum Lesen: lange Listen ganz (sonst bricht ExifTool nach 1000 Einträgen ab)
        if roh { a += ["-n", "-D"] }
        return a + ["--"] + pfade
    }

    /// Hat ExifTool eine Liste nach 1000 Einträgen abgeschnitten? Dann muss mit `vollstaendig` neu gelesen werden, sonst gingen beim
    /// Zurückschreiben einer Liste oder bei der Prüfung Einträge unbemerkt verloren.
    static func istKuerzungsWarnung(_ t: String) -> Bool { t.contains("Extracted only 1000") }

    /// Die vollständig gelesene Ansicht mit den Warnungen des normalen Lesens (ohne die Kürzungswarnung).
    static func zusammen(gekuerzt: MetadatenAnsicht, voll: MetadatenAnsicht) -> MetadatenAnsicht {
        var v = voll
        v.warnungen = gekuerzt.warnungen.filter { !istKuerzungsWarnung($0) }
        return v
    }

    // MARK: Auswerten

    /// Wandelt die JSON-Ausgabe (ein Objekt je Datei, in der Reihenfolge der Pfade) in Ansichten. `nil` bei kaputtem JSON.
    static func ansichten(aus json: Data) -> [(quelle: String, ansicht: MetadatenAnsicht)]? {
        guard let obj = try? JSONSerialization.jsonObject(with: zahlenAlsText(json)), let liste = obj as? [[String: Any]] else { return nil }
        return liste.map { d in
            let quelle = (d["SourceFile"] as? String) ?? ""
            return (quelle, ansicht(pfad: quelle, objekt: d))
        }
    }

    /// ExifTool schreibt zahlenähnliche Werte ohne Anführungszeichen (`1.10`, `1e3`, `007`-ähnliche). `JSONSerialization` machte daraus
    /// `1.1` und `1000`: der Anzeigewert wäre verfälscht. Darum werden Zahlen außerhalb von Texten vor dem Auswerten in Anführungszeichen
    /// gesetzt und so als Text mit genau der Schreibweise der Datei gelesen. `true`, `false` und `null` bleiben.
    static func zahlenAlsText(_ json: Data) -> Data {
        let b = [UInt8](json)
        var aus = [UInt8](); aus.reserveCapacity(b.count + b.count / 16)
        var imText = false, maskiert = false
        var i = 0
        func zahlZeichen(_ c: UInt8) -> Bool { (c >= 0x30 && c <= 0x39) || c == 0x2D || c == 0x2B || c == 0x2E || c == 0x65 || c == 0x45 }
        while i < b.count {
            let c = b[i]
            if imText {
                aus.append(c)
                if maskiert { maskiert = false } else if c == 0x5C { maskiert = true } else if c == 0x22 { imText = false }
                i += 1
            } else if c == 0x22 {
                imText = true; aus.append(c); i += 1
            } else if c == 0x2D || (c >= 0x30 && c <= 0x39) {
                var j = i
                while j < b.count, zahlZeichen(b[j]) { j += 1 }
                aus.append(0x22); aus.append(contentsOf: b[i..<j]); aus.append(0x22)
                i = j
            } else {
                aus.append(c); i += 1
            }
        }
        return Data(aus)
    }

    static func ansicht(pfad: String, objekt: [String: Any]) -> MetadatenAnsicht {
        var a = MetadatenAnsicht(pfad: pfad)
        // Zuerst grob zählen: Wie oft kommt (Gruppe0, Gruppe1, Name) vor, auch als Copy?
        struct Roh { let schluessel: String; let g0: String; let g1: String; let kopie: String?; let name: String; let wert: Any }
        var rohListe: [Roh] = []
        for (k, v) in objekt where k != "SourceFile" {
            let teile = k.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
            guard let name = teile.last, teile.count >= 2 else { continue }
            var mitte = Array(teile.dropLast())
            var kopie: String?
            if let l = mitte.last, l.hasPrefix("Copy"), Int(l.dropFirst(4)) != nil, mitte.count >= 2 { kopie = l; mitte.removeLast() }
            let g0 = mitte[0], g1 = mitte.count > 1 ? mitte[1] : mitte[0]
            rohListe.append(Roh(schluessel: k, g0: g0, g1: g1, kopie: kopie, name: name, wert: v))
        }
        // Meldungen von ExifTool selbst getrennt halten.
        var felder: [MetadatenFeld] = []
        let hatCodedCharset = rohListe.contains { $0.g0 == "IPTC" && $0.name == "CodedCharacterSet" }
        let hatIPTC = rohListe.contains { $0.g0 == "IPTC" }
        // „Copy1“ zählt ExifTool je Tagname über alle Gruppen: `XMP:XMP-tiff:Copy1:Make` ist nur das zweite „Make“ nach `EXIF:IFD0:Make`,
        // kein Doppel innerhalb von XMP. Ein Doppel liegt nur vor, wenn dieselbe Quelle (Gruppe 0) den Namen mehrfach hat.
        var anzahl: [String: Int] = [:]
        for r in rohListe { anzahl["\(r.g0):\(r.name)", default: 0] += 1 }
        for r in rohListe {
            if r.g0 == "ExifTool" && (r.name == "Warning" || r.name == "Error") {
                let texte = werteListe(r.wert).map(MetadatenText.sichtbar)
                if r.name == "Error" { a.problem = .exifTool(texte.joined(separator: " ")) } else { a.warnungen += texte }
                continue
            }
            let werte = werteListe(r.wert).map(MetadatenText.sichtbar)
            let quelle = MetadatenKatalog.quelle(gruppe0: r.g0)
            let doppel = (anzahl["\(r.g0):\(r.name)"] ?? 1) >= 2
            let kopie = doppel ? r.kopie : nil
            var merker = Set<MetadatenMerker>()
            if MetadatenKatalog.istUnbekannt(name: r.name) { merker.insert(.unknown) }
            if doppel { merker.insert(.duplicate) }
            if quelle == .composite { merker.insert(.composite) }
            if quelle == .iptc, hatIPTC, !hatCodedCharset, werte.contains(where: { !$0.allSatisfy(\.isASCII) }) { merker.insert(.charsetGuessed) }
            felder.append(MetadatenFeld(
                schluessel: r.schluessel, gruppe0: r.g0, gruppe1: r.g1, kopie: kopie, name: r.name,
                wert: werte.joined(separator: ", "), werte: werte, quelle: quelle, merker: merker,
                datenschutz: MetadatenKatalog.datenschutz(gruppe1: r.g1, name: r.name),
                logisch: kopie == nil ? MetadatenKatalog.logisch(quelle: quelle, name: r.name) : nil,
                technisch: MetadatenKatalog.technisch(gruppe0: r.g0, name: r.name)))
        }
        felder.sort {
            let (x, y) = (reihenfolge($0.quelle), reihenfolge($1.quelle))
            if x != y { return x < y }
            if $0.gruppe1 != $1.gruppe1 { return $0.gruppe1 < $1.gruppe1 }
            if $0.name != $1.name { return $0.name < $1.name }
            return ($0.kopie ?? "") < ($1.kopie ?? "")
        }
        a.felder = felder
        a.warnungen.sort()
        a.unstimmigkeiten = unstimmigkeiten(felder)
        return a
    }

    static func reihenfolge(_ q: MetadatenQuelle) -> Int {
        switch q {
        case .exif: return 0
        case .iptc: return 1
        case .xmp: return 2
        case .maker: return 3
        case .composite: return 4
        case .icc: return 5
        case .other: return 6
        case .file: return 7
        }
    }

    /// Text eines JSON-Werts: Zahlen und Texte, Listen als Einzelwerte, Strukturen als kompaktes JSON.
    static func werteListe(_ v: Any) -> [String] {
        switch v {
        case let s as String: return [s]
        case let l as [Any]: return l.flatMap { werteListe($0) }
        case let d as [String: Any]:
            guard let data = try? JSONSerialization.data(withJSONObject: d, options: [.sortedKeys, .withoutEscapingSlashes]) else { return [] }
            return [String(decoding: data, as: UTF8.self)]
        case let n as NSNumber:
            if CFGetTypeID(n) == CFBooleanGetTypeID() { return [n.boolValue ? "True" : "False"] }
            return [n.stringValue]
        case is NSNull: return [""]
        default: return ["\(v)"]
        }
    }

    // MARK: Unstimmigkeiten

    /// Gleicher gemeinsamer Schlüssel mit verschiedenen Werten in mindestens zwei Quellen. Listen (Stichwörter) als Menge verglichen.
    static func unstimmigkeiten(_ felder: [MetadatenFeld]) -> [MetadatenUnstimmigkeit] {
        var nachSchluessel: [String: [MetadatenFeld]] = [:]
        for f in felder { if let l = f.logisch, [.exif, .iptc, .xmp].contains(f.quelle) { nachSchluessel[l, default: []].append(f) } }
        var aus: [MetadatenUnstimmigkeit] = []
        for l in MetadatenKatalog.logischeReihenfolge {
            guard let fs = nachSchluessel[l], Set(fs.map(\.quelle)).count >= 2 else { continue }
            let normal = fs.map { f in f.werte.map { MetadatenText.vergleichbar($0, logisch: l) }.filter { !$0.isEmpty }.sorted() }
            guard Set(normal.map { $0.joined(separator: "\u{1F}") }).count > 1 else { continue }
            aus.append(MetadatenUnstimmigkeit(logisch: l, eintraege: fs.map { .init(quelle: $0.quelle, feld: $0.schluessel, wert: $0.wert) }))
        }
        return aus
    }

    // MARK: Rohwerte (zweiter Lauf, `-n -D`)

    struct Rohwert: Equatable, Sendable { let id: String; let wert: String }

    /// Schlüssel → Tag-Nummer und Rohwert, aus der Ausgabe von `-json -n -D`.
    static func rohwerte(aus json: Data) -> [String: Rohwert]? {
        guard let obj = try? JSONSerialization.jsonObject(with: zahlenAlsText(json)), let d = (obj as? [[String: Any]])?.first else { return nil }
        var aus: [String: Rohwert] = [:]
        for (k, v) in d where k != "SourceFile" {
            guard let dict = v as? [String: Any], let val = dict["val"] else { continue }
            aus[k] = Rohwert(id: "\(dict["id"] ?? "")", wert: werteListe(val).map(MetadatenText.sichtbar).joined(separator: ", "))
        }
        return aus
    }
}

// MARK: - Mehrere Dateien

/// Ein Feld über mehrere Dateien: gleicher Wert oder „Verschiedene Werte“.
struct MetadatenGemeinsamesFeld: Equatable, Sendable, Identifiable {
    let schluessel: String
    let name: String
    let quelle: MetadatenQuelle
    let wert: String?
    /// In allen Dateien vorhanden und gleich → `false`; sonst `true`.
    let verschieden: Bool
    let anzahlMit: Int
    var id: String { schluessel }
}

enum MetadatenGemeinsam {
    /// Gemeinsame Felder mehrerer Dateien. Felder der Gruppe „Datei“ (Name, Größe, Zeiten) bleiben weg.
    static func bilden(_ ansichten: [MetadatenAnsicht]) -> [MetadatenGemeinsamesFeld] {
        guard !ansichten.isEmpty else { return [] }
        var werte: [String: [String]] = [:]
        var erstes: [String: MetadatenFeld] = [:]
        for a in ansichten {
            for f in a.felder where f.quelle != .file {
                werte[f.schluessel, default: []].append(f.wert)
                if erstes[f.schluessel] == nil { erstes[f.schluessel] = f }
            }
        }
        return werte.compactMap { k, ws in
            guard let f = erstes[k] else { return nil }
            let gleich = Set(ws).count == 1 && ws.count == ansichten.count
            return MetadatenGemeinsamesFeld(schluessel: k, name: f.name, quelle: f.quelle, wert: gleich ? ws[0] : nil,
                                            verschieden: !gleich, anzahlMit: ws.count)
        }.sorted {
            let (x, y) = (MetadatenLesen.reihenfolge($0.quelle), MetadatenLesen.reihenfolge($1.quelle))
            return x != y ? x < y : $0.schluessel < $1.schluessel
        }
    }
}

// MARK: - Lesen (Hintergrund)

enum MetadatenLeser {
    /// Höchstens so viele Dateien je ExifTool-Lauf (Entwurf 17.3, M10).
    static let stapelGroesse = 200

    /// Liest Dateien in Stapeln; ein Lauf je Stapel, nicht je Datei. Das Ergebnis hat genau so viele Einträge wie `urls`, in derselben Reihenfolge.
    /// Ordner, fehlende Dateien und Dateien, die nur in iCloud liegen, kommen ohne ExifTool-Lauf als Problem zurück.
    static func lesen(_ urls: [URL], stapel: Int = stapelGroesse) async -> Result<[MetadatenAnsicht], ExifToolFehler> {
        // Der abgetrennte Task erbt den Abbruch nicht; ohne diese Kopplung wäre `Task.isCancelled` in `lesenSynchron` nie wahr.
        let t = Task.detached(priority: .userInitiated) { lesenSynchron(urls, stapel: stapel) }
        return await withTaskCancellationHandler { await t.value } onCancel: { t.cancel() }
    }

    static func lesenSynchron(_ urls: [URL], stapel: Int = stapelGroesse) -> Result<[MetadatenAnsicht], ExifToolFehler> {
        var ergebnis = urls.map { MetadatenAnsicht(pfad: $0.path) }
        var zuLesen: [Int] = []
        for (i, u) in urls.enumerated() {
            var istOrdner: ObjCBool = false
            if !FileManager.default.fileExists(atPath: u.path, isDirectory: &istOrdner) { ergebnis[i].problem = .fehlt }
            else if istOrdner.boolValue { ergebnis[i].problem = .ordner }
            else if Betrachter.liegtNurInICloud(u) { ergebnis[i].problem = .nurCloud }
            else { zuLesen.append(i) }
        }
        var start = 0
        while start < zuLesen.count {
            if Task.isCancelled { return .success(ergebnis) }
            let teil = Array(zuLesen[start..<min(start + max(1, stapel), zuLesen.count)])
            start += max(1, stapel)
            let pfade = teil.map { urls[$0].path }
            let netz = teil.contains { (try? urls[$0].resourceValues(forKeys: [.volumeIsLocalKey]))?.volumeIsLocal == false }
            switch ExifToolProzess.lauf(MetadatenLesen.argumente(pfade: pfade, roh: false),
                                        zeitgrenze: netz ? ExifToolProzess.zeitgrenzeNetz : ExifToolProzess.zeitgrenzeLokal) {
            case .failure(let f): return .failure(f)
            case .success(let aus):
                let gelesen = MetadatenLesen.ansichten(aus: aus.stdout) ?? []
                // Zuordnung über `SourceFile` (ExifTool schreibt den Pfad so zurück, wie er übergeben wurde).
                var nachPfad: [String: MetadatenAnsicht] = [:]
                for g in gelesen { nachPfad[g.quelle] = g.ansicht }
                let meldung = aus.stderr.split(separator: "\n").first.map(String.init) ?? "ExifTool: keine Ausgabe"
                let lang = pfade.filter { nachPfad[$0]?.warnungen.contains(where: MetadatenLesen.istKuerzungsWarnung) == true }
                if !lang.isEmpty {
                    guard case .success(let v) = ExifToolProzess.lauf(MetadatenLesen.argumente(pfade: lang, roh: false, vollstaendig: true),
                                                                      zeitgrenze: netz ? ExifToolProzess.zeitgrenzeNetz : ExifToolProzess.zeitgrenzeLokal)
                    else { return .failure(.unerwarteteAusgabe("Lange Liste ließ sich nicht vollständig lesen")) }
                    let voll = Dictionary((MetadatenLesen.ansichten(aus: v.stdout) ?? []).map { ($0.quelle, $0.ansicht) }, uniquingKeysWith: { a, _ in a })
                    for p in lang {
                        guard let g = nachPfad[p], let x = voll[p] else { nachPfad[p] = nil; continue }
                        nachPfad[p] = MetadatenLesen.zusammen(gekuerzt: g, voll: x)
                    }
                }
                for i in teil {
                    if var a = nachPfad[urls[i].path] { a.pfad = urls[i].path; ergebnis[i] = a }
                    else { ergebnis[i].problem = .exifTool(MetadatenText.sichtbar(meldung)) }
                }
            }
        }
        return .success(ergebnis)
    }

    /// Rohwerte und Tag-Nummern einer Datei auf Abruf.
    static func rohwerte(_ url: URL) async -> [String: MetadatenLesen.Rohwert]? {
        let t = Task.detached(priority: .userInitiated) { () -> [String: MetadatenLesen.Rohwert]? in
            guard case .success(let aus) = ExifToolProzess.lauf(MetadatenLesen.argumente(pfade: [url.path], roh: true)) else { return nil }
            return MetadatenLesen.rohwerte(aus: aus.stdout)
        }
        return await withTaskCancellationHandler { await t.value } onCancel: { t.cancel() }
    }
}
