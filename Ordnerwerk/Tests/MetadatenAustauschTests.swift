import Testing
import Foundation
import Darwin
@testable import Ordnerwerk

/// Block 5b: die Pipeline je Datei (Zustandsautomat Z0–Z6) mit Test-Dateisystem, Kill-Punkten und Fehlerinjektion.
@Suite("Metadaten: Pipeline und Austausch")
struct MetadatenAustauschTests {

    // MARK: Normalfall

    @Test("Normalfall je Betriebsart: Ziel hat die neue Fassung, Sicherung vorhanden, keine Reste")
    func normalfall() throws {
        for m in PWelt.Modus.allCases {
            let w = try PWelt(m)
            let r = try w.lauf()
            #expect(r.istGeaendert, "\(m): \(r)")
            #expect(w.invariante().isEmpty, "\(m)")
            if m == .neu {
                #expect(w.inhalt(w.zielPfad)?.hasSuffix(FakeWerkzeug.marke) == true)
                #expect(w.inhalt(w.bildPfad) == w.original)
            } else {
                #expect(w.inhalt(w.zielPfad) == w.neueFassung, "\(m)")
                let kopien = w.alleDateien().filter { $0.inhalt == w.original }
                #expect(kopien.count == 1, "\(m): Sicherung muss einmal vorhanden sein")
            }
            #expect(w.journalInhalt.zeilen.contains { $0.t == "fertig" && $0.s == "tausch" }, "\(m)")
            #expect(!w.gibtEs(w.ordner + "/.ordnerwerk-tmp"), "\(m): Arbeitsordner aufgeräumt")
        }
    }

    @Test("Journal: Zeilenfolge arbeit → sicherung/tausch → fertig, keine Metadaten-Texte")
    func journalFolge() throws {
        let w = try PWelt(.swapKlon)
        try w.lauf()
        let z = w.journalInhalt.zeilen.filter { $0.nr == 1 }
        let folge = z.map { "\($0.t):\($0.s ?? "")" }
        #expect(folge.first == "absicht:arbeit")
        #expect(folge.contains("absicht:tausch"))
        #expect(folge.last == "fertig:tausch")
        let roh = (try? String(contentsOf: w.journalURL, encoding: .utf8)) ?? ""
        #expect(!roh.contains("Haus"))
    }

    // MARK: Kill-Punkte

    private func killPunkte(_ m: PWelt.Modus) throws -> Int {
        let w = try PWelt(m)
        try w.lauf()
        return w.ds.anzahlSchritte
    }

    @Test("Kill-Punkte vor und nach jedem verändernden Aufruf: Invariante, Einordnung, Ziel gehört zur Einordnung")
    func killPunktSchleife() throws {
        for m in PWelt.Modus.allCases {
            let n = try killPunkte(m)
            #expect(n > 5, "\(m): zu wenige Schritte")
            for i in 1...n {
                for vorher in [true, false] {
                    let w = try PWelt(m)
                    if vorher { w.ds.absturzVor = i } else { w.ds.absturzNach = i }
                    let d = try w.planDatei()
                    do { _ = try w.pipeline(d).ausfuehren() } catch is Commander.SimulierterAbsturz {}
                    let tag = "\(m) \(vorher ? "vor" : "nach") \(i) (\(w.ds.namen.prefix(i).last ?? ""))"
                    #expect(w.invariante().isEmpty, "\(tag): \(w.invariante())")
                    let e = w.einordnung()
                    #expect(e != .unklar, "\(tag): Einordnung unklar")
                    switch e {
                    case .getauscht, .fertig:
                        if m != .neu { #expect(w.inhalt(w.zielPfad) == w.neueFassung, "\(tag)") }
                    case .nichtBegonnen, .nichtGetauscht, .keineAbsicht, .zurueckgetauscht:
                        if m != .neu { #expect(w.inhalt(w.zielPfad) == w.original, "\(tag)") }
                        else { #expect(!w.gibtEs(w.zielPfad), "\(tag)") }
                    default: break
                    }
                }
            }
        }
    }

    @Test("Absturz im ExifTool-Lauf: Original unverändert, Journal hat nur die Absicht")
    func absturzImExifTool() throws {
        for m in PWelt.Modus.allCases {
            let w = try PWelt(m)
            w.werkzeug.imSchreiben = { a in
                try? Data("halb".utf8).write(to: URL(fileURLWithPath: a.arbeitsordner + "/" + a.arbeitsname + "_exiftool_tmp"))
                throw Commander.SimulierterAbsturz(punkt: 99)
            }
            let d = try w.planDatei()
            do { _ = try w.pipeline(d).ausfuehren() } catch is Commander.SimulierterAbsturz {}
            #expect(w.invariante().isEmpty, "\(m)")
            #expect(w.einordnung() == .nichtBegonnen, "\(m)")
            if m != .neu { #expect(w.inhalt(w.zielPfad) == w.original) }
        }
    }

    // MARK: Fehler nach dem Swap

    @Test("Fehlerinjektion an jedem umbenennen: nie Datenverlust, Invariante bleibt")
    func fehlerAnJedemUmbenennen() throws {
        let fehler: [Int32] = [EACCES, ENOSPC, EEXIST, EXDEV]
        for m in PWelt.Modus.allCases {
            let basis = try PWelt(m)
            try basis.lauf()
            let namen = basis.ds.namen
            for (i, n) in namen.enumerated() where n == "umbenennen" || n == "tauschen" {
                for e in fehler {
                    let w = try PWelt(m)
                    w.ds.fehlerAn[i + 1] = Commander.DateiFehler.sys(e)
                    let d = try w.planDatei()
                    let r = try w.pipeline(d).ausfuehren()
                    let tag = "\(m) Schritt \(i + 1) \(n) errno \(e): \(r)"
                    #expect(w.invariante().isEmpty, "\(tag) \(w.invariante())")
                    #expect(w.einordnung() != .unklar, "\(tag)")
                    if case .fehlgeschlagen = r { #expect(w.inhalt(w.zielPfad) == w.original || m == .neu, "\(tag)") }
                }
            }
        }
    }

    @Test("Rück-Swap scheitert nach dem Swap: Lauf stoppt, kein fehler und kein ende im Journal")
    func zurueckSwapScheitert() throws {
        let w = try PWelt(.swapKlon)
        // Nach dem Swap ändert sich das (jetzt in der Sicherung liegende) Original → Rückkehr, dann scheitert der Rück-Swap.
        w.ds.hookNach["tauschen"] = { [ds = w.ds] in ds.fehlerBei["tauschen"] = Commander.DateiFehler.sys(EACCES) }
        w.ds.fehlerBei["umbenennen"] = Commander.DateiFehler.sys(EACCES)
        let d = try w.planDatei()
        let r = try w.pipeline(d).ausfuehren()
        guard case .gestoppt = r else { Issue.record("erwartet gestoppt, war \(r)"); return }
        #expect(w.invariante().isEmpty)
        #expect(!w.journalInhalt.zeilen.contains { $0.t == "fehler" })
        #expect(!w.journalInhalt.zeilen.contains { $0.t == "fertig" && $0.s == "tausch" })
    }

    @Test("Verwerfen nach dem Swap ist verboten: nichts verändert (Dateien, Inodes, Papierkorb, Journal)")
    func verwerfenNachSwapVerboten() throws {
        // Echter Zustand Z4: der Lauf bricht ab, als das Original aus A in die Sicherung soll (erster `umbenennen` nach dem Swap).
        let basis = try PWelt(.swapKlon)
        try basis.lauf()
        let iUmb = try #require(basis.ds.namen.firstIndex(of: "umbenennen")) + 1
        let w = try PWelt(.swapKlon)
        w.ds.absturzVor = iUmb
        let d = try w.planDatei()
        let p = w.pipeline(d)
        do { _ = try p.ausfuehren(); Issue.record("kein Absturz") } catch is Commander.SimulierterAbsturz {}
        #expect(p.zustand == .z4)
        let vorher = w.schnappschuss()
        let zeilen = w.journalInhalt.zeilen.count
        w.ds.zuruecksetzen()
        for z in [MetadatenZustand.z4, .z5, .z6] {
            #expect(throws: (any Error).self) { try p.testVerwerfen(als: z) }
            #expect(w.schnappschuss() == vorher, "\(z): nichts darf sich ändern")
        }
        #expect(w.journalInhalt.zeilen.count == zeilen, "kein `fehler` im Journal")
        #expect(w.ds.namen.isEmpty, "kein verändernder Aufruf: \(w.ds.namen)")
        let trash = (try? FileManager.default.contentsOfDirectory(atPath: w.b.p("trash"))) ?? []
        #expect(trash.isEmpty, "Papierkorb leer")
        #expect(w.inhalt(w.zielPfad) == w.neueFassung)
        #expect(w.alleDateien().contains { $0.inhalt == w.original && $0.pfad.contains("/.ordnerwerk-tmp/") }, "das Original liegt noch in A")
    }

    // MARK: Veränderung während des Laufs

    @Test("Original ändert sich zwischen Schreiben und Austausch: übersprungen, Original bleibt")
    func geaendertZwischenSchreibenUndAustausch() throws {
        for m in [PWelt.Modus.swapKlon, .ersetzenKopie] {
            let w = try PWelt(m)
            let pfad = w.bildPfad
            w.werkzeug.imSchreiben = { _ in try? Data("fremd-geaendert".utf8).write(to: URL(fileURLWithPath: pfad)) }
            let r = try w.lauf()
            #expect(r == .uebersprungen(.hatSichGeaendert), "\(m): \(r)")
            #expect(w.inhalt(w.zielPfad) == "fremd-geaendert", "\(m)")
            #expect(w.alleDateien().contains { $0.inhalt == "fremd-geaendert" })
        }
    }

    @Test("Original ändert sich im Swap-Fenster: Rück-Swap, übersprungen")
    func geaendertImSwapFenster() throws {
        let w = try PWelt(.swapKlon)
        let pfad = w.bildPfad
        w.ds.hookVor["tauschen"] = { try? Data("fremd-im-fenster".utf8).write(to: URL(fileURLWithPath: pfad)) }
        let r = try w.lauf()
        if r != .uebersprungen(.hatSichGeaendert) { Issue.record("war \(r) \(w.journalInhalt.zeilen.map { $0.t + ":" + ($0.s ?? "") })") }
        #expect(w.alleDateien().contains { $0.inhalt == "fremd-im-fenster" }, "Die fremde Fassung darf nie verloren gehen")
    }

    // MARK: Abbruch

    @Test("Abbruch an jeder Stelle bis 9.1: wirkt wirklich, Original byte-gleich (Inode, ctime, xattr), keine Reste; danach kein Abbruch mehr")
    func abbruchBis91() throws {
        for m in PWelt.Modus.allCases {
            // Grenze: Zahl der Dateisystem-Schritte beim letzten Abfragen vor `absicht tausch` (Messlauf).
            let basis = try PWelt(m)
            let grenze = Zaehler()
            let bd = try basis.planDatei()
            let bds = basis.ds
            _ = try basis.pipeline(bd, abbruch: {
                if !basis.journalInhalt.zeilen.contains(where: { $0.s == "tausch" }) { grenze.setzeMax(bds.anzahlSchritte) }
                return false
            }).ausfuehren()
            let n = basis.ds.anzahlSchritte
            #expect(grenze.wert > 2 && grenze.wert < n, "\(m): Grenze \(grenze.wert) von \(n)")
            // Vorab (c): Die Grenze liegt mindestens hinter den Schritten bis `vollenden` (gleich für alle Betriebsarten).
            let vollIdx = (basis.ds.namen.firstIndex(of: "syncVoll") ?? -1) + 1
            #expect(vollIdx > 0 && grenze.wert >= vollIdx, "\(m): Grenze \(grenze.wert) vor syncVoll (\(vollIdx))")
            for i in 0...n {
                let w = try PWelt(m)
                let pfad = w.bildPfad
                _ = setxattr(pfad, "com.ordnerwerk.test", "x", 1, 0, 0)
                let vorher = w.stat(pfad)
                let d = try w.planDatei()
                let ds = w.ds
                let r = try w.pipeline(d, abbruch: { ds.anzahlSchritte >= i && !w.journalInhalt.zeilen.contains { $0.s == "tausch" } }).ausfuehren()
                let tag = "\(m) \(i): \(r)"
                #expect(w.invariante().isEmpty, "\(tag)")
                if i <= grenze.wert {
                    #expect(r == .abgebrochen, "\(tag): muss abbrechen")
                    #expect(!w.gibtEs(w.ordner + "/.ordnerwerk-tmp"), "\(tag): Arbeitsordner")
                    #expect(!w.gibtEs(w.ordner + "/.ordnerwerk-sicherung"), "\(tag): Sicherungsordner")
                    #expect(w.inhalt(w.bildPfad) == w.original, "\(tag)")
                    let nachher = w.stat(pfad)
                    #expect(nachher?.st_ino == vorher?.st_ino, "\(tag): Inode")
                    #expect(nachher?.st_ctimespec.tv_nsec == vorher?.st_ctimespec.tv_nsec && nachher?.st_ctimespec.tv_sec == vorher?.st_ctimespec.tv_sec, "\(tag): ctime")
                    var puffer = [CChar](repeating: 0, count: 8)
                    #expect(getxattr(pfad, "com.ordnerwerk.test", &puffer, 8, 0, 0) == 1, "\(tag): xattr")
                } else {
                    #expect(r.istGeaendert, "\(tag): ab 9.1 kein Abbruch mehr")
                }
            }
        }
    }
}

final class Zaehler: @unchecked Sendable {
    private let l = NSLock(); private var n = 0
    func erhoehen() { l.lock(); n += 1; l.unlock() }
    func setzeMax(_ x: Int) { l.lock(); n = max(n, x); l.unlock() }
    var wert: Int { l.lock(); defer { l.unlock() }; return n }
}
