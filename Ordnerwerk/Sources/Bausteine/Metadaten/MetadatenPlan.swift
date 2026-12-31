import Foundation
import Darwin
import CryptoKit

/// Merkmale einer Datei, die über „darf geschrieben werden“ entscheiden (Entwurf 4, 17.1 H5). Gelesen mit `lstat`, nie über Verknüpfungen.
struct MetadatenDateiMerkmale: Sendable, Equatable {
    var pfad: String
    var vorhanden = true
    var istReguelaer = true
    var istSymlink = false
    var istAlias = false
    var linkAnzahl = 1
    var groesse: Int64 = 0
    var imPaket = false
    var volumeLokal = true
    var begleitdateiVorhanden = false
    /// Block 5d: Zahl der **verschiedenen** vorhandenen Begleitdateien (nach Inode; auf Volumes ohne Unterscheidung von Groß- und
    /// Kleinschreibung sind `Name.xmp` und `Name.XMP` dieselbe Datei). Mehr als eine ist mehrdeutig (Entwurf 7 Nr. 14, F6).
    var begleitdateiAnzahl = 0

    // Block 5 (Entwurf 7): Merkmale für die Vorabprüfungen. Die Vorgaben sind „alles in Ordnung“, damit Plan-Tests ohne Datei auskommen.
    /// Pfad als Rohbytes (NFD-Namen auf SMB und HFS+); der Schreiblauf benutzt nie den `String`.
    var pfadRoh: Commander.Pfad?
    var identitaet: MetadatenIdentitaet?
    var flags: UInt32 = 0
    var modus: UInt16 = 0o644
    /// `st_uid` gleich dem aktuellen Benutzer (Volumes ohne `st_uid`: immer wahr).
    var gehoertBenutzer = true
    /// `access(W_OK)` **und** Schreibbit: ein schreibgeschütztes Bild wird nicht ersetzt (Austausch gelingt trotzdem, Entwurf M4-c).
    var dateiSchreibbar = true
    var ordnerSchreibbar = true
    var elternFlags: UInt32 = 0
    var dateisystem = "apfs"
    var volumeNurLesen = false
    var volumeSchluessel = ""
    /// Ein `deny`-ACL-Eintrag auf `delete`, `write`, `writesecurity`, `add_file` oder `delete_child` an Datei oder Ordner.
    var aclVerbietet = false
    /// Schutzliste des Commanders (Stufe A, B, C, Papierkorb).
    var geschuetzterOrt = false

    init(pfad: String) { self.pfad = pfad }

    /// Dateisysteme ohne POSIX-Besitzer und -Modi: dort entfallen Besitzerprüfung und `0700` (Entwurf 4 Schritt 2.2, 7 Nr. 13).
    static let ohnePosixRechte: Set<String> = ["smbfs", "exfat", "msdos"]

    /// Liest die Merkmale. Verändert nichts.
    static func lesen(_ url: URL) -> MetadatenDateiMerkmale { lesen(url, umgebung: .system()) }

    static func lesen(_ url: URL, umgebung: CommanderSchutz.Umgebung) -> MetadatenDateiMerkmale {
        var m = MetadatenDateiMerkmale(pfad: url.path)
        let roh: [UInt8] = url.withUnsafeFileSystemRepresentation { p in
            guard let p else { return [] }
            return (0..<strlen(p)).map { UInt8(bitPattern: p[$0]) }
        }
        m.pfadRoh = roh.isEmpty ? Commander.Pfad(url.path) : Commander.Pfad(bytes: roh)
        var st = stat()
        guard lstat(url.path, &st) == 0 else { m.vorhanden = false; return m }
        let art = st.st_mode & S_IFMT
        m.istSymlink = art == S_IFLNK
        m.istReguelaer = art == S_IFREG
        m.linkAnzahl = Int(st.st_nlink)
        m.groesse = Int64(st.st_size)
        let v = try? url.resourceValues(forKeys: [.isAliasFileKey, .volumeIsLocalKey])
        m.istAlias = v?.isAliasFile == true
        m.volumeLokal = v?.volumeIsLocal ?? true
        // Pakete und Mediatheken: liegt ein Elternordner in einem Paket (`.app`, `.photoslibrary`, `.lrlibrary` …)?
        var eltern = url.deletingLastPathComponent()
        while eltern.path != "/" && !eltern.path.isEmpty {
            if (try? eltern.resourceValues(forKeys: [.isPackageKey]))?.isPackage == true { m.imPaket = true; break }
            let n = eltern.deletingLastPathComponent()
            if n.path == eltern.path { break }
            eltern = n
        }
        let treffer = begleitdateiTreffer(url)
        m.begleitdateiAnzahl = treffer.count
        m.begleitdateiVorhanden = !treffer.isEmpty

        m.flags = st.st_flags
        m.modus = UInt16(truncatingIfNeeded: st.st_mode)
        var fs = statfs()
        if statfs(url.path, &fs) == 0 {
            m.dateisystem = withUnsafePointer(to: fs.f_fstypename) { $0.withMemoryRebound(to: CChar.self, capacity: Int(MFSTYPENAMELEN)) { String(cString: $0) } }
            m.volumeNurLesen = fs.f_flags & UInt32(MNT_RDONLY) != 0
        }
        m.gehoertBenutzer = ohnePosixRechte.contains(m.dateisystem) || st.st_uid == geteuid()
        m.dateiSchreibbar = access(url.path, W_OK) == 0 && st.st_mode & 0o200 != 0
        let elternUrl = url.deletingLastPathComponent()
        m.ordnerSchreibbar = access(elternUrl.path, W_OK | X_OK) == 0
        var es = stat()
        if lstat(elternUrl.path, &es) == 0 { m.elternFlags = es.st_flags }
        let pfad = m.pfadRoh ?? Commander.Pfad(url.path)
        m.aclVerbietet = MetadatenACL.verbietetAustausch(pfad) || MetadatenACL.verbietetAustausch(pfad.eltern)
        let e = CommanderSchutz.einstufenEintrag(url.path, umgebung: umgebung)
        m.geschuetzterOrt = e.unantastbar || e.systembereich || e.imPapierkorb || e.warnung
        let uuid = MetadatenIdentitaet.volumeUUID(von: pfad)
        m.volumeSchluessel = uuid ?? "dev\(st.st_dev)"
        m.identitaet = MetadatenIdentitaet.lesen(pfad, volumeUUID: uuid)
        return m
    }

    /// Gibt es zur Datei schon eine Begleitdatei? Alle drei Namensformen (`Name.xmp`, `Name.<Endung>.xmp`, `Name.XMP`; dazu
    /// `Name.<Endung>.XMP`), jede mit `lstat` (auf Volumes mit Groß-/Kleinschreibung sind es verschiedene Dateien; auf anderen fallen sie zusammen).
    static func begleitdateiGibtEs(_ url: URL) -> Bool { !begleitdateiTreffer(url).isEmpty }

    /// Die vorhandenen Begleitdateien, je **verschiedene Datei** (Gerät und Inode) einmal, in fester Reihenfolge der Namensformen.
    /// Genau ein Treffer: die Begleitdatei, die der Plan liest und aktualisiert; mehr: mehrdeutig (Entwurf 7 Nr. 14, F6).
    static func begleitdateiTreffer(_ url: URL) -> [URL] {
        let ohne = url.deletingPathExtension()
        let kandidaten = [ohne.appendingPathExtension("xmp"), ohne.appendingPathExtension("XMP"),
                          url.appendingPathExtension("xmp"), url.appendingPathExtension("XMP")]
        var gesehen = Set<String>(), aus: [URL] = []
        for k in kandidaten {
            var s = stat()
            guard lstat(k.path, &s) == 0 else { continue }
            if gesehen.insert("\(s.st_dev):\(s.st_ino)").inserted { aus.append(k) }
        }
        return aus
    }

    /// `Name.xmp` neben der Datei (ohne die Endung der Datei).
    static func begleitdatei(_ url: URL) -> URL {
        url.deletingPathExtension().appendingPathExtension("xmp")
    }
}

enum MetadatenWarnung: Sendable, Equatable, Hashable {
    case iimGekuerzt(von: Int, auf: Int)
    case iimAusgelassen
    /// Datum auf den 1. Januar gesetzt, weil nur das Jahr bekannt ist.
    case nurJahr
    case exifNichtASCII
    case zeilenumbruchErsetzt
    /// EXIF, IIM und XMP hatten verschiedene Werte; sie werden angeglichen.
    case angeglichen
    case begleitdateiVorhanden
    /// Block 5 schreibt den vorhandenen IIM-Block neu in UTF-8 (vorher Latin-1 geraten).
    case iimUmkodieren
}

enum MetadatenUebersprungen: Sendable, Equatable {
    case nichtLesbar(String)
    case nichtGefunden
    case keineDatei
    case verknuepfung
    case mehrfachVerlinkt
    case paket
    case nurLesen(String)
    case endungPasstNicht
    case iimZeichensatz
    // Block 5, Vorabprüfungen (Entwurf 7). Jede wird vor dem Lauf frisch wiederholt.
    case geschuetzterOrt
    case schutzflag
    case schreibgeschuetzt
    case ordnerNichtBeschreibbar
    case laufwerkNichtUnterstuetzt(String)
    case nurInICloud
    case fremderBesitzer
    case begleitdateiVorhanden
    /// Block 5d: mehr als eine vorhandene Begleitdatei (z. B. `Name.xmp` und `Name.NEF.xmp`): nicht klar, welche gemeint ist.
    case begleitdateiMehrdeutig
    /// Block 5d: die vorhandene Begleitdatei ist kein XMP (ExifTool liest einen anderen Typ).
    case begleitdateiKeinXMP
    case begleitdateiDoppelt
    case dateiDoppelt
    /// Mehrere gewählte Dateien haben dasselbe Ziel, aber verschiedene Werte: keine wird geschrieben.
    case zielWerteVerschieden
    case aclVerbietet
    case hatSichGeaendert
    case bigTIFF
    case namenZuLang
    case zuWenigPlatz
}

/// Eine Änderung: ein Tag in einer Datei, alt → neu, mit den Befehlszeilen für ExifTool (Block 5).
struct MetadatenAenderung: Sendable, Equatable, Identifiable {
    var id: String { tag }
    let feld: String
    let container: MetadatenContainer
    let tag: String
    let alt: String?
    /// `nil`: das Feld wird geleert.
    let neu: String?
    let warnungen: [MetadatenWarnung]
    /// Je eine Zeile je ExifTool-Argument für die Argumentdatei (UTF-8, NFC). Leer, wenn das Feld ausgelassen wird.
    let zeilen: [String]
    /// Bei Listen die einzelnen Einträge in der Reihenfolge, wie sie geschrieben werden (die Zeile verbindet sie mit U+001F).
    var eintraege: [String]? = nil
    var ausgelassen: Bool { zeilen.isEmpty }
}

struct MetadatenPlanDatei: Sendable, Equatable, Identifiable {
    enum Ziel: Sendable, Equatable {
        case datei
        case begleitdatei(String)
    }
    var id: String { pfad }
    let pfad: String
    let ziel: Ziel?
    var uebersprungen: MetadatenUebersprungen?
    let aenderungen: [MetadatenAenderung]
    let warnungen: [MetadatenWarnung]
    let groesse: Int64
    let netz: Bool
    /// Block 5: Pfad der Datei als Rohbytes (nie über `String` umgebaut) und Pfad des Ziels (bei Begleitdatei `Name.xmp`).
    var pfadRoh: Commander.Pfad? = nil
    var zielRoh: Commander.Pfad? = nil
    /// Identität zum Zeitpunkt des Plans (Vorabprüfung Nr. 2 vor dem Lauf).
    var identitaet: MetadatenIdentitaet? = nil
    var dateisystem = "apfs"
    var volumeSchluessel = ""
    /// Block 5b: der Dateityp, den die Arbeitskopie nach dem Schreiben haben muss (aus dem Plan, nicht aus „Vorher“, Entwurf 5.2 Nr. 5):
    /// `JPEG`, `TIFF` oder `PNG`; bei einer Begleitdatei `XMP`.
    var erwarteterTyp = ""
    /// Block 5d: Das Ziel ist eine **vorhandene** Begleitdatei (Betriebsart `aendern` auf der `.xmp`). `identitaet`, `groesse`, `netz`
    /// und `zielRoh` gehören dann der Begleitdatei, `pfadRoh` bleibt das Bild.
    var begleitVorhanden = false

    /// Das Ziel ist eine Begleitdatei (neu oder vorhanden).
    var istBegleit: Bool { if case .begleitdatei = ziel { return true } else { return false } }
    /// Das Ziel ist eine **neue** Begleitdatei (Betriebsart `neu`).
    var neueBegleitdatei: Bool { istBegleit && !begleitVorhanden }
    /// Spitzenbedarf an Platz auf dem Volume des Ziels (Entwurf 8.1): Klon 2×, Kopie 3×, Begleitdatei 1 MiB.
    var spitzenBedarf: Int64 {
        guard wirdGeaendert else { return 0 }
        return neueBegleitdatei ? 1_048_576 : groesse * (dateisystem == "apfs" ? 2 : 3)
    }
    /// Wird die Datei verändert (geschrieben)?
    var wirdGeaendert: Bool { uebersprungen == nil && aenderungen.contains { !$0.ausgelassen } }
    var unveraendert: Bool { uebersprungen == nil && !aenderungen.contains { !$0.ausgelassen } }

    /// Alle Argumentzeilen für ExifTool; `IPTC:CodedCharacterSet=UTF8` steht dabei, sobald IIM-Text geschrieben wird.
    var argumentZeilen: [String] {
        guard wirdGeaendert else { return [] }
        var z: [String] = []
        // Listen: ein Argument je Liste, Einträge durch U+001F getrennt (Entwurf 6.2; `-TAG=` und `+=` ersetzen im selben Lauf nichts).
        if aenderungen.contains(where: { !$0.ausgelassen && ($0.eintraege?.isEmpty == false) }) { z += ["-sep", MetadatenSchreibText.listenTrenner] }
        if aenderungen.contains(where: { $0.container == .iptc && !$0.ausgelassen }) { z.append("-IPTC:CodedCharacterSet=UTF8") }
        for a in aenderungen { z += a.zeilen }
        return z
    }
}

struct MetadatenPlan: Sendable, Equatable {
    /// Höchstens so viele Dateien je Lauf (Entwurf 7.1).
    static let obergrenze = 2000

    enum Fehler: Sendable, Equatable { case zuViele(Int), eingabeFehlerhaft, nichtsGewaehlt }

    let eingabe: MetadatenEingabe
    let dateien: [MetadatenPlanDatei]
    let fehler: Fehler?

    var gesamt: Int { dateien.count }
    var zuAendern: Int { dateien.filter(\.wirdGeaendert).count }
    var unveraendert: Int { dateien.filter(\.unveraendert).count }
    var uebersprungen: Int { dateien.filter { $0.uebersprungen != nil }.count }
    var aenderungenAnzahl: Int { dateien.reduce(0) { $0 + $1.aenderungen.filter { !$0.ausgelassen }.count } }
    /// Größe der Dateien, die in der Datei selbst geschrieben werden (nicht Begleitdateien).
    var groesseInDatei: Int64 { dateien.filter { $0.wirdGeaendert && $0.ziel == .datei }.reduce(0) { $0 + $1.groesse } }
    /// Zwischendatei und Sicherung: auf APFS (Klon) 2× die Größe, sonst 3× (Entwurf 8.1). Begleitdateien zählen in `platzJeVolume`.
    var zusatzPlatz: Int64 {
        dateien.filter { $0.wirdGeaendert && $0.ziel == .datei }.reduce(0) { $0 + $1.groesse * ($1.dateisystem == "apfs" ? 2 : 3) }
    }
    /// Die Sicherung belegt nach dem Lauf den vollen Platz der Dateien (auf APFS teilt die neue Datei keine Blöcke mehr, Entwurf 8.1).
    var sicherungBelegt: Int64 { groesseInDatei }
    /// Höchster Spitzenbedarf je Volume (nacheinander gearbeitet, also das Maximum einer Datei, nicht die Summe) plus die dauerhafte Sicherung.
    var platzJeVolume: [String: Int64] {
        var spitze: [String: Int64] = [:], dauer: [String: Int64] = [:]
        for d in dateien where d.wirdGeaendert {
            spitze[d.volumeSchluessel] = max(spitze[d.volumeSchluessel] ?? 0, d.spitzenBedarf)
            if d.ziel == .datei || d.begleitVorhanden { dauer[d.volumeSchluessel, default: 0] += d.groesse }
        }
        var aus: [String: Int64] = [:]
        for k in Set(spitze.keys).union(dauer.keys) { aus[k] = (spitze[k] ?? 0) + (dauer[k] ?? 0) }
        return aus
    }
    /// Wird mindestens eine Begleitdatei geschrieben? Dann steht in der Vorschau der Hinweis, dass Fotos Begleitdateien ignoriert.
    var hatBegleitdateien: Bool { dateien.contains { $0.wirdGeaendert && $0.istBegleit } }
    var hatNetz: Bool { dateien.contains { $0.wirdGeaendert && $0.netz } }
    var hatWarnungen: Bool {
        dateien.contains { $0.wirdGeaendert && (!$0.warnungen.isEmpty || $0.aenderungen.contains { !$0.warnungen.isEmpty }) }
    }

    /// Wie bei `Zusammenfuehren`: Die Ausführung bekommt nur ein Bestätigungsobjekt, das entsteht, wenn die angezeigte Anzahl
    /// zur Vorschau passt und nichts Fehlerhaftes vorliegt. Es trägt den Hash des Plans (Entwurf 11 Nr. 1): Die Ausführung rechnet ihn
    /// neu und verweigert bei Abweichung. Der Initialisierer ist nur hier sichtbar; Einlösen (einmalig) kommt mit dem Lauf in 5b.
    struct Bestaetigung: Sendable, Equatable {
        let planHash: String
        let zuAendern: Int
        fileprivate init(planHash: String, zuAendern: Int) { self.planHash = planHash; self.zuAendern = zuAendern }
    }
    func bestaetigen(angezeigteAnzahl: Int) -> Bestaetigung? {
        guard fehler == nil, zuAendern > 0, angezeigteAnzahl == zuAendern else { return nil }
        return Bestaetigung(planHash: planHash, zuAendern: zuAendern)
    }
    /// Gehört das Token zu genau diesem Plan (Hash neu gerechnet)?
    func passt(_ b: Bestaetigung) -> Bool { fehler == nil && b.zuAendern == zuAendern && b.planHash == planHash }

    /// SHA-256 über je Datei Pfad (Rohbytes), Identität, Argumentzeilen, Betriebsart und Ziel, dazu die Optionen.
    var planHash: String {
        var h = SHA256()
        func fuettere(_ d: Data) {
            var n = UInt64(d.count).bigEndian
            withUnsafeBytes(of: &n) { h.update(bufferPointer: $0) }
            h.update(data: d)
        }
        func fuettere(_ s: String) { fuettere(Data(s.utf8)) }
        let json = JSONEncoder(); json.outputFormatting = [.sortedKeys]
        fuettere(String(describing: eingabe.optionen))
        for d in dateien {
            fuettere(Data((d.pfadRoh ?? Commander.Pfad(d.pfad)).bytes))
            fuettere(Data((d.zielRoh ?? d.pfadRoh ?? Commander.Pfad(d.pfad)).bytes))
            fuettere(d.neueBegleitdatei ? "neu" : "aendern")
            fuettere(d.wirdGeaendert ? "schreiben" : "nein")
            if let i = d.identitaet, let j = try? json.encode(i) { fuettere(j) } else { fuettere("-") }
            for z in d.argumentZeilen { fuettere(z) }
            fuettere("|")
        }
        return h.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

/// Rechnet je Datei das fertige Ergebnis aus (alt → neu), ohne etwas zu schreiben. Listen werden hier zusammengesetzt und
/// vollständig gesetzt (Entwurf 8 Nr. 1, M7), nie als „anhängen“.
enum MetadatenPlaner {
    struct Quelle: Sendable {
        let ansicht: MetadatenAnsicht
        let merkmale: MetadatenDateiMerkmale
        /// Block 5d (F6): die vorhandenen Begleitdateien (je verschiedene Datei eine), gelesen wie das Bild. Nur für RAW und „nur Begleitdatei“
        /// nötig. Genau eine: der Plan liest sie für „alt → neu“ und für Listen und aktualisiert sie. Fehlt die Angabe trotz vorhandener
        /// Begleitdatei (`merkmale.begleitdateiVorhanden`), bleibt es beim Überspringen (Entwurf 7 Nr. 14).
        var begleit: [Begleit] = []

        struct Begleit: Sendable {
            let ansicht: MetadatenAnsicht
            let merkmale: MetadatenDateiMerkmale
        }
    }

    static func planen(_ eingabe: MetadatenEingabe, quellen: [Quelle],
                       aktuellesJahr: Int = Calendar.current.component(.year, from: Date())) -> MetadatenPlan {
        if quellen.isEmpty { return MetadatenPlan(eingabe: eingabe, dateien: [], fehler: .nichtsGewaehlt) }
        if quellen.count > MetadatenPlan.obergrenze { return MetadatenPlan(eingabe: eingabe, dateien: [], fehler: .zuViele(quellen.count)) }
        if !eingabe.pruefen(aktuellesJahr: aktuellesJahr).isEmpty { return MetadatenPlan(eingabe: eingabe, dateien: [], fehler: .eingabeFehlerhaft) }
        // Block 6: Zellen der Tabelle und Titelmuster je Datei einrechnen; ab hier sieht die Datei eine gewöhnliche Eingabe.
        let nummern = eingabe.titelmuster.nummern(quellen.map(\.merkmale.pfad))
        let jeDatei = quellen.map { eingabe.fuer(pfad: $0.merkmale.pfad, nummer: nummern[$0.merkmale.pfad] ?? 0) }
        let dateien = zip(jeDatei, quellen).map { datei($0, $1) }
        return MetadatenPlan(eingabe: eingabe, dateien: doppelteZiele(zielKonflikte(dateien, jeDatei)), fehler: nil)
    }

    /// Zwei Dateien mit demselben Ziel (z. B. `IMG_1.NEF` und `IMG_1.JPG`, beide „nur Begleitdatei“ ⇒ beide `IMG_1.xmp`) oder dieselbe
    /// Datei zweimal (gleiche `(dev, ino)`): die zweite wird übersprungen (Entwurf 7 Nr. 10).
    static func doppelteZiele(_ liste: [MetadatenPlanDatei]) -> [MetadatenPlanDatei] {
        var ziele = Set<String>(), inodes = Set<String>()
        var aus = liste
        for i in aus.indices where aus[i].wirdGeaendert {
            let d = aus[i]
            if let k = inodeSchluessel(d), !inodes.insert(k).inserted {
                aus[i].uebersprungen = d.istBegleit ? .begleitdateiDoppelt : .dateiDoppelt; continue
            }
            if !ziele.insert(zielSchluessel(d)).inserted { aus[i].uebersprungen = d.istBegleit ? .begleitdateiDoppelt : .dateiDoppelt }
        }
        return aus
    }

    private static func inodeSchluessel(_ d: MetadatenPlanDatei) -> String? {
        d.identitaet.map { "\(d.volumeSchluessel):\($0.kennung.geraet):\($0.kennung.inode)" }
    }

    /// Konservativ wie `Commander.namensSchluessel`: NFC und ohne Groß-/Kleinschreibung.
    private static func zielSchluessel(_ d: MetadatenPlanDatei) -> String {
        d.volumeSchluessel + "|" + (d.zielRoh?.text ?? d.pfad).precomposedStringWithCanonicalMapping.lowercased()
    }

    /// Haben Dateien mit demselben Ziel (RAW + JPEG mit derselben `.xmp`) verschiedene Werte (Tabelle, Titelmuster), wird
    /// **keine** davon geschrieben: sonst entschiede still die Reihenfolge, welche Werte verloren gehen.
    /// Eine Datei, für die gar nichts eingetragen ist, verliert nichts und zählt nicht mit.
    static func zielKonflikte(_ liste: [MetadatenPlanDatei], _ eingaben: [MetadatenEingabe]) -> [MetadatenPlanDatei] {
        let werte = eingaben.map { e -> MetadatenEingabe in
            var w = e
            w.einzelwerte = [:]; w.titelmuster = MetadatenTitelmuster()
            return w
        }
        var gruppen: [String: [Int]] = [:]
        for i in liste.indices where liste[i].uebersprungen == nil && !werte[i].istLeer {
            gruppen["z" + zielSchluessel(liste[i]), default: []].append(i)
            if let k = inodeSchluessel(liste[i]) { gruppen["i" + k, default: []].append(i) }
        }
        var aus = liste
        for g in gruppen.values where g.count > 1 && g.contains(where: { liste[$0].wirdGeaendert }) && g.contains(where: { werte[$0] != werte[g[0]] }) {
            for i in g { aus[i].uebersprungen = .zielWerteVerschieden }
        }
        return aus
    }

    /// `Name.xmp` als Rohbytes (Endung der Datei ersetzt, wie `deletingPathExtension` + `xmp`).
    static func begleitPfad(_ p: Commander.Pfad) -> Commander.Pfad {
        let name = p.name
        let stamm: [UInt8]
        if let i = name.lastIndex(of: 0x2e), i > 0 { stamm = Array(name[..<i]) } else { stamm = name }
        return p.eltern.anhaengen(stamm + Commander.rohbytes(".xmp"))
    }

    // MARK: Eine Datei

    private static func dateiErgebnis(_ q: Quelle, ziel: MetadatenPlanDatei.Ziel? = nil, grund: MetadatenUebersprungen? = nil,
                                      aenderungen: [MetadatenAenderung] = [], warnungen: [MetadatenWarnung] = [],
                                      begleit: Quelle.Begleit? = nil) -> MetadatenPlanDatei {
        let roh = q.merkmale.pfadRoh ?? Commander.Pfad(q.merkmale.pfad)
        // Vorhandene Begleitdatei (5d): Größe, Netz, Ziel, Identität und Volume sind die der Begleitdatei; das Bild bleibt unberührt.
        let m = begleit?.merkmale ?? q.merkmale
        var d = MetadatenPlanDatei(pfad: q.merkmale.pfad, ziel: ziel, uebersprungen: grund, aenderungen: aenderungen, warnungen: warnungen,
                                   groesse: m.groesse, netz: !m.volumeLokal)
        d.pfadRoh = roh
        if let b = begleit {
            d.begleitVorhanden = true
            d.zielRoh = b.merkmale.pfadRoh ?? Commander.Pfad(b.merkmale.pfad)
        } else if case .begleitdatei? = ziel { d.zielRoh = begleitPfad(roh) } else { d.zielRoh = roh }
        d.identitaet = m.identitaet
        d.dateisystem = m.dateisystem
        d.volumeSchluessel = m.volumeSchluessel
        if case .begleitdatei? = ziel { d.erwarteterTyp = "XMP" }
        else { d.erwarteterTyp = q.ansicht.felder.first { $0.gruppe0 == "File" && $0.name == "FileType" }?.wert ?? "" }
        return d
    }

    /// Wohin würde geschrieben (vor dem Lesen des Dateityps): RAW und „nur Begleitdatei“ gehen in `Name.xmp`.
    private static func zielVorab(_ e: MetadatenEingabe, _ q: Quelle) -> MetadatenPlanDatei.Ziel? {
        let typ = q.ansicht.felder.first { $0.gruppe0 == "File" && $0.name == "FileType" }?.wert ?? ""
        let art = MetadatenAbbildung.art(fileType: typ)
        let url = URL(fileURLWithPath: q.merkmale.pfad)
        return (art == .raw || e.optionen.nurBegleitdatei) ? .begleitdatei(MetadatenDateiMerkmale.begleitdatei(url).path) : .datei
    }

    private static func datei(_ e: MetadatenEingabe, _ q: Quelle) -> MetadatenPlanDatei {
        let m = q.merkmale
        if !m.vorhanden { return dateiErgebnis(q, grund: .nichtGefunden) }
        if m.istSymlink || m.istAlias { return dateiErgebnis(q, grund: .verknuepfung) }
        if !m.istReguelaer { return dateiErgebnis(q, grund: .keineDatei) }
        if m.linkAnzahl > 1 { return dateiErgebnis(q, grund: .mehrfachVerlinkt) }
        if m.imPaket { return dateiErgebnis(q, grund: .paket) }
        // Vorabprüfungen 6, 7, 3, 4, 13, 5, 15 (Entwurf 7); der Lauf wiederholt sie frisch. Für eine neue Begleitdatei bleibt das Bild unberührt.
        let begleitFuerPruefung: Bool = { if case .begleitdatei? = zielVorab(e, q) { return true } else { return false } }()
        if let g = MetadatenVorabpruefung.pruefen(m, begleitZiel: begleitFuerPruefung) { return dateiErgebnis(q, grund: g) }
        if let p = q.ansicht.problem {
            switch p {
            case .exifTool(let t): return dateiErgebnis(q, grund: .nichtLesbar(t))
            default: return dateiErgebnis(q, grund: .nichtLesbar(""))
            }
        }
        let typ = q.ansicht.felder.first { $0.gruppe0 == "File" && $0.name == "FileType" }?.wert ?? ""
        let art = MetadatenAbbildung.art(fileType: typ)
        let url = URL(fileURLWithPath: m.pfad)
        if art == .nurLesen {
            return dateiErgebnis(q, grund: typ.uppercased() == "BTF" ? .bigTIFF : .nurLesen(typ.isEmpty ? "?" : typ))
        }
        guard MetadatenAbbildung.endungPasst(url.pathExtension, zu: art) else { return dateiErgebnis(q, grund: .endungPasstNicht) }

        // Wohin, und in welche Container?
        let begleit = art == .raw || e.optionen.nurBegleitdatei
        let ziel: MetadatenPlanDatei.Ziel = begleit ? .begleitdatei(MetadatenDateiMerkmale.begleitdatei(url).path) : .datei
        var container: Set<MetadatenContainer> = [.exif, .iptc, .xmp]
        if begleit || art == .png || e.optionen.nurXMP { container = [.xmp] }

        // IIM mit geratenem Zeichensatz: ohne Zustimmung wird die Datei nicht angefasst (Entwurf 6.3).
        var dateiWarnungen: [MetadatenWarnung] = []
        let iimRaten = q.ansicht.felder.contains { $0.merker.contains(.charsetGuessed) }
        if container.contains(.iptc), iimRaten {
            if e.optionen.iimAltUmkodieren { dateiWarnungen.append(.iimUmkodieren) } else { return dateiErgebnis(q, ziel: ziel, grund: .iimZeichensatz) }
        }
        // Vorhandene Begleitdatei (Entwurf 7 Nr. 14, F6): genau eine ⇒ der Plan liest **sie** (für „alt → neu“ und für Listen) und
        // aktualisiert sie; mehrere verschiedene Namensformen ⇒ mehrdeutig, nichts wird angefasst.
        if begleit {
            let anzahl = max(m.begleitdateiAnzahl, m.begleitdateiVorhanden ? 1 : 0, q.begleit.count)
            if anzahl > 1 { return dateiErgebnis(q, ziel: ziel, grund: .begleitdateiMehrdeutig) }
            if anzahl == 1 {
                // Ohne gelesene Begleitdatei kennt der Plan ihre Werte nicht: lieber überspringen als Stichworte aus dem RAW einzutragen.
                guard let b = q.begleit.first else { return dateiErgebnis(q, ziel: ziel, grund: .begleitdateiVorhanden) }
                if let g = begleitGrund(b) { return dateiErgebnis(q, ziel: .begleitdatei(b.merkmale.pfad), grund: g, begleit: b) }
                let aend = aenderungen(e, b.ansicht, container: container)
                return dateiErgebnis(q, ziel: .begleitdatei(b.merkmale.pfad), aenderungen: aend, warnungen: dateiWarnungen, begleit: b)
            }
            if begleitPfad(m.pfadRoh ?? Commander.Pfad(m.pfad)).name.count > 255 { return dateiErgebnis(q, ziel: ziel, grund: .namenZuLang) }
        }

        let aend = aenderungen(e, q.ansicht, container: container)
        return dateiErgebnis(q, ziel: ziel, aenderungen: aend, warnungen: dateiWarnungen)
    }

    /// Darf diese vorhandene Begleitdatei aktualisiert werden? Die Prüfungen gelten für **sie** (nicht für das Bild): reguläre Datei,
    /// ein Name, Schutzflags, Besitzer, Schreibschutz, ACL, Volume (Entwurf 7), und ExifTool muss sie als XMP lesen.
    static func begleitGrund(_ b: Quelle.Begleit) -> MetadatenUebersprungen? {
        let m = b.merkmale
        if !m.vorhanden { return .nichtGefunden }
        if m.istSymlink || m.istAlias { return .verknuepfung }
        if !m.istReguelaer { return .keineDatei }
        if m.linkAnzahl > 1 { return .mehrfachVerlinkt }
        if let g = MetadatenVorabpruefung.pruefen(m, begleitZiel: false) { return g }
        if let p = b.ansicht.problem {
            switch p {
            case .exifTool(let t): return .nichtLesbar(t)
            default: return .nichtLesbar("")
            }
        }
        let typ = b.ansicht.felder.first { $0.gruppe0 == "File" && $0.name == "FileType" }?.wert ?? ""
        if typ != "XMP" { return .begleitdateiKeinXMP }
        return nil
    }

    // MARK: Felder

    /// Sollwerte je logisches Feld; `nil` = Feld nicht berührt, `.some(nil)` = leeren.
    enum Soll { case text(String?), liste([String]?), zahl(Double?), info([Double]?), datum(MetadatenDatumAngabe?) }

    private static func aenderungen(_ e: MetadatenEingabe, _ a: MetadatenAnsicht, container: Set<MetadatenContainer>) -> [MetadatenAenderung] {
        var soll: [(feld: String, wert: Soll, extra: [MetadatenWarnung])] = []
        func text(_ feld: String, _ akt: MetadatenAktion<String>) {
            switch akt {
            case .nichtAendern: break
            case .leeren: soll.append((feld, .text(nil), []))
            case .setzen(let s):
                let b = MetadatenSchreibText.bereinigen(s)
                soll.append((feld, .text(b.text.isEmpty ? nil : b.text), b.umbruch ? [.zeilenumbruchErsetzt] : []))
            }
        }
        // Kamera
        switch e.kamera {
        case .nichtAendern: break
        case .leeren: soll += [("make", .text(nil), []), ("model", .text(nil), [])]
        case .setzen(let k):
            let h = MetadatenSchreibText.bereinigen(k.hersteller).text
            let mo = MetadatenSchreibText.bereinigen(k.modell.isEmpty ? k.name : k.modell).text
            if !h.isEmpty { soll.append(("make", .text(h), [])) }
            if !mo.isEmpty { soll.append(("model", .text(mo), [])) }
        }
        // Objektiv
        switch e.objektiv {
        case .nichtAendern: break
        case .leeren: soll += [("lensMake", .text(nil), []), ("lensModel", .text(nil), []), ("lensInfo", .info(nil), []), ("lensAux", .text(nil), [])]
        case .setzen(let o):
            let h = MetadatenSchreibText.bereinigen(o.hersteller).text
            let mo = MetadatenSchreibText.bereinigen(o.modell.isEmpty ? o.name : o.modell).text
            if !h.isEmpty { soll.append(("lensMake", .text(h), [])) }
            if !mo.isEmpty { soll += [("lensModel", .text(mo), []), ("lensAux", .text(mo), [])] }
            if let v = o.brennweiteVon, let b = o.brennweiteBis, let k = o.blendeKleinste, let g = o.blendeGroesste {
                soll.append(("lensInfo", .info([v, b, k, g]), []))
            }
        }
        // Zahlen
        switch e.brennweite {
        case .nichtAendern: break
        case .leeren: soll += [("brennweite", .zahl(nil), []), ("brennweite35", .zahl(nil), [])]
        case .setzen(let b):
            soll.append(("brennweite", .zahl(b), []))
            if e.film.wert?.format.contains("35") == true { soll.append(("brennweite35", .zahl(b), [])) }
        }
        switch e.blende {
        case .nichtAendern: break
        case .leeren: soll.append(("blende", .zahl(nil), []))
        case .setzen(let b): soll.append(("blende", .zahl(b), []))
        }
        switch e.film {
        case .nichtAendern: break
        case .leeren: soll.append(("iso", .zahl(nil), []))
        case .setzen(let f): if let i = f.iso { soll.append(("iso", .zahl(Double(i)), [])) }
        }
        // Datum
        switch e.datum {
        case .nichtAendern: break
        case .leeren: soll.append(("datum", .datum(nil), []))
        case .setzen(let d): soll.append(("datum", .datum(d), d.monat == nil ? [.nurJahr] : []))
        }
        text("titel", e.titel)
        // Beschreibung (mit optionaler Zeile zu Film und Entwicklung)
        let vorhandeneBeschreibung = bestehend(a, "beschreibung", container: [.xmp, .exif, .iptc]).first
        let zeile = beschreibungsZeile(e)
        switch e.beschreibung {
        case .leeren: soll.append(("beschreibung", .text(nil), []))
        case .setzen(let s):
            let b = MetadatenSchreibText.bereinigen(s)
            var t = b.text
            if let z = zeile, !t.contains(z) { t = t.isEmpty ? z : t + " " + z }
            soll.append(("beschreibung", .text(t.isEmpty ? nil : t), b.umbruch ? [.zeilenumbruchErsetzt] : []))
        case .nichtAendern:
            if let z = zeile {
                let basis = MetadatenSchreibText.bereinigen(vorhandeneBeschreibung ?? "").text
                if !basis.contains(z) { soll.append(("beschreibung", .text(basis.isEmpty ? z : basis + " " + z), [])) }
            }
        }
        // Stichworte
        let (liste, listeWarn) = stichwortListe(e, a)
        if let l = liste { soll.append(("stichworte", .liste(l), listeWarn)) }
        if let h = hierarchie(e, a) { soll.append(("hierarchie", .liste(h), [])) }
        // Ort, Urheber
        text("ort", e.ort); text("stadt", e.stadt); text("bundesland", e.bundesland); text("land", e.land)
        text("laenderCode", e.laenderCode); text("urheber", e.urheber); text("copyright", e.copyright)

        // Aufteilen auf die Tags der gewählten Container.
        var aus: [MetadatenAenderung] = []
        for s in soll {
            for z in MetadatenAbbildung.ziele(fuer: s.feld, in: container) {
                if let x = aenderung(z, s.wert, s.extra, a, e, container: container) { aus.append(x) }
            }
        }
        return aus
    }

    private static func beschreibungsZeile(_ e: MetadatenEingabe) -> String? {
        guard e.entwicklungInBeschreibung else { return nil }
        var teile: [String] = []
        if let f = e.film.wert { teile.append("Film: \(MetadatenSchreibText.bereinigen(f.name).text)") }
        if let en = e.entwicklung.wert { teile.append("Entwicklung: \(MetadatenSchreibText.bereinigen(en.name).text)") }
        return teile.isEmpty ? nil : teile.joined(separator: " · ")
    }

    /// Vorhandene Werte eines logischen Felds, in der Reihenfolge der Container.
    private static func bestehend(_ a: MetadatenAnsicht, _ feld: String, container: [MetadatenContainer]) -> [String] {
        var aus: [String] = []
        for c in container {
            for z in MetadatenAbbildung.tabelle where z.feld == feld && z.container == c {
                if let f = lesen(a, z) { aus += f.werte }
            }
        }
        return aus
    }

    private static func lesen(_ a: MetadatenAnsicht, _ z: MetadatenTagZiel) -> MetadatenFeld? {
        a.felder.first { $0.gruppe0 == z.g0 && $0.gruppe1 == z.g1 && $0.name == z.name && $0.kopie == nil }
    }

    private static func stichwortListe(_ e: MetadatenEingabe, _ a: MetadatenAnsicht) -> ([String]?, [MetadatenWarnung]) {
        let vorher = eindeutig(getrimmt(bestehend(a, "stichworte", container: [.xmp, .iptc])))
        var neue = (e.stichworte.wert ?? []).map { MetadatenSchreibText.bereinigen($0).text }.filter { !$0.isEmpty }
        var besondere: [String] = []
        if e.filmAlsStichwort, let f = e.film.wert { besondere.append(MetadatenSchreibText.bereinigen(f.name).text) }
        if let en = e.entwicklung.wert { besondere.append(MetadatenSchreibText.bereinigen(en.name).text) }
        if e.jahrAlsStichwort, let d = e.datum.wert { besondere.append(String(d.jahr)) }
        besondere = besondere.filter { !$0.isEmpty }
        switch e.stichworte {
        case .leeren: return ([], [])
        case .nichtAendern:
            if besondere.isEmpty { return (nil, []) }
            return (eindeutig(vorher + besondere), [])
        case .setzen:
            switch e.stichwortModus {
            case .hinzufuegen: neue += besondere; return (eindeutig(vorher + neue), [])
            case .ersetzen: neue += besondere; return (eindeutig(neue), [])
            case .entfernen:
                let weg = Set(neue)
                return (vorher.filter { !weg.contains($0) }, [])
            }
        }
    }

    private static func hierarchie(_ e: MetadatenEingabe, _ a: MetadatenAnsicht) -> [String]? {
        var neu: [String] = []
        if e.filmAlsStichwort, let f = e.film.wert { neu.append("Film|" + MetadatenSchreibText.bereinigen(f.name).text) }
        if let en = e.entwicklung.wert { neu.append("Entwicklung|" + MetadatenSchreibText.bereinigen(en.name).text) }
        if let k = e.kamera.wert { neu.append("Kamera|" + MetadatenSchreibText.bereinigen(k.name).text) }
        if neu.isEmpty { return nil }
        return eindeutig(getrimmt(bestehend(a, "hierarchie", container: [.xmp])) + neu)
    }

    /// ExifTool entfernt Leerzeichen am Rand eines Werts aus der Argumentdatei (gemessen); der Plan trimmt deshalb selbst, damit
    /// Vorschau, Schreiben und Prüfung denselben Wert meinen (Entwurf 6.1, N-1). Auch Einträge, die schon in der Datei stehen.
    private static func getrimmt(_ l: [String]) -> [String] {
        l.map { MetadatenSchreibText.bereinigen($0).text }.filter { !$0.isEmpty }
    }

    private static func eindeutig(_ l: [String]) -> [String] {
        var gesehen = Set<String>()
        return l.compactMap { s in
            let n = s.precomposedStringWithCanonicalMapping
            return gesehen.insert(n).inserted ? n : nil
        }
    }

    // MARK: Ein Tag

    private static func aenderung(_ z: MetadatenTagZiel, _ wert: Soll, _ extra: [MetadatenWarnung], _ a: MetadatenAnsicht,
                                  _ e: MetadatenEingabe, container: Set<MetadatenContainer>) -> MetadatenAenderung? {
        let feld = lesen(a, z)
        let alt: String? = feld.map { $0.werte.count > 1 ? $0.werte.joined(separator: ", ") : $0.wert }
        var warn = extra
        var neuText: String?
        var zeilen: [String] = []
        var eintraege: [String]?
        var ausgelassen = false

        func zeile(_ w: String) -> String { "-\(z.tag)=\(w)" }

        switch wert {
        case .text(let t):
            guard var t else { neuText = nil; break }
            if z.feld == "laenderCode", z.container == .iptc || z.container == .xmp { t = t.uppercased() }
            if z.tag == "IFD0:ImageDescription" && !MetadatenSchreibText.istASCII(t) { warn.append(.exifNichtASCII) }
            if let max = z.maxBytes {
                let k = MetadatenSchreibText.kuerzen(t, maxBytes: max)
                if k.gekuerzt {
                    if e.optionen.iimZuLangAuslassen { ausgelassen = true; warn.append(.iimAusgelassen) }
                    else { warn.append(.iimGekuerzt(von: t.utf8.count, auf: k.text.utf8.count)); t = k.text }
                }
            }
            neuText = t
            if !ausgelassen { zeilen = [zeile(t)] }
        case .zahl(let d):
            guard let d else { neuText = nil; break }
            neuText = MetadatenSchreibText.zahl(d)
            zeilen = [zeile(neuText!)]
        case .info(let n):
            guard let n else { neuText = nil; break }
            neuText = n.map(MetadatenSchreibText.zahl).joined(separator: " ")
            zeilen = [zeile(neuText!)]
        case .datum(let d):
            guard let d else { neuText = nil; break }
            neuText = datumsText(d, container: z.container)
            zeilen = [zeile(neuText!)]
            if z.container == .xmp { warn.removeAll { $0 == .nurJahr } }
        case .liste(let l):
            guard var l else { neuText = nil; break }
            if let max = z.maxBytes {
                var laengste = 0
                l = eindeutig(l.map { s in
                    let k = MetadatenSchreibText.kuerzen(s, maxBytes: max)
                    if k.gekuerzt { laengste = Swift.max(laengste, s.utf8.count) }
                    return e.optionen.iimZuLangAuslassen ? s : k.text
                })
                if laengste > 0 {
                    if e.optionen.iimZuLangAuslassen { ausgelassen = true; warn.append(.iimAusgelassen) }
                    else { warn.append(.iimGekuerzt(von: laengste, auf: max)) }
                }
            }
            neuText = l.joined(separator: ", ")
            // Ein Argument je Liste, Einträge durch U+001F getrennt (mit `-sep`): ersetzt die ganze Liste. Die frühere Form
            // `-TAG=` gefolgt von `-TAG+=…` ersetzt im selben Lauf nichts (Entwurf 6.2, gemessen).
            zeilen = ["-\(z.tag)=" + l.joined(separator: MetadatenSchreibText.listenTrenner)]
            eintraege = l
            if l.isEmpty { neuText = nil }
        }
        // Gleich geblieben?
        if gleich(alt: feld, neu: neuText, art: z.art, liste: wert) { return nil }
        if neuText == nil { zeilen = ["-\(z.tag)="] }
        if angeglichen(a, z, container) { warn.append(.angeglichen) }
        return MetadatenAenderung(feld: z.feld, container: z.container, tag: z.tag, alt: alt, neu: neuText, warnungen: warn, zeilen: ausgelassen ? [] : zeilen,
                                eintraege: ausgelassen ? nil : eintraege)
    }

    /// Zeigen die Container, in die geschrieben wird, für dasselbe Feld verschiedene Werte? Dann werden sie angeglichen.
    /// Container, die unberührt bleiben, zählen nicht; Aufnahmedaten werden auf Sekunden verglichen (EXIF, IIM und XMP
    /// schreiben sie verschieden genau, das ist kein Widerspruch).
    private static func angeglichen(_ a: MetadatenAnsicht, _ z: MetadatenTagZiel, _ container: Set<MetadatenContainer>) -> Bool {
        let werte = MetadatenAbbildung.tabelle.filter { $0.feld == z.feld && container.contains($0.container) }.compactMap { lesen(a, $0) }
            .map { f in f.werte.map { z.feld == "datum" ? MetadatenText.vergleichbar($0, logisch: "datum") : MetadatenText.vergleichbar($0) }.sorted() }
        return Set(werte.map { $0.joined(separator: "\u{1}") }).count > 1
    }

    private static func datumsText(_ d: MetadatenDatumAngabe, container: MetadatenContainer) -> String {
        let m = String(format: "%02d", d.monat ?? 1), t = String(format: "%02d", d.tag ?? 1)
        switch container {
        case .exif: return "\(d.jahr):\(m):\(t) 12:00:00"
        case .iptc: return "\(d.jahr):\(m):\(t)"
        case .xmp:
            if let mo = d.monat {
                let mm = String(format: "%02d", mo)
                if let ta = d.tag { return "\(d.jahr)-\(mm)-\(String(format: "%02d", ta))" }
                return "\(d.jahr)-\(mm)"
            }
            return "\(d.jahr)"
        }
    }

    private static func gleichText(_ a: String, _ b: String) -> Bool {
        MetadatenText.vergleichbar(a) == MetadatenText.vergleichbar(b)
    }

    private static func zahlen(_ s: String) -> [Double] {
        let r = try! NSRegularExpression(pattern: #"-?\d+(?:\.\d+)?"#)
        return r.matches(in: s, range: NSRange(s.startIndex..., in: s)).compactMap { Double(String(s[Range($0.range, in: s)!])) }
    }

    /// `LensInfo` in vier Zahlen: ExifTool zeigt eine Festbrennweite als `50mm f/1.8` (zwei Zahlen), ein Zoom mit gleicher Blende
    /// als `24-70mm f/2.8` (drei). Die Reihenfolge zählt.
    static func objektivInfo(_ roh: [Double]) -> [Double] {
        let n = roh.map { abs($0) }   // „24-70mm“ liefert 24 und −70
        switch n.count {
        case 2: return [n[0], n[0], n[1], n[1]]
        case 3: return [n[0], n[1], n[2], n[2]]
        default: return n
        }
    }

    static func gleich(alt: MetadatenFeld?, neu: String?, art: MetadatenWertArt, liste: Soll) -> Bool {
        guard let alt else { return neu == nil }
        guard let neu else { return alt.wert.isEmpty }
        switch art {
        case .text: return gleichText(alt.wert, neu)
        case .zahl:
            guard let x = zahlen(alt.wert).first, let y = zahlen(neu).first else { return false }
            return abs(x - y) < 1e-6
        case .objektivInfo:
            return objektivInfo(zahlen(alt.wert)) == objektivInfo(zahlen(neu))
        case .liste:
            if case .liste(let l?) = liste {
                return Set(alt.werte.map { $0.precomposedStringWithCanonicalMapping }) == Set(l.map { $0.precomposedStringWithCanonicalMapping })
                    && alt.werte.count == l.count
            }
            return false
        }
    }
}
