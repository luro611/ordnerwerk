import Foundation
import CryptoKit
import Darwin

/// Baustein „Teilen“: eine große Datei in gleich große Teile zerlegen und Teile wieder zusammenfügen.
/// Das Original und die Teile werden nie verändert oder gelöscht. Teilen legt immer einen neuen Ordner an, Zusammenfügen
/// schreibt in eine neue Datei (nie überschreiben). Mit Prüfsummen (SHA-256) je Teil und für das Ganze. Alles mit Vorschau,
/// Bestätigung, Protokoll und Rückgängig (neue Ordner und Dateien gehen in den Papierkorb).
enum Teilen {
    struct Bestaetigung: Sendable { fileprivate init() {} }

    static let maxTeile = 10_000
    static let stueck = 1 << 20
    static let manifestEndung = ".teile.json"

    enum Konflikt: String, Sendable, Equatable {
        case quelleFehlt, keineDatei, leer, groesseUngueltig, zuVieleTeile, zielFehlt, zuWenigPlatz
        case teileFehlen, groesseFalsch, manifestUngueltig
    }

    struct Teil: Codable, Sendable, Equatable {
        let datei: String
        let groesse: Int64
        let sha256: String
    }

    /// Wird neben die Teile geschrieben: Name, Größe und Prüfsummen, damit sich alles beim Zusammenfügen prüfen lässt.
    struct Manifest: Codable, Sendable, Equatable {
        var version = 1
        let name: String
        let groesse: Int64
        let sha256: String
        let teilGroesse: Int64
        let teile: [Teil]
    }

    static func teilName(_ name: String, _ nr: Int) -> String { name + ".part" + String(format: "%03d", nr) }

    static func gueltigerDateiname(_ n: String) -> Bool {
        !n.isEmpty && n != "." && n != ".." && !n.contains("/") && !n.contains("\0") && n.utf8.count <= 255
    }

    static func hex(_ h: SHA256.Digest) -> String { h.map { String(format: "%02x", $0) }.joined() }

    // MARK: Protokoll

    struct Protokoll: Codable, Sendable, Equatable, Identifiable {
        enum Art: String, Codable, Sendable { case teilen, zusammenfuegen }
        var id: UUID
        var datum: Date
        var art: Art
        var quelle: String
        /// Teilen: der neue Ordner. Zusammenfügen: die neue Datei.
        var ziel: String
        var anzahl: Int
        /// Teilen: Fingerabdruck des Ordners. Zusammenfügen: „Inode|Größe|Zeit“ der Datei.
        var fingerabdruck: String
        var rueckgaengigAm: Date?
    }

    struct ProtokollSpeicher: Sendable {
        let ordner: URL
        static var standard: ProtokollSpeicher {
            ProtokollSpeicher(ordner: AppOrdner.basis.appendingPathComponent("Teilen", isDirectory: true))
        }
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

    struct Bericht: Sendable, Equatable {
        enum Ausgang: Sendable, Equatable { case fertig, abgebrochen, fehler, pruefsummeFalsch, quelleGeaendert }
        var ausgang: Ausgang
        var protokoll: Protokoll?
        var hinweise: [String] = []
        var zielPfad: String
    }

    typealias Papierkorb = Zusammenfuehren.Papierkorb

    private static func schreibe(_ fd: Int32, _ puffer: UnsafeRawBufferPointer) -> Bool {
        var off = 0
        while off < puffer.count {
            let n = write(fd, puffer.baseAddress! + off, puffer.count - off)
            if n < 0 { if errno == EINTR { continue }; return false }
            off += n
        }
        return true
    }

    // MARK: Teilen: Vorschau

    struct TeilenVorschau: Sendable, Equatable {
        let quelle: String
        let groesse: Int64
        let geaendertNs: Int64
        let teilGroesse: Int64
        let anzahl: Int
        let zielBasis: String
        let zielName: String
        let konflikt: Konflikt?
        var zielPfad: String { zielBasis + "/" + zielName }
        func bestaetigen(angezeigteAnzahl: Int) -> Bestaetigung? {
            guard konflikt == nil, anzahl > 0, angezeigteAnzahl == anzahl else { return nil }
            return Bestaetigung()
        }
    }

    static func teilenVorschau(quelle: String, teilGroesse: Int64, zielBasis: String,
                               freierPlatz: (String) -> Int64? = Archive.freierPlatz) -> TeilenVorschau {
        let st = DateiStat.leseBeruhigt(quelle)
        let groesse = st?.groesse ?? 0
        let name = (quelle as NSString).lastPathComponent
        let belegt = Set(((try? FileManager.default.contentsOfDirectory(atPath: zielBasis)) ?? []).map(Zusammenfuehren.namensSchluessel))
        let wunsch = name + " (geteilt)"
        let zielName = belegt.contains(Zusammenfuehren.namensSchluessel(wunsch)) ? Zusammenfuehren.freierName(wunsch, belegt: belegt) : wunsch
        let anzahl = teilGroesse > 0 && groesse > 0 ? Int((groesse + teilGroesse - 1) / teilGroesse) : 0
        var k: Konflikt?
        if st == nil { k = .quelleFehlt }
        else if st?.art != .datei { k = .keineDatei }
        else if groesse == 0 { k = .leer }
        else if teilGroesse <= 0 || teilGroesse >= groesse { k = .groesseUngueltig }
        else if anzahl > maxTeile { k = .zuVieleTeile }
        else if DateiStat.lese(zielBasis)?.art != .ordner { k = .zielFehlt }
        else if let frei = freierPlatz(zielBasis), frei < groesse + groesse / 50 + 1_000_000 { k = .zuWenigPlatz }
        return TeilenVorschau(quelle: quelle, groesse: groesse, geaendertNs: st?.geaendertNs ?? 0, teilGroesse: teilGroesse,
                              anzahl: anzahl, zielBasis: zielBasis, zielName: zielName, konflikt: k)
    }

    // MARK: Teilen: ausführen

    /// Zerlegt die Datei in Teile in einem neuen Ordner. Ändert sich die Quelle währenddessen, geht der Ordner in den Papierkorb.
    static func teilen(_ v: TeilenVorschau, bestaetigung: Bestaetigung, speicher: ProtokollSpeicher,
                       papierkorb: Papierkorb = Zusammenfuehren.systemPapierkorb,
                       abbruch: () -> Bool = { false }, fortschritt: (Int64) -> Void = { _ in }) -> Bericht {
        let ziel = v.zielPfad
        guard v.anzahl >= 1 else { return Bericht(ausgang: .fehler, protokoll: nil, zielPfad: ziel) }
        guard mkdir(ziel, 0o755) == 0 else {
            return Bericht(ausgang: .fehler, protokoll: nil, hinweise: [String(cString: strerror(errno))], zielPfad: ziel)
        }
        func weg(_ a: Bericht.Ausgang, _ h: [String] = []) -> Bericht {
            _ = try? papierkorb(URL(fileURLWithPath: ziel))
            return Bericht(ausgang: a, protokoll: nil, hinweise: h, zielPfad: ziel)
        }
        let src = open(v.quelle, O_RDONLY | O_CLOEXEC)
        guard src >= 0 else { return weg(.fehler, [String(cString: strerror(errno))]) }
        defer { close(src) }
        let name = (v.quelle as NSString).lastPathComponent
        var gesamt = SHA256()
        var teile: [Teil] = []
        var puffer = [UInt8](repeating: 0, count: stueck)
        var gelesenGesamt: Int64 = 0
        for nr in 1...v.anzahl {
            let dateiName = teilName(name, nr)
            let out = open(ziel + "/" + dateiName, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o644)
            guard out >= 0 else { return weg(.fehler, [String(cString: strerror(errno))]) }
            var teilHash = SHA256()
            var rest = min(v.teilGroesse, v.groesse - gelesenGesamt)
            var geschrieben: Int64 = 0
            while rest > 0 {
                if abbruch() { close(out); return weg(.abgebrochen) }
                let n = puffer.withUnsafeMutableBytes { read(src, $0.baseAddress, Int(min(Int64(stueck), rest))) }
                if n < 0 { if errno == EINTR { continue }; close(out); return weg(.fehler, [String(cString: strerror(errno))]) }
                if n == 0 { break }
                let ok = puffer.withUnsafeBytes { p -> Bool in
                    let teil = UnsafeRawBufferPointer(rebasing: p[0..<n])
                    teilHash.update(bufferPointer: teil); gesamt.update(bufferPointer: teil)
                    return schreibe(out, teil)
                }
                if !ok { close(out); return weg(.fehler, [String(cString: strerror(errno))]) }
                rest -= Int64(n); geschrieben += Int64(n); gelesenGesamt += Int64(n)
                fortschritt(gelesenGesamt)
            }
            close(out)
            teile.append(Teil(datei: dateiName, groesse: geschrieben, sha256: hex(teilHash.finalize())))
        }
        // Hat sich die Quelle währenddessen verändert (Größe, Zeit) oder wurde nicht alles gelesen?
        guard gelesenGesamt == v.groesse, let jetzt = DateiStat.lese(v.quelle), jetzt.groesse == v.groesse, jetzt.geaendertNs == v.geaendertNs else {
            return weg(.quelleGeaendert)
        }
        let m = Manifest(name: name, groesse: v.groesse, sha256: hex(gesamt.finalize()), teilGroesse: v.teilGroesse, teile: teile)
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let daten = try? enc.encode(m) else { return weg(.fehler) }
        let mfd = open(ziel + "/" + name + manifestEndung, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o644)
        guard mfd >= 0, daten.withUnsafeBytes({ schreibe(mfd, $0) }) else { if mfd >= 0 { close(mfd) }; return weg(.fehler) }
        close(mfd)
        for n in teile.map(\.datei) + [name + manifestEndung] { _ = DateiStat.leseBeruhigt(ziel + "/" + n) }
        guard let fp = Archive.fingerabdruck(ziel) else { return weg(.abgebrochen) }
        let p = Protokoll(id: UUID(), datum: Date(), art: .teilen, quelle: v.quelle, ziel: ziel, anzahl: v.anzahl, fingerabdruck: fp, rueckgaengigAm: nil)
        try? speicher.speichern(p)
        return Bericht(ausgang: .fertig, protokoll: p, zielPfad: ziel)
    }

    // MARK: Zusammenfügen: Teile finden

    struct Satz: Sendable, Equatable {
        struct Eintrag: Sendable, Equatable { let pfad: String; let name: String; let groesse: Int64?; let sha256: String? }
        /// Name der fertigen Datei.
        let name: String
        let teile: [Eintrag]
        let manifest: Manifest?
        let fehlend: [String]
        let falscheGroesse: [String]
        var gesamtGroesse: Int64 { teile.reduce(0) { $0 + ($1.groesse ?? 0) } }
        var vollstaendig: Bool { fehlend.isEmpty && falscheGroesse.isEmpty && !teile.isEmpty }
    }

    enum SatzFehler: Error, Equatable { case nichtErkannt, manifestUngueltig }

    /// Findet alle Teile zu einer gewählten Datei: das Manifest (`….teile.json`) oder ein Teil (`….part001`, `….001`).
    static func satzFinden(ausDatei pfad: String) throws -> Satz {
        let ordner = (pfad as NSString).deletingLastPathComponent
        let datei = (pfad as NSString).lastPathComponent
        if datei.hasSuffix(manifestEndung) { return try satz(manifestPfad: pfad) }
        let rx = try! NSRegularExpression(pattern: #"^(.+)\.(?:part)?(\d{3,})$"#)
        func zerlege(_ n: String) -> (String, Int, Int)? {
            let ns = n as NSString
            guard let m = rx.firstMatch(in: n, range: NSRange(location: 0, length: ns.length)) else { return nil }
            let z = ns.substring(with: m.range(at: 2))
            return (ns.substring(with: m.range(at: 1)), Int(z) ?? 0, z.count)
        }
        guard let (prefix, _, breite) = zerlege(datei) else { throw SatzFehler.nichtErkannt }
        let mpfad = ordner + "/" + prefix + manifestEndung
        if DateiStat.lese(mpfad)?.art == .datei { return try satz(manifestPfad: mpfad) }
        let alle = ((try? FileManager.default.contentsOfDirectory(atPath: ordner)) ?? [])
        var nummern: [Int: String] = [:]
        for n in alle { if let (p, nr, b) = zerlege(n), p == prefix, b == breite, nr > 0 { nummern[nr] = n } }
        // „dump.20241231“ ist kein Teil Nr. 20 Millionen: mehr als maxTeile gibt es nie.
        guard let letzte = nummern.keys.max(), letzte <= maxTeile, gueltigerDateiname(prefix) else { throw SatzFehler.nichtErkannt }
        var teile: [Satz.Eintrag] = []
        var fehlend: [String] = []
        for nr in 1...letzte {
            if let n = nummern[nr] {
                teile.append(.init(pfad: ordner + "/" + n, name: n, groesse: DateiStat.lese(ordner + "/" + n)?.groesse, sha256: nil))
            } else { fehlend.append(String(nr)) }
        }
        return Satz(name: prefix, teile: teile, manifest: nil, fehlend: fehlend, falscheGroesse: [])
    }

    private static func satz(manifestPfad: String) throws -> Satz {
        let ordner = (manifestPfad as NSString).deletingLastPathComponent
        guard let d = try? Data(contentsOf: URL(fileURLWithPath: manifestPfad)), d.count < 10_000_000,
              let m = try? JSONDecoder().decode(Manifest.self, from: d), m.version == 1,
              gueltigerDateiname(m.name), !m.teile.isEmpty, m.teile.count <= maxTeile,
              m.teile.allSatisfy({ gueltigerDateiname($0.datei) && $0.groesse >= 0 && $0.sha256.count == 64 }),
              m.teile.reduce(0, { $0 + $1.groesse }) == m.groesse, m.sha256.count == 64 else { throw SatzFehler.manifestUngueltig }
        var fehlend: [String] = [], falsch: [String] = []
        var teile: [Satz.Eintrag] = []
        for t in m.teile {
            let p = ordner + "/" + t.datei
            let st = DateiStat.lese(p)
            if st?.art != .datei { fehlend.append(t.datei) } else if st?.groesse != t.groesse { falsch.append(t.datei) }
            teile.append(.init(pfad: p, name: t.datei, groesse: t.groesse, sha256: t.sha256))
        }
        return Satz(name: m.name, teile: teile, manifest: m, fehlend: fehlend, falscheGroesse: falsch)
    }

    // MARK: Zusammenfügen: Vorschau

    struct FuegenVorschau: Sendable, Equatable {
        let satz: Satz
        let zielBasis: String
        let zielName: String
        let konflikt: Konflikt?
        var anzahl: Int { satz.teile.count }
        var zielPfad: String { zielBasis + "/" + zielName }
        func bestaetigen(angezeigteAnzahl: Int) -> Bestaetigung? {
            guard konflikt == nil, anzahl > 0, angezeigteAnzahl == anzahl else { return nil }
            return Bestaetigung()
        }
    }

    static func fuegenVorschau(satz: Satz, zielBasis: String, freierPlatz: (String) -> Int64? = Archive.freierPlatz) -> FuegenVorschau {
        let belegt = Set(((try? FileManager.default.contentsOfDirectory(atPath: zielBasis)) ?? []).map(Zusammenfuehren.namensSchluessel))
        let name = belegt.contains(Zusammenfuehren.namensSchluessel(satz.name)) ? Zusammenfuehren.freierName(satz.name, belegt: belegt) : satz.name
        var k: Konflikt?
        if !satz.fehlend.isEmpty { k = .teileFehlen }
        else if !satz.falscheGroesse.isEmpty { k = .groesseFalsch }
        else if satz.teile.isEmpty { k = .teileFehlen }
        else if DateiStat.lese(zielBasis)?.art != .ordner { k = .zielFehlt }
        else if let frei = freierPlatz(zielBasis), frei < satz.gesamtGroesse + satz.gesamtGroesse / 50 + 1_000_000 { k = .zuWenigPlatz }
        return FuegenVorschau(satz: satz, zielBasis: zielBasis, zielName: name, konflikt: k)
    }

    // MARK: Zusammenfügen: ausführen

    /// Fügt die Teile in eine neue Datei zusammen: erst in eine Hilfsdatei, mit Prüfsummen geprüft, dann ohne Überschreiben an
    /// den Platz gesetzt. Stimmt eine Prüfsumme nicht, geht die Hilfsdatei in den Papierkorb und es entsteht keine Datei.
    static func zusammenfuegen(_ v: FuegenVorschau, bestaetigung: Bestaetigung, speicher: ProtokollSpeicher,
                               papierkorb: Papierkorb = Zusammenfuehren.systemPapierkorb,
                               abbruch: () -> Bool = { false }, fortschritt: (Int64) -> Void = { _ in }) -> Bericht {
        let ziel = v.zielPfad
        let hilfe = v.zielBasis + "/.ordnerwerk-" + UUID().uuidString + ".tmp"
        let out = open(hilfe, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o644)
        guard out >= 0 else { return Bericht(ausgang: .fehler, protokoll: nil, hinweise: [String(cString: strerror(errno))], zielPfad: ziel) }
        var offen = true
        func weg(_ a: Bericht.Ausgang, _ h: [String] = []) -> Bericht {
            if offen { close(out); offen = false }
            _ = try? papierkorb(URL(fileURLWithPath: hilfe))
            return Bericht(ausgang: a, protokoll: nil, hinweise: h, zielPfad: ziel)
        }
        var gesamt = SHA256()
        var puffer = [UInt8](repeating: 0, count: stueck)
        var gelesen: Int64 = 0
        var falsch: [String] = []
        for t in v.satz.teile {
            let fd = open(t.pfad, O_RDONLY | O_CLOEXEC)
            guard fd >= 0 else { return weg(.fehler, [t.name + ": " + String(cString: strerror(errno))]) }
            var teilHash = SHA256()
            var n = 0
            var bytes: Int64 = 0
            repeat {
                if abbruch() { close(fd); return weg(.abgebrochen) }
                n = puffer.withUnsafeMutableBytes { read(fd, $0.baseAddress, stueck) }
                if n < 0 { if errno == EINTR { n = 1; continue }; close(fd); return weg(.fehler, [t.name + ": " + String(cString: strerror(errno))]) }
                if n > 0 {
                    let ok = puffer.withUnsafeBytes { p -> Bool in
                        let teil = UnsafeRawBufferPointer(rebasing: p[0..<n])
                        teilHash.update(bufferPointer: teil); gesamt.update(bufferPointer: teil)
                        return schreibe(out, teil)
                    }
                    if !ok { close(fd); return weg(.fehler, [String(cString: strerror(errno))]) }
                    bytes += Int64(n); gelesen += Int64(n)
                    fortschritt(gelesen)
                }
            } while n != 0
            close(fd)
            if let erwartet = t.sha256, hex(teilHash.finalize()) != erwartet { falsch.append(t.name) }
            else if let g = t.groesse, g != bytes { falsch.append(t.name) }
        }
        if let m = v.satz.manifest, hex(gesamt.finalize()) != m.sha256 || gelesen != m.groesse, falsch.isEmpty { falsch.append(m.name) }
        guard falsch.isEmpty else { return weg(.pruefsummeFalsch, falsch) }
        close(out); offen = false
        guard Archive.umbenennen(hilfe, nach: ziel) else {
            let h = String(cString: strerror(errno))
            _ = try? papierkorb(URL(fileURLWithPath: hilfe))
            return Bericht(ausgang: .fehler, protokoll: nil, hinweise: [h], zielPfad: ziel)
        }
        guard let st = DateiStat.leseBeruhigt(ziel) else { return Bericht(ausgang: .fehler, protokoll: nil, zielPfad: ziel) }
        let p = Protokoll(id: UUID(), datum: Date(), art: .zusammenfuegen, quelle: v.satz.teile.first?.pfad ?? "", ziel: ziel, anzahl: v.anzahl,
                          fingerabdruck: "\(st.inode)|\(st.groesse)|\(st.geaendertNs)", rueckgaengigAm: nil)
        try? speicher.speichern(p)
        return Bericht(ausgang: .fertig, protokoll: p, zielPfad: ziel)
    }

    // MARK: Rückgängig

    enum RueckgaengigErgebnis: Sendable, Equatable { case zurueck, fehlt, geaendert, fehler, schonErledigt }

    /// Legt den neuen Ordner (Teilen) oder die neue Datei (Zusammenfügen) in den Papierkorb, aber nur, wenn alles noch unverändert ist.
    static func rueckgaengig(_ p: Protokoll, speicher: ProtokollSpeicher, papierkorb: Papierkorb = Zusammenfuehren.systemPapierkorb) -> RueckgaengigErgebnis {
        guard p.rueckgaengigAm == nil else { return .schonErledigt }
        guard let st = DateiStat.leseBeruhigt(p.ziel) else { return .fehlt }
        switch p.art {
        case .teilen:
            guard st.art == .ordner else { return .geaendert }
            guard Archive.fingerabdruck(p.ziel) == p.fingerabdruck else { return .geaendert }
        case .zusammenfuegen:
            guard st.art == .datei, "\(st.inode)|\(st.groesse)|\(st.geaendertNs)" == p.fingerabdruck else { return .geaendert }
        }
        do { guard try papierkorb(URL(fileURLWithPath: p.ziel)) != nil else { return .fehler } } catch { return .fehler }
        var neu = p
        neu.rueckgaengigAm = Date()
        try? speicher.speichern(neu)
        return .zurueck
    }
}
