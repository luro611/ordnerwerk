import Foundation
import Darwin

/// Baustein „Umbenennen“: viele Dateien nach Regeln umbenennen, mit Vorschau, Bestätigung und Rückgängig.
/// Überschreibt nie (`renamex_np` mit `RENAME_EXCL`), ändert nur Namen, nie Inhalt, und nur innerhalb eines Ordners.
enum Umbenennen {
    // MARK: Regeln

    enum Schreibweise: String, CaseIterable, Sendable { case klein, gross, wortanfang, satzanfang }
    enum DatumQuelle: String, CaseIterable, Sendable { case geaendert, erstellt }
    enum DatumFormat: String, CaseIterable, Sendable {
        case jahrMonatTag, kompakt, mitUhrzeit
        var muster: String {
            switch self {
            case .jahrMonatTag: "yyyy-MM-dd"
            case .kompakt: "yyyyMMdd"
            case .mitUhrzeit: "yyyy-MM-dd HH.mm.ss"
            }
        }
    }

    /// Eine Regel; die Felder gelten je nach `art`. Flach gehalten, damit die Oberfläche sie direkt binden kann.
    struct Regel: Identifiable, Equatable, Sendable {
        enum Art: String, CaseIterable, Sendable { case ersetzen, schreibweise, nummer, datum, text, leerzeichen }
        var id = UUID()
        var art: Art = .ersetzen
        // ersetzen
        var suche = ""
        var durch = ""
        var gleichGrossKlein = false      // true: Groß-/Kleinschreibung beachten
        // schreibweise
        var schreibweise: Schreibweise = .klein
        // nummer
        var start = 1
        var schritt = 1
        var stellen = 3
        // nummer und datum
        var trenner = "_"
        var vorn = false
        // datum
        var datumQuelle: DatumQuelle = .geaendert
        var datumFormat: DatumFormat = .jahrMonatTag
        // text
        var textVorn = ""
        var textHinten = ""
        // leerzeichen
        var ersatz = "_"
    }

    struct Optionen: Equatable, Sendable {
        var unterordner = false
        var versteckte = false
        /// Kommagetrennte Endungen („jpg, png“); leer heißt alle Dateien.
        var nurEndungen = ""
        /// Die Endung mit umbenennen? Standard nein: sie bleibt, wie sie ist.
        var mitEndung = false
        var regeln: [Regel] = []

        var endungsFilter: Set<String> {
            Set(nurEndungen.split(whereSeparator: { $0 == "," || $0 == " " || $0 == ";" })
                .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased() }.filter { !$0.isEmpty })
        }
    }

    // MARK: Einlesen

    struct Eintrag: Sendable, Equatable {
        let ordner: String
        let name: String
        let groesse: Int64
        let geaendertNs: Int64
        let erstelltNs: Int64
        var pfad: String { ordner + "/" + name }
    }

    struct Einlesung: Sendable, Equatable {
        var eintraege: [Eintrag] = []
        /// Je Ordner die Namen (normalisiert) von allem, was nicht umbenannt wird; ein neuer Name darf sie nicht treffen.
        var fremdeNamen: [String: Set<String>] = [:]
    }

    enum Fehler: Error, Equatable { case ordnerUngueltig, ohneBestaetigung }

    /// Liest die Dateien ein (verändert nichts). Läuft synchron, im Hintergrund aufrufen.
    static func einlesen(wurzel: URL, optionen: Optionen, abbruch: () -> Bool = { Task.isCancelled }) throws -> Einlesung {
        let w = echterPfad(wurzel)
        guard w != "/", DateiStat.lese(w)?.art == .ordner else { throw Fehler.ordnerUngueltig }
        let filter = optionen.endungsFilter
        var e = Einlesung()
        var stapel = [w]
        while let ordner = stapel.popLast() {
            if abbruch() { throw CancellationError() }
            guard let namen = try? FileManager.default.contentsOfDirectory(atPath: ordner) else { continue }
            var fremde = Set<String>()
            for n in namen.sorted() {
                let pfad = ordner + "/" + n
                var st = stat()
                guard lstat(pfad, &st) == 0 else { continue }
                let art = st.st_mode & S_IFMT
                if art == S_IFDIR {
                    fremde.insert(Zusammenfuehren.namensSchluessel(n))
                    if optionen.unterordner, !n.hasPrefix(".") || optionen.versteckte,
                       (try? URL(fileURLWithPath: pfad).resourceValues(forKeys: [.isPackageKey]).isPackage) != true {
                        stapel.append(pfad)
                    }
                    continue
                }
                let versteckt = n.hasPrefix(".")
                let endung = (n as NSString).pathExtension.lowercased()
                guard art == S_IFREG, !(versteckt && !optionen.versteckte), n != ".DS_Store",
                      filter.isEmpty || filter.contains(endung) else {
                    fremde.insert(Zusammenfuehren.namensSchluessel(n)); continue
                }
                let ns = Int64(st.st_mtimespec.tv_sec) * 1_000_000_000 + Int64(st.st_mtimespec.tv_nsec)
                let bs = Int64(st.st_birthtimespec.tv_sec) * 1_000_000_000 + Int64(st.st_birthtimespec.tv_nsec)
                e.eintraege.append(Eintrag(ordner: ordner, name: n, groesse: Int64(st.st_size), geaendertNs: ns, erstelltNs: bs))
            }
            e.fremdeNamen[ordner] = fremde
        }
        e.eintraege.sort { a, b in
            a.ordner != b.ordner ? a.ordner < b.ordner : a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
        return e
    }

    // MARK: Vorschau

    enum Konflikt: String, Sendable, Equatable { case leer, zeichen, zuLang, punkt, doppelt, vorhanden }
    enum Status: Sendable, Equatable { case gleich, neu, konflikt(Konflikt) }

    struct Zeile: Sendable, Equatable, Identifiable {
        var id: String { eintrag.pfad }
        let eintrag: Eintrag
        let neuerName: String
        let status: Status
        var geaendert: Bool { neuerName != eintrag.name }
    }

    struct Vorschau: Sendable, Equatable {
        let wurzel: String
        let zeilen: [Zeile]
        var aenderungen: [Zeile] { zeilen.filter { $0.status == .neu } }
        var konflikte: [Zeile] { zeilen.filter { if case .konflikt = $0.status { true } else { false } } }

        /// Ohne Bestätigung wird nichts umbenannt. Sie entsteht nur, wenn kein Konflikt offen ist und die Anzahl,
        /// die der Nutzer sah, zur Vorschau passt.
        struct Bestaetigung: Sendable { fileprivate init() {} }
        func bestaetigen(angezeigteAnzahl: Int) -> Bestaetigung? {
            let n = aenderungen.count
            guard n > 0, konflikte.isEmpty, angezeigteAnzahl == n else { return nil }
            return Bestaetigung()
        }
    }

    /// Rechnet die neuen Namen aus. Rein rechnerisch, verändert nichts.
    static func vorschau(wurzel: String, _ einlesung: Einlesung, optionen: Optionen) -> Vorschau {
        var neueNamen: [String] = []
        neueNamen.reserveCapacity(einlesung.eintraege.count)
        var zaehler = 0
        for e in einlesung.eintraege {
            neueNamen.append(neuerName(e, index: zaehler, optionen: optionen))
            zaehler += 1
        }
        // Wer trägt am Ende welchen Namen? (alle Kandidaten, auch unveränderte)
        var gruppen: [String: Int] = [:]
        for (i, e) in einlesung.eintraege.enumerated() {
            gruppen[e.ordner + "\u{0}" + Zusammenfuehren.namensSchluessel(neueNamen[i]), default: 0] += 1
        }
        var zeilen: [Zeile] = []
        zeilen.reserveCapacity(einlesung.eintraege.count)
        for (i, e) in einlesung.eintraege.enumerated() {
            let neu = neueNamen[i]
            guard neu != e.name else { zeilen.append(Zeile(eintrag: e, neuerName: neu, status: .gleich)); continue }
            let schluessel = Zusammenfuehren.namensSchluessel(neu)
            let status: Status
            if neu.isEmpty || neu == "." || neu == ".." { status = .konflikt(.leer) }
            else if neu.contains("/") || neu.contains("\u{0}") { status = .konflikt(.zeichen) }
            else if neu.utf8.count > 255 { status = .konflikt(.zuLang) }
            else if neu.hasPrefix(".") && !e.name.hasPrefix(".") { status = .konflikt(.punkt) }
            else if (gruppen[e.ordner + "\u{0}" + schluessel] ?? 0) > 1 { status = .konflikt(.doppelt) }
            else if einlesung.fremdeNamen[e.ordner]?.contains(schluessel) == true { status = .konflikt(.vorhanden) }
            else { status = .neu }
            zeilen.append(Zeile(eintrag: e, neuerName: neu, status: status))
        }
        return Vorschau(wurzel: wurzel, zeilen: zeilen)
    }

    /// Wendet alle Regeln der Reihe nach an. Ohne `mitEndung` bleibt die Endung unberührt.
    static func neuerName(_ e: Eintrag, index: Int, optionen: Optionen) -> String {
        let ns = e.name as NSString
        let endung = ns.pathExtension
        // „.bashrc“ hat keine Endung; „a.“ auch nicht.
        let hatEndung = !endung.isEmpty && !optionen.mitEndung
        var basis = hatEndung ? ns.deletingPathExtension : e.name
        for r in optionen.regeln { basis = anwenden(r, auf: basis, e, index: index) }
        return hatEndung ? basis + "." + endung : basis
    }

    static func anwenden(_ r: Regel, auf s: String, _ e: Eintrag, index: Int) -> String {
        switch r.art {
        case .ersetzen:
            guard !r.suche.isEmpty else { return s }
            return s.replacingOccurrences(of: r.suche, with: r.durch,
                                          options: r.gleichGrossKlein ? [] : [.caseInsensitive])
        case .schreibweise:
            switch r.schreibweise {
            case .klein: return s.lowercased()
            case .gross: return s.uppercased()
            case .wortanfang: return s.capitalized
            case .satzanfang: return s.prefix(1).uppercased() + s.dropFirst().lowercased()
            }
        case .nummer:
            // &* und &+: übergroße Eingaben dürfen nie zum Absturz führen; „ld“, weil Int 64 Bit breit ist.
            let n = r.start &+ r.schritt &* index
            let zahl = String(format: "%0\(max(1, min(r.stellen, 12)))ld", n)
            return r.vorn ? zahl + r.trenner + s : s + r.trenner + zahl
        case .datum:
            let ns = r.datumQuelle == .geaendert ? e.geaendertNs : e.erstelltNs
            let d = Date(timeIntervalSince1970: Double(ns) / 1_000_000_000)
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = r.datumFormat.muster
            let text = f.string(from: d)
            return r.vorn ? text + r.trenner + s : s + r.trenner + text
        case .text:
            return r.textVorn + s + r.textHinten
        case .leerzeichen:
            return s.replacingOccurrences(of: " ", with: r.ersatz)
        }
    }

    // MARK: Protokoll

    struct Schritt: Codable, Sendable, Equatable {
        let von: String
        let nach: String
        let groesse: Int64
        let geaendertNs: Int64
    }

    struct Protokoll: Codable, Sendable, Equatable, Identifiable {
        var id: UUID
        var datum: Date
        var wurzel: String
        var schritte: [Schritt]
        var rueckgaengigAm: Date?
    }

    struct ProtokollSpeicher: Sendable {
        let ordner: URL
        static var standard: ProtokollSpeicher {
            ProtokollSpeicher(ordner: AppOrdner.basis.appendingPathComponent("Umbenennen", isDirectory: true))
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

    enum Grund: String, Sendable, Equatable { case fehlt, geaendert, nameVorhanden, fehler }
    struct Uebersprungen: Sendable, Equatable { let pfad: String; let grund: Grund }

    struct Bericht: Sendable, Equatable {
        var protokoll: Protokoll
        var umbenannt: Int { protokoll.schritte.count }
        var uebersprungen: [Uebersprungen] = []
    }

    /// Benennt um, ohne je zu überschreiben. Ist ein Zielname noch von einer anderen Datei des Laufs belegt, wird erst
    /// diese weiterbewegt; bei einem Kreis (a↔b) und bei reiner Groß-/Kleinschreibung geht eine Datei über einen
    /// Zwischennamen. Gibt zurück, was gelang und was übersprungen wurde.
    static func umbenennenBatch(_ schritte: [Schritt], abbruch: () -> Bool = { false }) -> (fertig: [Schritt], uebersprungen: [Uebersprungen]) {
        var offen: [(s: Schritt, quelle: String)] = []
        var uebersprungen: [Uebersprungen] = []
        for s in schritte {
            guard let q = DateiStat.lese(s.von) else { uebersprungen.append(.init(pfad: s.von, grund: .fehlt)); continue }
            guard q.art == .datei, q.groesse == s.groesse, q.geaendertNs == s.geaendertNs else {
                uebersprungen.append(.init(pfad: s.von, grund: .geaendert)); continue
            }
            offen.append((s, s.von))
        }
        var fertig: [Schritt] = []
        func exklusiv(_ von: String, _ nach: String) -> Int32 { renamex_np(von, nach, UInt32(RENAME_EXCL)) == 0 ? 0 : errno }
        while !offen.isEmpty, !abbruch() {
            var vorangekommen = false
            var rest: [(s: Schritt, quelle: String)] = []
            for o in offen {
                if abbruch() { rest.append(o); continue }
                let fehler = DateiStat.lese(o.s.nach) == nil ? exklusiv(o.quelle, o.s.nach) : EEXIST
                switch fehler {
                case 0: fertig.append(o.s); vorangekommen = true
                case EEXIST: rest.append(o)
                default: uebersprungen.append(.init(pfad: o.s.von, grund: .fehler)); vorangekommen = true
                }
            }
            offen = rest
            if !vorangekommen, !offen.isEmpty, !abbruch() {
                // Stillstand: Kreis oder Groß-/Kleinschreibung. Die erste Datei geht über einen Zwischennamen.
                let o = offen.removeFirst()
                // Schon einmal über einen Zwischennamen gegangen und das Ziel ist immer noch belegt: aufgeben und zurück.
                if o.quelle != o.s.von {
                    if exklusiv(o.quelle, o.s.von) != 0 { uebersprungen.append(.init(pfad: o.quelle, grund: .fehler)) }
                    else { uebersprungen.append(.init(pfad: o.s.von, grund: .nameVorhanden)) }
                    continue
                }
                let eltern = (o.quelle as NSString).deletingLastPathComponent
                let tmp = eltern + "/.ordnerwerk-" + UUID().uuidString
                if exklusiv(o.quelle, tmp) == 0 { offen.append((o.s, tmp)) }
                else { uebersprungen.append(.init(pfad: o.s.von, grund: .fehler)) }
            }
        }
        // Unterbrochen: Zwischennamen zurücknehmen, damit nichts unter einem fremden Namen liegen bleibt.
        for o in offen {
            if o.quelle != o.s.von, exklusiv(o.quelle, o.s.von) != 0 { uebersprungen.append(.init(pfad: o.quelle, grund: .fehler)) }
            else { uebersprungen.append(.init(pfad: o.s.von, grund: .nameVorhanden)) }
        }
        return (fertig, uebersprungen)
    }

    static func ausfuehren(_ v: Vorschau, bestaetigung: Vorschau.Bestaetigung, speicher: ProtokollSpeicher,
                           abbruch: () -> Bool = { false }) -> Bericht {
        let schritte = v.aenderungen.map {
            Schritt(von: $0.eintrag.pfad, nach: $0.eintrag.ordner + "/" + $0.neuerName,
                    groesse: $0.eintrag.groesse, geaendertNs: $0.eintrag.geaendertNs)
        }
        let r = umbenennenBatch(schritte, abbruch: abbruch)
        let p = Protokoll(id: UUID(), datum: Date(), wurzel: v.wurzel, schritte: r.fertig, rueckgaengigAm: nil)
        if !r.fertig.isEmpty { try? speicher.speichern(p) }
        return Bericht(protokoll: p, uebersprungen: r.uebersprungen)
    }

    // MARK: Rückgängig

    struct RueckgaengigBericht: Sendable, Equatable {
        var zurueck = 0
        var uebersprungen: [Uebersprungen] = []
    }

    /// Benennt zurück, soweit die Dateien noch unter dem neuen Namen liegen und unverändert sind.
    /// Was nicht ging, bleibt im Protokoll, damit „Rückgängig“ später noch einmal geht.
    static func rueckgaengig(_ p: Protokoll, speicher: ProtokollSpeicher) -> RueckgaengigBericht {
        var b = RueckgaengigBericht()
        guard p.rueckgaengigAm == nil else { return b }
        let umgekehrt = p.schritte.map { Schritt(von: $0.nach, nach: $0.von, groesse: $0.groesse, geaendertNs: $0.geaendertNs) }
        let r = umbenennenBatch(umgekehrt)
        b.zurueck = r.fertig.count
        b.uebersprungen = r.uebersprungen
        // Wiederholbar bleibt alles, was nicht zurückbenannt wurde und nicht „fehlt“ oder „geändert“ ist
        // (auch ein Schritt, dessen Datei nach einem Fehler unter einem Zwischennamen liegt, geht nicht verloren).
        let fertigNach = Set(r.fertig.map(\.von))
        let aufgegeben = Set(r.uebersprungen.filter { $0.grund == .fehlt || $0.grund == .geaendert }.map(\.pfad))
        let rest = p.schritte.filter { !fertigNach.contains($0.nach) && !aufgegeben.contains($0.nach) }
        var neu = p
        if rest.isEmpty { neu.rueckgaengigAm = Date() }
        else { neu.schritte = rest }
        try? speicher.speichern(neu)
        return b
    }
}
