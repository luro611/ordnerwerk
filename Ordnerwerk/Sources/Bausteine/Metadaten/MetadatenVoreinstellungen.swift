import Foundation

/// Voreinstellungen für das Bearbeiten von Bild-Metadaten (Entwurf Abschnitt 11): Kameras, Objektive, Filme,
/// Entwicklungen und „Sätze“, die alles bündeln. Reine Daten und Logik, ohne Oberfläche.
/// Nichts davon enthält Pfade. Ein fehlendes Feld in einem Satz heißt „nicht ändern“, nicht „leeren“.

/// Gemeinsame Form der fünf Listen-Einträge (für Zusammenführen und Bereinigen).
protocol MetadatenEintrag: Codable, Sendable, Equatable, Identifiable where ID == String {
    var id: String { get set }
    var name: String { get set }
}

struct MetadatenKamera: MetadatenEintrag {
    var id: String = UUID().uuidString
    var name = ""
    var hersteller = ""
    var modell = ""
    var bemerkung = ""

    init(id: String = UUID().uuidString, name: String = "", hersteller: String = "", modell: String = "", bemerkung: String = "") {
        self.id = id; self.name = name; self.hersteller = hersteller; self.modell = modell; self.bemerkung = bemerkung
    }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        hersteller = try c.decodeIfPresent(String.self, forKey: .hersteller) ?? ""
        modell = try c.decodeIfPresent(String.self, forKey: .modell) ?? ""
        bemerkung = try c.decodeIfPresent(String.self, forKey: .bemerkung) ?? ""
    }
}

struct MetadatenObjektiv: MetadatenEintrag {
    var id: String = UUID().uuidString
    var name = ""
    var hersteller = ""
    var modell = ""
    /// Zoom: Von ≠ Bis (dann gilt die Brennweite je Bild).
    var brennweiteVon: Double?
    var brennweiteBis: Double?
    var blendeKleinste: Double?
    var blendeGroesste: Double?
    var baujahr: Int?
    var bemerkung = ""

    init(id: String = UUID().uuidString, name: String = "", hersteller: String = "", modell: String = "",
         brennweiteVon: Double? = nil, brennweiteBis: Double? = nil, blendeKleinste: Double? = nil,
         blendeGroesste: Double? = nil, baujahr: Int? = nil, bemerkung: String = "") {
        self.id = id; self.name = name; self.hersteller = hersteller; self.modell = modell
        self.brennweiteVon = brennweiteVon; self.brennweiteBis = brennweiteBis
        self.blendeKleinste = blendeKleinste; self.blendeGroesste = blendeGroesste
        self.baujahr = baujahr; self.bemerkung = bemerkung
    }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        hersteller = try c.decodeIfPresent(String.self, forKey: .hersteller) ?? ""
        modell = try c.decodeIfPresent(String.self, forKey: .modell) ?? ""
        brennweiteVon = try c.decodeIfPresent(Double.self, forKey: .brennweiteVon)
        brennweiteBis = try c.decodeIfPresent(Double.self, forKey: .brennweiteBis)
        blendeKleinste = try c.decodeIfPresent(Double.self, forKey: .blendeKleinste)
        blendeGroesste = try c.decodeIfPresent(Double.self, forKey: .blendeGroesste)
        baujahr = try c.decodeIfPresent(Int.self, forKey: .baujahr)
        bemerkung = try c.decodeIfPresent(String.self, forKey: .bemerkung) ?? ""
    }
    var istZoom: Bool {
        guard let v = brennweiteVon, let b = brennweiteBis else { return false }
        return v != b
    }
}

struct MetadatenFilm: MetadatenEintrag {
    var id: String = UUID().uuidString
    var name = ""
    var hersteller = ""
    var iso: Int?
    var art = ""
    var format = ""

    init(id: String = UUID().uuidString, name: String = "", hersteller: String = "", iso: Int? = nil, art: String = "", format: String = "") {
        self.id = id; self.name = name; self.hersteller = hersteller; self.iso = iso; self.art = art; self.format = format
    }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        hersteller = try c.decodeIfPresent(String.self, forKey: .hersteller) ?? ""
        iso = try c.decodeIfPresent(Int.self, forKey: .iso)
        art = try c.decodeIfPresent(String.self, forKey: .art) ?? ""
        format = try c.decodeIfPresent(String.self, forKey: .format) ?? ""
    }
}

struct MetadatenEntwicklung: MetadatenEintrag {
    var id: String = UUID().uuidString
    var name = ""

    init(id: String = UUID().uuidString, name: String = "") { self.id = id; self.name = name }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
    }
}

struct MetadatenOrtAngabe: Codable, Sendable, Equatable {
    var ort = ""
    var stadt = ""
    var land = ""
    var laenderCode = ""
    var bundesland = ""

    init(ort: String = "", stadt: String = "", land: String = "", laenderCode: String = "", bundesland: String = "") {
        self.ort = ort; self.stadt = stadt; self.land = land; self.laenderCode = laenderCode; self.bundesland = bundesland
    }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        ort = try c.decodeIfPresent(String.self, forKey: .ort) ?? ""
        stadt = try c.decodeIfPresent(String.self, forKey: .stadt) ?? ""
        land = try c.decodeIfPresent(String.self, forKey: .land) ?? ""
        laenderCode = try c.decodeIfPresent(String.self, forKey: .laenderCode) ?? ""
        bundesland = try c.decodeIfPresent(String.self, forKey: .bundesland) ?? ""
    }
    var istLeer: Bool { ort.isEmpty && stadt.isEmpty && land.isEmpty && laenderCode.isEmpty && bundesland.isEmpty }
}

/// Wie die Stichworte eines Satzes zu den vorhandenen kommen.
enum MetadatenStichwortModus: String, Codable, Sendable, CaseIterable {
    case hinzufuegen, ersetzen
}

struct MetadatenSatzFelder: Codable, Sendable, Equatable {
    var titel: String?
    var beschreibung: String?
    var stichworte: [String]?
    var stichwortModus: MetadatenStichwortModus?
    var jahr: Int?
    var ort: MetadatenOrtAngabe?
    /// Persönliche Angaben: kommen nur in Sätzen vor, nie in Kameras, Objektiven und Filmen.
    var urheber: String?
    var copyright: String?
    var filmAlsStichwort = true
    var entwicklungInBeschreibung = false

    init() {}
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        titel = try c.decodeIfPresent(String.self, forKey: .titel)
        beschreibung = try c.decodeIfPresent(String.self, forKey: .beschreibung)
        stichworte = try c.decodeIfPresent([String].self, forKey: .stichworte)
        // Ein unbekannter Modus (neuere Version) fällt auf „nicht angegeben“ zurück.
        stichwortModus = (try? c.decodeIfPresent(MetadatenStichwortModus.self, forKey: .stichwortModus)) ?? nil
        jahr = try c.decodeIfPresent(Int.self, forKey: .jahr)
        ort = try c.decodeIfPresent(MetadatenOrtAngabe.self, forKey: .ort)
        urheber = try c.decodeIfPresent(String.self, forKey: .urheber)
        copyright = try c.decodeIfPresent(String.self, forKey: .copyright)
        filmAlsStichwort = try c.decodeIfPresent(Bool.self, forKey: .filmAlsStichwort) ?? true
        entwicklungInBeschreibung = try c.decodeIfPresent(Bool.self, forKey: .entwicklungInBeschreibung) ?? false
    }

    var hatPersoenliches: Bool {
        !(urheber ?? "").isEmpty || !(copyright ?? "").isEmpty
    }
}

struct MetadatenSatz: MetadatenEintrag {
    var id: String = UUID().uuidString
    var name = ""
    var kamera: String?
    var objektiv: String?
    var film: String?
    var entwicklung: String?
    var felder = MetadatenSatzFelder()

    init(id: String = UUID().uuidString, name: String = "", kamera: String? = nil, objektiv: String? = nil,
         film: String? = nil, entwicklung: String? = nil, felder: MetadatenSatzFelder = MetadatenSatzFelder()) {
        self.id = id; self.name = name; self.kamera = kamera; self.objektiv = objektiv
        self.film = film; self.entwicklung = entwicklung; self.felder = felder
    }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        kamera = try c.decodeIfPresent(String.self, forKey: .kamera)
        objektiv = try c.decodeIfPresent(String.self, forKey: .objektiv)
        film = try c.decodeIfPresent(String.self, forKey: .film)
        entwicklung = try c.decodeIfPresent(String.self, forKey: .entwicklung)
        felder = try c.decodeIfPresent(MetadatenSatzFelder.self, forKey: .felder) ?? MetadatenSatzFelder()
    }
}

/// Alle Voreinstellungen zusammen.
struct MetadatenVoreinstellungen: Sendable, Equatable {
    var kameras: [MetadatenKamera] = []
    var objektive: [MetadatenObjektiv] = []
    var filme: [MetadatenFilm] = []
    var entwicklungen: [MetadatenEntwicklung] = []
    var saetze: [MetadatenSatz] = []

    var istLeer: Bool { kameras.isEmpty && objektive.isEmpty && filme.isEmpty && entwicklungen.isEmpty && saetze.isEmpty }
    var anzahl: Int { kameras.count + objektive.count + filme.count + entwicklungen.count + saetze.count }
}

/// Ein Satz mit aufgelösten Verweisen. Ein Verweis auf einen gelöschten Eintrag bleibt als „fehlend“ sichtbar
/// und trägt keine Werte mehr ein (er wird nie still weiterverwendet).
struct MetadatenSatzAufloesung: Sendable, Equatable {
    enum Bereich: String, Sendable { case kamera, objektiv, film, entwicklung }
    var kamera: MetadatenKamera?
    var objektiv: MetadatenObjektiv?
    var film: MetadatenFilm?
    var entwicklung: MetadatenEntwicklung?
    var fehlend: [Bereich] = []
}

extension MetadatenVoreinstellungen {
    func aufloesen(_ satz: MetadatenSatz) -> MetadatenSatzAufloesung {
        var a = MetadatenSatzAufloesung()
        if let id = satz.kamera {
            if let k = kameras.first(where: { $0.id == id }) { a.kamera = k } else { a.fehlend.append(.kamera) }
        }
        if let id = satz.objektiv {
            if let o = objektive.first(where: { $0.id == id }) { a.objektiv = o } else { a.fehlend.append(.objektiv) }
        }
        if let id = satz.film {
            if let f = filme.first(where: { $0.id == id }) { a.film = f } else { a.fehlend.append(.film) }
        }
        if let id = satz.entwicklung {
            if let e = entwicklungen.first(where: { $0.id == id }) { a.entwicklung = e } else { a.fehlend.append(.entwicklung) }
        }
        return a
    }
}

// MARK: Speicher

/// Liest und schreibt die fünf JSON-Dateien im Datenordner `Metadaten/`.
enum MetadatenVoreinstellungenSpeicher {
    static let version = 1
    /// Obergrenze je Datei beim Lesen (Schutz vor beschädigten oder fremden Dateien).
    static let maxDateiBytes = 8_000_000

    static var standardOrdner: URL { AppOrdner.basis.appendingPathComponent("Metadaten", isDirectory: true) }

    private struct Datei<T: Codable>: Codable {
        var version: Int
        var eintraege: [T]
        init(version: Int, eintraege: [T]) { self.version = version; self.eintraege = eintraege }
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
            eintraege = try c.decodeIfPresent([T].self, forKey: .eintraege) ?? []
        }
    }

    private struct NurVersion: Decodable { var version: Int }

    struct Ergebnis: Sendable {
        var daten = MetadatenVoreinstellungen()
        /// Dateien, die nicht gelesen werden konnten. Sie wurden zur Seite gelegt (`….defekt`), nicht überschrieben.
        var defekt: [String] = []
        /// Dateien aus einer neueren Programmversion: bleiben unangetastet, es wird nichts gespeichert.
        var zuNeu: [String] = []
        var darfSpeichern: Bool { zuNeu.isEmpty }
    }

    static func laden(ordner: URL = standardOrdner) -> Ergebnis {
        var e = Ergebnis()
        func lies<T: Codable>(_ name: String, _ typ: T.Type) -> [T] {
            let url = ordner.appendingPathComponent(name)
            guard FileManager.default.fileExists(atPath: url.path) else { return [] }
            do {
                let attr = try FileManager.default.attributesOfItem(atPath: url.path)
                if let g = attr[.size] as? Int, g > maxDateiBytes { throw CocoaError(.fileReadTooLarge) }
                let daten = try Data(contentsOf: url)
                // Erst nur die Version lesen: Eine neuere Datei darf auch dann nie zur Seite gelegt werden,
                // wenn ihr Aufbau für diese Version nicht mehr lesbar ist.
                if let v = try? JSONDecoder().decode(NurVersion.self, from: daten), v.version > version {
                    e.zuNeu.append(name); return []
                }
                let d = try JSONDecoder().decode(Datei<T>.self, from: daten)
                return d.eintraege
            } catch {
                e.defekt.append(name)
                let stempel = Int(Date().timeIntervalSince1970)
                try? FileManager.default.moveItem(at: url, to: ordner.appendingPathComponent("\(name).\(stempel).defekt"))
                return []
            }
        }
        e.daten.kameras = lies("kameras.json", MetadatenKamera.self)
        e.daten.objektive = lies("objektive.json", MetadatenObjektiv.self)
        e.daten.filme = lies("filme.json", MetadatenFilm.self)
        e.daten.entwicklungen = lies("entwicklungen.json", MetadatenEntwicklung.self)
        e.daten.saetze = lies("saetze.json", MetadatenSatz.self)
        return e
    }

    @discardableResult
    static func speichern(_ d: MetadatenVoreinstellungen, ordner: URL = standardOrdner) -> Bool {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: ordner, withIntermediateDirectories: true)
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            func schreibe<T: Codable>(_ name: String, _ liste: [T]) throws {
                let data = try enc.encode(Datei(version: version, eintraege: liste))
                try data.write(to: ordner.appendingPathComponent(name), options: .atomic)
            }
            try schreibe("kameras.json", d.kameras)
            try schreibe("objektive.json", d.objektive)
            try schreibe("filme.json", d.filme)
            try schreibe("entwicklungen.json", d.entwicklungen)
            try schreibe("saetze.json", d.saetze)
            return true
        } catch {
            return false
        }
    }
}

// MARK: Austausch (Export und Import)

enum MetadatenAustausch {
    static let art = "ordnerwerk-metadaten-voreinstellungen"
    static let version = 1
    static let maxDateiBytes = 8_000_000
    static let maxEintraege = 5_000
    static let maxText = 4_000

    enum Fehler: Error, Equatable, Sendable {
        case keinJSON
        case fremdeDatei
        case zuNeu(Int)
        case zuGross
        case zuViele
    }

    private struct Huelle: Codable {
        var art: String
        var version: Int
        var persoenlicheAngaben: Bool
        var kameras: [MetadatenKamera]
        var objektive: [MetadatenObjektiv]
        var filme: [MetadatenFilm]
        var entwicklungen: [MetadatenEntwicklung]
        var saetze: [MetadatenSatz]

        init(art: String, version: Int, persoenlicheAngaben: Bool, kameras: [MetadatenKamera], objektive: [MetadatenObjektiv],
             filme: [MetadatenFilm], entwicklungen: [MetadatenEntwicklung], saetze: [MetadatenSatz]) {
            self.art = art; self.version = version; self.persoenlicheAngaben = persoenlicheAngaben
            self.kameras = kameras; self.objektive = objektive; self.filme = filme
            self.entwicklungen = entwicklungen; self.saetze = saetze
        }
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            art = try c.decode(String.self, forKey: .art)
            version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
            persoenlicheAngaben = try c.decodeIfPresent(Bool.self, forKey: .persoenlicheAngaben) ?? true
            kameras = try c.decodeIfPresent([MetadatenKamera].self, forKey: .kameras) ?? []
            objektive = try c.decodeIfPresent([MetadatenObjektiv].self, forKey: .objektive) ?? []
            filme = try c.decodeIfPresent([MetadatenFilm].self, forKey: .filme) ?? []
            entwicklungen = try c.decodeIfPresent([MetadatenEntwicklung].self, forKey: .entwicklungen) ?? []
            saetze = try c.decodeIfPresent([MetadatenSatz].self, forKey: .saetze) ?? []
        }
    }

    /// Eine Datei zum Teilen. Ohne `persoenlicheAngaben` werden Urheber und Copyright aus den Sätzen entfernt.
    static func exportieren(_ d: MetadatenVoreinstellungen, persoenlicheAngaben: Bool) throws -> Data {
        var saetze = d.saetze
        if !persoenlicheAngaben {
            for i in saetze.indices {
                saetze[i].felder.urheber = nil
                saetze[i].felder.copyright = nil
            }
        }
        let h = Huelle(art: art, version: version, persoenlicheAngaben: persoenlicheAngaben, kameras: d.kameras,
                       objektive: d.objektive, filme: d.filme, entwicklungen: d.entwicklungen, saetze: saetze)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try enc.encode(h)
    }

    /// Liest eine Austauschdatei und prüft sie (Art, Version, Größe, Anzahl). Verändert nichts.
    static func lesen(_ data: Data) throws -> MetadatenVoreinstellungen {
        if data.count > maxDateiBytes { throw Fehler.zuGross }
        guard let h = try? JSONDecoder().decode(Huelle.self, from: data) else {
            // Gültiges JSON, aber nicht von uns, oder gar kein JSON.
            if (try? JSONSerialization.jsonObject(with: data)) != nil { throw Fehler.fremdeDatei }
            throw Fehler.keinJSON
        }
        guard h.art == art else { throw Fehler.fremdeDatei }
        guard h.version <= version else { throw Fehler.zuNeu(h.version) }
        let summe = h.kameras.count + h.objektive.count + h.filme.count + h.entwicklungen.count + h.saetze.count
        guard summe <= maxEintraege else { throw Fehler.zuViele }
        var d = MetadatenVoreinstellungen(kameras: h.kameras, objektive: h.objektive, filme: h.filme,
                                           entwicklungen: h.entwicklungen, saetze: h.saetze)
        d.bereinigen()
        return d
    }

    // MARK: Zusammenführen

    enum Lage: String, Sendable, Equatable {
        /// Gibt es noch nicht: wird hinzugefügt.
        case neu
        /// Gibt es schon, gleicher Inhalt: nichts zu tun.
        case gleich
        /// Gleiche Kennung oder gleicher Name, anderer Inhalt: braucht eine Entscheidung.
        case abweichend
    }

    enum Entscheidung: String, Sendable, Equatable {
        /// Den vorhandenen Eintrag behalten, den importierten verwerfen.
        case behalten
        /// Den importierten als eigenen Eintrag („… (Import)“) daneben legen.
        case alsKopie
    }

    struct Zeile: Sendable, Equatable, Identifiable {
        enum Bereich: String, Sendable { case kamera, objektiv, film, entwicklung, satz }
        var id: String { "\(bereich.rawValue):\(eintragID)" }
        var bereich: Bereich
        var eintragID: String
        var name: String
        var lage: Lage
        /// Bei „abweichend“: die Kennung des vorhandenen Eintrags.
        var vorhandenID: String?
    }

    struct Vorschau: Sendable, Equatable {
        var zeilen: [Zeile]
        var neu: Int { zeilen.filter { $0.lage == .neu }.count }
        var gleich: Int { zeilen.filter { $0.lage == .gleich }.count }
        var abweichend: Int { zeilen.filter { $0.lage == .abweichend }.count }
    }

    /// Was ein Import täte, ohne etwas zu verändern. Verweise in Sätzen werden wie beim Zusammenführen umgestellt,
    /// bevor die Sätze verglichen werden.
    static func vorschau(importiert i: MetadatenVoreinstellungen, in v: MetadatenVoreinstellungen) -> Vorschau {
        Vorschau(zeilen: durchlauf(importiert: i, in: v, entscheidungen: [:]).zeilen)
    }

    /// Führt zusammen. Vorhandenes wird nie überschrieben: Neues kommt dazu, Gleiches bleibt, Abweichendes wird
    /// je nach Entscheidung behalten (Standard) oder als Kopie angelegt. Verweise in importierten Sätzen werden
    /// auf die tatsächlich verwendeten Kennungen umgestellt.
    static func zusammenfuehren(importiert i: MetadatenVoreinstellungen, in v: MetadatenVoreinstellungen,
                                entscheidungen: [String: Entscheidung] = [:]) -> MetadatenVoreinstellungen {
        durchlauf(importiert: i, in: v, entscheidungen: entscheidungen).ziel
    }

    private static func durchlauf(importiert i: MetadatenVoreinstellungen, in v: MetadatenVoreinstellungen,
                                  entscheidungen: [String: Entscheidung]) -> (ziel: MetadatenVoreinstellungen, zeilen: [Zeile]) {
        var ziel = v
        var zeilen: [Zeile] = []
        func fuehre<T: MetadatenEintrag>(_ liste: [T], in zielListe: inout [T], bereich: Zeile.Bereich) -> [String: String] {
            var karte: [String: String] = [:]
            for e in liste {
                if let vorh = passend(e, in: zielListe) {
                    if gleichInhalt(e, vorh) {
                        zeilen.append(Zeile(bereich: bereich, eintragID: e.id, name: e.name, lage: .gleich, vorhandenID: vorh.id))
                        karte[e.id] = vorh.id
                    } else if entscheidungen["\(bereich.rawValue):\(e.id)"] == .alsKopie {
                        zeilen.append(Zeile(bereich: bereich, eintragID: e.id, name: e.name, lage: .abweichend, vorhandenID: vorh.id))
                        var kopie = e
                        kopie.name = e.name + " (Import)"
                        // Wiederholter Import: Die Kopie von beim letzten Mal wird wiederverwendet, keine zweite angelegt.
                        if let bekannt = zielListe.first(where: { normalisiert($0.name) == normalisiert(kopie.name) && gleichInhalt(kopie, $0) }) {
                            karte[e.id] = bekannt.id
                        } else {
                            kopie.id = UUID().uuidString
                            zielListe.append(kopie)
                            karte[e.id] = kopie.id
                        }
                    } else {
                        zeilen.append(Zeile(bereich: bereich, eintragID: e.id, name: e.name, lage: .abweichend, vorhandenID: vorh.id))
                        karte[e.id] = vorh.id
                    }
                } else {
                    zeilen.append(Zeile(bereich: bereich, eintragID: e.id, name: e.name, lage: .neu, vorhandenID: nil))
                    zielListe.append(e)
                    karte[e.id] = e.id
                }
            }
            return karte
        }
        let km = fuehre(i.kameras, in: &ziel.kameras, bereich: .kamera)
        let om = fuehre(i.objektive, in: &ziel.objektive, bereich: .objektiv)
        let fm = fuehre(i.filme, in: &ziel.filme, bereich: .film)
        let em = fuehre(i.entwicklungen, in: &ziel.entwicklungen, bereich: .entwicklung)
        // Sätze: Verweise erst auf die verwendeten Kennungen umstellen, dann vergleichen.
        let umgestellt = i.saetze.map { s -> MetadatenSatz in
            var s = s
            if let k = s.kamera, let n = km[k] { s.kamera = n }
            if let o = s.objektiv, let n = om[o] { s.objektiv = n }
            if let f = s.film, let n = fm[f] { s.film = n }
            if let e = s.entwicklung, let n = em[e] { s.entwicklung = n }
            return s
        }
        _ = fuehre(umgestellt, in: &ziel.saetze, bereich: .satz)
        return (ziel, zeilen)
    }

    /// Vorhandener Eintrag zur Kennung, sonst zum Namen (ohne Groß-/Kleinschreibung und Normalisierung).
    private static func passend<T: MetadatenEintrag>(_ e: T, in liste: [T]) -> T? {
        if let m = liste.first(where: { $0.id == e.id }) { return m }
        let n = normalisiert(e.name)
        guard !n.isEmpty else { return nil }
        return liste.first { normalisiert($0.name) == n }
    }

    private static func normalisiert(_ s: String) -> String {
        s.precomposedStringWithCanonicalMapping.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// Gleicher Inhalt, die Kennung zählt nicht.
    private static func gleichInhalt<T: MetadatenEintrag>(_ a: T, _ b: T) -> Bool {
        var x = a
        x.id = b.id
        return x == b
    }
}

extension MetadatenVoreinstellungen {
    /// Kürzt zu lange Texte, entfernt Steuerzeichen und leere Namen, macht Kennungen eindeutig.
    mutating func bereinigen() {
        func t(_ s: String) -> String {
            let o = String(s.unicodeScalars.filter { !($0.value < 0x20 && $0 != "\n") && $0.value != 0x7F })
            return String(o.prefix(MetadatenAustausch.maxText))
        }
        func eindeutig<T: MetadatenEintrag>(_ l: inout [T]) {
            var gesehen = Set<String>()
            for i in l.indices {
                if l[i].id.isEmpty || gesehen.contains(l[i].id) { l[i].id = UUID().uuidString }
                gesehen.insert(l[i].id)
            }
        }
        for i in kameras.indices {
            kameras[i].name = t(kameras[i].name); kameras[i].hersteller = t(kameras[i].hersteller)
            kameras[i].modell = t(kameras[i].modell); kameras[i].bemerkung = t(kameras[i].bemerkung)
        }
        for i in objektive.indices {
            objektive[i].name = t(objektive[i].name); objektive[i].hersteller = t(objektive[i].hersteller)
            objektive[i].modell = t(objektive[i].modell); objektive[i].bemerkung = t(objektive[i].bemerkung)
        }
        for i in filme.indices {
            filme[i].name = t(filme[i].name); filme[i].hersteller = t(filme[i].hersteller)
            filme[i].art = t(filme[i].art); filme[i].format = t(filme[i].format)
        }
        for i in entwicklungen.indices { entwicklungen[i].name = t(entwicklungen[i].name) }
        for i in saetze.indices {
            saetze[i].name = t(saetze[i].name)
            saetze[i].felder.titel = saetze[i].felder.titel.map(t)
            saetze[i].felder.beschreibung = saetze[i].felder.beschreibung.map(t)
            saetze[i].felder.stichworte = saetze[i].felder.stichworte.map { Array($0.prefix(1000)).map(t) }
            saetze[i].felder.urheber = saetze[i].felder.urheber.map(t)
            saetze[i].felder.copyright = saetze[i].felder.copyright.map(t)
        }
        kameras.removeAll { $0.name.trimmingCharacters(in: .whitespaces).isEmpty }
        objektive.removeAll { $0.name.trimmingCharacters(in: .whitespaces).isEmpty }
        filme.removeAll { $0.name.trimmingCharacters(in: .whitespaces).isEmpty }
        entwicklungen.removeAll { $0.name.trimmingCharacters(in: .whitespaces).isEmpty }
        saetze.removeAll { $0.name.trimmingCharacters(in: .whitespaces).isEmpty }
        eindeutig(&kameras)
        eindeutig(&objektive)
        eindeutig(&filme)
        eindeutig(&entwicklungen)
        eindeutig(&saetze)
    }
}
