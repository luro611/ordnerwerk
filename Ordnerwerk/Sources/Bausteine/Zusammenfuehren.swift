import Foundation

/// Baustein „Ordner zusammenführen“: alle Dateien aus Unterordnern in einen Ordner verschieben (flach machen).
/// Nie überschreiben, nie endgültig löschen, nur innerhalb eines Volumes (`moveItem`), mit Protokoll für „Rückgängig“.
enum Zusammenfuehren {
    enum Konfliktregel: String, Codable, Sendable, CaseIterable { case umbenennen, ueberspringen }

    struct Optionen: Sendable, Equatable {
        var regel: Konfliktregel = .umbenennen
        var versteckte = false
        var leereOrdnerInPapierkorb = true
    }

    struct Zug: Codable, Sendable, Equatable, Identifiable {
        var id: String { von }
        let von: String
        let nach: String
        let groesse: Int64
        let geaendertNs: Int64
        /// Der Name war im Ziel schon vergeben und wurde angepasst („Name 2.ext“).
        let umbenannt: Bool
    }

    enum Grund: String, Codable, Sendable {
        case nameVorhanden, anderesVolume, symlink, sonderdatei, paket, geaendert, fehlt, fehler
    }
    struct Uebersprungen: Sendable, Equatable {
        let pfad: String
        let grund: Grund
    }

    enum Fehler: Error, Equatable {
        case ordnerUngueltig
        case zielUngueltig
        case ohneBestaetigung
    }

    struct Vorschau: Sendable, Equatable {
        let wurzel: String
        let ziel: String
        let optionen: Optionen
        let zuege: [Zug]
        let uebersprungen: [Uebersprungen]
        /// Unterordner unterhalb von `wurzel`, tiefste zuerst (Kandidaten fürs Aufräumen).
        let unterordner: [String]

        var umbenennungen: Int { zuege.reduce(0) { $0 + ($1.umbenannt ? 1 : 0) } }
        var bytes: Int64 { zuege.reduce(0) { $0 + $1.groesse } }
        func anzahl(_ g: Grund) -> Int { uebersprungen.reduce(0) { $0 + ($1.grund == g ? 1 : 0) } }

        /// Ohne Bestätigung wird nichts verschoben: Das Ausführen verlangt dieses Objekt, und es entsteht nur,
        /// wenn die Anzahl, die der Nutzer sah, zur Vorschau passt.
        struct Bestaetigung: Sendable { fileprivate init() {} }
        func bestaetigen(angezeigteAnzahl: Int) -> Bestaetigung? {
            guard !zuege.isEmpty, angezeigteAnzahl == zuege.count else { return nil }
            return Bestaetigung()
        }
    }

    // MARK: Vorschau

    /// Baut die Vorschau. Verändert nichts. Läuft synchron (im Hintergrund aufrufen).
    static func vorschau(wurzel: URL, ziel: URL? = nil, optionen: Optionen = .init(),
                         abbruch: () -> Bool = { Task.isCancelled }) throws -> Vorschau {
        let wurzelPfad = echterPfad(wurzel)
        let zielPfad = echterPfad(ziel ?? wurzel)
        guard wurzelPfad != "/", let ws = DateiStat.lese(wurzelPfad), ws.art == .ordner else { throw Fehler.ordnerUngueltig }
        guard let zs = DateiStat.lese(zielPfad), zs.art == .ordner else { throw Fehler.zielUngueltig }

        let fm = FileManager.default
        var enumOptionen: FileManager.DirectoryEnumerationOptions = [.skipsPackageDescendants]
        if !optionen.versteckte { enumOptionen.insert(.skipsHiddenFiles) }
        guard let e = fm.enumerator(at: URL(fileURLWithPath: wurzelPfad), includingPropertiesForKeys: [.isPackageKey],
                                    options: enumOptionen, errorHandler: { _, _ in true }) else { throw Fehler.ordnerUngueltig }

        var kandidaten: [(pfad: String, stat: DateiStat)] = []
        var uebersprungen: [Uebersprungen] = []
        var ordner: [String] = []
        while let url = e.nextObject() as? URL {
            if abbruch() { throw CancellationError() }
            let pfad = url.path
            guard let s = DateiStat.lese(pfad) else { continue }
            switch s.art {
            case .ordner:
                if (try? url.resourceValues(forKeys: [.isPackageKey]).isPackage) == true {
                    uebersprungen.append(.init(pfad: pfad, grund: .paket))
                } else { ordner.append(pfad) }
            case .datei:
                let eltern = (pfad as NSString).deletingLastPathComponent
                // Dateien, die schon im Ziel liegen, und lose Dateien direkt im gewählten Ordner bleiben, wo sie sind.
                if eltern == zielPfad || eltern == wurzelPfad { continue }
                kandidaten.append((pfad, s))
            case .symlink:
                if (pfad as NSString).deletingLastPathComponent != wurzelPfad { uebersprungen.append(.init(pfad: pfad, grund: .symlink)) }
            case .sonstiges:
                uebersprungen.append(.init(pfad: pfad, grund: .sonderdatei))
            }
        }

        // Flachere Dateien zuerst, damit sie den ursprünglichen Namen behalten; danach nach Pfad (stabil).
        kandidaten.sort { a, b in
            let da = a.pfad.utf8.reduce(0) { $0 + ($1 == 0x2f ? 1 : 0) }, db = b.pfad.utf8.reduce(0) { $0 + ($1 == 0x2f ? 1 : 0) }
            return da != db ? da < db : a.pfad < b.pfad
        }

        var belegt = Set<String>()
        for n in (try? fm.contentsOfDirectory(atPath: zielPfad)) ?? [] { belegt.insert(namensSchluessel(n)) }

        var zuege: [Zug] = []
        zuege.reserveCapacity(kandidaten.count)
        // Merkt sich je Name die nächste Nummer, damit 100.000 Dateien „IMG.jpg“ nicht quadratisch lange suchen.
        var naechsteNummer: [String: Int] = [:]
        let zielURL = URL(fileURLWithPath: zielPfad)
        for k in kandidaten {
            if abbruch() { throw CancellationError() }
            guard k.stat.geraet == zs.geraet else { uebersprungen.append(.init(pfad: k.pfad, grund: .anderesVolume)); continue }
            let name = (k.pfad as NSString).lastPathComponent
            var neuerName = name
            var umbenannt = false
            if belegt.contains(namensSchluessel(name)) {
                if optionen.regel == .ueberspringen { uebersprungen.append(.init(pfad: k.pfad, grund: .nameVorhanden)); continue }
                neuerName = freierName(name, belegt: belegt, nummern: &naechsteNummer)
                umbenannt = true
            }
            belegt.insert(namensSchluessel(neuerName))
            zuege.append(Zug(von: k.pfad, nach: zielURL.appendingPathComponent(neuerName).path,
                             groesse: k.stat.groesse, geaendertNs: k.stat.geaendertNs, umbenannt: umbenannt))
        }
        // Tiefste Ordner zuerst.
        ordner.sort { $0.utf8.count != $1.utf8.count ? $0.utf8.count > $1.utf8.count : $0 > $1 }
        return Vorschau(wurzel: wurzelPfad, ziel: zielPfad, optionen: optionen, zuege: zuege,
                        uebersprungen: uebersprungen, unterordner: ordner)
    }

    /// Namen vergleichen ohne Rücksicht auf Groß-/Kleinschreibung und Unicode-Form (macOS-Volumes sind meist so).
    static func namensSchluessel(_ n: String) -> String { n.precomposedStringWithCanonicalMapping.lowercased() }

    /// „Name.ext“ → „Name 2.ext“, „Name 3.ext“ … bis ein freier Name gefunden ist.
    static func freierName(_ name: String, belegt: Set<String>) -> String {
        var nummern: [String: Int] = [:]
        return freierName(name, belegt: belegt, nummern: &nummern)
    }

    static func freierName(_ name: String, belegt: Set<String>, nummern: inout [String: Int]) -> String {
        let ns = name as NSString
        let ext = ns.pathExtension
        let basis = ext.isEmpty ? name : ns.deletingPathExtension
        let schluessel = namensSchluessel(name)
        var i = nummern[schluessel] ?? 2
        while true {
            let kandidat = ext.isEmpty ? "\(basis) \(i)" : "\(basis) \(i).\(ext)"
            i += 1
            if !belegt.contains(namensSchluessel(kandidat)) { nummern[schluessel] = i; return kandidat }
        }
    }

    // MARK: Protokoll

    struct OrdnerEintrag: Codable, Sendable, Equatable {
        let von: String
        /// Wo der Ordner im Papierkorb landete (zum Zurückholen).
        let papierkorb: String?
    }

    struct Protokoll: Codable, Sendable, Equatable, Identifiable {
        var id: UUID
        var datum: Date
        var wurzel: String
        var ziel: String
        var zuege: [Zug]
        var ordner: [OrdnerEintrag]
        var rueckgaengigAm: Date?
    }

    /// Protokolle als JSON im Datenordner der App. Das Verzeichnis ist austauschbar (Tests).
    struct ProtokollSpeicher: Sendable {
        let ordner: URL
        static var standard: ProtokollSpeicher {
            ProtokollSpeicher(ordner: AppOrdner.basis.appendingPathComponent("Zusammenfuehren", isDirectory: true))
        }

        private func datei(_ id: UUID) -> URL { ordner.appendingPathComponent("\(id.uuidString).json") }
        private var encoder: JSONEncoder { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return e }
        private var decoder: JSONDecoder { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }

        func speichern(_ p: Protokoll) throws {
            try FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
            try encoder.encode(p).write(to: datei(p.id), options: .atomic)
        }

        /// Neueste zuerst.
        func alle() -> [Protokoll] {
            let urls = (try? FileManager.default.contentsOfDirectory(at: ordner, includingPropertiesForKeys: nil)) ?? []
            return urls.filter { $0.pathExtension == "json" }
                .compactMap { try? decoder.decode(Protokoll.self, from: Data(contentsOf: $0)) }
                .sorted { $0.datum > $1.datum }
        }
    }

    // MARK: Ausführen

    struct Bericht: Sendable, Equatable {
        var protokoll: Protokoll
        var verschoben: Int { protokoll.zuege.count }
        var bytes: Int64 { protokoll.zuege.reduce(0) { $0 + $1.groesse } }
        var uebersprungen: [Uebersprungen] = []
        var ordnerImPapierkorb: Int { protokoll.ordner.count }
    }

    /// Legt einen Ordner in den Papierkorb und gibt dessen neuen Ort zurück.
    typealias Papierkorb = @Sendable (URL) throws -> URL?
    static let systemPapierkorb: Papierkorb = { url in
        var ergebnis: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &ergebnis)
        return ergebnis as URL?
    }

    static func ausfuehren(_ v: Vorschau, bestaetigung: Vorschau.Bestaetigung, speicher: ProtokollSpeicher,
                           papierkorb: Papierkorb = systemPapierkorb,
                           abbruch: () -> Bool = { false }) -> Bericht {
        let fm = FileManager.default
        var p = Protokoll(id: UUID(), datum: Date(), wurzel: v.wurzel, ziel: v.ziel, zuege: [], ordner: [], rueckgaengigAm: nil)
        var uebersprungen: [Uebersprungen] = []
        // Zwischenstände zeitgesteuert statt alle n Züge: sonst schreibt man bei 100.000 Dateien hunderte Male das ganze Protokoll.
        var letzteSicherung = ContinuousClock.now
        for z in v.zuege {
            if abbruch() { break }
            // Direkt vor dem Verschieben noch einmal prüfen: Quelle unverändert, Ziel noch frei.
            guard let q = DateiStat.lese(z.von) else { uebersprungen.append(.init(pfad: z.von, grund: .fehlt)); continue }
            guard q.art == .datei, q.groesse == z.groesse, q.geaendertNs == z.geaendertNs else {
                uebersprungen.append(.init(pfad: z.von, grund: .geaendert)); continue
            }
            guard DateiStat.lese(z.nach) == nil else { uebersprungen.append(.init(pfad: z.von, grund: .nameVorhanden)); continue }
            do {
                try fm.moveItem(atPath: z.von, toPath: z.nach)
                p.zuege.append(z)
                if letzteSicherung.duration(to: .now) > .seconds(2) {
                    try? speicher.speichern(p)
                    letzteSicherung = .now
                }
            } catch {
                uebersprungen.append(.init(pfad: z.von, grund: .fehler))
            }
        }
        if v.optionen.leereOrdnerInPapierkorb {
            let sperren = geschuetzt(wurzel: v.wurzel, ziel: v.ziel)
            for o in v.unterordner where !sperren.contains(o) && istLeer(o) {
                if let ziel = try? papierkorb(URL(fileURLWithPath: o)) {
                    p.ordner.append(.init(von: o, papierkorb: ziel.path))
                }
            }
        }
        try? speicher.speichern(p)
        return Bericht(protokoll: p, uebersprungen: uebersprungen)
    }

    /// Diese Ordner kommen nie in den Papierkorb: der gewählte Ordner, das Ziel und alles darüber.
    private static func geschuetzt(wurzel: String, ziel: String) -> Set<String> {
        var s: Set<String> = [wurzel, ziel]
        var u = ziel
        while u != "/" && !u.isEmpty { u = (u as NSString).deletingLastPathComponent; s.insert(u) }
        return s
    }

    /// Leer heißt: echter Ordner (kein Symlink) ohne Inhalt, außer einer `.DS_Store`.
    static func istLeer(_ pfad: String) -> Bool {
        guard DateiStat.lese(pfad)?.art == .ordner,
              let inhalt = try? FileManager.default.contentsOfDirectory(atPath: pfad) else { return false }
        return inhalt.allSatisfy { $0 == ".DS_Store" }
    }

    // MARK: Rückgängig

    struct RueckgaengigBericht: Sendable, Equatable {
        var zurueck = 0
        var ordnerZurueck = 0
        var uebersprungen: [Uebersprungen] = []
    }

    /// Holt die Dateien aus dem Protokoll zurück, soweit sie noch am Ziel liegen und unverändert sind.
    /// Überschreibt nichts; ist der alte Platz belegt, bleibt die Datei, wo sie ist.
    static func rueckgaengig(_ protokoll: Protokoll, speicher: ProtokollSpeicher) -> RueckgaengigBericht {
        var b = RueckgaengigBericht()
        guard protokoll.rueckgaengigAm == nil else { return b }
        let fm = FileManager.default
        // Zuerst Ordner aus dem Papierkorb (flachster zuerst: Eltern vor Kindern).
        for o in protokoll.ordner.reversed() {
            guard let k = o.papierkorb, DateiStat.lese(k)?.art == .ordner, DateiStat.lese(o.von) == nil else { continue }
            try? fm.createDirectory(atPath: (o.von as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            if (try? fm.moveItem(atPath: k, toPath: o.von)) != nil { b.ordnerZurueck += 1 }
        }
        for z in protokoll.zuege.reversed() {
            guard let s = DateiStat.lese(z.nach) else { b.uebersprungen.append(.init(pfad: z.nach, grund: .fehlt)); continue }
            guard s.art == .datei, s.groesse == z.groesse, s.geaendertNs == z.geaendertNs else {
                b.uebersprungen.append(.init(pfad: z.nach, grund: .geaendert)); continue
            }
            guard DateiStat.lese(z.von) == nil else { b.uebersprungen.append(.init(pfad: z.nach, grund: .nameVorhanden)); continue }
            do {
                try fm.createDirectory(atPath: (z.von as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
                try fm.moveItem(atPath: z.nach, toPath: z.von)
                b.zurueck += 1
            } catch { b.uebersprungen.append(.init(pfad: z.nach, grund: .fehler)) }
        }
        // Was nicht zurückging (Platz belegt, Fehler), bleibt im Protokoll, damit „Rückgängig“ später noch einmal geht.
        // Verschwundene oder veränderte Dateien lassen sich nie zurückholen und fallen heraus.
        let offen = Set(b.uebersprungen.filter { $0.grund == .nameVorhanden || $0.grund == .fehler }.map(\.pfad))
        var fertig = protokoll
        fertig.zuege = protokoll.zuege.filter { offen.contains($0.nach) }
        fertig.ordner = protokoll.ordner.filter { o in
            guard let k = o.papierkorb else { return false }
            return DateiStat.lese(k)?.art == .ordner && DateiStat.lese(o.von) == nil
        }
        if fertig.zuege.isEmpty && fertig.ordner.isEmpty { fertig.rueckgaengigAm = Date(); fertig.zuege = protokoll.zuege; fertig.ordner = protokoll.ordner }
        try? speicher.speichern(fertig)
        return b
    }
}
