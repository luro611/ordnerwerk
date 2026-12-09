import Foundation
import Darwin

/// Baustein „Aufräumen“: Dateien eines Ordners nach Datum oder Typ in Unterordner sortieren und leere Ordner finden.
/// Überschreibt nie, löscht nie endgültig (leere Ordner gehen in den Papierkorb), alles mit Vorschau, Bestätigung und Rückgängig.
enum Aufraeumen {
    /// Ohne Bestätigung passiert nichts. Sie entsteht nur, wenn die gezeigte Anzahl zur Vorschau passt.
    struct Bestaetigung: Sendable { fileprivate init() {} }

    // MARK: Sortieren

    enum Modus: String, CaseIterable, Sendable { case jahrMonatGeaendert, jahrMonatErstellt, typ }
    enum Typ: String, CaseIterable, Sendable { case bilder, dokumente, filme, musik, archive, sonstiges }

    static func typ(endung: String) -> Typ {
        switch endung.lowercased() {
        case "jpg", "jpeg", "png", "gif", "heic", "heif", "tif", "tiff", "bmp", "webp", "raw", "cr2", "cr3", "nef", "arw", "dng", "svg": return .bilder
        case "pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "pages", "numbers", "key", "txt", "rtf", "md", "odt", "ods", "odp", "csv", "epub": return .dokumente
        case "mov", "mp4", "m4v", "avi", "mkv", "wmv", "webm", "mpg", "mpeg": return .filme
        case "mp3", "m4a", "aac", "wav", "flac", "aiff", "aif", "ogg", "opus", "wma": return .musik
        case "zip", "tar", "gz", "tgz", "bz2", "xz", "7z", "rar", "dmg", "iso", "pkg": return .archive
        default: return .sonstiges
        }
    }

    /// Name des Zielordners für einen Typ, in der Sprache der App.
    static func ordnerName(_ t: Typ) -> String {
        switch t {
        case .bilder: tr("auf.typ.bilder")
        case .dokumente: tr("auf.typ.dokumente")
        case .filme: tr("auf.typ.filme")
        case .musik: tr("auf.typ.musik")
        case .archive: tr("auf.typ.archive")
        case .sonstiges: tr("auf.typ.sonstiges")
        }
    }

    struct Zeile: Sendable, Equatable, Identifiable {
        var id: String { eintrag.pfad }
        let eintrag: Umbenennen.Eintrag
        /// Ordner relativ zur Wurzel („2026/12“ oder „Bilder“).
        let zielOrdner: String
        let neuerName: String
        var umbenannt: Bool { neuerName != eintrag.name }
    }

    struct Vorschau: Sendable, Equatable {
        let wurzel: String
        let modus: Modus
        let zeilen: [Zeile]
        func bestaetigen(angezeigteAnzahl: Int) -> Bestaetigung? {
            guard !zeilen.isEmpty, angezeigteAnzahl == zeilen.count else { return nil }
            return Bestaetigung()
        }
    }

    /// Liest die Dateien direkt im Ordner und rechnet die Ziele aus. Verändert nichts.
    static func sortierVorschau(wurzel: URL, modus: Modus, versteckte: Bool = false,
                                abbruch: () -> Bool = { Task.isCancelled }) throws -> Vorschau {
        let e = try Umbenennen.einlesen(wurzel: wurzel, optionen: .init(unterordner: false, versteckte: versteckte), abbruch: abbruch)
        let w = echterPfad(wurzel)
        var kal = Calendar(identifier: .gregorian); kal.timeZone = .current
        var belegt: [String: Set<String>] = [:]   // Zielordner → schon vergebene Namen (normalisiert)
        var nummern: [String: [String: Int]] = [:]
        var zeilen: [Zeile] = []
        for x in e.eintraege {
            let ziel: String
            switch modus {
            case .typ: ziel = ordnerName(typ(endung: (x.name as NSString).pathExtension))
            case .jahrMonatGeaendert, .jahrMonatErstellt:
                let ns = modus == .jahrMonatGeaendert ? x.geaendertNs : x.erstelltNs
                let c = kal.dateComponents([.year, .month], from: Date(timeIntervalSince1970: Double(ns) / 1_000_000_000))
                ziel = String(format: "%04d/%02d", c.year ?? 1970, c.month ?? 1)
            }
            if belegt[ziel] == nil {
                let inhalt = (try? FileManager.default.contentsOfDirectory(atPath: w + "/" + ziel)) ?? []
                belegt[ziel] = Set(inhalt.map(Zusammenfuehren.namensSchluessel))
            }
            var name = x.name
            if belegt[ziel]!.contains(Zusammenfuehren.namensSchluessel(name)) {
                name = Zusammenfuehren.freierName(name, belegt: belegt[ziel]!, nummern: &nummern[ziel, default: [:]])
            }
            belegt[ziel]!.insert(Zusammenfuehren.namensSchluessel(name))
            zeilen.append(Zeile(eintrag: x, zielOrdner: ziel, neuerName: name))
        }
        return Vorschau(wurzel: w, modus: modus, zeilen: zeilen)
    }

    // MARK: Protokoll

    struct Protokoll: Codable, Sendable, Equatable, Identifiable {
        enum Art: String, Codable, Sendable { case sortieren, leereOrdner }
        var id: UUID
        var datum: Date
        var art: Art
        var wurzel: String
        /// Dateien: von → nach. Leere Ordner: Ursprungsort → Ort im Papierkorb.
        var schritte: [Umbenennen.Schritt]
        /// Beim Sortieren neu angelegte Ordner (zum Aufräumen beim Rückgängig).
        var angelegteOrdner: [String]
        var rueckgaengigAm: Date?
    }

    struct ProtokollSpeicher: Sendable {
        let ordner: URL
        static var standard: ProtokollSpeicher {
            ProtokollSpeicher(ordner: AppOrdner.basis.appendingPathComponent("Aufraeumen", isDirectory: true))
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

    struct Bericht: Sendable, Equatable {
        var protokoll: Protokoll
        var erledigt: Int { protokoll.schritte.count }
        var uebersprungen: [Umbenennen.Uebersprungen] = []
    }

    /// Legt fehlende Ordner an und merkt sich, welche neu sind.
    private static func ordnerAnlegen(_ pfad: String, angelegt: inout [String]) -> Bool {
        var teile: [String] = []
        var p = pfad
        while DateiStat.lese(p) == nil, p != "/", !p.isEmpty { teile.append(p); p = (p as NSString).deletingLastPathComponent }
        for t in teile.reversed() {
            if mkdir(t, 0o755) == 0 { angelegt.append(t) } else if errno != EEXIST { return false }
        }
        return DateiStat.lese(pfad)?.art == .ordner
    }

    static func sortieren(_ v: Vorschau, bestaetigung: Bestaetigung, speicher: ProtokollSpeicher,
                          abbruch: () -> Bool = { false }) -> Bericht {
        var angelegt: [String] = []
        var uebersprungen: [Umbenennen.Uebersprungen] = []
        var schritte: [Umbenennen.Schritt] = []
        for z in v.zeilen {
            schritte.append(.init(von: z.eintrag.pfad, nach: v.wurzel + "/" + z.zielOrdner + "/" + z.neuerName,
                                  groesse: z.eintrag.groesse, geaendertNs: z.eintrag.geaendertNs))
        }
        // Nur Zielordner anlegen, für die es etwas zu tun gibt und die Quelle noch da ist.
        var bereit: [Umbenennen.Schritt] = []
        for s in schritte {
            if abbruch() { break }
            let ziel = (s.nach as NSString).deletingLastPathComponent
            if ordnerAnlegen(ziel, angelegt: &angelegt) { bereit.append(s) }
            else { uebersprungen.append(.init(pfad: s.von, grund: .fehler)) }
        }
        let r = Umbenennen.umbenennenBatch(bereit, abbruch: abbruch)
        uebersprungen += r.uebersprungen
        // Ordner, in die nichts kam, wieder entfernen (rmdir klappt nur bei leeren).
        for o in angelegt.sorted(by: { $0.count > $1.count }) { _ = rmdir(o) }
        let behalten = angelegt.filter { DateiStat.lese($0) != nil }
        let p = Protokoll(id: UUID(), datum: Date(), art: .sortieren, wurzel: v.wurzel, schritte: r.fertig,
                          angelegteOrdner: behalten, rueckgaengigAm: nil)
        if !r.fertig.isEmpty { try? speicher.speichern(p) }
        return Bericht(protokoll: p, uebersprungen: uebersprungen)
    }

    // MARK: Leere Ordner

    struct LeererOrdner: Sendable, Equatable, Identifiable {
        var id: String { pfad }
        let pfad: String
        /// Wie viele leere Ordner darin stecken, den Ordner selbst mitgezählt.
        let anzahl: Int
    }

    /// Findet Ordner, die leer sind (nur `.DS_Store` zählt als leer, auch verschachtelt). Gelistet wird nur der oberste
    /// leere Ordner einer Kette. Pakete und Verknüpfungen zählen nie als leer. Verändert nichts.
    static func leereFinden(wurzel: URL, abbruch: () -> Bool = { Task.isCancelled }) throws -> [LeererOrdner] {
        let w = echterPfad(wurzel)
        guard w != "/", DateiStat.lese(w)?.art == .ordner else { throw Umbenennen.Fehler.ordnerUngueltig }
        var gefunden: [LeererOrdner] = []
        func pruefe(_ pfad: String, istWurzel: Bool) throws -> Int? {   // Anzahl leerer Ordner, wenn dieser leer ist
            if abbruch() { throw CancellationError() }
            guard let inhalt = try? FileManager.default.contentsOfDirectory(atPath: pfad) else { return nil }
            if !istWurzel, (try? URL(fileURLWithPath: pfad).resourceValues(forKeys: [.isPackageKey]).isPackage) == true { return nil }
            var alleLeer = true
            var summe = 1
            var kinder: [(String, Int)] = []
            for n in inhalt where n != ".DS_Store" {
                let p = pfad + "/" + n
                if DateiStat.lese(p)?.art == .ordner, let k = try pruefe(p, istWurzel: false) { kinder.append((p, k)); summe += k }
                else { alleLeer = false }
            }
            if alleLeer && !istWurzel { return summe }
            for (p, k) in kinder { gefunden.append(LeererOrdner(pfad: p, anzahl: k)) }
            return nil
        }
        _ = try pruefe(w, istWurzel: true)
        return gefunden.sorted { $0.pfad.localizedStandardCompare($1.pfad) == .orderedAscending }
    }

    struct LeereVorschau: Sendable, Equatable {
        let wurzel: String
        let ordner: [LeererOrdner]
        func bestaetigen(auswahl: [LeererOrdner], angezeigteAnzahl: Int) -> Bestaetigung? {
            guard !auswahl.isEmpty, auswahl.count == angezeigteAnzahl, auswahl.allSatisfy({ ordner.contains($0) }) else { return nil }
            return Bestaetigung()
        }
    }

    typealias Papierkorb = @Sendable (URL) throws -> URL?
    static let systemPapierkorb: Papierkorb = Zusammenfuehren.systemPapierkorb

    static func inPapierkorb(_ auswahl: [LeererOrdner], wurzel: String, bestaetigung: Bestaetigung, speicher: ProtokollSpeicher,
                             papierkorb: Papierkorb = systemPapierkorb, abbruch: () -> Bool = { false }) -> Bericht {
        var schritte: [Umbenennen.Schritt] = []
        var uebersprungen: [Umbenennen.Uebersprungen] = []
        for o in auswahl {
            if abbruch() { break }
            // Gerade erst geprüft: Ist noch alles leer? Sonst bleibt der Ordner.
            guard DateiStat.lese(o.pfad) != nil else { uebersprungen.append(.init(pfad: o.pfad, grund: .fehlt)); continue }
            guard nurLeer(o.pfad) else { uebersprungen.append(.init(pfad: o.pfad, grund: .geaendert)); continue }
            do {
                guard let ziel = try papierkorb(URL(fileURLWithPath: o.pfad)) else { uebersprungen.append(.init(pfad: o.pfad, grund: .fehler)); continue }
                schritte.append(.init(von: o.pfad, nach: ziel.path, groesse: 0, geaendertNs: 0))
            } catch { uebersprungen.append(.init(pfad: o.pfad, grund: .fehler)) }
        }
        let p = Protokoll(id: UUID(), datum: Date(), art: .leereOrdner, wurzel: wurzel, schritte: schritte,
                          angelegteOrdner: [], rueckgaengigAm: nil)
        if !schritte.isEmpty { try? speicher.speichern(p) }
        return Bericht(protokoll: p, uebersprungen: uebersprungen)
    }

    /// Ist der Ordner (rekursiv) nur noch aus Ordnern und `.DS_Store` gebaut?
    private static func nurLeer(_ pfad: String) -> Bool {
        guard DateiStat.lese(pfad)?.art == .ordner, let inhalt = try? FileManager.default.contentsOfDirectory(atPath: pfad) else { return false }
        return inhalt.allSatisfy { $0 == ".DS_Store" || nurLeer(pfad + "/" + $0) }
    }

    // MARK: Rückgängig

    struct RueckgaengigBericht: Sendable, Equatable {
        var zurueck = 0
        var uebersprungen: [Umbenennen.Uebersprungen] = []
    }

    static func rueckgaengig(_ p: Protokoll, speicher: ProtokollSpeicher) -> RueckgaengigBericht {
        var b = RueckgaengigBericht()
        guard p.rueckgaengigAm == nil else { return b }
        var rest: [Umbenennen.Schritt] = []
        switch p.art {
        case .sortieren:
            let um = p.schritte.map { Umbenennen.Schritt(von: $0.nach, nach: $0.von, groesse: $0.groesse, geaendertNs: $0.geaendertNs) }
            let r = Umbenennen.umbenennenBatch(um)
            b.zurueck = r.fertig.count; b.uebersprungen = r.uebersprungen
            let fertigNach = Set(r.fertig.map(\.von))
            let aufgegeben = Set(r.uebersprungen.filter { $0.grund == .fehlt || $0.grund == .geaendert }.map(\.pfad))
            rest = p.schritte.filter { !fertigNach.contains($0.nach) && !aufgegeben.contains($0.nach) }
            for o in p.angelegteOrdner.sorted(by: { $0.count > $1.count }) { _ = rmdir(o) }   // nur leere gehen weg
        case .leereOrdner:
            for s in p.schritte {
                guard DateiStat.lese(s.nach) != nil else { b.uebersprungen.append(.init(pfad: s.nach, grund: .fehlt)); continue }
                // Im Papierkorb kann inzwischen etwas anderes unter diesem Namen liegen: nur zurück, wenn es noch leer ist.
                guard nurLeer(s.nach) else { b.uebersprungen.append(.init(pfad: s.nach, grund: .geaendert)); continue }
                let eltern = (s.von as NSString).deletingLastPathComponent
                guard DateiStat.lese(eltern)?.art == .ordner else { b.uebersprungen.append(.init(pfad: s.von, grund: .fehler)); rest.append(s); continue }
                if renamex_np(s.nach, s.von, UInt32(RENAME_EXCL)) == 0 { b.zurueck += 1 }
                else { b.uebersprungen.append(.init(pfad: s.von, grund: errno == EEXIST ? .nameVorhanden : .fehler)); rest.append(s) }
            }
        }
        var neu = p
        if rest.isEmpty { neu.rueckgaengigAm = Date() } else { neu.schritte = rest }
        try? speicher.speichern(neu)
        return b
    }
}
