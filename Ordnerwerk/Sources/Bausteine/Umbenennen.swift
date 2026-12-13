import Foundation
import Darwin

/// Baustein „Umbenennen“: viele Dateien nach Regeln umbenennen, mit Vorschau, Bestätigung und Rückgängig.
/// Überschreibt nie (`renamex_np` mit `RENAME_EXCL`), ändert nur Namen, nie Inhalt, und nur innerhalb eines Ordners.
enum Umbenennen {
    // MARK: Regeln

    enum Schreibweise: String, CaseIterable, Codable, Sendable { case klein, gross, wortanfang, satzanfang }
    enum DatumQuelle: String, CaseIterable, Codable, Sendable { case geaendert, erstellt }
    enum DatumFormat: String, CaseIterable, Codable, Sendable {
        case jahrMonatTag, kompakt, mitUhrzeit
        var muster: String {
            switch self {
            case .jahrMonatTag: "yyyy-MM-dd"
            case .kompakt: "yyyyMMdd"
            case .mitUhrzeit: "yyyy-MM-dd HH.mm.ss"
            }
        }
    }

    /// Ein Teil der Regel „Neuer Name“. Die Felder gelten je nach `art`.
    struct Baustein: Identifiable, Equatable, Codable, Sendable {
        enum Art: String, CaseIterable, Codable, Sendable { case text, zaehler, alteNummer, ordner, datum, alterName, serie }
        var id = UUID()
        var art: Art = .text
        var text = ""
        // zaehler
        var stellen = 3
        var start = 1
        var jeOrdner = false
        // alteNummer: 0 heißt „wie bisher“
        var nummerStellen = 0
        // ordner: womit Leerzeichen und Punkte ersetzt werden; leer heißt „so lassen“
        var leerErsatz = "_"
        var punktErsatz = "-"
        // datum
        var datumQuelle: DatumQuelle = .geaendert
        var datumFormat: DatumFormat = .jahrMonatTag

        init(_ art: Art = .text, text: String = "") { self.art = art; self.text = text }
    }

    /// Ein Nummernbereich mit Namen, z. B. 1–157 = „Serie1“. Jede Serie zählt neu.
    struct Serie: Identifiable, Equatable, Codable, Sendable {
        var id = UUID()
        var von = 1
        var bis = 100
        var name = ""
    }

    /// Eine Regel; die Felder gelten je nach `art`. Flach gehalten, damit die Oberfläche sie direkt binden kann.
    struct Regel: Identifiable, Equatable, Codable, Sendable {
        enum Art: String, CaseIterable, Codable, Sendable { case nameUndNummer, neuerName, nummerAendern, ersetzen, schreibweise, nummer, datum, text, leerzeichen }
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
        // nameUndNummer (nutzt außerdem `start`, `stellen`, `trenner`); eigenes Feld, damit beim Wechsel der Regelart
        // nicht der Ersatztext von „Suchen und ersetzen“ zum Namen wird.
        var neuerNameText: String?
        /// `true`: die vorhandene Nummer übernehmen statt neu zu zählen. Optional, damit alte Vorlagen lesbar bleiben.
        var alteNummer: Bool?
        // neuerName
        var bausteine: [Baustein] = []
        var serien: [Serie] = []

        /// Die erste Serie, in deren Bereich die Nummer liegt.
        func serie(fuer nummer: Int?) -> String? {
            guard let n = nummer else { return nil }
            return serien.first { min($0.von, $0.bis) <= n && n <= max($0.von, $0.bis) }?.name
        }
        /// „Neuer Name + Nummer“ mit der alten Nummer; ohne neuen Namen tut die Regel nichts.
        var behaeltNummer: Bool { art == .nameUndNummer && alteNummer == true && !(neuerNameText ?? "").isEmpty }
        var brauchtSerie: Bool { art == .neuerName && bausteine.contains { $0.art == .serie } }
    }

    struct Optionen: Equatable, Sendable {
        var unterordner = false
        var versteckte = false
        /// Kommagetrennte Endungen („jpg, png“); leer heißt alle Dateien.
        var nurEndungen = ""
        /// Die Endung mit umbenennen? Standard nein: sie bleibt, wie sie ist.
        var mitEndung = false
        var regeln: [Regel] = []
        /// Nur Dateien, deren Nummer im Namen in diesem Bereich liegt (beide Grenzen freiwillig).
        var nummerVon: Int?
        var nummerBis: Int?
        /// In der Vorschau abgewählte Dateien (Pfade). Sie bleiben unberührt.
        var abgewaehlt: Set<String> = []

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
        /// Begleitdateien (`.xmp`), die mit umbenannt werden.
        var begleiter: [Begleiter] = []
        var pfad: String { ordner + "/" + name }
    }

    struct Begleiter: Sendable, Equatable {
        let name: String
        let groesse: Int64
        let geaendertNs: Int64
    }

    /// RAW-Endungen: Eine Begleitdatei „Bild.xmp“ gehört bei RAW+JPEG zur RAW-Datei.
    static let rawEndungen: Set<String> = ["nef", "nrw", "cr2", "cr3", "crw", "arw", "srf", "sr2", "dng", "raf", "orf", "rw2", "pef", "srw", "3fr", "iiq", "x3f"]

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
            var kandidaten: [Eintrag] = []
            /// Alle normalen Dateien des Ordners (auch gefilterte), für die Zuordnung der Begleitdateien.
            var dateien: [String: (name: String, groesse: Int64, ns: Int64)] = [:]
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
                let ns = Int64(st.st_mtimespec.tv_sec) * 1_000_000_000 + Int64(st.st_mtimespec.tv_nsec)
                if art == S_IFREG { dateien[Zusammenfuehren.namensSchluessel(n)] = (n, Int64(st.st_size), ns) }
                let versteckt = n.hasPrefix(".")
                let endung = (n as NSString).pathExtension.lowercased()
                guard art == S_IFREG, !(versteckt && !optionen.versteckte), n != ".DS_Store",
                      filter.isEmpty || filter.contains(endung) else {
                    fremde.insert(Zusammenfuehren.namensSchluessel(n)); continue
                }
                let bs = Int64(st.st_birthtimespec.tv_sec) * 1_000_000_000 + Int64(st.st_birthtimespec.tv_nsec)
                kandidaten.append(Eintrag(ordner: ordner, name: n, groesse: Int64(st.st_size), geaendertNs: ns, erstelltNs: bs))
            }
            begleiterZuordnen(&kandidaten, fremde: &fremde, dateien: dateien)
            e.eintraege += kandidaten
            e.fremdeNamen[ordner] = fremde
        }
        e.eintraege.sort { a, b in
            a.ordner != b.ordner ? a.ordner < b.ordner : a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
        return e
    }

    /// Hängt `Bild.xmp` und `Bild.nef.xmp` an ihre Datei. Sie sind dann keine eigenen Kandidaten mehr.
    /// Ist die Hauptdatei da, aber nicht ausgewählt (Endungsfilter), bleibt die Begleitdatei unberührt.
    private static func begleiterZuordnen(_ kandidaten: inout [Eintrag], fremde: inout Set<String>,
                                          dateien: [String: (name: String, groesse: Int64, ns: Int64)]) {
        let xmp = dateien.keys.filter { ($0 as NSString).pathExtension == "xmp" }.sorted()
        guard !xmp.isEmpty else { return }
        func rang(_ name: String) -> Int { rawEndungen.contains((name as NSString).pathExtension.lowercased()) ? 0 : 1 }
        // Stamm (Name ohne Endung) → Schlüssel der Hauptdateien, RAW zuerst.
        var nachStamm: [String: [String]] = [:]
        for (k, d) in dateien where (k as NSString).pathExtension != "xmp" {
            nachStamm[(k as NSString).deletingPathExtension, default: []].append(d.name)
        }
        var platz: [String: Int] = [:]
        for (i, e) in kandidaten.enumerated() { platz[Zusammenfuehren.namensSchluessel(e.name)] = i }
        var vergeben = Set<String>()
        for k in xmp {
            let stamm = (k as NSString).deletingPathExtension
            let haupt: String?
            if dateien[stamm] != nil, (stamm as NSString).pathExtension != "xmp" { haupt = stamm }
            else {
                haupt = nachStamm[stamm]?.sorted { (rang($0), $0) < (rang($1), $1) }.first.map(Zusammenfuehren.namensSchluessel)
            }
            guard let haupt, let d = dateien[k] else { continue }
            if let i = platz[haupt] { kandidaten[i].begleiter.append(Begleiter(name: d.name, groesse: d.groesse, geaendertNs: d.ns)) }
            vergeben.insert(k)
            fremde.remove(k)
            if platz[haupt] == nil { fremde.insert(k) }
        }
        kandidaten.removeAll { vergeben.contains(Zusammenfuehren.namensSchluessel($0.name)) }
    }

    /// Neuer Name einer Begleitdatei zum neuen Namen der Hauptdatei.
    static func begleiterName(_ begleiter: String, haupt: String, neu: String) -> String {
        let endung = (begleiter as NSString).pathExtension
        let stamm = (begleiter as NSString).deletingPathExtension
        let mitEndung = Zusammenfuehren.namensSchluessel(stamm) == Zusammenfuehren.namensSchluessel(haupt)
        return (mitEndung ? neu : (neu as NSString).deletingPathExtension) + "." + endung
    }

    /// Die letzte Ziffernfolge im Namen ohne Endung („MarjanvanGessel00001-vi.tif“ → „00001“).
    static func ziffern(_ name: String) -> String? {
        let basis = (name as NSString).deletingPathExtension
        var letzte = "", laufend = ""
        for c in basis {
            if c.isASCII, c.isNumber { laufend.append(c) }
            else if !laufend.isEmpty { letzte = laufend; laufend = "" }
        }
        if !laufend.isEmpty { letzte = laufend }
        return letzte.isEmpty ? nil : letzte
    }
    static func nummer(_ name: String) -> Int? { ziffern(name).flatMap { Int($0) } }

    // MARK: Vorschau

    enum Konflikt: String, Sendable, Equatable { case leer, zeichen, zuLang, punkt, doppelt, vorhanden }
    /// Warum eine Datei nicht mitmacht.
    enum Ausschluss: String, Sendable, Equatable { case abgewaehlt, bereich, ohneSerie, ohneNummer }
    enum Status: Sendable, Equatable { case gleich, neu, konflikt(Konflikt), aus(Ausschluss) }

    struct Zeile: Sendable, Equatable, Identifiable {
        var id: String { eintrag.pfad }
        let eintrag: Eintrag
        let neuerName: String
        let status: Status
        var geaendert: Bool { neuerName != eintrag.name }
        /// Alte und neue Namen der Begleitdateien.
        var begleiter: [(alt: Begleiter, neu: String)] {
            eintrag.begleiter.map { ($0, geaendert ? Umbenennen.begleiterName($0.name, haupt: eintrag.name, neu: neuerName) : $0.name) }
        }
    }

    struct Vorschau: Sendable, Equatable {
        let wurzel: String
        let zeilen: [Zeile]
        var aenderungen: [Zeile] { zeilen.filter { $0.status == .neu } }
        var konflikte: [Zeile] { zeilen.filter { if case .konflikt = $0.status { true } else { false } } }
        var ausgeschlossen: [Zeile] { zeilen.filter { if case .aus = $0.status { true } else { false } } }
        /// Begleitdateien, die mit umbenannt werden.
        var anzahlBegleiter: Int { aenderungen.reduce(0) { $0 + $1.eintrag.begleiter.count } }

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
        let ausschluss = einlesung.eintraege.map { ausgeschlossen($0, optionen: optionen) }
        var neueNamen: [String] = []
        neueNamen.reserveCapacity(einlesung.eintraege.count)
        var index = 0
        var zaehler = Zaehler()
        for (i, e) in einlesung.eintraege.enumerated() {
            guard ausschluss[i] == nil else { neueNamen.append(e.name); continue }
            neueNamen.append(neuerName(e, index: index, optionen: optionen, zaehler: &zaehler))
            index += 1
        }
        // Wer trägt am Ende welchen Namen? (alle Kandidaten samt Begleitdateien, auch unveränderte)
        var gruppen: [String: Int] = [:]
        func schluessel(_ ordner: String, _ name: String) -> String { ordner + "\u{0}" + Zusammenfuehren.namensSchluessel(name) }
        var belegt = einlesung.fremdeNamen
        for (i, e) in einlesung.eintraege.enumerated() {
            let z = Zeile(eintrag: e, neuerName: neueNamen[i], status: .gleich)
            if ausschluss[i] != nil {
                // Unberührte Dateien belegen ihren Namen.
                for n in [e.name] + e.begleiter.map(\.name) { belegt[e.ordner, default: []].insert(Zusammenfuehren.namensSchluessel(n)) }
            } else {
                for n in [z.neuerName] + z.begleiter.map(\.neu) { gruppen[schluessel(e.ordner, n), default: 0] += 1 }
            }
        }
        // Wer wegen eines Konflikts nicht umbenannt wird, behält seinen Namen: Der ist dann auch belegt.
        // Deshalb wiederholen, bis kein neuer Konflikt mehr dazukommt.
        var status = [Status](repeating: .gleich, count: einlesung.eintraege.count)
        var neuerKonflikt = true
        while neuerKonflikt {
            neuerKonflikt = false
            for (i, e) in einlesung.eintraege.enumerated() {
                if case .konflikt = status[i] { continue }
                let neu = neueNamen[i]
                if let a = ausschluss[i] { status[i] = .aus(a); continue }
                guard neu != e.name else { status[i] = .gleich; continue }
                let namen = [neu] + Zeile(eintrag: e, neuerName: neu, status: .neu).begleiter.map(\.neu)
                if neu.isEmpty || neu == "." || neu == ".." { status[i] = .konflikt(.leer) }
                else if neu.contains("/") || neu.contains("\u{0}") { status[i] = .konflikt(.zeichen) }
                else if namen.contains(where: { $0.utf8.count > 255 }) { status[i] = .konflikt(.zuLang) }
                else if neu.hasPrefix(".") && !e.name.hasPrefix(".") { status[i] = .konflikt(.punkt) }
                else if namen.contains(where: { (gruppen[schluessel(e.ordner, $0)] ?? 0) > 1 }) { status[i] = .konflikt(.doppelt) }
                else if namen.contains(where: { belegt[e.ordner]?.contains(Zusammenfuehren.namensSchluessel($0)) == true }) {
                    status[i] = .konflikt(.vorhanden)
                }
                else { status[i] = .neu }
                if case .konflikt = status[i] {
                    neuerKonflikt = true
                    for n in [e.name] + e.begleiter.map(\.name) { belegt[e.ordner, default: []].insert(Zusammenfuehren.namensSchluessel(n)) }
                }
            }
        }
        let zeilen = einlesung.eintraege.enumerated().map { Zeile(eintrag: $0.element, neuerName: neueNamen[$0.offset], status: status[$0.offset]) }
        return Vorschau(wurzel: wurzel, zeilen: zeilen)
    }

    static func ausgeschlossen(_ e: Eintrag, optionen o: Optionen) -> Ausschluss? {
        let n = nummer(e.name)
        if o.nummerVon != nil || o.nummerBis != nil {
            guard let n, n >= (o.nummerVon ?? Int.min), n <= (o.nummerBis ?? Int.max) else { return .bereich }
        }
        if o.abgewaehlt.contains(e.pfad) { return .abgewaehlt }
        if o.regeln.contains(where: { $0.art == .nummerAendern || $0.behaeltNummer }), ziffern(e.name) == nil { return .ohneNummer }
        if o.regeln.contains(where: { $0.brauchtSerie && $0.serie(fuer: n) == nil }) { return .ohneSerie }
        return nil
    }

    /// Zähler der Regel „Neuer Name“: je Zählerbaustein (und Serie, wahlweise Ordner) eine eigene Folge.
    /// Dateien mit gleichem Namen und anderer Endung (RAW + JPEG) bekommen dieselbe Zahl.
    struct Zaehler {
        var naechste: [String: Int] = [:]
        var vergeben: [String: Int] = [:]

        mutating func wert(folge: String, stamm: String) -> Int {
            let k = folge + "\u{0}" + stamm
            if let w = vergeben[k] { return w }
            let w = naechste[folge] ?? 0
            naechste[folge] = w &+ 1
            vergeben[k] = w
            return w
        }
    }

    /// Wendet alle Regeln der Reihe nach an. Ohne `mitEndung` bleibt die Endung unberührt.
    static func neuerName(_ e: Eintrag, index: Int, optionen: Optionen) -> String {
        var z = Zaehler()
        return neuerName(e, index: index, optionen: optionen, zaehler: &z)
    }

    static func neuerName(_ e: Eintrag, index: Int, optionen: Optionen, zaehler: inout Zaehler) -> String {
        let ns = e.name as NSString
        let endung = ns.pathExtension
        // „.bashrc“ hat keine Endung; „a.“ auch nicht.
        let hatEndung = !endung.isEmpty && !optionen.mitEndung
        var basis = hatEndung ? ns.deletingPathExtension : e.name
        for r in optionen.regeln {
            if r.art == .nameUndNummer {
                basis = nameMitNummer(r, in: basis, e, mitEndung: optionen.mitEndung, zaehler: &zaehler)
            } else if r.art == .nummerAendern {
                basis = nummerErsetzen(r, in: basis, e, mitEndung: optionen.mitEndung, zaehler: &zaehler)
            } else if r.art == .neuerName {
                // Ohne Bausteine ändert die Regel nichts.
                if !r.bausteine.isEmpty { basis = zusammensetzen(r, alterName: basis, e, zaehler: &zaehler) }
            } else {
                basis = anwenden(r, auf: basis, e, index: index)
            }
        }
        return hatEndung ? basis + "." + endung : basis
    }

    /// Ersetzt den ganzen Namen durch den neuen und hängt eine Nummer an: neu gezählt (je Ordner ohne Lücken,
    /// RAW und JPEG gleich) oder die vorhandene. `stellen` 0 heißt bei der vorhandenen: wie bisher.
    private static func nameMitNummer(_ r: Regel, in basis: String, _ e: Eintrag, mitEndung: Bool, zaehler: inout Zaehler) -> String {
        guard let name = r.neuerNameText, !name.isEmpty else { return basis }
        var endung = mitEndung ? (basis as NSString).pathExtension : ""
        // „backup.tar.gz“: Das „.tar“ gehört zur Endung.
        if ["gz", "bz2", "xz", "zst"].contains((e.name as NSString).pathExtension.lowercased()) {
            let stamm = endung.isEmpty ? basis : (basis as NSString).deletingPathExtension
            let innen = (stamm as NSString).pathExtension
            if innen.lowercased() == "tar" { endung = endung.isEmpty ? innen : innen + "." + endung }
        }
        let zahl: String
        if r.alteNummer == true {
            guard let z = ziffern(e.name) else { return basis }
            if r.stellen > 0 {
                let kurz = z.drop { $0 == "0" }
                let ohne = kurz.isEmpty ? "0" : String(kurz)
                zahl = String(repeating: "0", count: max(0, min(r.stellen, 12) - ohne.count)) + ohne
            } else { zahl = z }
        } else {
            let stamm = e.ordner + "/" + Zusammenfuehren.namensSchluessel((e.name as NSString).deletingPathExtension)
            let n = r.start &+ zaehler.wert(folge: r.id.uuidString + "\u{0}" + e.ordner, stamm: stamm)
            zahl = String(format: "%0\(max(1, min(r.stellen, 12)))ld", n)
        }
        let neu = name + r.trenner + zahl
        return endung.isEmpty ? neu : neu + "." + endung
    }

    /// Ersetzt nur die letzte Zahl im Namen. Gezählt wird je Ordner fortlaufend (Lücken werden geschlossen);
    /// `stellen` 0 heißt: so breit wie die alte Zahl.
    private static func nummerErsetzen(_ r: Regel, in basis: String, _ e: Eintrag, mitEndung: Bool, zaehler: inout Zaehler) -> String {
        // Mit „Endung mit ändern“ steht die Endung in `basis`; die „3“ aus „.mp3“ ist keine Nummer.
        let endung = mitEndung ? (basis as NSString).pathExtension : ""
        let stamm = endung.isEmpty ? basis : (basis as NSString).deletingPathExtension
        func ziffer(_ c: Character) -> Bool { c.isASCII && c.isNumber }
        guard let letzte = stamm.lastIndex(where: ziffer) else { return basis }
        var anfang = letzte
        while anfang > stamm.startIndex, ziffer(stamm[stamm.index(before: anfang)]) { anfang = stamm.index(before: anfang) }
        let alt = stamm[anfang...letzte]
        let schluessel = e.ordner + "/" + Zusammenfuehren.namensSchluessel((e.name as NSString).deletingPathExtension)
        let n = r.start &+ zaehler.wert(folge: r.id.uuidString + "\u{0}" + e.ordner, stamm: schluessel)
        let breite = r.stellen > 0 ? min(r.stellen, 12) : min(alt.count, 40)
        let neu = stamm[..<anfang] + String(format: "%0\(max(1, breite))ld", n) + stamm[stamm.index(after: letzte)...]
        return endung.isEmpty ? String(neu) : neu + "." + endung
    }

    private static func zusammensetzen(_ r: Regel, alterName: String, _ e: Eintrag, zaehler: inout Zaehler) -> String {
        let serie = r.serie(fuer: nummer(e.name))
        let stamm = e.ordner + "/" + Zusammenfuehren.namensSchluessel((e.name as NSString).deletingPathExtension)
        return r.bausteine.map { b -> String in
            switch b.art {
            case .text: return b.text
            case .serie: return serie ?? ""
            case .alterName: return alterName
            case .ordner:
                var n = (e.ordner as NSString).lastPathComponent
                if !b.punktErsatz.isEmpty { n = n.replacingOccurrences(of: ".", with: b.punktErsatz) }
                if !b.leerErsatz.isEmpty { n = n.replacingOccurrences(of: " ", with: b.leerErsatz) }
                return n
            case .datum:
                return datumText(e, b.datumQuelle, b.datumFormat)
            case .alteNummer:
                guard let z = ziffern(e.name) else { return "" }
                guard b.nummerStellen > 0 else { return z }
                let kurz = z.drop { $0 == "0" }
                let ohneNullen = kurz.isEmpty ? "0" : String(kurz)
                return String(repeating: "0", count: max(0, min(b.nummerStellen, 12) - ohneNullen.count)) + ohneNullen
            case .zaehler:
                // Serien zählen getrennt, sobald es eine Serien-Tabelle gibt.
                let folge = [b.id.uuidString, r.serien.isEmpty ? "" : (serie ?? ""), b.jeOrdner ? e.ordner : ""].joined(separator: "\u{0}")
                let n = b.start &+ zaehler.wert(folge: folge, stamm: stamm)
                return String(format: "%0\(max(1, min(b.stellen, 12)))ld", n)
            }
        }.joined()
    }

    static func datumText(_ e: Eintrag, _ quelle: DatumQuelle, _ format: DatumFormat) -> String {
        let ns = quelle == .geaendert ? e.geaendertNs : e.erstelltNs
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = format.muster
        return f.string(from: Date(timeIntervalSince1970: Double(ns) / 1_000_000_000))
    }

    static func anwenden(_ r: Regel, auf s: String, _ e: Eintrag, index: Int) -> String {
        switch r.art {
        case .nameUndNummer, .neuerName, .nummerAendern:
            return s     // braucht die Zähler, siehe `neuerName`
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
            let text = datumText(e, r.datumQuelle, r.datumFormat)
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
        var groesse: Int64
        var geaendertNs: Int64
        /// Hauptdatei und Begleitdateien gehören zusammen: Geht eine nicht, bleibt das ganze Bündel beim Alten.
        var bund: String?
        var begleiter: Bool?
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

    /// `bund`: selbst in Ordnung, aber eine zugehörige Datei ging nicht.
    enum Grund: String, Sendable, Equatable { case fehlt, geaendert, nameVorhanden, fehler, bund }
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

    /// Wie `umbenennenBatch`, aber Bündel (Datei + Begleitdateien) gehen nur ganz: Ist ein Teil nicht (mehr)
    /// in Ordnung, wird keiner umbenannt; scheitert einer unterwegs, gehen die anderen zurück.
    static func umbenennenBuendel(_ schritte: [Schritt], abbruch: () -> Bool = { false }) -> (fertig: [Schritt], uebersprungen: [Uebersprungen]) {
        var uebersprungen: [Uebersprungen] = []
        var eigene: [String: Grund] = [:]    // Pfad → eigener Grund
        var kaputt = Set<String>()           // betroffene Bündel
        for s in schritte {
            guard let b = s.bund else { continue }
            guard let q = DateiStat.lese(s.von) else { eigene[s.von] = .fehlt; kaputt.insert(b); continue }
            if q.art != .datei || q.groesse != s.groesse || q.geaendertNs != s.geaendertNs { eigene[s.von] = .geaendert; kaputt.insert(b) }
        }
        let los = schritte.filter { s in
            guard s.bund.map(kaputt.contains) ?? false else { return true }
            uebersprungen.append(.init(pfad: s.von, grund: eigene[s.von] ?? .bund))
            return false
        }
        var (fertig, rest) = umbenennenBatch(los, abbruch: abbruch)
        uebersprungen += rest
        // Nicht über die gemeldeten Pfade suchen: Dort kann auch ein Zwischenname stehen.
        let gegangen = Set(fertig.map(\.von))
        let gescheitert = Set(los.filter { !gegangen.contains($0.von) }.compactMap(\.bund))
        let zurueck = fertig.filter { $0.bund.map(gescheitert.contains) ?? false }
        if !zurueck.isEmpty {
            let r = umbenennenBatch(zurueck.map { Schritt(von: $0.nach, nach: $0.von, groesse: $0.groesse, geaendertNs: $0.geaendertNs) })
            let wieder = Set(r.fertig.map(\.nach))
            uebersprungen += fertig.filter { wieder.contains($0.von) }.map { Uebersprungen(pfad: $0.von, grund: .bund) }
            // Ging auch die Rücknahme nicht, bleibt der Schritt im Protokoll und wird gemeldet.
            uebersprungen += r.uebersprungen
            fertig.removeAll { wieder.contains($0.von) }
        }
        return (fertig, uebersprungen)
    }

    static func ausfuehren(_ v: Vorschau, bestaetigung: Vorschau.Bestaetigung, speicher: ProtokollSpeicher,
                           abbruch: () -> Bool = { false }) -> Bericht {
        var schritte: [Schritt] = []
        for z in v.aenderungen {
            let ordner = z.eintrag.ordner + "/"
            let begleiter = z.begleiter.filter { $0.alt.name != $0.neu }
            let bund = begleiter.isEmpty ? nil : z.eintrag.pfad
            schritte.append(Schritt(von: z.eintrag.pfad, nach: ordner + z.neuerName,
                                    groesse: z.eintrag.groesse, geaendertNs: z.eintrag.geaendertNs, bund: bund))
            schritte += begleiter.map {
                Schritt(von: ordner + $0.alt.name, nach: ordner + $0.neu, groesse: $0.alt.groesse,
                        geaendertNs: $0.alt.geaendertNs, bund: bund, begleiter: true)
            }
        }
        let r = umbenennenBuendel(schritte, abbruch: abbruch)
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
        // Eine inzwischen gelöschte Begleitdatei hält die Hauptdatei nicht auf; ihr Schritt entfällt.
        let weg = p.schritte.filter { $0.begleiter == true && DateiStat.lese($0.nach) == nil }
        let vorhanden = p.schritte.filter { !weg.contains($0) }
        let umgekehrt = vorhanden.map { s -> Schritt in
            var u = Schritt(von: s.nach, nach: s.von, groesse: s.groesse, geaendertNs: s.geaendertNs, bund: s.bund)
            // Begleitdateien werden von Fotoprogrammen weitergeschrieben; umbenennen verändert sie nicht.
            if s.begleiter == true, let q = DateiStat.lese(s.nach) { u.groesse = q.groesse; u.geaendertNs = q.geaendertNs }
            return u
        }
        let r = umbenennenBuendel(umgekehrt)
        b.zurueck = r.fertig.count
        b.uebersprungen = r.uebersprungen + weg.map { Uebersprungen(pfad: $0.nach, grund: .fehlt) }
        // Wiederholbar bleibt alles, was nicht zurückbenannt wurde und nicht „fehlt“ oder „geändert“ ist
        // (auch ein Schritt, dessen Datei nach einem Fehler unter einem Zwischennamen liegt, geht nicht verloren).
        let fertigNach = Set(r.fertig.map(\.von))
        let aufgegeben = Set(b.uebersprungen.filter { $0.grund == .fehlt || $0.grund == .geaendert }.map(\.pfad))
        // Ein Bündel wird ganz aufgegeben: Sonst ginge später die Begleitdatei allein zurück.
        // Die vorher aussortierten, fehlenden Begleitdateien (`weg`) zählen dafür nicht.
        let hin = Set(r.uebersprungen.filter { $0.grund == .fehlt || $0.grund == .geaendert }.map(\.pfad))
        let aufgegebeneBuendel = Set(p.schritte.filter { hin.contains($0.nach) }.compactMap(\.bund))
        let rest = p.schritte.filter {
            !fertigNach.contains($0.nach) && !aufgegeben.contains($0.nach) && !($0.bund.map(aufgegebeneBuendel.contains) ?? false)
        }
        var neu = p
        if rest.isEmpty { neu.rueckgaengigAm = Date() }
        else { neu.schritte = rest }
        try? speicher.speichern(neu)
        return b
    }
}
