import Testing
import Foundation
import CryptoKit
@testable import Ordnerwerk

@Suite struct TeilenTests {
    typealias T = Teilen

    final class Ort {
        let t: TempOrdner
        init() throws { t = try TempOrdner() }
        var s: T.ProtokollSpeicher { .init(ordner: t.url.appendingPathComponent("p-ablage")) }
        var korb: URL { t.url.appendingPathComponent("korb") }
        var papierkorb: T.Papierkorb {
            let k = korb
            return { u in
                try FileManager.default.createDirectory(at: k, withIntermediateDirectories: true)
                let z = k.appendingPathComponent(UUID().uuidString + "-" + u.lastPathComponent)
                try FileManager.default.moveItem(at: u, to: z)
                return z
            }
        }
    }

    private func daten(_ n: Int) -> Data { Data((0..<n).map { UInt8(($0 &* 31 &+ 7) % 251) }) }
    private func quelle(_ t: TempOrdner, _ n: Int = 2_500_000) throws -> (pfad: String, daten: Data) {
        let d = daten(n); let u = try t.datei("gross.bin", daten: d); return (u.path, d)
    }
    private func teile(_ o: Ort, _ q: String, teil: Int64, ziel: String? = nil) throws -> (T.TeilenVorschau, T.Bericht) {
        try o.t.ordner("ziel")
        let v = T.teilenVorschau(quelle: q, teilGroesse: teil, zielBasis: ziel ?? o.t.pfad("ziel"))
        let b = T.teilen(v, bestaetigung: try #require(v.bestaetigen(angezeigteAnzahl: v.anzahl)), speicher: o.s, papierkorb: o.papierkorb)
        return (v, b)
    }
    private func fuegen(_ o: Ort, _ satz: T.Satz, ziel: String, abbruch: @escaping () -> Bool = { false }) throws -> (T.FuegenVorschau, T.Bericht) {
        try o.t.ordner("aus")
        let v = T.fuegenVorschau(satz: satz, zielBasis: ziel)
        let b = T.zusammenfuegen(v, bestaetigung: try #require(v.bestaetigen(angezeigteAnzahl: v.anzahl)), speicher: o.s, papierkorb: o.papierkorb, abbruch: abbruch)
        return (v, b)
    }

    @Test func vorschauRechnetUndVeraendertNichts() throws {
        let t = try TempOrdner(); let (q, _) = try quelle(t); try t.ordner("ziel")
        let v = T.teilenVorschau(quelle: q, teilGroesse: 1_000_000, zielBasis: t.pfad("ziel"))
        #expect(v.anzahl == 3 && v.konflikt == nil && v.zielName == "gross.bin (geteilt)")
        #expect(try FileManager.default.contentsOfDirectory(atPath: t.pfad("ziel")).isEmpty)
        #expect(v.bestaetigen(angezeigteAnzahl: 3) != nil && v.bestaetigen(angezeigteAnzahl: 2) == nil)
        #expect(T.teilenVorschau(quelle: q, teilGroesse: 0, zielBasis: t.pfad("ziel")).konflikt == .groesseUngueltig)
        #expect(T.teilenVorschau(quelle: q, teilGroesse: 5_000_000, zielBasis: t.pfad("ziel")).konflikt == .groesseUngueltig)
        #expect(T.teilenVorschau(quelle: q, teilGroesse: 1, zielBasis: t.pfad("ziel")).konflikt == .zuVieleTeile)
        #expect(T.teilenVorschau(quelle: t.pfad("nix"), teilGroesse: 10, zielBasis: t.pfad("ziel")).konflikt == .quelleFehlt)
        #expect(T.teilenVorschau(quelle: t.pfad("ziel"), teilGroesse: 10, zielBasis: t.pfad("ziel")).konflikt == .keineDatei)
        #expect(T.teilenVorschau(quelle: q, teilGroesse: 1_000_000, zielBasis: t.pfad("weg")).konflikt == .zielFehlt)
        #expect(T.teilenVorschau(quelle: q, teilGroesse: 1_000_000, zielBasis: t.pfad("ziel"), freierPlatz: { _ in 10 }).konflikt == .zuWenigPlatz)
        try t.datei("leer.bin")
        #expect(T.teilenVorschau(quelle: t.pfad("leer.bin"), teilGroesse: 10, zielBasis: t.pfad("ziel")).konflikt == .leer)
    }

    @Test func teilenUndZusammenfuegenErgibtDieselbeDatei() throws {
        let o = try Ort(); let (q, d) = try quelle(o.t)
        let (v, b) = try teile(o, q, teil: 1_000_000)
        #expect(b.ausgang == .fertig)
        let namen = try FileManager.default.contentsOfDirectory(atPath: v.zielPfad).sorted()
        #expect(namen == ["gross.bin.part001", "gross.bin.part002", "gross.bin.part003", "gross.bin.teile.json"])
        #expect(DateiStat.lese(v.zielPfad + "/gross.bin.part001")?.groesse == 1_000_000 && DateiStat.lese(v.zielPfad + "/gross.bin.part003")?.groesse == 500_000)
        #expect(try Data(contentsOf: URL(fileURLWithPath: q)) == d)                // Original unberührt
        // Über das Manifest
        let satz = try T.satzFinden(ausDatei: v.zielPfad + "/gross.bin.teile.json")
        #expect(satz.vollstaendig && satz.teile.count == 3 && satz.name == "gross.bin" && satz.manifest?.sha256 == SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined())
        let (fv, fb) = try fuegen(o, satz, ziel: o.t.pfad("aus"))
        #expect(fb.ausgang == .fertig && fv.zielName == "gross.bin")
        #expect(try Data(contentsOf: URL(fileURLWithPath: o.t.pfad("aus/gross.bin"))) == d)
        #expect(try FileManager.default.contentsOfDirectory(atPath: o.t.pfad("aus")) == ["gross.bin"])    // keine Hilfsdatei übrig
        // Über einen Teil
        let satz2 = try T.satzFinden(ausDatei: v.zielPfad + "/gross.bin.part002")
        #expect(satz2.manifest != nil && satz2.teile.count == 3)
    }

    @Test func fuegenUeberschreibtNieSondernNimmtNeuenNamen() throws {
        let o = try Ort(); let (q, d) = try quelle(o.t); try o.t.datei("aus/gross.bin", "ALT")
        let (v, _) = try teile(o, q, teil: 1_000_000)
        let satz = try T.satzFinden(ausDatei: v.zielPfad + "/gross.bin.teile.json")
        let (fv, fb) = try fuegen(o, satz, ziel: o.t.pfad("aus"))
        #expect(fb.ausgang == .fertig && fv.zielName == "gross 2.bin")
        #expect(try String(contentsOfFile: o.t.pfad("aus/gross.bin"), encoding: .utf8) == "ALT")
        #expect(try Data(contentsOf: URL(fileURLWithPath: o.t.pfad("aus/gross 2.bin"))) == d)
    }

    @Test func zweiterTeilenLaufNimmtNeuenOrdner() throws {
        let o = try Ort(); let (q, _) = try quelle(o.t)
        let (v1, _) = try teile(o, q, teil: 1_000_000)
        let (v2, b2) = try teile(o, q, teil: 1_000_000)
        #expect(v1.zielName == "gross.bin (geteilt)" && v2.zielName == "gross.bin (geteilt) 2" && b2.ausgang == .fertig)
    }

    @Test func beschaedigterTeilWirdErkanntUndNichtsAngelegt() throws {
        let o = try Ort(); let (q, _) = try quelle(o.t)
        let (v, _) = try teile(o, q, teil: 1_000_000)
        // Ein Byte im zweiten Teil ändern (Größe bleibt gleich).
        let p = v.zielPfad + "/gross.bin.part002"
        var d = try Data(contentsOf: URL(fileURLWithPath: p)); d[10] = d[10] &+ 1; try d.write(to: URL(fileURLWithPath: p))
        let satz = try T.satzFinden(ausDatei: v.zielPfad + "/gross.bin.teile.json")
        let (_, fb) = try fuegen(o, satz, ziel: o.t.pfad("aus"))
        #expect(fb.ausgang == .pruefsummeFalsch && fb.hinweise == ["gross.bin.part002"])
        #expect(try FileManager.default.contentsOfDirectory(atPath: o.t.pfad("aus")).isEmpty)
    }

    @Test func fehlendeUndFalscheTeileSperrenDasZusammenfuegen() throws {
        let o = try Ort(); let (q, _) = try quelle(o.t)
        let (v, _) = try teile(o, q, teil: 1_000_000)
        try FileManager.default.removeItem(atPath: v.zielPfad + "/gross.bin.part002")
        var satz = try T.satzFinden(ausDatei: v.zielPfad + "/gross.bin.teile.json")
        #expect(!satz.vollstaendig && satz.fehlend == ["gross.bin.part002"])
        #expect(T.fuegenVorschau(satz: satz, zielBasis: o.t.pfad("ziel")).konflikt == .teileFehlen)
        try Data(count: 5).write(to: URL(fileURLWithPath: v.zielPfad + "/gross.bin.part002"))
        satz = try T.satzFinden(ausDatei: v.zielPfad + "/gross.bin.teile.json")
        #expect(satz.falscheGroesse == ["gross.bin.part002"] && T.fuegenVorschau(satz: satz, zielBasis: o.t.pfad("ziel")).konflikt == .groesseFalsch)
    }

    @Test func teileOhneManifestAusFremdemWerkzeug() throws {
        let o = try Ort(); let d = daten(30)
        try o.t.datei("t/film.mkv.001", daten: d.prefix(10)); try o.t.datei("t/film.mkv.002", daten: d[10..<20]); try o.t.datei("t/film.mkv.003", daten: d.suffix(10))
        let satz = try T.satzFinden(ausDatei: o.t.pfad("t/film.mkv.002"))
        #expect(satz.name == "film.mkv" && satz.vollstaendig && satz.manifest == nil)
        let (_, fb) = try fuegen(o, satz, ziel: o.t.pfad("aus"))
        #expect(fb.ausgang == .fertig)
        #expect(try Data(contentsOf: URL(fileURLWithPath: o.t.pfad("aus/film.mkv"))) == d)
        // Lücke: .002 fehlt
        try FileManager.default.removeItem(atPath: o.t.pfad("t/film.mkv.002"))
        let lueck = try T.satzFinden(ausDatei: o.t.pfad("t/film.mkv.003"))
        #expect(lueck.fehlend == ["2"] && !lueck.vollstaendig)
    }

    @Test func nichtErkannteUndUngueltigeManifesteWerdenAbgelehnt() throws {
        let t = try TempOrdner(); try t.datei("a.txt", "x"); try t.datei("x.teile.json", "kein json")
        #expect(throws: T.SatzFehler.nichtErkannt) { try T.satzFinden(ausDatei: t.pfad("a.txt")) }
        #expect(throws: T.SatzFehler.manifestUngueltig) { try T.satzFinden(ausDatei: t.pfad("x.teile.json")) }
        // Manifest mit Pfad im Teilnamen (Path-Traversal) wird abgelehnt.
        let h = String(repeating: "0", count: 64)
        let m = T.Manifest(name: "x", groesse: 1, sha256: h, teilGroesse: 1, teile: [T.Teil(datei: "../geheim", groesse: 1, sha256: h)])
        try JSONEncoder().encode(m).write(to: URL(fileURLWithPath: t.pfad("evil.teile.json")))
        #expect(throws: T.SatzFehler.manifestUngueltig) { try T.satzFinden(ausDatei: t.pfad("evil.teile.json")) }
        let m2 = T.Manifest(name: "../x", groesse: 1, sha256: h, teilGroesse: 1, teile: [T.Teil(datei: "a", groesse: 1, sha256: h)])
        try JSONEncoder().encode(m2).write(to: URL(fileURLWithPath: t.pfad("evil2.teile.json")))
        #expect(throws: T.SatzFehler.manifestUngueltig) { try T.satzFinden(ausDatei: t.pfad("evil2.teile.json")) }
    }

    @Test func abbruchLegtDasUnfertigeInDenPapierkorb() throws {
        let o = try Ort(); let (q, _) = try quelle(o.t); try o.t.ordner("ziel")
        let v = T.teilenVorschau(quelle: q, teilGroesse: 1_000_000, zielBasis: o.t.pfad("ziel"))
        var n = 0
        let b = T.teilen(v, bestaetigung: try #require(v.bestaetigen(angezeigteAnzahl: v.anzahl)), speicher: o.s, papierkorb: o.papierkorb,
                         abbruch: { n += 1; return n > 2 })
        #expect(b.ausgang == .abgebrochen && !o.t.existiert("ziel/gross.bin (geteilt)") && o.t.existiert("korb"))
        #expect(o.s.alle().isEmpty)
        // Zusammenfügen abbrechen: keine Datei, keine Hilfsdatei.
        let (v2, _) = try teile(o, q, teil: 1_000_000)
        let satz = try T.satzFinden(ausDatei: v2.zielPfad + "/gross.bin.teile.json")
        let (_, fb) = try fuegen(o, satz, ziel: o.t.pfad("aus"), abbruch: { true })
        let rest = try FileManager.default.contentsOfDirectory(atPath: o.t.pfad("aus"))
        #expect(fb.ausgang == .abgebrochen && rest.isEmpty)
    }

    @Test func quelleVeraendertSichWaehrendDesTeilens() throws {
        let o = try Ort(); let (q, _) = try quelle(o.t); try o.t.ordner("ziel")
        let v = T.teilenVorschau(quelle: q, teilGroesse: 1_000_000, zielBasis: o.t.pfad("ziel"))
        // Zeitstempel verändern, wie wenn jemand die Datei währenddessen schreibt.
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_000_000)], ofItemAtPath: q)
        let b = T.teilen(v, bestaetigung: try #require(v.bestaetigen(angezeigteAnzahl: v.anzahl)), speicher: o.s, papierkorb: o.papierkorb)
        #expect(b.ausgang == .quelleGeaendert && !o.t.existiert("ziel/gross.bin (geteilt)"))
    }

    @Test func rueckgaengigNurBeiUnveraendertem() throws {
        let o = try Ort(); let (q, d) = try quelle(o.t)
        let (v, b) = try teile(o, q, teil: 1_000_000)
        let p = try #require(b.protokoll)
        #expect(T.rueckgaengig(p, speicher: o.s, papierkorb: o.papierkorb) == .zurueck && !o.t.existiert("ziel/gross.bin (geteilt)"))
        #expect(try Data(contentsOf: URL(fileURLWithPath: q)) == d)
        let erledigt = try #require(o.s.alle().first { $0.id == p.id })
        #expect(T.rueckgaengig(erledigt, speicher: o.s, papierkorb: o.papierkorb) == .schonErledigt)
        // Zusammengefügte Datei: unverändert → weg, verändert → bleibt.
        let (v2, _) = try teile(o, q, teil: 1_000_000)
        let satz = try T.satzFinden(ausDatei: v2.zielPfad + "/gross.bin.teile.json")
        let (_, f1) = try fuegen(o, satz, ziel: o.t.pfad("aus"))
        let fp = try #require(f1.protokoll)
        try Data("geändert".utf8).write(to: URL(fileURLWithPath: fp.ziel))
        #expect(T.rueckgaengig(fp, speicher: o.s, papierkorb: o.papierkorb) == .geaendert && o.t.existiert("aus/gross.bin"))
        _ = v
        // Teilen-Ordner mit hinzugefügter Datei bleibt.
        let p2 = try #require(o.s.alle().first { $0.art == .teilen && $0.rueckgaengigAm == nil })
        try Data("x".utf8).write(to: URL(fileURLWithPath: p2.ziel + "/extra.txt"))
        #expect(T.rueckgaengig(p2, speicher: o.s, papierkorb: o.papierkorb) == .geaendert)
    }

    @Test func datumsEndungIstKeinTeil() throws {
        let t = try TempOrdner(); try t.datei("dump.20241231", "x")
        #expect(throws: T.SatzFehler.nichtErkannt) { try T.satzFinden(ausDatei: t.pfad("dump.20241231")) }
    }
}
