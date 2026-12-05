import Testing
import Foundation
import Darwin
@testable import Ordnerwerk

/// Absturzsimulation an **jedem** verändernden Aufruf (ENTWURF 10.13): vor und nach dem n-ten Schritt bricht der Lauf ab,
/// ohne aufzuräumen. Danach muss jeder Inhalt noch irgendwo existieren, der Wiederanlauf darf nichts verändern, und das
/// Rückgängig darf nichts verlieren.
@Suite struct CommanderSKillPunktTests {
    struct Szenario: @unchecked Sendable {
        var name: String
        var zweiVolumes = false
        var aufbau: (SWelt) throws -> Commander.Plan
    }

    static let szenarien: [Szenario] = [
        Szenario(name: "kopierenBaumMitLink") { w in
            try w.datei("src/t/a.txt"); try w.datei("src/t/sub/b.txt")
            try w.b.link("src/t/link", auf: "a.txt")
            return try w.plan(.kopieren, quellen: [w.b.p("src/t")], ziel: w.dst)
        },
        Szenario(name: "kopierenDateien") { w in
            try w.datei("src/a.txt"); try w.datei("src/b.txt")
            return try w.plan(.kopieren, quellen: [w.b.p("src/a.txt"), w.b.p("src/b.txt")], ziel: w.dst)
        },
        Szenario(name: "verschiebenGleichDateiUndOrdner") { w in
            try w.datei("src/a.txt"); try w.datei("src/o/x.txt")
            return try w.plan(.verschieben, quellen: [w.b.p("src/a.txt"), w.b.p("src/o")], ziel: w.dst)
        },
        Szenario(name: "verschiebenZusammenfuehrenGleich") { w in
            try w.datei("src/o/x.txt"); try w.datei("src/o/y.txt"); try w.datei("dst/o/z.txt")
            return try w.plan(.verschieben, quellen: [w.b.p("src/o")], ziel: w.dst)
        },
        Szenario(name: "verschiebenUeberVolumeDatei", zweiVolumes: true) { w in
            try w.datei("src/a.txt")
            return try w.plan(.verschieben, quellen: [w.b.p("src/a.txt")], ziel: w.dst)
        },
        Szenario(name: "verschiebenUeberVolumeOrdner", zweiVolumes: true) { w in
            try w.datei("src/o/x.txt"); try w.datei("src/o/s/y.txt")
            try w.b.link("src/o/l", auf: "x.txt")
            return try w.plan(.verschieben, quellen: [w.b.p("src/o")], ziel: w.dst)
        },
        Szenario(name: "papierkorb") { w in
            try w.datei("src/a.txt"); try w.datei("src/o/x.txt")
            return try w.plan(.papierkorb, quellen: [w.b.p("src/a.txt"), w.b.p("src/o")])
        },
        Szenario(name: "ordnerAnlegen") { w in
            try w.datei("src/a.txt")
            return try w.plan(.ordnerAnlegen, quellen: [String](), ziel: w.dst, name: "neu")
        },
        Szenario(name: "umbenennen") { w in
            try w.datei("src/a.txt")
            return try w.plan(.umbenennen, quellen: [w.b.p("src/a.txt")], name: "neu.txt")
        },
    ]

    /// Läuft ein Szenario mit Absturz beim `k`-ten Schritt; liefert Welt und ob der Absturz wirklich geworfen wurde.
    static func absturzLauf(_ s: Szenario, k: Int, vor: Bool) throws -> (SWelt, Bool) {
        let w = try SWelt(zweiVolumes: s.zweiVolumes)
        let p = try s.aufbau(w)
        w.ds.zuruecksetzen()
        if vor { w.ds.absturzVor = k } else { w.ds.absturzNach = k }
        var gestuerzt = false
        do { _ = try w.lauf(p) } catch is Commander.SimulierterAbsturz { gestuerzt = true }
        return (w, gestuerzt)
    }

    @Test(arguments: szenarien.map(\.name))
    func absturzAnJedemSchrittVerliertNichts(name: String) throws {
        let s = try #require(Self.szenarien.first { $0.name == name })
        // Trockenlauf: wie viele verändernde Aufrufe hat das Szenario?
        let w0 = try SWelt(zweiVolumes: s.zweiVolumes)
        let p0 = try s.aufbau(w0)
        w0.ds.zuruecksetzen()
        let b0 = try w0.lauf(p0)
        #expect(b0.ende == .fertig)
        #expect(w0.inhaltErhalten().isEmpty)
        let n = w0.ds.anzahlSchritte
        #expect(n > 0)

        for k in 1...max(n, 1) {
            for vor in [true, false] {
                let (w, gestuerzt) = try Self.absturzLauf(s, k: k, vor: vor)
                let wo = "\(name) Schritt \(k) \(vor ? "vor" : "nach")"
                #expect(gestuerzt, "\(wo): Absturz wurde nicht geworfen")
                // 1. Kein Inhalt ist verschwunden.
                #expect(w.inhaltErhalten().isEmpty, "\(wo): Inhalt verloren \(w.inhaltErhalten())")
                // 2. Der Wiederanlauf liest nur: keine verändernden Aufrufe, Dateibaum unverändert.
                let vorher = Self.zustand(w)
                w.ds.zuruecksetzen()
                let offene = CommanderWiederanlauf.offeneAktionen(in: w.journal, fs: w.ds, volumes: w.vol)
                #expect(w.ds.anzahlSchritte == 0, "\(wo): Wiederanlauf hat etwas verändert")
                #expect(Self.zustand(w) == vorher, "\(wo): Dateibaum durch Wiederanlauf verändert")
                // Das Journal hat kein `ende`, also taucht es auf (außer der Absturz kam vor dem Anlegen des Journals).
                if !w.journalDateien().isEmpty { #expect(offene.count == 1, "\(wo): offenes Journal nicht erkannt") }
                // 3. Rückgängig nach dem Absturz verliert ebenfalls nichts.
                if let j = w.journalDateien().last {
                    let r = CommanderRueckgaengig(fs: w.ds, volumes: w.vol)
                    _ = try? r.ausfuehren(journal: j)
                    #expect(w.inhaltErhalten().isEmpty, "\(wo): Rückgängig verlor Inhalt")
                }
            }
        }
    }

    /// Dateibaum (ohne Journal) als sortierte Liste „Pfad:Art:Größe“.
    static func zustand(_ w: SWelt) -> [String] {
        var r: [String] = []
        guard let e = FileManager.default.enumerator(atPath: w.b.pfad) else { return r }
        for case let rel as String in e {
            var s = stat()
            guard lstat(w.b.p(rel), &s) == 0 else { continue }
            r.append("\(rel):\(s.st_mode & S_IFMT):\(s.st_size)")
        }
        return r.sorted()
    }

    // MARK: Gezielte Einordnung nach Absturz beim Ersetzen

    /// Ersetzen läuft (Schalter nur im Test, mit ausdrücklicher Freigabe): `trashAlt` ist geschehen, `einsetzen` noch nicht.
    @Test func ersetzenHalbFertigWirdAlsHalbEingeordnetUndBeideWegeFunktionieren() throws {
        for weg in ["fertigstellen", "zurueckholen"] {
            let w = try SWelt()
            try w.datei("src/a.txt", "neu"); try w.datei("dst/a.txt", "alt")
            let p = try w.plan(.kopieren, quellen: [w.b.p("src/a.txt")], ziel: w.dst, entscheidung: .ersetzen, ersetzen: true)
            guard p.fehler.isEmpty, p.zuege.contains(where: { $0.art == .kopieren }) else {
                Issue.record("Ersetzen im Plan nicht möglich: \(p.fehler)"); return
            }
            // Dem `papierkorb`-Aufruf folgt nichts, der Absturz kommt direkt nach dem Papierkorb.
            let dry = try SWelt()
            try dry.datei("src/a.txt", "neu"); try dry.datei("dst/a.txt", "alt")
            _ = try dry.lauf(try dry.plan(.kopieren, quellen: [dry.b.p("src/a.txt")], ziel: dry.dst, entscheidung: .ersetzen, ersetzen: true), ersetzen: true)
            let pos = try #require(dry.ds.namen.firstIndex(of: "papierkorb")) + 1
            w.ds.zuruecksetzen()
            w.ds.absturzNach = pos
            do { _ = try w.lauf(p, ersetzen: true); Issue.record("kein Absturz") } catch is Commander.SimulierterAbsturz {}
            #expect(!w.gibtEs(w.b.p("dst/a.txt")))
            #expect(w.inhaltErhalten().isEmpty)
            w.ds.zuruecksetzen()
            let befund = try #require(CommanderWiederanlauf.offeneAktionen(in: w.journal, fs: w.ds, volumes: w.vol).first)
            #expect(befund.halbe.count == 1)
            #expect(w.ds.anzahlSchritte == 0)
            let h = try #require(befund.halbe.first)
            let wz = CommanderWiederanlauf.Werkzeug(fs: w.ds, volumes: w.vol)
            if weg == "fertigstellen" {
                try wz.ersetzenFertigstellen(befund, nr: h.nr)
                #expect(w.lies(w.b.p("dst/a.txt")) == "neu")
            } else {
                try wz.alteFassungZurueckholen(befund, nr: h.nr)
                #expect(w.lies(w.b.p("dst/a.txt")) == "alt")
            }
            #expect(w.inhaltErhalten().isEmpty)
        }
    }

    @Test func zwischendateiNachAbsturzWirdNurAufWunschInDenPapierkorbGelegt() throws {
        let w = try SWelt()
        try w.datei("src/a.txt")
        let dry = try SWelt()
        try dry.datei("src/a.txt")
        _ = try dry.lauf(try dry.plan(.kopieren, quellen: [dry.b.p("src/a.txt")], ziel: dry.dst))
        let pos = try #require(dry.ds.namen.firstIndex(of: "zwischendateiKopieren")) + 1
        let p = try w.plan(.kopieren, quellen: [w.b.p("src/a.txt")], ziel: w.dst)
        w.ds.zuruecksetzen(); w.ds.absturzNach = pos
        do { _ = try w.lauf(p) } catch is Commander.SimulierterAbsturz {}
        let tmps = ((try? FileManager.default.contentsOfDirectory(atPath: w.dst)) ?? []).filter { $0.hasPrefix(Commander.zwischenPraefix) }
        #expect(tmps.count == 1)
        w.ds.zuruecksetzen()
        let befund = try #require(CommanderWiederanlauf.offeneAktionen(in: w.journal, fs: w.ds, volumes: w.vol).first)
        #expect(befund.zwischendateien.count == 1)
        #expect(w.ds.anzahlSchritte == 0)                        // nichts geschieht automatisch
        #expect(((try? FileManager.default.contentsOfDirectory(atPath: w.dst)) ?? []).count == 1)
        let weg = try CommanderWiederanlauf.Werkzeug(fs: w.ds, volumes: w.vol).zwischendateienWeglegen(befund)
        #expect(weg.count == 1)
        #expect(((try? FileManager.default.contentsOfDirectory(atPath: w.dst)) ?? []).isEmpty)
        #expect(w.ds.namen.contains("papierkorb") && !w.ds.namen.contains("zwischendateiEntfernen"))   // Papierkorb, nie unlink
    }
}
