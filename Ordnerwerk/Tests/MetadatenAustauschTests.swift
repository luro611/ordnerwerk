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

    @Test("Verwerfen nach dem Swap ist verboten")
    func verwerfenNachSwapVerboten() throws {
        let w = try PWelt(.swapKlon)
        let d = try w.planDatei()
        let p = w.pipeline(d)
        _ = try p.ausfuehren()
        #expect(throws: (any Error).self) { try p.testVerwerfen(als: .z4) }
        #expect(w.inhalt(w.zielPfad) == w.neueFassung)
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

    @Test("Abbruch an jeder Stelle bis 9.1: Original byte-gleich, keine Reste")
    func abbruchBis91() throws {
        for m in PWelt.Modus.allCases {
            let basis = try PWelt(m)
            try basis.lauf()
            let n = basis.ds.anzahlSchritte
            for i in 0...n {
                let w = try PWelt(m)
                let zaehler = Zaehler()
                w.ds.hookVor["__"] = {}
                let d = try w.planDatei()
                let ds = w.ds
                let r = try w.pipeline(d, abbruch: { zaehler.erhoehen(); return ds.anzahlSchritte >= i && i < n && !w.journalInhalt.zeilen.contains { $0.s == "tausch" } }).ausfuehren()
                #expect(w.invariante().isEmpty, "\(m) \(i): \(r)")
                if case .abgebrochen = r {
                    if m != .neu { #expect(w.inhalt(w.zielPfad) == w.original, "\(m) \(i)") }
                    #expect(!w.gibtEs(w.ordner + "/.ordnerwerk-tmp"), "\(m) \(i): Arbeitsordner")
                }
            }
        }
    }
}

final class Zaehler: @unchecked Sendable {
    private let l = NSLock(); private var n = 0
    func erhoehen() { l.lock(); n += 1; l.unlock() }
}
