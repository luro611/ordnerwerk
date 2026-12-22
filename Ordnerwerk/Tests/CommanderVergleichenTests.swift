import Testing
import Foundation
import Darwin
@testable import Ordnerwerk

/// Muss-Tests Schritt 7 (ENTWURF 10.13): Vergleichen (F9) — neu, geändert, nur drüben, gleich; Zeittoleranz 2 s; Prüfsumme bei
/// gleicher Größe; Symlink und Paket; der Vergleich ändert nichts am Dateisystem. Alles auf temporären Ordnern.
@MainActor @Suite struct CommanderVergleichenTests {
    func bytes(_ s: String) -> [UInt8] { Array(s.utf8) }
    func zeit(_ pfad: String, sekunden: Double) {
        let s = Int(sekunden.rounded(.down)), us = Int((sekunden - Double(s)) * 1_000_000)
        var t = [timeval(tv_sec: s, tv_usec: Int32(us)), timeval(tv_sec: s, tv_usec: Int32(us))]
        #expect(utimes(pfad, &t) == 0)
    }
    func vergleiche(_ w: SWelt, _ o: Commander.VergleichOptionen = .init()) throws -> Commander.VergleichErgebnis {
        try Commander.Vergleich.vergleiche(links: Commander.Pfad(w.src), rechts: Commander.Pfad(w.dst), fs: w.ds, optionen: o)
    }
    func urteil(_ e: Commander.VergleichErgebnis, _ name: String) -> Commander.VergleichUrteil? {
        e.zeilen.first { $0.links == bytes(name) || $0.rechts == bytes(name) }?.urteil
    }
    let basis = 1_700_000_000.0

    @Test func neuGeaendertNurDruebenUndGleichWerdenUnterschieden() throws {
        let w = try SWelt()
        try w.datei("src/gleich.txt", "gleich"); try w.datei("dst/gleich.txt", "gleich")
        try w.datei("src/links-neuer.txt", "neu!"); try w.datei("dst/links-neuer.txt", "alt")
        try w.datei("src/rechts-neuer.txt", "alt"); try w.datei("dst/rechts-neuer.txt", "neu!")
        try w.datei("src/nur-hier.txt"); try w.datei("dst/nur-drueben.txt")
        for n in ["gleich.txt"] { zeit(w.b.p("src/" + n), sekunden: basis); zeit(w.b.p("dst/" + n), sekunden: basis) }
        zeit(w.b.p("src/links-neuer.txt"), sekunden: basis + 600); zeit(w.b.p("dst/links-neuer.txt"), sekunden: basis)
        zeit(w.b.p("src/rechts-neuer.txt"), sekunden: basis); zeit(w.b.p("dst/rechts-neuer.txt"), sekunden: basis + 600)
        let e = try vergleiche(w)
        #expect(urteil(e, "gleich.txt") == .gleich)
        #expect(urteil(e, "links-neuer.txt") == .linksNeuer)
        #expect(urteil(e, "rechts-neuer.txt") == .rechtsNeuer)
        #expect(urteil(e, "nur-hier.txt") == .nurLinks)
        #expect(urteil(e, "nur-drueben.txt") == .nurRechts)
        // F9 (Standard): hier „nur hier“ und „neuer“, drüben „nur dort“ und „neuer“.
        let m = e.markierungen(.standard)
        #expect(m.links == [bytes("links-neuer.txt"), bytes("nur-hier.txt")])
        #expect(m.rechts == [bytes("rechts-neuer.txt"), bytes("nur-drueben.txt")])
        #expect(e.markierungen(.nurHier).links == [bytes("nur-hier.txt")] && e.markierungen(.nurHier).rechts == [bytes("nur-drueben.txt")])
        #expect(e.markierungen(.neuere).links == [bytes("links-neuer.txt")] && e.markierungen(.neuere).rechts == [bytes("rechts-neuer.txt")])
        let u = e.markierungen(.unterschiede)
        #expect(u.links == [bytes("links-neuer.txt"), bytes("nur-hier.txt"), bytes("rechts-neuer.txt")])
        #expect(u.rechts == [bytes("links-neuer.txt"), bytes("nur-drueben.txt"), bytes("rechts-neuer.txt")])
    }

    @Test func zeittoleranzVonZweiSekundenStandardUndEinstellbar() throws {
        let w = try SWelt()
        // Gleiche Größe, Zeiten 2 s auseinander: noch gleich; 3 s: neuer.
        try w.datei("src/zwei.txt", "xx"); try w.datei("dst/zwei.txt", "xx")
        zeit(w.b.p("src/zwei.txt"), sekunden: basis + 2); zeit(w.b.p("dst/zwei.txt"), sekunden: basis)
        try w.datei("src/drei.txt", "xx"); try w.datei("dst/drei.txt", "xx")
        zeit(w.b.p("src/drei.txt"), sekunden: basis + 3); zeit(w.b.p("dst/drei.txt"), sekunden: basis)
        // Gleich große Dateien mit Bruchteilen von Sekunden (FAT-Rundung auf 2 s).
        try w.datei("src/bruch.txt", "xx"); try w.datei("dst/bruch.txt", "xx")
        zeit(w.b.p("src/bruch.txt"), sekunden: basis + 1.9); zeit(w.b.p("dst/bruch.txt"), sekunden: basis)
        let e = try vergleiche(w)
        #expect(urteil(e, "zwei.txt") == .gleich && urteil(e, "bruch.txt") == .gleich)
        #expect(urteil(e, "drei.txt") == .linksNeuer)
        var o = Commander.VergleichOptionen(); o.toleranzSekunden = 5
        #expect(urteil(try vergleiche(w, o), "drei.txt") == .gleich)
        o.toleranzSekunden = 0
        #expect(urteil(try vergleiche(w, o), "bruch.txt") == .linksNeuer)
    }

    @Test func andereGroesseBeiGleicherZeitIstUngleichUndWirdBeiderseitsMarkiert() throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "kurz"); try w.datei("dst/a.txt", "deutlich laenger")
        zeit(w.b.p("src/a.txt"), sekunden: basis); zeit(w.b.p("dst/a.txt"), sekunden: basis)
        let e = try vergleiche(w)
        #expect(urteil(e, "a.txt") == .ungleich)
        #expect(e.markierungen(.standard).links == [bytes("a.txt")] && e.markierungen(.standard).rechts == [bytes("a.txt")])
        #expect(e.markierungen(.neuere).links.isEmpty && e.markierungen(.nurHier).links.isEmpty)
    }

    @Test func pruefsummeNurBeiGleicherGroesseEntscheidetUeberDenInhalt() throws {
        let w = try SWelt()
        // Gleiche Größe und Zeit, aber anderer Inhalt: ohne Prüfsumme „gleich“, mit Prüfsumme „ungleich“.
        try w.datei("src/inhalt.txt", "AAAA"); try w.datei("dst/inhalt.txt", "BBBB")
        zeit(w.b.p("src/inhalt.txt"), sekunden: basis); zeit(w.b.p("dst/inhalt.txt"), sekunden: basis)
        // Gleicher Inhalt, andere Zeit: mit Prüfsumme „gleich“.
        try w.datei("src/zeit.txt", "CCCC"); try w.datei("dst/zeit.txt", "CCCC")
        zeit(w.b.p("src/zeit.txt"), sekunden: basis + 900); zeit(w.b.p("dst/zeit.txt"), sekunden: basis)
        // Andere Größe: nie eine Prüfsumme gelesen.
        try w.datei("src/groesse.txt", "kurz"); try w.datei("dst/groesse.txt", "viel laenger")
        zeit(w.b.p("src/groesse.txt"), sekunden: basis); zeit(w.b.p("dst/groesse.txt"), sekunden: basis)
        let ohne = try vergleiche(w)
        #expect(urteil(ohne, "inhalt.txt") == .gleich && urteil(ohne, "zeit.txt") == .linksNeuer)
        var o = Commander.VergleichOptionen(); o.pruefsumme = true
        let mit = try vergleiche(w, o)
        #expect(urteil(mit, "inhalt.txt") == .ungleich)
        #expect(urteil(mit, "zeit.txt") == .gleich)
        #expect(urteil(mit, "groesse.txt") == .ungleich)
        // Gelesen wurde nur bei gleicher Größe.
        let zaehler = ZaehlDS(w.ds)
        _ = try Commander.Vergleich.vergleiche(links: Commander.Pfad(w.src), rechts: Commander.Pfad(w.dst), fs: zaehler, optionen: o)
        #expect(zaehler.summen == 4, "Prüfsummen gelesen: \(zaehler.summen)")           // zwei Paare mit gleicher Größe
    }

    @Test func dateienNurInICloudWerdenNieGelesen() throws {
        let w = try SWelt()
        try w.datei("src/wolke.txt", "AAAA"); try w.datei("dst/wolke.txt", "BBBB")
        zeit(w.b.p("src/wolke.txt"), sekunden: basis); zeit(w.b.p("dst/wolke.txt"), sekunden: basis)
        w.ds.kennungFlags = [:]
        let eigen = FlagDS(w.ds, flag: Commander.Eintrag.flagDataless, bei: [Commander.Pfad(w.b.p("src/wolke.txt")).name])
        var o = Commander.VergleichOptionen(); o.pruefsumme = true
        let zaehler = ZaehlDS(eigen)
        let e = try Commander.Vergleich.vergleiche(links: Commander.Pfad(w.src), rechts: Commander.Pfad(w.dst), fs: zaehler, optionen: o)
        #expect(zaehler.summen == 0, "eine Datei nur in iCloud wurde gelesen (und damit heruntergeladen)")
        #expect(urteil(e, "wolke.txt") == .gleich)             // nur nach Größe und Zeit
    }

    @Test func ordnerUndPaketeNurNachNamenSymlinksNachInhalt() throws {
        let w = try SWelt()
        try w.datei("src/o/a.txt", "1"); try w.datei("dst/o/ganz-anders.txt", "2")          // gleicher Ordnername: gleich
        try w.datei("src/P.app/Contents/x", "1"); try w.datei("dst/P.app/Contents/y", "22")  // Paket: wie ein Ordner nach Namen
        try w.ordner("src/nurordner")
        try w.b.link("src/l1", auf: "ziel-a"); try w.b.link("dst/l1", auf: "ziel-a")           // gleicher Link
        try w.b.link("src/l2", auf: "ziel-a"); try w.b.link("dst/l2", auf: "ziel-b")           // anderer Link
        try w.datei("src/art", "Datei"); try w.ordner("dst/art")                              // Datei gegen Ordner
        try w.datei("src/ld", "Datei"); try w.b.link("dst/ld", auf: "ld")                     // Datei gegen Link
        let e = try vergleiche(w)
        #expect(urteil(e, "o") == .gleich && urteil(e, "P.app") == .gleich)
        #expect(urteil(e, "nurordner") == .nurLinks)
        #expect(urteil(e, "l1") == .gleich && urteil(e, "l2") == .ungleich)
        #expect(urteil(e, "art") == .artVerschieden && urteil(e, "ld") == .artVerschieden)
        // Ein Link wird nie verfolgt: ein Link auf einen Ordner ist ein Link, kein Ordner.
        try w.b.link("src/zumordner", auf: w.dst); try w.ordner("dst/zumordner")
        #expect(urteil(try vergleiche(w), "zumordner") == .artVerschieden)
        let m = e.markierungen(.standard)
        #expect(m.links.contains(bytes("art")) && m.rechts.contains(bytes("art")) && !m.links.contains(bytes("o")))
    }

    @Test func namenMitUnicodeUndGrossKleinWerdenNachVolumeEigenschaftZugeordnet() throws {
        let w = try SWelt()
        let nfd = "e\u{301}.txt", nfc = "\u{e9}.txt"
        // Zwei Seiten, auf denen derselbe Name in NFC und NFD steht (z. B. APFS gegen ein Laufwerk, das NFD speichert): derselbe Eintrag.
        try w.datei("src/" + nfd, "E")
        try w.datei("dst/" + nfc, "E")
        let e = try vergleiche(w)
        #expect(e.zeilen.count == 1, "NFC und NFD gelten als derselbe Name: \(e.zeilen)")
        // Groß-/Kleinschreibung: auf Volumes ohne Unterscheidung derselbe Name, mit Unterscheidung zwei.
        let w2 = try SWelt()
        try w2.datei("src/Foto.jpg", "F")
        try w2.datei("dst/foto.jpg", "F")
        var o = Commander.VergleichOptionen(); o.grossKleinUnterscheidend = false
        #expect(try vergleiche(w2, o).zeilen.count == 1)
        o.grossKleinUnterscheidend = true
        let z = try vergleiche(w2, o)
        #expect(Set(z.zeilen.map(\.urteil)) == [.nurLinks, .nurRechts])
    }

    @Test func vergleichAendertNichtsAmDateisystem() throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "AAAA"); try w.datei("dst/a.txt", "BBBB")
        try w.datei("src/o/b.txt"); try w.datei("dst/c.txt"); try w.b.link("src/l", auf: "a.txt")
        zeit(w.b.p("src/a.txt"), sekunden: basis); zeit(w.b.p("dst/a.txt"), sekunden: basis)
        func abbild() -> [String] {
            var r: [String] = []
            guard let e = FileManager.default.enumerator(atPath: w.b.pfad) else { return r }
            for case let rel as String in e {
                var s = stat()
                guard lstat(w.b.p(rel), &s) == 0 else { continue }
                r.append("\(rel):\(s.st_mode):\(s.st_size):\(s.st_mtimespec.tv_sec).\(s.st_mtimespec.tv_nsec):\(s.st_ino)")
            }
            return r.sorted()
        }
        let vorher = abbild()
        w.ds.zuruecksetzen()
        for m in Commander.VergleichModus.allCases {
            var o = Commander.VergleichOptionen(); o.pruefsumme = true
            _ = try vergleiche(w, o).markierungen(m)
        }
        // Weder ein verändernder Aufruf der Dateisystem-Schnittstelle noch ein anderer Stand des Baums (auch kein neues Journal).
        #expect(w.ds.anzahlSchritte == 0 && w.ds.namen.isEmpty)
        #expect(abbild() == vorher)
        #expect(w.journalDateien().isEmpty)
    }

    @Test func abbruchBeendetDenVergleichMitAbgebrochen() throws {
        let w = try SWelt()
        for i in 0..<20 { try w.datei("src/f\(i).txt", "x"); try w.datei("dst/f\(i).txt", "x") }
        var o = Commander.VergleichOptionen(); o.abbruch = { true }
        #expect(throws: Commander.DateiFehler.abgebrochen) { _ = try vergleiche(w, o) }
    }

    // MARK: Oberfläche

    func steuerung(_ w: SWelt) -> CommanderSteuerung {
        let d = UserDefaults(suiteName: "cmd-test-\(UUID().uuidString)")!
        return CommanderSteuerung(defaults: d, volumes: w.vol, umgebung: { w.umgebung }, dateisystem: w.ds, journalOrdner: w.journal)
    }
    func warte(_ bedingung: () -> Bool, _ sek: Double = 8) async throws {
        let ende = Date().addingTimeInterval(sek)
        while !bedingung(), Date() < ende { try await Task.sleep(for: .milliseconds(20)) }
    }

    @Test func f9MarkiertInBeidenPanelsUndStartetNichtsAnderes() async throws {
        let w = try SWelt()
        try w.datei("src/nur-hier.txt"); try w.datei("dst/nur-drueben.txt")
        try w.datei("src/gleich.txt", "g"); try w.datei("dst/gleich.txt", "g")
        zeit(w.b.p("src/gleich.txt"), sekunden: basis); zeit(w.b.p("dst/gleich.txt"), sekunden: basis)
        let s = steuerung(w)
        s.links.gehe(zu: w.src); s.rechts.gehe(zu: w.dst)
        try await warte { s.links.zustand == .fertig && s.rechts.zustand == .fertig && s.links.pfad == w.src && s.rechts.pfad == w.dst }
        w.ds.zuruecksetzen()
        s.fuehreAus(.vergleichen, in: .links)
        try await warte { s.hinweisText != nil }
        #expect(s.links.markierte.map(\.name) == ["nur-hier.txt"])
        #expect(s.rechts.markierte.map(\.name) == ["nur-drueben.txt"])
        #expect(s.anfrage == nil && !s.lauf.aktiv && w.ds.anzahlSchritte == 0 && w.journalDateien().isEmpty)
        // Menüvariante „Unterschiede“ ersetzt die Markierung (nichts kommt dazu).
        s.vergleichen(.nurHier)
        try await warte { !s.vergleichLaeuft }
        #expect(s.links.markierte.map(\.name) == ["nur-hier.txt"])
    }
}

/// Zählt die Prüfsummen-Aufrufe (liest nichts anderes mit).
final class ZaehlDS: CommanderDateisystem, @unchecked Sendable {
    let innen: CommanderDateisystem
    private let lock = NSLock()
    private var n = 0
    var summen: Int { lock.lock(); defer { lock.unlock() }; return n }
    init(_ i: CommanderDateisystem) { innen = i }
    func kennung(_ p: Commander.Pfad) throws -> Commander.Kennung? { try innen.kennung(p) }
    func eintraege(in ordner: Commander.Pfad) throws -> [Commander.OrdnerEintrag] { try innen.eintraege(in: ordner) }
    func linkInhalt(_ p: Commander.Pfad) throws -> [UInt8] { try innen.linkInhalt(p) }
    func linkZeigtInsLeere(_ p: Commander.Pfad) -> Bool { innen.linkZeigtInsLeere(p) }
    func pruefsumme(_ p: Commander.Pfad, abbruch: @Sendable () -> Bool) throws -> Data {
        lock.lock(); n += 1; lock.unlock()
        return try innen.pruefsumme(p, abbruch: abbruch)
    }
    func identitaetskette(_ ordner: Commander.Pfad) throws -> [Commander.Identitaet] { try innen.identitaetskette(ordner) }
    func kanonisch(_ p: Commander.Pfad) -> Commander.Pfad { innen.kanonisch(p) }
    func freierPlatz(bei p: Commander.Pfad) -> Int64? { innen.freierPlatz(bei: p) }
    func schreibbar(_ ordner: Commander.Pfad) -> Bool { innen.schreibbar(ordner) }
    func papierkorbOrdner(fuer p: Commander.Pfad) -> Commander.Pfad? { innen.papierkorbOrdner(fuer: p) }
    func ordnerAnlegen(_ p: Commander.Pfad, modus: UInt16, eltern: Commander.Kennung?) throws { try innen.ordnerAnlegen(p, modus: modus, eltern: eltern) }
    func zwischendateiKopieren(von q: Commander.Pfad, erwartet: Commander.Kennung, nach tmp: Commander.Pfad, elternZiel: Commander.Kennung?,
                               abbruch: @escaping @Sendable () -> Bool, bytes: @escaping @Sendable (Int64) -> Void) throws -> Commander.Kennung {
        try innen.zwischendateiKopieren(von: q, erwartet: erwartet, nach: tmp, elternZiel: elternZiel, abbruch: abbruch, bytes: bytes)
    }
    func linkAnlegen(inhalt: [UInt8], an p: Commander.Pfad, eltern: Commander.Kennung?) throws { try innen.linkAnlegen(inhalt: inhalt, an: p, eltern: eltern) }
    func umbenennen(von: Commander.Pfad, nach: Commander.Pfad, modus: Commander.Umbenennen, elternVon: Commander.Kennung?, elternNach: Commander.Kennung?) throws {
        try innen.umbenennen(von: von, nach: nach, modus: modus, elternVon: elternVon, elternNach: elternNach)
    }
    func attributeUebertragen(von q: Commander.Pfad, auf z: Commander.Pfad) throws -> Int32 { try innen.attributeUebertragen(von: q, auf: z) }
    func zwischendateiEntfernen(_ p: Commander.Pfad, erwartet: Commander.Kennung) throws { try innen.zwischendateiEntfernen(p, erwartet: erwartet) }
    func papierkorb(_ p: Commander.Pfad) throws -> Commander.Pfad { try innen.papierkorb(p) }
    func sync(_ p: Commander.Pfad, voll: Bool) throws { try innen.sync(p, voll: voll) }
    func tauschen(a: Commander.Pfad, b: Commander.Pfad, elternA: Commander.Kennung?, elternB: Commander.Kennung?) throws { try innen.tauschen(a: a, b: b, elternA: elternA, elternB: elternB) }
    func attributeUebertragen(von q: Commander.Pfad, auf z: Commander.Pfad, zeiten: Bool) throws -> Int32 { try innen.attributeUebertragen(von: q, auf: z, zeiten: zeiten) }
    func erstelldatumSetzen(_ p: Commander.Pfad, ns: Int64) throws { try innen.erstelldatumSetzen(p, ns: ns) }
    func zeitenSetzen(_ p: Commander.Pfad, zugriffNs: Int64, aenderungNs: Int64) throws { try innen.zeitenSetzen(p, zugriffNs: zugriffNs, aenderungNs: aenderungNs) }
    func rechteUebernehmen(von q: Commander.Pfad, auf z: Commander.Pfad) throws -> Int32 { try innen.rechteUebernehmen(von: q, auf: z) }
    func dateiAnlegen(_ p: Commander.Pfad, inhalt: Data, eltern: Commander.Kennung?) throws -> Commander.Kennung { try innen.dateiAnlegen(p, inhalt: inhalt, eltern: eltern) }
    func aclEntfernen(_ p: Commander.Pfad) throws { try innen.aclEntfernen(p) }
    func modusSetzen(_ p: Commander.Pfad, modus: UInt16) throws { try innen.modusSetzen(p, modus: modus) }
    func leerenOrdnerEntfernen(_ p: Commander.Pfad, erwartet: Commander.Kennung) throws { try innen.leerenOrdnerEntfernen(p, erwartet: erwartet) }
}

/// Gibt Einträgen mit bestimmten Namen das Flag „nur in iCloud“ (in `eintraege`), ohne sie wirklich so anzulegen.
final class FlagDS: CommanderDateisystem, @unchecked Sendable {
    let innen: CommanderDateisystem
    let flag: UInt32
    let namen: Set<[UInt8]>
    init(_ i: CommanderDateisystem, flag: UInt32, bei namen: [[UInt8]]) { innen = i; self.flag = flag; self.namen = Set(namen) }
    func kennung(_ p: Commander.Pfad) throws -> Commander.Kennung? { try innen.kennung(p) }
    func eintraege(in ordner: Commander.Pfad) throws -> [Commander.OrdnerEintrag] {
        try innen.eintraege(in: ordner).map { e in
            var e = e
            if namen.contains(e.name) { e.kennung.flags |= flag }
            return e
        }
    }
    func linkInhalt(_ p: Commander.Pfad) throws -> [UInt8] { try innen.linkInhalt(p) }
    func linkZeigtInsLeere(_ p: Commander.Pfad) -> Bool { innen.linkZeigtInsLeere(p) }
    func pruefsumme(_ p: Commander.Pfad, abbruch: @Sendable () -> Bool) throws -> Data { try innen.pruefsumme(p, abbruch: abbruch) }
    func identitaetskette(_ ordner: Commander.Pfad) throws -> [Commander.Identitaet] { try innen.identitaetskette(ordner) }
    func kanonisch(_ p: Commander.Pfad) -> Commander.Pfad { innen.kanonisch(p) }
    func freierPlatz(bei p: Commander.Pfad) -> Int64? { innen.freierPlatz(bei: p) }
    func schreibbar(_ ordner: Commander.Pfad) -> Bool { innen.schreibbar(ordner) }
    func papierkorbOrdner(fuer p: Commander.Pfad) -> Commander.Pfad? { innen.papierkorbOrdner(fuer: p) }
    func ordnerAnlegen(_ p: Commander.Pfad, modus: UInt16, eltern: Commander.Kennung?) throws { try innen.ordnerAnlegen(p, modus: modus, eltern: eltern) }
    func zwischendateiKopieren(von q: Commander.Pfad, erwartet: Commander.Kennung, nach tmp: Commander.Pfad, elternZiel: Commander.Kennung?,
                               abbruch: @escaping @Sendable () -> Bool, bytes: @escaping @Sendable (Int64) -> Void) throws -> Commander.Kennung {
        try innen.zwischendateiKopieren(von: q, erwartet: erwartet, nach: tmp, elternZiel: elternZiel, abbruch: abbruch, bytes: bytes)
    }
    func linkAnlegen(inhalt: [UInt8], an p: Commander.Pfad, eltern: Commander.Kennung?) throws { try innen.linkAnlegen(inhalt: inhalt, an: p, eltern: eltern) }
    func umbenennen(von: Commander.Pfad, nach: Commander.Pfad, modus: Commander.Umbenennen, elternVon: Commander.Kennung?, elternNach: Commander.Kennung?) throws {
        try innen.umbenennen(von: von, nach: nach, modus: modus, elternVon: elternVon, elternNach: elternNach)
    }
    func attributeUebertragen(von q: Commander.Pfad, auf z: Commander.Pfad) throws -> Int32 { try innen.attributeUebertragen(von: q, auf: z) }
    func zwischendateiEntfernen(_ p: Commander.Pfad, erwartet: Commander.Kennung) throws { try innen.zwischendateiEntfernen(p, erwartet: erwartet) }
    func papierkorb(_ p: Commander.Pfad) throws -> Commander.Pfad { try innen.papierkorb(p) }
    func sync(_ p: Commander.Pfad, voll: Bool) throws { try innen.sync(p, voll: voll) }
    func tauschen(a: Commander.Pfad, b: Commander.Pfad, elternA: Commander.Kennung?, elternB: Commander.Kennung?) throws { try innen.tauschen(a: a, b: b, elternA: elternA, elternB: elternB) }
    func attributeUebertragen(von q: Commander.Pfad, auf z: Commander.Pfad, zeiten: Bool) throws -> Int32 { try innen.attributeUebertragen(von: q, auf: z, zeiten: zeiten) }
    func erstelldatumSetzen(_ p: Commander.Pfad, ns: Int64) throws { try innen.erstelldatumSetzen(p, ns: ns) }
    func zeitenSetzen(_ p: Commander.Pfad, zugriffNs: Int64, aenderungNs: Int64) throws { try innen.zeitenSetzen(p, zugriffNs: zugriffNs, aenderungNs: aenderungNs) }
    func rechteUebernehmen(von q: Commander.Pfad, auf z: Commander.Pfad) throws -> Int32 { try innen.rechteUebernehmen(von: q, auf: z) }
    func dateiAnlegen(_ p: Commander.Pfad, inhalt: Data, eltern: Commander.Kennung?) throws -> Commander.Kennung { try innen.dateiAnlegen(p, inhalt: inhalt, eltern: eltern) }
    func aclEntfernen(_ p: Commander.Pfad) throws { try innen.aclEntfernen(p) }
    func modusSetzen(_ p: Commander.Pfad, modus: UInt16) throws { try innen.modusSetzen(p, modus: modus) }
    func leerenOrdnerEntfernen(_ p: Commander.Pfad, erwartet: Commander.Kennung) throws { try innen.leerenOrdnerEntfernen(p, erwartet: erwartet) }
}
