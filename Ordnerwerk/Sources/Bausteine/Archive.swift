import Foundation
import CryptoKit
import Darwin

/// Baustein „Archive“: ZIP- und TAR-Archive wie einen Ordner ansehen (nur lesen) und in einen neuen Ordner entpacken.
/// Gearbeitet wird mit dem Systemwerkzeug `bsdtar` (libarchive). Beim Entpacken: erst Vorschau, dann Bestätigung, immer ein
/// neuer Ordner (nie überschreiben), Protokoll mit Fingerabdruck, Rückgängig nur bei unverändertem Ergebnis (Papierkorb).
enum Archive {
    struct Bestaetigung: Sendable { fileprivate init() {} }

    static let bsdtar = "/usr/bin/bsdtar"
    static let maxEintraege = 2_000_000
    static let endungen = ["zip", "7z", "rar", "tar", "tgz", "tar.gz", "tbz", "tbz2", "tar.bz2", "txz", "tar.xz"]

    static func istArchiv(_ name: String) -> Bool {
        let n = name.lowercased()
        return endungen.contains { n.hasSuffix("." + $0) }
    }

    /// Diese Formate liest und entpackt nur das mitgelieferte 7-Zip.
    static func istSiebenZipFormat(_ name: String) -> Bool {
        let n = name.lowercased()
        return n.hasSuffix(".7z") || n.hasSuffix(".rar")
    }

    /// Name des Archivs ohne Endung („foo.tar.gz“ → „foo“).
    static func basisName(_ name: String) -> String {
        let n = name.lowercased()
        for e in endungen.sorted(by: { $0.count > $1.count }) where n.hasSuffix("." + e) && name.count > e.count + 1 {
            return String(name.dropLast(e.count + 1))
        }
        return name
    }

    // MARK: Inhalt lesen

    struct Eintrag: Sendable, Equatable, Identifiable {
        var id: String { pfad }
        /// Pfad im Archiv, ohne „./“ vorn und ohne „/“ hinten.
        let pfad: String
        let istOrdner: Bool
        let istLink: Bool
        let linkZiel: String?
        let groesse: Int64
        let datum: String
        var name: String { (pfad as NSString).lastPathComponent }
    }

    struct Inhalt: Sendable, Equatable {
        /// Mindestens eine Datei ist mit Passwort verschlüsselt (ZIP).
        var verschluesselt = false
        var eintraege: [Eintrag] = []
        /// Zeilen, die nicht gelesen werden konnten, und abgelehnte Pfade („..“, absolut).
        var abgelehnt = 0
        var abgeschnitten = false
        var gesamtGroesse: Int64 { eintraege.reduce(0) { $0 + $1.groesse } }
    }

    private static let zeilenMuster = try! NSRegularExpression(
        pattern: #"^([-dlbcpsh])[rwxsStT-]{9}[+@.]?\s+\d+\s+\S+\s+\S+\s+(\d+)\s+(\w{3}\s+\d{1,2}\s+(?:\d{1,2}:\d{2}|\d{4}))\s(.*)$"#)

    /// Eine Zeile von `bsdtar -tvf`. `nil`, wenn sie nicht lesbar ist oder der Pfad abgelehnt wird (dann `abgelehnt` setzen).
    static func zeile(_ z: String) -> (eintrag: Eintrag?, gelesen: Bool) {
        let ns = z as NSString
        guard let m = zeilenMuster.firstMatch(in: z, range: NSRange(location: 0, length: ns.length)) else { return (nil, false) }
        let art = ns.substring(with: m.range(at: 1))
        let groesse = Int64(ns.substring(with: m.range(at: 2))) ?? 0
        let datum = ns.substring(with: m.range(at: 3)).split(separator: " ").joined(separator: " ")
        var name = ns.substring(with: m.range(at: 4))
        var ziel: String?
        if art == "l", let r = name.range(of: " -> ", options: .backwards) {
            ziel = String(name[r.upperBound...]); name = String(name[..<r.lowerBound])
        }
        guard let pfad = normalisiere(name) else { return (nil, true) }
        return (Eintrag(pfad: pfad, istOrdner: art == "d" || name.hasSuffix("/"), istLink: art == "l", linkZiel: ziel,
                        groesse: art == "d" ? 0 : groesse, datum: datum), true)
    }

    /// Entfernt „./“ und „/“ am Ende; `nil` bei leer, absolut oder mit „..“.
    static func normalisiere(_ name: String) -> String? {
        var n = name
        while n.hasPrefix("./") { n.removeFirst(2) }
        while n.hasSuffix("/") { n.removeLast() }
        if n.isEmpty || n == "." { return nil }
        if n.hasPrefix("/") { return nil }
        if n.split(separator: "/", omittingEmptySubsequences: false).contains("..") { return nil }
        return n
    }

    enum Fehler: Error, Equatable { case nichtLesbar, werkzeugFehlt, siebenZipFehlt, passwortNoetig, passwortFalsch }

    private static func umgebung() -> [String: String] { ["LC_ALL": "en_US.UTF-8", "PATH": "/usr/bin:/bin"] }

    static func istHilfsdatei(_ pfad: String) -> Bool {
        let n = (pfad as NSString).lastPathComponent
        return n.hasPrefix("._") || n == ".DS_Store"
    }

    /// Dateien und Links unter einem Ordner (Links werden nicht verfolgt).
    static func zaehleDateien(_ ordner: String) -> Int {
        guard let e = FileManager.default.enumerator(atPath: ordner) else { return 0 }
        var n = 0
        while let pfad = e.nextObject() as? String {
            if e.fileAttributes?[.type] as? FileAttributeType != .typeDirectory, !istHilfsdatei(pfad) { n += 1 }
        }
        return n
    }

    /// Sind Dateien im ZIP mit Passwort verschlüsselt? (`7zz l -slt`, nur Lesen; ohne 7-Zip: unbekannt = nein, dann greift der Abbruch beim Entpacken.)
    static func istVerschluesselt(archiv: String, siebenZipPfad: String? = Komprimieren.siebenZip()) -> Bool {
        guard let sz = siebenZipPfad else { return false }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: sz)
        p.arguments = ["l", "-slt", "-bd", "--", archiv]
        p.environment = umgebung()
        let aus = Pipe()
        p.standardOutput = aus
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { return false }
        var rest = Data(), gefunden = false
        while true {
            let d = aus.fileHandleForReading.availableData
            if d.isEmpty { break }
            rest.append(d)
            if rest.range(of: Data("\nEncrypted = +".utf8)) != nil { gefunden = true; p.terminate(); break }
            if rest.count > 4096 { rest = rest.suffix(64) }
        }
        p.waitUntilExit()
        return gefunden
    }

    /// Liest das Inhaltsverzeichnis. Läuft synchron, im Hintergrund aufrufen. Verändert nichts.
    static func lesen(archiv: String, passwort: String? = nil, siebenZipPfad: String? = Komprimieren.siebenZip(),
                      abbruch: () -> Bool = { Task.isCancelled }) throws -> Inhalt {
        if istSiebenZipFormat(archiv) {
            return try lesenSiebenZip(archiv: archiv, passwort: passwort, siebenZipPfad: siebenZipPfad, abbruch: abbruch)
        }
        guard FileManager.default.isExecutableFile(atPath: bsdtar) else { throw Fehler.werkzeugFehlt }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: bsdtar)
        p.arguments = ["--numeric-owner", "-tvf", archiv]
        p.environment = umgebung()
        let aus = Pipe()
        p.standardOutput = aus
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { throw Fehler.werkzeugFehlt }
        var inh = Inhalt()
        var rest = Data()
        var vorhanden = Set<String>()
        func verarbeite(_ zeilen: [Substring]) {
            for z in zeilen where !z.isEmpty {
                let (e, gelesen) = zeile(String(z))
                if let e {
                    if inh.eintraege.count >= maxEintraege { inh.abgeschnitten = true; continue }
                    if vorhanden.insert(e.pfad).inserted { inh.eintraege.append(e) }
                } else { _ = gelesen; inh.abgelehnt += 1 }
            }
        }
        while true {
            if abbruch() { p.terminate(); p.waitUntilExit(); throw CancellationError() }
            let d = aus.fileHandleForReading.availableData
            if d.isEmpty { break }
            rest.append(d)
            // Erst am Zeilenende trennen, dann lesen: Ein Block kann mitten in einem Umlaut enden.
            guard let ende = rest.lastIndex(of: 10) else { continue }
            let ganz = String(decoding: rest[rest.startIndex..<ende], as: UTF8.self)
            rest = Data(rest[rest.index(after: ende)...])
            verarbeite(ganz.split(separator: "\n"))
            if inh.abgeschnitten, inh.eintraege.count >= maxEintraege { p.terminate(); break }
        }
        verarbeite([Substring(String(decoding: rest, as: UTF8.self))])
        p.waitUntilExit()
        if archiv.lowercased().hasSuffix(".zip") { inh.verschluesselt = istVerschluesselt(archiv: archiv) }
        if inh.eintraege.isEmpty, p.terminationStatus != 0 || inh.abgelehnt > 0 { throw Fehler.nichtLesbar }
        return inh
    }

    // MARK: 7z und RAR (7-Zip)

    /// Liest 7z und RAR mit `7zz l -slt`. Das Passwort geht nur über die Standardeingabe.
    /// Nötig ist es zum Lesen nur, wenn auch die Dateinamen verschlüsselt sind.
    static func lesenSiebenZip(archiv: String, passwort: String?, siebenZipPfad: String?, abbruch: () -> Bool) throws -> Inhalt {
        guard let sz = siebenZipPfad else { throw Fehler.siebenZipFehlt }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: sz)
        p.arguments = ["l", "-slt", "-ba", "-bd", "--", archiv]
        p.environment = umgebung()
        let aus = Pipe(), eingabe = Pipe()
        p.standardOutput = aus
        p.standardError = aus
        p.standardInput = eingabe
        do { try p.run() } catch { throw Fehler.werkzeugFehlt }
        Komprimieren.sendeUndSchliesse(Data(passwort.map { ($0 + "\n").utf8 } ?? "".utf8), an: eingabe.fileHandleForWriting)
        var daten = Data()
        while true {
            if abbruch() { p.terminate(); p.waitUntilExit(); throw CancellationError() }
            let d = aus.fileHandleForReading.availableData
            if d.isEmpty { break }
            daten.append(d)
            if daten.count > 200_000_000 { p.terminate(); throw Fehler.nichtLesbar }
        }
        p.waitUntilExit()
        let text = String(decoding: daten, as: UTF8.self)
        var inh = liesSlt(text)
        if p.terminationStatus != 0 {
            if text.contains("Enter password") || text.contains("Wrong password") || text.contains("encrypted archive") {
                throw passwort == nil ? Fehler.passwortNoetig : Fehler.passwortFalsch
            }
            throw Fehler.nichtLesbar
        }
        // Waren die Namen verschlüsselt, ist es das ganze Archiv.
        if passwort != nil, text.contains("Enter password") { inh.verschluesselt = true }
        return inh
    }

    /// Wertet die Blöcke „Schlüssel = Wert“ von `7zz l -slt -ba` aus.
    static func liesSlt(_ text: String) -> Inhalt {
        var inh = Inhalt()
        var felder: [String: String] = [:]
        var vorhanden = Set<String>()
        func fertig() {
            defer { felder = [:] }
            guard let roh = felder["Path"] else { return }
            guard let pfad = normalisiere(roh) else { inh.abgelehnt += 1; return }
            if inh.eintraege.count >= maxEintraege { inh.abgeschnitten = true; return }
            let attr = felder["Attributes"] ?? ""
            let unix = attr.split(separator: " ").last.map(String.init) ?? ""
            let ziel = ["Symbolic Link", "Hard Link", "Copy Link"].compactMap { felder[$0] }.first { !$0.isEmpty }
            let istOrdner = felder["Folder"] == "+" || attr.hasPrefix("D") || unix.hasPrefix("d")
            if felder["Encrypted"] == "+" { inh.verschluesselt = true }
            // Zweimal derselbe Pfad (z. B. Ordner und Link) wird nicht entpackt.
            guard vorhanden.insert(pfad).inserted else { inh.abgelehnt += 1; return }
            inh.eintraege.append(Eintrag(pfad: pfad, istOrdner: istOrdner, istLink: ziel != nil || (unix.count == 10 && unix.hasPrefix("l")),
                                         linkZiel: ziel, groesse: istOrdner ? 0 : Int64(felder["Size"] ?? "") ?? 0,
                                         datum: String((felder["Modified"] ?? "").prefix(10))))
        }
        for z in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if z.isEmpty { fertig(); continue }
            if z.hasPrefix("Enter password") { continue }
            if let r = z.range(of: " =") {
                let schluessel = String(z[..<r.lowerBound])
                if schluessel == "Path", felder["Path"] != nil { fertig() }
                felder[schluessel] = String(z[r.upperBound...].dropFirst())
            }
        }
        fertig()
        // Ein Eintrag unterhalb eines Links würde beim Entpacken durch den Link hindurch schreiben.
        let links = Set(inh.eintraege.filter(\.istLink).map(\.pfad))
        for e in inh.eintraege {
            let teile = e.pfad.split(separator: "/")
            if teile.count > 1, (1..<teile.count).contains(where: { links.contains(teile.prefix($0).joined(separator: "/")) }) { inh.abgelehnt += 1 }
            else if let z = e.linkZiel, !linkBleibtDrin(pfad: e.pfad, ziel: z) { inh.abgelehnt += 1 }
        }
        return inh
    }

    /// Zeigt ein Link sicher auf etwas innerhalb des entpackten Ordners? Streng: nicht absolut, „..“ nur vorn
    /// und nie über die oberste Ebene hinaus.
    static func linkBleibtDrin(pfad: String, ziel: String) -> Bool {
        if ziel.hasPrefix("/") { return false }
        var tiefe = pfad.split(separator: "/").count - 1
        var abwaerts = false
        for t in ziel.split(separator: "/") where t != "." {
            if t == ".." {
                if abwaerts || tiefe == 0 { return false }
                tiefe -= 1
            } else { abwaerts = true }
        }
        return true
    }

    /// Alle Links unter dem Ordner bleiben darin (Prüfung nach dem Entpacken mit 7-Zip).
    static func linksBleibenDrin(_ ordner: String) -> Bool {
        guard let e = FileManager.default.enumerator(atPath: ordner) else { return false }
        while let pfad = e.nextObject() as? String {
            guard e.fileAttributes?[.type] as? FileAttributeType == .typeSymbolicLink else { continue }
            guard let z = try? FileManager.default.destinationOfSymbolicLink(atPath: ordner + "/" + pfad),
                  linkBleibtDrin(pfad: pfad, ziel: z) else { return false }
        }
        return true
    }

    // MARK: Ordneransicht

    struct Kind: Sendable, Equatable, Identifiable {
        var id: String { pfad }
        let pfad: String
        let name: String
        let istOrdner: Bool
        let istLink: Bool
        /// Datei: Größe. Ordner: Summe aller Dateien darin.
        let groesse: Int64
        /// Ordner: Anzahl der Einträge darin (alle Ebenen).
        let anzahl: Int
        let datum: String
    }

    /// Der Inhalt einer Ebene („“ = oberste). Zwischenordner, die im Archiv nicht eigens stehen, werden ergänzt.
    static func ebene(_ inh: Inhalt, pfad: String) -> [Kind] {
        let vorn = pfad.isEmpty ? "" : pfad + "/"
        var d: [String: (ordner: Bool, link: Bool, groesse: Int64, anzahl: Int, datum: String)] = [:]
        for e in inh.eintraege where e.pfad.hasPrefix(vorn) && e.pfad.count > vorn.count {
            let rest = e.pfad.dropFirst(vorn.count)
            let teile = rest.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: true)
            guard let erste = teile.first else { continue }
            let name = String(erste)
            var x = d[name] ?? (false, false, 0, 0, "")
            if teile.count == 2 {
                x.ordner = true; x.anzahl += 1; x.groesse += e.groesse
            } else {
                x.ordner = x.ordner || e.istOrdner; x.link = e.istLink; x.datum = e.datum
                if !e.istOrdner { x.groesse += e.groesse }
            }
            d[name] = x
        }
        return d.map { Kind(pfad: vorn + $0.key, name: $0.key, istOrdner: $0.value.ordner, istLink: $0.value.link,
                            groesse: $0.value.groesse, anzahl: $0.value.anzahl, datum: $0.value.datum) }
            .sorted { x, y in
                if x.istOrdner != y.istOrdner { return x.istOrdner }
                return x.name.localizedStandardCompare(y.name) == .orderedAscending
            }
    }

    // MARK: Vorschau

    enum Konflikt: String, Sendable, Equatable { case zielFehlt, nichtsGewaehlt, zuWenigPlatz, zuViele, nichtLesbar , unsicherePfade}

    struct Vorschau: Sendable, Equatable {
        let archiv: String
        let zielBasis: String
        /// Name des neuen Ordners.
        let zielName: String
        /// Gewählte Pfade im Archiv; `nil` = alles.
        let auswahl: [String]?
        let anzahl: Int
        let groesse: Int64
        let konflikt: Konflikt?
        var verschluesselt = false
        /// So viele Dateien und Links (ohne Mac-Hilfsdateien) müssen nach dem Entpacken im Ziel liegen.
        var erwarteteDateien = 0
        /// Ziel liegt auf einem Netzlaufwerk (dort dauern viele kleine Dateien länger).
        var netzlaufwerk = false
        var zielPfad: String { zielBasis + "/" + zielName }
        func bestaetigen(angezeigteAnzahl: Int) -> Bestaetigung? {
            guard konflikt == nil, anzahl > 0, angezeigteAnzahl == anzahl else { return nil }
            return Bestaetigung()
        }
    }

    /// Was gehört zur Auswahl? Ein gewählter Ordner bringt alles darunter mit.
    static func gewaehlt(_ inh: Inhalt, auswahl: [String]?) -> [Eintrag] {
        guard let a = auswahl else { return inh.eintraege }
        // Je Eintrag nur ihn selbst und seine Ordner nachschlagen: Auswahl × Einträge wäre bei großen Archiven zu langsam.
        let gewaehlte = Set(a)
        return inh.eintraege.filter { e in
            var p = Substring(e.pfad)
            while true {
                if gewaehlte.contains(String(p)) { return true }
                guard let i = p.lastIndex(of: "/") else { return false }
                p = p[..<i]
            }
        }
    }

    static func vorschau(inhalt: Inhalt, archiv: String, zielBasis: String, auswahl: [String]?,
                         freierPlatz: (String) -> Int64? = Archive.freierPlatz,
                         siebenZipPfad: String? = Komprimieren.siebenZip()) -> Vorschau {
        let sel = gewaehlt(inhalt, auswahl: auswahl)
        let groesse = sel.reduce(0) { $0 + $1.groesse }
        let basisOk = DateiStat.lese(zielBasis)?.art == .ordner
        let belegt = Set(((try? FileManager.default.contentsOfDirectory(atPath: zielBasis)) ?? []).map(Zusammenfuehren.namensSchluessel))
        let wunsch = basisName((archiv as NSString).lastPathComponent)
        let name = belegt.contains(Zusammenfuehren.namensSchluessel(wunsch)) ? Zusammenfuehren.freierName(wunsch, belegt: belegt) : wunsch
        var k: Konflikt?
        if !basisOk { k = .zielFehlt }
        else if sel.isEmpty { k = .nichtsGewaehlt }
        else if inhalt.abgeschnitten { k = .zuViele }
        else if (inhalt.verschluesselt || istSiebenZipFormat(archiv)) && inhalt.abgelehnt > 0 { k = .unsicherePfade }
        else if let frei = freierPlatz(zielBasis), frei < groesse + groesse / 10 { k = .zuWenigPlatz }
        return Vorschau(archiv: archiv, zielBasis: zielBasis, zielName: name, auswahl: auswahl, anzahl: sel.count, groesse: groesse, konflikt: k, verschluesselt: inhalt.verschluesselt,
                        erwarteteDateien: sel.filter { !$0.istOrdner && !istHilfsdatei($0.pfad) }.count,
                        netzlaufwerk: (try? URL(fileURLWithPath: zielBasis).resourceValues(forKeys: [.volumeIsLocalKey]))?.volumeIsLocal == false)
    }

    /// Freier Platz am Ziel; `nil`, wenn er unbekannt ist (dann wird nicht blockiert).
    static func freierPlatz(_ pfad: String) -> Int64? {
        let w = try? URL(fileURLWithPath: pfad).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        return freierPlatz(wichtig: w?.volumeAvailableCapacityForImportantUsage, einfach: w?.volumeAvailableCapacity)
    }

    /// Netzlaufwerke (SMB) melden für „wichtige Nutzung“ 0, obwohl Platz frei ist: dann zählt der einfache Wert. 0 oder nichts gilt als unbekannt.
    static func freierPlatz(wichtig: Int64?, einfach: Int?) -> Int64? {
        if let w = wichtig, w > 0 { return w }
        if let e = einfach, e > 0 { return Int64(e) }
        return nil
    }

    // MARK: Protokoll

    struct Protokoll: Codable, Sendable, Equatable, Identifiable {
        var id: UUID
        var datum: Date
        var archiv: String
        var ziel: String
        var anzahl: Int
        /// SHA-256 über Pfad, Größe, Zeit und Art aller Einträge im Zielordner nach dem Entpacken.
        var fingerabdruck: String
        var rueckgaengigAm: Date?
    }

    struct ProtokollSpeicher: Sendable {
        let ordner: URL
        static var standard: ProtokollSpeicher {
            ProtokollSpeicher(ordner: AppOrdner.basis.appendingPathComponent("Archive", isDirectory: true))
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

    /// Fingerabdruck eines Ordners: SHA-256 über sortierte Zeilen „Pfad|Art|Größe|Zeit“ aller Einträge darunter.
    static func fingerabdruck(_ ordner: String, abbruch: () -> Bool = { false }) -> String? {
        guard let en = FileManager.default.enumerator(atPath: ordner) else { return nil }
        var zeilen: [String] = []
        for case let rel as String in en {
            if abbruch() { return nil }
            if (rel as NSString).lastPathComponent == ".DS_Store" { continue }   // legt der Finder beim bloßen Ansehen an
            guard let st = DateiStat.lese(ordner + "/" + rel) else { continue }
            zeilen.append("\(rel)|\(st.art)|\(st.art == .ordner ? 0 : st.groesse)|\(st.art == .ordner ? 0 : st.geaendertNs)")
        }
        zeilen.sort()
        return SHA256.hash(data: Data(zeilen.joined(separator: "\n").utf8)).map { String(format: "%02x", $0) }.joined()
    }

    struct Bericht: Sendable, Equatable {
        enum Ausgang: Sendable, Equatable { case fertig, abgebrochen, fehler }
        var ausgang: Ausgang
        var protokoll: Protokoll?
        /// Erste Meldungen von `bsdtar` (Warnungen oder Fehler).
        var hinweise: [String] = []
        var zielPfad: String
    }

    /// `bsdtar`-Muster für einen Pfad: Zeichen, die dort als Muster gelten, werden mit „\“ entwertet.
    static func muster(_ pfad: String) -> String {
        var s = ""
        for c in pfad { if "\\*?[]".contains(c) { s.append("\\") }; s.append(c) }
        return s
    }

    // MARK: Entpacken

    typealias Papierkorb = Zusammenfuehren.Papierkorb

    enum Phase: Sendable, Equatable { case entpacken(Int?), pruefen }

    /// Liest die Prozentzahl aus der Fortschrittsausgabe von 7-Zip. Jede Meldung beginnt nach Rückschritt- oder
    /// Zeilenzeichen mit „ 12%“; dahinter steht der Dateiname, in dem auch „50 %“ vorkommen darf.
    final class Prozent: @unchecked Sendable {
        private let schloss = NSLock()
        private var letzte: Int?
        private var offen: [UInt8] = []
        var wert: Int? { schloss.withLock { letzte } }
        func lies(_ d: Data) {
            schloss.withLock {
                var meldung = offen
                for b in d {
                    if b == 8 || b == 10 || b == 13 { uebernimm(meldung); meldung.removeAll(keepingCapacity: true) }
                    else if meldung.count < 16 { meldung.append(b) }   // nur der Anfang zählt
                }
                uebernimm(meldung)
                offen = meldung
            }
        }
        private func uebernimm(_ meldung: [UInt8]) {
            let rest = meldung.drop { $0 == 32 }
            let ziffern = rest.prefix { (48...57).contains($0) }
            guard rest.dropFirst(ziffern.count).first == 37, let n = Int(String(decoding: ziffern, as: UTF8.self)),
                  (0...100).contains(n) else { return }
            letzte = n
        }
    }

    /// Benennt um, ohne etwas zu überschreiben. Netzlaufwerke (SMB) können `RENAME_EXCL` nicht („Operation not supported“):
    /// Dort wird erst nachgesehen, ob der Name frei ist, dann gewöhnlich umbenannt. Bei `false` steht der Grund in `errno`.
    static func umbenennen(_ von: String, nach: String,
                           exklusiv: (String, String) -> Int32 = { renamex_np($0, $1, UInt32(RENAME_EXCL)) }) -> Bool {
        if exklusiv(von, nach) == 0 { return true }
        guard errno == ENOTSUP || errno == EINVAL else { return false }
        // Frei ist der Name nur bei ENOENT. Ein Zeitüberlauf oder Lesefehler im Netz darf nie zum Überschreiben führen.
        var s = stat()
        if lstat(nach, &s) == 0 { errno = EEXIST; return false }
        guard errno == ENOENT else { return false }
        return rename(von, nach) == 0
    }

    /// Entpackt in einen versteckten Zwischenordner und benennt ihn am Ende um. Überschreibt nie (`-k` bzw. `-aos`).
    /// Bei Abbruch oder Fehler wird nur dieser Zwischenordner gelöscht.
    static func entpacken(_ v: Vorschau, bestaetigung: Bestaetigung, speicher: ProtokollSpeicher,
                          papierkorb: Papierkorb = Zusammenfuehren.systemPapierkorb,
                          abbruch: () -> Bool = { false }, passwort: String? = nil,
                          siebenZipPfad: String? = Komprimieren.siebenZip(),
                          fortschritt: (Phase) -> Void = { _ in }) -> Bericht {
        let zielFertig = v.zielPfad
        // Entpackt wird in einen versteckten Zwischenordner: Der Finder liest ihn nicht bei jeder neuen Datei neu ein
        // (auf Netzlaufwerken bremst das sonst alles aus), und unter dem richtigen Namen liegt nie etwas Halbes.
        let ziel = v.zielBasis + "/.ordnerwerk-entpacken-" + String(UUID().uuidString.prefix(8))
        guard mkdir(ziel, 0o755) == 0 else {
            return Bericht(ausgang: .fehler, protokoll: nil, hinweise: [String(cString: strerror(errno))], zielPfad: zielFertig)
        }
        let logURL = FileManager.default.temporaryDirectory.appendingPathComponent("ordnerwerk-bsdtar-\(UUID().uuidString).log")
        FileManager.default.createFile(atPath: logURL.path, contents: nil)
        defer { try? FileManager.default.removeItem(at: logURL) }
        let p = Process()
        let eingabe = Pipe()
        let ausgabe = Pipe()
        let prozent = Prozent()
        let log = try? FileHandle(forWritingTo: logURL)
        p.environment = umgebung()
        // Passwort-ZIP, 7z und RAR: nur 7-Zip. Das Passwort geht über die Leitung, nie über die Befehlszeile, und wird nirgends gespeichert.
        let mitSiebenZip = v.verschluesselt || istSiebenZipFormat(v.archiv)
        if mitSiebenZip {
            guard let sz = siebenZipPfad, !v.verschluesselt || passwort?.isEmpty == false else {
                _ = rmdir(ziel)
                return Bericht(ausgang: .fehler, protokoll: nil, hinweise: [tr(siebenZipPfad == nil ? "arc.err.siebenzip" : "arc.err.passwort")], zielPfad: zielFertig)
            }
            p.executableURL = URL(fileURLWithPath: sz)
            // -aos: nichts überschreiben; -spd: Namen sind keine Muster.
            p.arguments = ["x", "-o" + ziel, "-aos", "-spd", "-bso0", "-bse2", "-bsp1", "--", v.archiv] + (v.auswahl ?? [])
            p.standardInput = eingabe
            p.standardOutput = ausgabe
        } else {
            p.executableURL = URL(fileURLWithPath: bsdtar)
            var args = ["-x", "-k", "--no-same-owner", "-f", v.archiv, "-C", ziel]
            if let a = v.auswahl { args += ["--"] + a.map(muster) }
            p.arguments = args
            p.standardInput = FileHandle.nullDevice
            p.standardOutput = FileHandle.nullDevice
        }
        p.standardError = log ?? FileHandle.nullDevice
        func aufraeumen(_ ausgang: Bericht.Ausgang, _ hinweise: [String]) -> Bericht {
            try? FileManager.default.removeItem(atPath: ziel)   // nur unser eigener, gerade angelegter Zwischenordner
            return Bericht(ausgang: ausgang, protokoll: nil, hinweise: hinweise, zielPfad: zielFertig)
        }
        do { try p.run() } catch { return aufraeumen(.fehler, [error.localizedDescription]) }
        if mitSiebenZip {
            Komprimieren.sendeUndSchliesse(Data(passwort.map { ($0 + "\n").utf8 } ?? "".utf8), an: eingabe.fileHandleForWriting)
            ausgabe.fileHandleForReading.readabilityHandler = { h in
                let d = h.availableData
                if d.isEmpty { h.readabilityHandler = nil } else { prozent.lies(d) }
            }
        }
        defer { ausgabe.fileHandleForReading.readabilityHandler = nil }
        fortschritt(.entpacken(nil))
        var runde = 0
        // bsdtar nennt keine Prozente: Wie weit es im Archiv gelesen hat, sagt das System.
        let archivGroesse = mitSiebenZip ? 0 : DateiStat.lese(v.archiv)?.groesse ?? 0
        // Erst zählen, wenn die erste Datei da ist: Vorher liest bsdtar das Inhaltsverzeichnis am Ende des Archivs.
        var begonnen = false
        var weiteste = 0
        while p.isRunning {
            if let n = prozent.wert { fortschritt(.entpacken(n)) }
            if abbruch() { p.terminate(); p.waitUntilExit(); try? log?.close(); return aufraeumen(.abgebrochen, []) }
            usleep(100_000)
            runde += 1
            if archivGroesse > 0, runde % 5 == 0 {
                if !begonnen { begonnen = !Komprimieren.namenIn(ziel).isEmpty }
                if begonnen, let stelle = Leseposition.in_(v.archiv, pid: p.processIdentifier) {
                    weiteste = max(weiteste, Int(min(99, max(0, stelle) * 100 / archivGroesse)))
                    fortschritt(.entpacken(weiteste))
                }
            }
            // `bsdtar` fragt bei einem unerkannten Passwort-ZIP bei jeder Datei endlos nach: sofort abbrechen.
            if !mitSiebenZip, runde % 5 == 0, ((try? String(contentsOf: logURL, encoding: .utf8)) ?? "").lowercased().contains("passphrase") {
                p.terminate(); p.waitUntilExit(); try? log?.close(); return aufraeumen(.fehler, [tr("arc.err.passwort")])
            }
        }
        try? log?.close()
        let meldungen = ((try? String(contentsOf: logURL, encoding: .utf8)) ?? "").split(separator: "\n").prefix(5).map(String.init)
        // Bei jedem Fehlerstatus nie „fertig“: `bsdtar` legt z. B. bei Passwort-ZIPs Dateien aus lauter Nullbytes an.
        // Der (nur von uns gefüllte) Ordner kommt in den Papierkorb.
        // Ausnahme: Es wurden nur absichtlich unsichere Pfade („..“) verweigert, die schon die Vorschau ausgeschlossen hat.
        if mitSiebenZip && p.terminationStatus != 0 {
            let l = (try? String(contentsOf: logURL, encoding: .utf8)) ?? ""
            if l.contains("Wrong password") { return aufraeumen(.fehler, [tr("arc.err.passwortfalsch")]) }
            return aufraeumen(.fehler, l.split(separator: "\n").filter { $0.contains("ERROR") }.prefix(5).map(String.init))
        }
        fortschritt(.pruefen)
        // 7-Zip meldet auch dann Erfolg, wenn es gewählte Namen nicht findet oder gleich lautende überspringt: nachzählen.
        if mitSiebenZip && zaehleDateien(ziel) < v.erwarteteDateien { return aufraeumen(.fehler, [tr("arc.err.unvollstaendig")]) }
        if mitSiebenZip && !linksBleibenDrin(ziel) { return aufraeumen(.fehler, [tr("arc.err.links")]) }
        if p.terminationStatus != 0 && !nurUnsicherePfadeVerweigert((try? String(contentsOf: logURL, encoding: .utf8)) ?? "") {
            let passwort = ((try? String(contentsOf: logURL, encoding: .utf8)) ?? "").lowercased().contains("passphrase")
            return aufraeumen(.fehler, passwort ? [tr("arc.err.passwort")] : meldungen)
        }
        guard let fp = fingerabdruck(ziel, abbruch: abbruch), !abbruch() else { return aufraeumen(.abgebrochen, meldungen) }
        guard umbenennen(ziel, nach: zielFertig) else { return aufraeumen(.fehler, [String(cString: strerror(errno))]) }
        let proto = Protokoll(id: UUID(), datum: Date(), archiv: v.archiv, ziel: zielFertig, anzahl: v.anzahl, fingerabdruck: fp, rueckgaengigAm: nil)
        try? speicher.speichern(proto)
        return Bericht(ausgang: .fertig, protokoll: proto, hinweise: meldungen, zielPfad: zielFertig)
    }

    static func nurUnsicherePfadeVerweigert(_ log: String) -> Bool {
        let zeilen = log.split(separator: "\n").filter { !$0.contains("Error exit delayed") }
        return !zeilen.isEmpty && zeilen.allSatisfy { $0.contains("Path contains '..'") }
    }

    // MARK: Rückgängig

    enum RueckgaengigErgebnis: Sendable, Equatable { case zurueck, fehlt, geaendert, fehler, schonErledigt }

    /// Legt den entpackten Ordner in den Papierkorb, aber nur, wenn noch alles genau so darin liegt wie nach dem Entpacken.
    static func rueckgaengig(_ p: Protokoll, speicher: ProtokollSpeicher, papierkorb: Papierkorb = Zusammenfuehren.systemPapierkorb) -> RueckgaengigErgebnis {
        guard p.rueckgaengigAm == nil else { return .schonErledigt }
        guard DateiStat.lese(p.ziel)?.art == .ordner else { return .fehlt }
        guard fingerabdruck(p.ziel) == p.fingerabdruck else { return .geaendert }
        do {
            guard try papierkorb(URL(fileURLWithPath: p.ziel)) != nil else { return .fehler }
        } catch { return .fehler }
        var neu = p
        neu.rueckgaengigAm = Date()
        try? speicher.speichern(neu)
        return .zurueck
    }
}
