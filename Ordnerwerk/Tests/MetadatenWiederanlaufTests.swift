import Testing
import Foundation
import Darwin
@testable import Ordnerwerk

/// Block 5c: Wiederanlauf (Entwurf 9.2/9.3), Start-Prüfung (Schritt 0) und die Kill-Punkt-Tests der ganzen Kette.
/// Alles in Wegwerf-Ordnern mit erfundenen Dateien; die Datei-Operationen gehen über das Test-Dateisystem (Kill-Punkte).
@Suite("Metadaten: Wiederanlauf")
struct MetadatenWiederanlaufTests {
    typealias WA = MetadatenWiederanlauf

    // MARK: Hilfen

    final class Einmal: @unchecked Sendable {
        private let l = NSLock(); private var n = 0
        func erstesMal() -> Bool { l.lock(); defer { l.unlock() }; n += 1; return n == 1 }
    }

    /// Ändert das Original einmalig im Swap-Fenster (löst die Rückkehr mit `tausch.rueck` aus).
    static let fremd = "fremd-im-fenster"
    private func fensterHook(_ w: PWelt) {
        let pfad = w.bildPfad, e = Einmal()
        w.ds.hookVor["tauschen"] = { if e.erstesMal() { try? Data(Self.fremd.utf8).write(to: URL(fileURLWithPath: pfad)) } }
    }

    private func sperre(_ w: PWelt) throws -> URL {
        let o = w.b.p("sperre")
        try FileManager.default.createDirectory(atPath: o, withIntermediateDirectories: true)
        return URL(fileURLWithPath: o)
    }

    private func analyse(_ w: PWelt) throws -> WA.Befund { try WA.analysiere(w.journalURL, fs: w.ds, volumes: w.vol) }
    private func datei(_ w: PWelt) throws -> WA.Datei { try #require(try analyse(w).dateien.first { $0.nr == 1 }, "keine offene Datei im Journal") }

    @discardableResult
    private func schritt(_ w: PWelt, _ a: WA.Aktion) throws -> WA.Befund? {
        w.ds.zuruecksetzen()
        return try WA.fuehreAus(.aktion(a), journal: w.journalURL, fs: w.ds, volumes: w.vol, sperreOrdner: try sperre(w))
    }

    /// Index (1-basiert) des n-ten Aufrufs mit diesem Namen im Test-Dateisystem.
    private func index(_ ds: TestDS, _ name: String, _ n: Int = 1) -> Int? {
        var z = 0
        for (i, x) in ds.namen.enumerated() where x == name { z += 1; if z == n { return i + 1 } }
        return nil
    }

    private func stopp(_ m: PWelt.Modus, vor: Bool = false, bei name: String, nr n: Int = 1, einrichten: ((PWelt) -> Void)? = nil,
                       nachDemAbsturz: ((PWelt) throws -> Void)? = nil) throws -> PWelt {
        let basis = try PWelt(m)
        einrichten?(basis)
        _ = try basis.lauf()
        let i = try #require(index(basis.ds, name, n), "\(m): kein Schritt \(name) #\(n) in \(basis.ds.namen)")
        let w = try PWelt(m)
        einrichten?(w)
        if vor { w.ds.absturzVor = i } else { w.ds.absturzNach = i }
        let d = try w.planDatei()
        do { _ = try w.pipeline(d).ausfuehren(); Issue.record("\(m): kein Absturz bei \(name)") } catch is Commander.SimulierterAbsturz {}
        w.ds.zuruecksetzen()
        try nachDemAbsturz?(w)
        return w
    }

    private func imPapierkorb(_ w: PWelt) -> [String] {
        let t = w.b.p("trash")
        return ((try? FileManager.default.contentsOfDirectory(atPath: t)) ?? []).compactMap { w.inhalt(t + "/" + $0) }
    }

    private func journalHat(_ w: PWelt, _ t: String, _ s: String? = nil) -> Bool {
        w.journalInhalt.zeilen.contains { $0.t == t && (s == nil || $0.s == s) }
    }

    // MARK: Tabelle 9.3, Zeile für Zeile

    @Test("WiederanlaufTabelle: arbeit, Ziel wie im Journal, nichts angelegt → nicht begonnen, nur nachtragen")
    func zeile1OhneReste() throws {
        for m in PWelt.Modus.allCases {
            let w = try stopp(m, vor: true, bei: "ordnerAnlegen")
            let d = try datei(w)
            #expect(d.status == .nichtBegonnen, "\(m): \(d.status)")
            #expect(d.reste.isEmpty, "\(m)")
            #expect(d.angebote == [.eintragNachtragen(nr: 1)], "\(m): \(d.angebote)")
        }
    }

    @Test("WiederanlaufTabelle: arbeit mit Arbeitskopie → Reste (W) in den Papierkorb, danach nachtragen")
    func zeile1MitReste() throws {
        for m in PWelt.Modus.allCases {
            let w = try stopp(m, bei: m == .neu ? "dateiAnlegen" : "zwischendateiKopieren")
            let d = try datei(w)
            #expect(d.status == .nichtBegonnen, "\(m): \(d.status)")
            #expect(d.reste.count == 1, "\(m): \(d.reste.map(\.pfad.text))")
            #expect(d.angebote == [.resteInPapierkorb(nr: 1)], "\(m)")
            let unsere = d.reste.first.flatMap { w.inhalt($0.pfad.text) }
            let b = try #require(try schritt(w, .resteInPapierkorb(nr: 1)))
            #expect(imPapierkorb(w).contains(unsere ?? "?"), "\(m): W liegt im Papierkorb")
            #expect(b.dateien.first?.angebote == [.eintragNachtragen(nr: 1)], "\(m)")
            #expect(!w.gibtEs(w.ordner + "/.ordnerwerk-tmp"), "\(m): leerer Arbeitsordner entfernt")
            _ = try schritt(w, .eintragNachtragen(nr: 1))
            #expect(journalHat(w, "fehler"), "\(m)")
            #expect(try analyse(w).dateien.isEmpty, "\(m): erledigt")
            #expect(w.invariante().isEmpty, "\(m)")
            if m != .neu { #expect(w.inhalt(w.zielPfad) == w.original, "\(m)") }
        }
    }

    @Test("WiederanlaufTabelle: Kopie-Betriebsart mit s=sicherung, ohne tausch → S-tmp und S in den Papierkorb (nie unlink)")
    func kopieSicherungOhneTauschImPapierkorb() throws {
        // vor und nach `absicht s=sicherung`: vor dem Umbenennen S-tmp→S (Absicht steht) und danach (S liegt da)
        for vor in [true, false] {
            let w = try stopp(.ersetzenKopie, vor: vor, bei: "umbenennen", nr: 1)
            let d = try datei(w)
            #expect(d.status == .nichtBegonnen, "vor=\(vor): \(d.status)")
            #expect(journalHat(w, "absicht", "sicherung"))
            let namen = d.reste.map { String(decoding: $0.pfad.name, as: UTF8.self) }
            #expect(namen.count == 2, "vor=\(vor): W und S-tmp bzw. S: \(namen)")
            #expect(namen.contains("bild.jpg") == !vor, "vor=\(vor): nach dem Umbenennen heißt die Kopie wie das Ziel: \(namen)")
            #expect(d.angebote == [.resteInPapierkorb(nr: 1)])
            let unlinksVorher = w.ds.namen.filter { $0 == "zwischendateiEntfernen" }.count
            try schritt(w, .resteInPapierkorb(nr: 1))
            #expect(w.ds.namen.filter { $0 == "zwischendateiEntfernen" }.count == unlinksVorher, "Reste nie per unlink")
            #expect(w.ds.namen.contains("papierkorb"))
            #expect(imPapierkorb(w).filter { $0 == w.original }.count == 1, "die Sicherungskopie liegt im Papierkorb")
            #expect(w.inhalt(w.zielPfad) == w.original, "Ziel bleibt das Original")
            #expect(!w.gibtEs(w.ordner + "/.ordnerwerk-sicherung"), "leere Sicherungsordner entfernt")
        }
    }

    @Test("killPunkt: Absturz vor `absicht s=sicherung` (S-tmp ohne Journaleintrag) wird gefunden")
    func sicherungVorAbsicht() throws {
        // Der Schritt davor ist der `syncVoll` der Sicherungskopie: danach folgt im Code `absicht s=sicherung`.
        let basis = try PWelt(.ersetzenKopie)
        _ = try basis.lauf()
        let namen = basis.ds.namen
        let iUmb = try #require(namen.firstIndex(of: "umbenennen"))
        // letzter syncVoll vor dem ersten Umbenennen = Sicherungskopie
        let iSync = try #require(namen[..<iUmb].lastIndex(of: "syncVoll"))
        let w = try PWelt(.ersetzenKopie)
        w.ds.absturzNach = iSync + 1
        let d = try w.planDatei()
        do { _ = try w.pipeline(d).ausfuehren() } catch is Commander.SimulierterAbsturz {}
        #expect(!journalHat(w, "absicht", "sicherung"), "Absicht steht noch nicht")
        w.ds.zuruecksetzen()
        let e = try datei(w)
        #expect(e.status == .nichtBegonnen)
        #expect(e.reste.count == 2, "W und die unprotokollierte S-tmp: \(e.reste.map(\.pfad.text))")
        try schritt(w, .resteInPapierkorb(nr: 1))
        #expect(imPapierkorb(w).filter { $0 == w.original }.count == 1)
        #expect(w.inhalt(w.zielPfad) == w.original)
    }

    @Test("WiederanlaufTabelle: Ziel mit dritter Kennung (arbeit): unklar, nur Reste")
    func arbeitDritteKennung() throws {
        let w = try stopp(.swapKlon, bei: "zwischendateiKopieren")
        // jemand ersetzt die Datei durch eine andere (neue Inode)
        try Data("dritte".utf8).write(to: URL(fileURLWithPath: w.b.p("dritte")))
        #expect(rename(w.b.p("dritte"), w.bildPfad) == 0)
        let d = try datei(w)
        #expect(d.status == .unklar && d.hinweis == .dritteKennung, "\(d.status) \(d.hinweis)")
        #expect(d.angebote == [.resteInPapierkorb(nr: 1)], "\(d.angebote)")
        #expect(d.reste.count == 1)
        // Ziel fehlt ganz
        let v = try stopp(.swapKlon, bei: "zwischendateiKopieren")
        unlink(v.bildPfad)
        let e = try datei(v)
        #expect(e.status == .unklar && e.hinweis == .zielFehlt, "\(e.status) \(e.hinweis)")
        #expect(e.angebote == [.resteInPapierkorb(nr: 1)])
    }

    @Test("WiederanlaufTabelle: tausch, Ziel = Original → nicht getauscht, Reste in den Papierkorb")
    func tauschNichtGetauscht() throws {
        for m in PWelt.Modus.allCases {
            let name = m == .neu ? "umbenennen" : (m.swap ? "tauschen" : "umbenennen")
            // ersetzen: das zweite `umbenennen` (W→Ziel); das erste ist S-tmp→S
            let w = try stopp(m, vor: true, bei: name, nr: m == .ersetzenKlon || m == .ersetzenKopie ? 2 : 1)
            let d = try datei(w)
            #expect(d.status == .nichtGetauscht, "\(m): \(d.status)")
            #expect(!d.reste.isEmpty, "\(m)")
            #expect(d.angebote == [.resteInPapierkorb(nr: 1)], "\(m)")
            try schritt(w, .resteInPapierkorb(nr: 1))
            let weg = imPapierkorb(w)
            if m == .ersetzenKlon || m == .ersetzenKopie {
                #expect(weg.contains(w.original), "\(m): überflüssige Sicherungskopie im Papierkorb")
            }
            if m == .neu ? weg.isEmpty : !weg.contains(w.neueFassung) { Issue.record("\(m): die nie getauschte Arbeitskopie fehlt im Papierkorb: \(weg) / \(w.neueFassung)") }
            if m != .neu { #expect(w.inhalt(w.zielPfad) == w.original, "\(m)") }
            try schritt(w, .eintragNachtragen(nr: 1))
            #expect(try analyse(w).dateien.isEmpty, "\(m)")
        }
    }

    @Test("WiederanlaufTabelle: tausch (swap), Zielname = W, Original unter dem Arbeitsnamen → drei Wege, nie „W entfernen“")
    func tauschSwapZ4() throws {
        let w = try stopp(.swapKlon, bei: "tauschen")
        let d = try datei(w)
        #expect(d.status == .getauscht, "\(d.status)")
        #expect(d.originalLiegtUnter != nil)
        #expect(d.reste.isEmpty, "A wird erst danach aufgeräumt")
        #expect(d.angebote == [.originalInSicherung(nr: 1), .zurueckTauschen(nr: 1)], "\(d.angebote)")
        // Nie „W entfernen“: der Papierkorb-Weg ist hier nicht angeboten und wird verweigert.
        #expect(throws: (any Error).self) { try schritt(w, .resteInPapierkorb(nr: 1)) }
        #expect(w.inhalt(d.originalLiegtUnter!.text) == w.original, "Original liegt noch unter W")
        #expect(try analyse(w).kannAbschliessen == false, "solange das Original unter dem Arbeitsnamen liegt, kein Abschluss")
        #expect(throws: (any Error).self) {
            w.ds.zuruecksetzen()
            _ = try WA.fuehreAus(.abschliessen, journal: w.journalURL, fs: w.ds, volumes: w.vol, sperreOrdner: try sperre(w))
        }
        #expect(!journalHat(w, "ende"))
    }

    @Test("Original in die Sicherung verschieben, dann nachtragen: Rückgängig findet die Sicherung im Journal")
    func originalInSicherungDannNachtragen() throws {
        let w = try stopp(.swapKlon, bei: "tauschen")
        // Sicherungsordner fehlen (z. B. aufgeräumt): die Aktion legt sie wieder an
        rmdir(w.ordner + "/.ordnerwerk-sicherung/LAUF"); rmdir(w.ordner + "/.ordnerwerk-sicherung")
        let b = try #require(try schritt(w, .originalInSicherung(nr: 1)))
        let d = try #require(b.dateien.first)
        #expect(d.status == .getauscht && d.originalLiegtUnter == nil, "\(d.status)")
        #expect(d.angebote.contains(.eintragNachtragen(nr: 1)))
        #expect(w.inhalt(w.ordner + "/.ordnerwerk-sicherung/LAUF/bild.jpg") == w.original)
        #expect(w.inhalt(w.zielPfad) == w.neueFassung)
        _ = try schritt(w, .eintragNachtragen(nr: 1))
        let f = try #require(w.journalInhalt.zeilen.last { $0.t == "fertig" && $0.s == "tausch" })
        #expect(f.pfade?["sicherung"]?.text == w.ordner + "/.ordnerwerk-sicherung/LAUF/bild.jpg")
        #expect(f.stat != nil)
        w.ds.zuruecksetzen()
        _ = try WA.fuehreAus(.abschliessen, journal: w.journalURL, fs: w.ds, volumes: w.vol, sperreOrdner: try sperre(w))
        #expect(journalHat(w, "ende"))
        #expect(w.journalInhalt.hatEnde)
        #expect(FileManager.default.fileExists(atPath: w.journalURL.path), "Journal wird nie gelöscht")
    }

    @Test("Zurücktauschen im Zustand getauscht: Original wieder am Namen, neue Datei unter W in den Papierkorb")
    func zurueckTauschen() throws {
        let w = try stopp(.swapKlon, bei: "tauschen")
        let b = try #require(try schritt(w, .zurueckTauschen(nr: 1)))
        #expect(w.inhalt(w.zielPfad) == w.original)
        #expect(journalHat(w, "absicht", "tausch.rueck"), "die Absicht steht fest vor dem Rück-Swap")
        let absichtVorSwap = w.journalInhalt.zeilen.firstIndex { $0.t == "absicht" && $0.s == "tausch.rueck" }!
        let fertigNach = w.journalInhalt.zeilen.firstIndex { $0.t == "fertig" && $0.s == "tausch.rueck" }!
        #expect(absichtVorSwap < fertigNach)
        let d = try #require(b.dateien.first)
        #expect(d.status == .zurueckgetauscht, "\(d.status)")
        #expect(d.angebote == [.resteInPapierkorb(nr: 1)])
        try schritt(w, .resteInPapierkorb(nr: 1))
        #expect(imPapierkorb(w).contains(w.neueFassung))
        try schritt(w, .eintragNachtragen(nr: 1))
        #expect(try analyse(w).dateien.isEmpty)
        #expect(w.inhalt(w.zielPfad) == w.original)
        #expect(w.invariante().isEmpty)
    }

    @Test("WiederanlaufTabelle: tausch (swap), Original schon in der Sicherung → nur nachtragen")
    func tauschSwapZ5() throws {
        let w = try stopp(.swapKlon, bei: "umbenennen")
        let d = try datei(w)
        #expect(d.status == .getauscht && d.originalLiegtUnter == nil, "\(d.status)")
        #expect(d.angebote.contains(.eintragNachtragen(nr: 1)))
        #expect(!d.angebote.contains(.zurueckTauschen(nr: 1)))
    }

    @Test("WiederanlaufTabelle: tausch (ersetzen), Ziel = W → getauscht, nachtragen; Sicherung bleibt")
    func tauschErsetzenGetauscht() throws {
        for m in [PWelt.Modus.ersetzenKlon, .ersetzenKopie] {
            let w = try stopp(m, bei: "umbenennen", nr: 2)
            let d = try datei(w)
            #expect(d.status == .getauscht, "\(m): \(d.status)")
            #expect(d.sicherungOrt != nil)
            #expect(d.angebote == [.eintragNachtragen(nr: 1)], "\(m): \(d.angebote)")
            _ = try schritt(w, .eintragNachtragen(nr: 1))
            #expect(journalHat(w, "fertig", "tausch"))
            #expect(w.inhalt(w.zielPfad) == w.neueFassung)
            #expect(w.alleDateien().contains { $0.inhalt == w.original }, "\(m): Sicherung bleibt")
        }
    }

    @Test("WiederanlaufTabelle: tausch (neu), Ziel = W → getauscht, nachtragen")
    func tauschNeuGetauscht() throws {
        let w = try stopp(.neu, bei: "umbenennen")
        let d = try datei(w)
        #expect(d.status == .getauscht, "\(d.status)")
        #expect(d.angebote == [.eintragNachtragen(nr: 1)])
        _ = try schritt(w, .eintragNachtragen(nr: 1))
        #expect(journalHat(w, "fertig", "tausch"))
    }

    @Test("WiederanlaufTabelle: tausch (swap), Ziel fehlt → unklar, nichts außer Hinweis")
    func tauschSwapZielFehlt() throws {
        let w = try stopp(.swapKlon, vor: true, bei: "tauschen")
        unlink(w.bildPfad)
        let d = try datei(w)
        #expect(d.status == .unklar && d.hinweis == .zielFehlt, "\(d.status) \(d.hinweis)")
    }

    @Test("WiederanlaufTabelle: Merkmale von Ziel und W nicht unterscheidbar (Volume ohne dauerhafte IDs) → unklar, kein Raten")
    func nichtUnterscheidbar() throws {
        let w = try PWelt(.ersetzenKopie)
        w.vol.aendere(0) { $0.dauerhafteIDs = false }
        let z = w.stat(w.bildPfad)!
        var k = Commander.Kennung(stat: z)
        k.volumeUUID = "UUID-A"; k.mountpunkt = w.b.pfad
        func zeile(_ t: String, _ s: String) -> Commander.JournalZeile { var j = Commander.JournalZeile(t: t); j.nr = 1; j.s = s; return j }
        var a = zeile("absicht", "arbeit")
        a.pfade = ["ziel": Commander.Pfad(w.bildPfad), "arbeitsordner": Commander.Pfad(w.ordner + "/.ordnerwerk-tmp"),
                   "arbeit": Commander.Pfad(w.ordner + "/.ordnerwerk-tmp/.ordnerwerk-tmp-\(UUID().uuidString)"),
                   "sicherung": Commander.Pfad(w.ordner + "/.ordnerwerk-sicherung/LAUF/bild.jpg")]
        a.stats = ["ziel": k]; a.extra = ["modus": "ersetzen", "volume": "UUID-A"]
        var t = zeile("absicht", "tausch")
        t.stats = ["arbeit": k, "ziel": k]; t.pfade = a.pfade; t.extra = ["modus": "ersetzen"]
        try w.journal.fest([a, t])
        let d = try datei(w)
        #expect(d.status == .unklar && d.hinweis == .mehrdeutig, "\(d.status) \(d.hinweis)")
        #expect(d.angebote.isEmpty)
    }

    @Test("WiederanlaufTabelle: Laufwerk nicht angeschlossen → nichts tun")
    func laufwerkFehlt() throws {
        let w = try stopp(.swapKlon, bei: "tauschen")
        let leer = SimVolumes(volumes: [])
        let b = try WA.analysiere(w.journalURL, fs: w.ds, volumes: leer)
        let d = try #require(b.dateien.first)
        #expect(d.status == .nichtAngeschlossen, "\(d.status)")
        #expect(d.angebote.isEmpty)
        #expect(!b.kannAbschliessen)
    }

    // MARK: tausch.rueck

    @Test("tausch.rueck: Absturz vor dem Rück-Swap = getauscht (Zeile 6), danach = zurückgetauscht (Zeile 5)")
    func rueckSwapKillPunkte() throws {
        // Absicht `tausch.rueck` steht fest, der Rück-Swap ist noch nicht geschehen
        let vor = try stopp(.swapKlon, vor: true, bei: "tauschen", nr: 2, einrichten: { self.fensterHook($0) })
        #expect(journalHat(vor, "absicht", "tausch.rueck"))
        #expect(!journalHat(vor, "fertig", "tausch.rueck"))
        let dv = try datei(vor)
        #expect(dv.status == .getauscht, "\(dv.status)")
        #expect(dv.angebote == [.originalInSicherung(nr: 1), .zurueckTauschen(nr: 1)], "\(dv.angebote)")
        #expect(vor.inhalt(dv.originalLiegtUnter!.text) == Self.fremd, "die im Fenster geänderte Fassung liegt unter W")

        // Rück-Swap geschehen, `fertig tausch.rueck` noch nicht
        let nach = try stopp(.swapKlon, bei: "tauschen", nr: 2, einrichten: { self.fensterHook($0) })
        #expect(!journalHat(nach, "fertig", "tausch.rueck"))
        let dn = try datei(nach)
        #expect(dn.status == .zurueckgetauscht, "\(dn.status)")
        #expect(nach.inhalt(nach.zielPfad) == Self.fremd)
        #expect(dn.angebote == [.resteInPapierkorb(nr: 1)])
        try schritt(nach, .resteInPapierkorb(nr: 1))
        #expect(imPapierkorb(nach).contains(nach.neueFassung))
        try schritt(nach, .eintragNachtragen(nr: 1))
        #expect(journalHat(nach, "fertig", "tausch.rueck"), "fehlendes fertig wird nachgetragen")
        #expect(journalHat(nach, "fehler"))
        #expect(nach.inhalt(nach.zielPfad) == Self.fremd)

        // vor der Absicht tausch.rueck (nach dem ersten Swap): wie Z4
        let davor = try stopp(.swapKlon, bei: "tauschen", nr: 1, einrichten: { self.fensterHook($0) })
        #expect(!journalHat(davor, "absicht", "tausch.rueck"))
        #expect(try datei(davor).status == .getauscht)
    }

    // MARK: Schleifen über jeden Kill-Punkt

    /// Nach dem Absturz einordnen und **alle angebotenen Schritte** ausführen; prüft bei jedem, dass nur Erlaubtes angeboten wird.
    private func abwickeln(_ w: PWelt, origIno: UInt64, orig: String, zurueckBevorzugen: Bool, tag: String) throws {
        for _ in 0..<12 {
            w.ds.zuruecksetzen()
            let b = try analyse(w)
            guard let d = b.dateien.first(where: { $0.nr == 1 }) else { break }
            #expect(d.status != .nichtAngeschlossen, "\(tag)")
            // Erlaubtes: kein Rest ist das Original, kein Rest liegt außerhalb der Arbeits-/Sicherungsordner
            for r in d.reste {
                #expect(UInt64(w.stat(r.pfad.text)?.st_ino ?? 0) != origIno || w.modus == .neu, "\(tag): Original als Rest angeboten: \(r.pfad.text)")
                #expect(r.pfad.text != w.bildPfad, "\(tag): Bild als Rest")
                let ordner = String(decoding: r.pfad.eltern.name, as: UTF8.self)
                let oben = String(decoding: r.pfad.eltern.eltern.name, as: UTF8.self)
                #expect(ordner == ".ordnerwerk-tmp" || oben == ".ordnerwerk-sicherung", "\(tag): Rest am falschen Ort \(r.pfad.text)")
            }
            if d.status == .getauscht, d.originalLiegtUnter != nil {
                #expect(d.reste.isEmpty && !d.angebote.contains(.resteInPapierkorb(nr: 1)), "\(tag): W darf im Zustand getauscht nie entfernt werden")
            }
            if d.angebote.contains(.zurueckTauschen(nr: 1)) {
                let zi = w.stat(w.zielPfad).map { UInt64($0.st_ino) }, wi = d.originalLiegtUnter.flatMap { w.stat($0.text) }.map { UInt64($0.st_ino) }
                #expect(zi != origIno && wi == origIno, "\(tag): Zurücktauschen ohne die Bedingung")
            }
            if d.status == .unklar { Issue.record("\(tag): unklar (\(d.hinweis))"); break }
            let wahl: WA.Aktion? = (zurueckBevorzugen ? d.angebote.first { if case .zurueckTauschen = $0 { true } else { false } } : nil) ?? d.angebote.first
            guard let wahl else { break }
            _ = try WA.fuehreAus(.aktion(wahl), journal: w.journalURL, fs: w.ds, volumes: w.vol, sperreOrdner: try sperre(w))
        }
        // Ergebnis: alles aufgelöst, nichts verloren
        let rest = try analyse(w).dateien.filter(\.offen)
        #expect(rest.isEmpty, "\(tag): noch offen: \(rest.map(\.status))")
        let trash = w.b.p("trash")
        if w.modus == .neu {
            #expect(w.inhalt(w.bildPfad) == w.original, "\(tag)")
        } else {
            let z = w.inhalt(w.zielPfad)
            let moegliche = Set([orig, w.original, w.neueFassung])
            #expect(z.map(moegliche.contains) == true, "\(tag): Ziel unvollständig: \(z ?? "nil")")
            // Liegt die neue Fassung am Ziel, muss die vorherige Fassung (das Original, oder die im Fenster geänderte) noch außerhalb des Papierkorbs liegen
            if z == w.neueFassung {
                #expect(w.alleDateien().contains { ($0.inhalt == orig || $0.inhalt == w.original) && !$0.pfad.hasPrefix(trash) }, "\(tag): das Original liegt nicht mehr außerhalb des Papierkorbs")
            }
        }
        #expect(w.alleDateien().filter { $0.pfad.contains("/.ordnerwerk-tmp/") }.isEmpty, "\(tag): Arbeitsordner nicht leer")
        #expect(FileManager.default.fileExists(atPath: w.journalURL.path), "\(tag): Journal weg")
    }

    private func schleife(_ modi: [PWelt.Modus], einrichten: ((PWelt) -> Void)? = nil, orig: ((PWelt) -> String)? = nil) throws {
        for m in modi {
            let basis = try PWelt(m)
            einrichten?(basis)
            _ = try basis.lauf()
            let n = basis.ds.anzahlSchritte
            for i in 1...n {
                for vor in [true, false] {
                    for zurueck in [false, true] {
                        let w = try PWelt(m)
                        einrichten?(w)
                        let o = orig?(w) ?? w.original
                        let origIno = UInt64(w.stat(w.bildPfad)!.st_ino)
                        if vor { w.ds.absturzVor = i } else { w.ds.absturzNach = i }
                        let d = try w.planDatei()
                        do { _ = try w.pipeline(d).ausfuehren() } catch is Commander.SimulierterAbsturz {}
                        let tag = "\(m) \(vor ? "vor" : "nach") \(i) (\(w.ds.namen.prefix(i).last ?? "")) \(zurueck ? "zurück" : "vorwärts")"
                        try abwickeln(w, origIno: origIno, orig: o, zurueckBevorzugen: zurueck, tag: tag)
                    }
                }
            }
        }
    }

    @Test("killPunkt.*: nach jedem Kill-Punkt der 5b-Kette bietet der Wiederanlauf nur Erlaubtes an und löst alles auf")
    func killPunktKette() throws {
        try schleife(PWelt.Modus.allCases)
    }

    @Test("killPunkt.rueckkehr: Kill-Punkte rund um tausch.rueck (Änderung im Swap-Fenster, Rück-Swap, Verwerfen)")
    func killPunktRueckkehr() throws {
        try schleife([.swapKlon, .swapKopie], einrichten: { self.fensterHook($0) }, orig: { _ in Self.fremd })
    }

    @Test("killPunkt.exiftool: Absturz im ExifTool-Lauf, Rest `_exiftool_tmp` neben der Arbeitskopie → Reste in den Papierkorb")
    func killPunktExifTool() throws {
        for m in PWelt.Modus.allCases {
            let w = try PWelt(m)
            w.werkzeug.imSchreiben = { a in
                try? Data("halb".utf8).write(to: URL(fileURLWithPath: a.arbeitsordner + "/" + a.arbeitsname + "_exiftool_tmp"))
                try? Data("-TAG=x".utf8).write(to: URL(fileURLWithPath: a.arbeitsordner + "/" + a.arbeitsname + ".args"))
                throw Commander.SimulierterAbsturz(punkt: 99)
            }
            let d = try w.planDatei()
            do { _ = try w.pipeline(d).ausfuehren() } catch is Commander.SimulierterAbsturz {}
            let e = try datei(w)
            #expect(e.status == .nichtBegonnen, "\(m)")
            #expect(e.reste.count == 3, "\(m): W, _exiftool_tmp und .args: \(e.reste.map(\.pfad.text))")
            try abwickeln(w, origIno: UInt64(w.stat(w.bildPfad)!.st_ino), orig: w.original, zurueckBevorzugen: false, tag: "\(m)")
        }
    }

    // MARK: Dritte Kennung, Rest-Regel

    @Test("tauschDritteKennungOriginalBleibt: Ziel von Dritten ersetzt → unklar, das Original unter dem Arbeitsnamen ist nie ein Rest")
    func tauschDritteKennungOriginalBleibt() throws {
        let w = try stopp(.swapKlon, bei: "tauschen")
        let unterW = try #require(try datei(w).originalLiegtUnter)
        try Data("dritte".utf8).write(to: URL(fileURLWithPath: w.b.p("dritte")))
        #expect(rename(w.b.p("dritte"), w.bildPfad) == 0)
        let d = try datei(w)
        #expect(d.status == .unklar && d.hinweis == .dritteKennung, "\(d.status) \(d.hinweis)")
        #expect(d.reste.isEmpty, "Inode O ist nie ein Rest: \(d.reste.map(\.pfad.text))")
        #expect(d.angebote.isEmpty, "\(d.angebote)")
        #expect(throws: (any Error).self) { try schritt(w, .resteInPapierkorb(nr: 1)) }
        #expect(throws: (any Error).self) { try schritt(w, .zurueckTauschen(nr: 1)) }
        #expect(throws: (any Error).self) { try schritt(w, .originalInSicherung(nr: 1)) }
        #expect(w.inhalt(unterW.text) == w.original, "das Original liegt unangetastet unter dem Arbeitsnamen")
        #expect(imPapierkorb(w).isEmpty)
    }

    @Test("resteOhneKennungNurMitFrischerKennung: nur Dateien am Journalpfad mit Namensmuster im Arbeitsordner")
    func resteOhneKennungNurMitFrischerKennung() throws {
        // Absturz nach dem Anlegen von W, aber vor `fertig arbeit` (keine Kennung von W im Journal)
        let w = try stopp(.swapKlon, bei: "zwischendateiKopieren")
        // `fertig arbeit` ist im Journal schon geschrieben; für den Test eine Kopie des Journals ohne diese Zeile
        let zeilen = w.journalInhalt.zeilen.filter { !($0.t == "fertig" && $0.s == "arbeit") }
        let ohne = URL(fileURLWithPath: w.b.p("journal/ohne.jsonl"))
        let kopf = try JSONEncoder().encode(Commander.JournalZeile(t: "kopf"))
        var daten = kopf + Data([0x0a])
        for z in zeilen { daten += try JSONEncoder().encode(z) + Data([0x0a]) }
        try daten.write(to: ohne)
        // Fremde Dateien im Arbeitsordner: kein Namensmuster, anderer UUID-Name, und eine Datei mit Inode O (hart gelinkt nicht möglich: Kopie)
        let a = w.ordner + "/.ordnerwerk-tmp"
        try Data("fremd".utf8).write(to: URL(fileURLWithPath: a + "/fremd.txt"))
        try Data("anderer".utf8).write(to: URL(fileURLWithPath: a + "/.ordnerwerk-tmp-\(UUID().uuidString)"))
        let b = try WA.analysiere(ohne, fs: w.ds, volumes: w.vol)
        let d = try #require(b.dateien.first)
        #expect(d.status == .nichtBegonnen)
        #expect(d.reste.count == 1, "nur W (Journalpfad + Muster): \(d.reste.map(\.pfad.text))")
        let r = try #require(d.reste.first)
        #expect(r.kennung == (try w.ds.kennung(r.pfad)), "frisch gelesene Kennung")
        #expect(w.gibtEs(a + "/fremd.txt"))
        // Ausführen geht nur über das echte Journal: dort mit `fertig arbeit`; die fremden Dateien bleiben liegen
        try schritt(w, .resteInPapierkorb(nr: 1))
        #expect(w.gibtEs(a + "/fremd.txt"), "fremde Datei bleibt")
        #expect(w.gibtEs(a), "Arbeitsordner nicht leer, bleibt")
    }

    @Test("Eine Datei mit der Inode O im Arbeitsordner ist nie ein Rest, auch bei nicht begonnen")
    func inodeONieRest() throws {
        let w = try stopp(.swapKlon, bei: "zwischendateiKopieren")
        // Das Original wird (zufällig oder mutwillig) unter dem Namen von W hart gelinkt: nlink ≠ 1 und Inode O
        let d0 = try datei(w)
        let wPfad = try #require(d0.reste.first?.pfad)
        unlink(wPfad.text)
        #expect(link(w.bildPfad, wPfad.text) == 0)
        let d = try datei(w)
        #expect(d.reste.isEmpty, "\(d.reste.map(\.pfad.text))")
    }

    // MARK: Journal, Start-Prüfung, App-Start

    @Test("Journale ohne ende werden gefunden, solche mit ende nicht; nichts geschieht automatisch")
    func offeneLaeufe() throws {
        let w = try stopp(.swapKlon, bei: "tauschen")
        let ordner = w.journalURL.deletingLastPathComponent()
        let vorher = try Data(contentsOf: w.journalURL)
        let l = WA.offeneLaeufe(in: ordner, fs: w.ds, volumes: w.vol)
        #expect(l.count == 1 && l[0].dateien.count == 1)
        #expect(try Data(contentsOf: w.journalURL) == vorher, "Analyse verändert das Journal nicht")
        #expect(w.inhalt(w.zielPfad) == w.neueFassung && w.gibtEs(w.ordner + "/.ordnerwerk-tmp"), "und keine Datei")
        var e = Commander.JournalZeile(t: "ende"); e.ergebnis = "fertig"
        try w.journal.fest(e)
        #expect(WA.offeneLaeufe(in: ordner, fs: w.ds, volumes: w.vol).isEmpty)
    }

    private func laufMit(_ w: PWelt, pfade: [String], journalOrdner: String) throws -> MetadatenLauf {
        let plan = w.planMehrere(pfade)
        let tok = try #require(plan.bestaetigen(angezeigteAnzahl: plan.zuAendern))
        var o = MetadatenLauf.Optionen()
        o.sperreOrdner = try sperre(w)
        o.journalOrdner = URL(fileURLWithPath: journalOrdner)
        o.umgebung = w.umgebung
        o.gruendlich = false
        o.journalMindestPlatz = 0
        #if DEBUG
        o.testFreigabeOrdner = w.b.pfad
        #endif
        return MetadatenLauf(plan: plan, bestaetigung: tok, fs: w.ds, volumes: w.vol, werkzeug: w.werkzeug, optionen: o)
    }

    @Test("Start-Prüfung: ein Lauf zu Dateien mit offenem Journal wird verweigert, bis der Befund angesehen wurde")
    func startVerweigertBisAngesehen() throws {
        let w = try PWelt(.swapKlon)
        let zweites = try w.zusaetzlich("zwei.jpg")
        let jo = w.b.p("lauf-journal")
        // 1. Lauf stirbt im ExifTool-Lauf: Journal bleibt ohne ende
        w.werkzeug.imSchreiben = { _ in throw Commander.SimulierterAbsturz(punkt: 1) }
        do { _ = try laufMit(w, pfade: [w.bildPfad], journalOrdner: jo).start(); Issue.record("kein Absturz") } catch is Commander.SimulierterAbsturz {}
        w.werkzeug.imSchreiben = nil
        let offen = Commander.Journal.offene(in: URL(fileURLWithPath: jo))
        #expect(offen.count == 1)

        // 2. Lauf zu derselben Datei: verweigert, nichts geschrieben
        #expect(try laufMit(w, pfade: [w.bildPfad], journalOrdner: jo).start() == .failure(.unterbrochenerLauf))
        #expect(w.inhalt(w.bildPfad) == w.original)
        // eine andere Datei ist nicht betroffen
        let r = try laufMit(w, pfade: [zweites], journalOrdner: jo).start().get()
        #expect(r.geaendert == 1)

        // Befund ansehen: aufräumen, nachtragen, abschließen → dann geht es
        let url = try #require(offen.first)
        func lauf(_ s: WA.Schritt) throws -> WA.Befund? {
            w.ds.zuruecksetzen()
            return try WA.fuehreAus(s, journal: url, fs: w.ds, volumes: w.vol, sperreOrdner: try sperre(w))
        }
        let b = try #require(try WA.analysiere(url, fs: w.ds, volumes: w.vol).dateien.first)
        #expect(b.status == .nichtBegonnen)
        _ = try lauf(.aktion(.resteInPapierkorb(nr: b.nr)))
        _ = try lauf(.aktion(.eintragNachtragen(nr: b.nr)))
        // Noch ohne ende: der Befund ist aufgelöst, das Journal bleibt aber offen, bis es abgeschlossen wird
        #expect(Commander.Journal.offene(in: URL(fileURLWithPath: jo)).count == 1)
        #expect(try laufMit(w, pfade: [w.bildPfad], journalOrdner: jo).start().get().geaendert == 1, "aufgelöste Einträge blockieren nicht mehr")
        _ = try lauf(.abschliessen)
        #expect(Commander.Journal.offene(in: URL(fileURLWithPath: jo)).isEmpty)
        #expect(FileManager.default.fileExists(atPath: url.path), "nichts wird gelöscht")
    }

    @Test("Start-Prüfung: ungelöster Eintrag (unklar) blockiert, bis „abschließen“")
    func startBlockiertBeiUnklar() throws {
        let w = try PWelt(.swapKlon)
        let jo = w.b.p("lauf-journal")
        w.werkzeug.imSchreiben = { _ in throw Commander.SimulierterAbsturz(punkt: 1) }
        do { _ = try laufMit(w, pfade: [w.bildPfad], journalOrdner: jo).start() } catch is Commander.SimulierterAbsturz {}
        w.werkzeug.imSchreiben = nil
        unlink(w.bildPfad)   // Ziel fehlt: unklar
        try Data("neu-angelegt".utf8).write(to: URL(fileURLWithPath: w.bildPfad))
        let url = try #require(Commander.Journal.offene(in: URL(fileURLWithPath: jo)).first)
        #expect(try WA.analysiere(url, fs: w.ds, volumes: w.vol).dateien.first?.status == .unklar)
        #expect(try laufMit(w, pfade: [w.bildPfad], journalOrdner: jo).start() == .failure(.unterbrochenerLauf))
        w.ds.zuruecksetzen()
        _ = try WA.fuehreAus(.abschliessen, journal: url, fs: w.ds, volumes: w.vol, sperreOrdner: try sperre(w))
        #expect(try laufMit(w, pfade: [w.bildPfad], journalOrdner: jo).start().get().geaendert == 1)
    }

    @Test("Z4-Stopp: das Journal bleibt offen, ohne fehler und ohne ende; der Wiederanlauf bietet den Weg an (Fall 3 in 9.2)")
    func z4StoppLaesstJournalOffen() throws {
        let w = try PWelt(.swapKlon)
        fensterHook(w)
        w.ds.fehlerBei["umbenennen"] = Commander.DateiFehler.sys(EACCES)   // Original → Sicherung scheitert (nicht im Fenster-Hook-Fall)
        // Änderung im Fenster ist hier nicht nötig: Verschieben scheitert, Rück-Swap scheitert auch
        w.ds.hookNach["tauschen"] = { [ds = w.ds] in ds.fehlerBei["tauschen"] = Commander.DateiFehler.sys(EACCES) }
        w.ds.hookVor["tauschen"] = nil
        let r = try w.lauf()
        guard case .gestoppt = r else { Issue.record("erwartet gestoppt: \(r)"); return }
        #expect(!journalHat(w, "fehler") && !journalHat(w, "ende"))
        w.ds.zuruecksetzen()
        let d = try datei(w)
        #expect(d.status == .getauscht && d.originalLiegtUnter != nil, "\(d.status)")
        #expect(d.angebote == [.originalInSicherung(nr: 1), .zurueckTauschen(nr: 1)])
        #expect(w.invariante().isEmpty)
    }

    @Test("Texte: jeder Status, Hinweis und jede Aktion hat einen übersetzten Text")
    func texte() {
        for s in [WA.Status.nichtBegonnen, .nichtGetauscht, .getauscht, .zurueckgetauscht, .fertig, .unklar, .nichtAngeschlossen] {
            #expect(!MetadatenWiederanlaufTexte.status(s).hasPrefix("mwa."), "\(s)")
        }
        for h in [WA.Hinweis.dritteKennung, .zielFehlt, .mehrdeutig, .originalNichtGefunden, .laufwerkUnklar] {
            #expect(MetadatenWiederanlaufTexte.hinweis(h).map { !$0.hasPrefix("mwa.") } == true, "\(h)")
        }
        for a in [WA.Aktion.resteInPapierkorb(nr: 1), .eintragNachtragen(nr: 1), .originalInSicherung(nr: 1), .zurueckTauschen(nr: 1)] {
            #expect(!MetadatenWiederanlaufTexte.aktion(a, reste: 2).hasPrefix("mwa."), "\(a)")
        }
    }
}
