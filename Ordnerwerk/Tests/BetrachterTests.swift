import Testing
import Foundation
import AppKit
@testable import Ordnerwerk

/// Kleine echte Bilddatei mit bekannten Maßen.
private func png(_ u: URL, _ b: Int, _ h: Int) throws {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: b, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    try rep.representation(using: .png, properties: [:])!.write(to: u)
}

private func baum() throws -> URL {
    let fm = FileManager.default
    let t = fm.temporaryDirectory.appendingPathComponent("btr-\(UUID())", isDirectory: true)
    try fm.createDirectory(at: t.appendingPathComponent("b-unter/tief"), withIntermediateDirectories: true)
    try fm.createDirectory(at: t.appendingPathComponent("a-unter"), withIntermediateDirectories: true)
    try fm.createDirectory(at: t.appendingPathComponent("Paket.app/Contents"), withIntermediateDirectories: true)
    try fm.createDirectory(at: t.appendingPathComponent(".versteckt"), withIntermediateDirectories: true)
    try png(t.appendingPathComponent("bild10.png"), 40, 20)
    try png(t.appendingPathComponent("bild2.png"), 20, 40)
    for n in ["film.mov", "seite.pdf", "notiz.txt", "lied.mp3", ".unsichtbar.png",
              "a-unter/eins.JPG", "b-unter/zwei.heic", "b-unter/tief/drei.cr2", "Paket.app/Contents/nein.png", ".versteckt/nein.png"] {
        try Data("x".utf8).write(to: t.appendingPathComponent(n))
    }
    // Verknüpfung auf einen Ordner (auch im Kreis): wird nicht betreten.
    try fm.createSymbolicLink(at: t.appendingPathComponent("b-unter/kreis"), withDestinationURL: t)
    return t
}

private func lies(_ t: URL, unter: Bool, limit: Int = Betrachter.hoechstens) -> ([String], Betrachter.Ergebnis) {
    var namen: [String] = []
    let r = Betrachter.lesen(t, unterordner: unter, limit: limit) { namen.append(contentsOf: $0.map { $0.url.lastPathComponent }) }
    return (namen, r)
}

@Suite struct BetrachterTests {
    let liste = ["a", "b", "c"].map { URL(fileURLWithPath: "/x/\($0)") }

    @Test func blaetternOhneUmbruch() {
        #expect(Betrachter.nachbar(in: liste, von: liste[0], schritt: 1) == liste[1])
        #expect(Betrachter.nachbar(in: liste, von: liste[1], schritt: -1) == liste[0])
        #expect(Betrachter.nachbar(in: liste, von: liste[2], schritt: 1) == liste[2], "am Ende bleibt es stehen")
        #expect(Betrachter.nachbar(in: liste, von: liste[0], schritt: -1) == liste[0], "am Anfang bleibt es stehen")
        #expect(Betrachter.nachbar(in: liste, von: nil, schritt: 1) == liste[0])
        #expect(Betrachter.nachbar(in: [], von: nil, schritt: 1) == nil)
        #expect(Betrachter.position(in: liste, von: liste[1])! == (2, 3))
        #expect(Betrachter.position(in: liste, von: nil) == nil)
    }

    @Test func artNachEndung() {
        #expect(["a.jpg", "a.HEIC", "a.cr2", "a.nef", "a.arw", "a.dng", "a.png"].allSatisfy { Betrachter.art($0) == .bild })
        #expect(Betrachter.art("a.mov") == .video && Betrachter.art("a.mp4") == .video)
        #expect(Betrachter.art("a.pdf") == .pdf)
        #expect(["a.txt", "a.mp3", "ohne"].allSatisfy { Betrachter.art($0) == .andere })
    }

    @Test func nurEinOrdner() throws {
        let t = try baum(); defer { try? FileManager.default.removeItem(at: t) }
        let (namen, r) = lies(t, unter: false)
        #expect(namen == ["bild2.png", "bild10.png", "film.mov", "seite.pdf"])
        #expect(r.anzahl == 4 && !r.abgeschnitten && !r.fehler)
    }

    @Test func mitUnterordnernOhneVerstecktesPaketeUndVerknuepfungen() throws {
        let t = try baum(); defer { try? FileManager.default.removeItem(at: t) }
        #expect(lies(t, unter: true).0 == ["bild2.png", "bild10.png", "film.mov", "seite.pdf", "eins.JPG", "zwei.heic", "drei.cr2"])
    }

    @Test func obergrenzeAbbruchUndFehler() throws {
        let t = try baum(); defer { try? FileManager.default.removeItem(at: t) }
        let (namen, r) = lies(t, unter: true, limit: 3)
        #expect(namen.count == 3 && r.abgeschnitten)
        var etwas = false
        Betrachter.lesen(t, unterordner: true, abbruch: { true }) { _ in etwas = true }
        #expect(!etwas)
        #expect(lies(t.appendingPathComponent("gibtsnicht"), unter: true).1.fehler)
    }

    @Test func seitenverhaeltnisAusDemKopf() throws {
        let t = try baum(); defer { try? FileManager.default.removeItem(at: t) }
        #expect(Betrachter.verhaeltnis(Betrachter.datei(t.appendingPathComponent("bild10.png"))) == 2)
        #expect(Betrachter.verhaeltnis(Betrachter.datei(t.appendingPathComponent("bild2.png"))) == 0.5)
        #expect(Betrachter.verhaeltnis(.init(url: t.appendingPathComponent("bild2.png"), art: .bild, nurCloud: true)) == nil, "Cloud-Dateien werden nicht angefasst")
        #expect(!Betrachter.liegtNurInICloud(URL(fileURLWithPath: "/gibt/es/nicht")))
    }

    @Test func wasserfallDichtOhneUeberlappung() {
        let v = (0..<500).map { [0.5, 1.0, 1.5, 0.05, 20][$0 % 5] }
        let w = Betrachter.wasserfall(verhaeltnisse: v, breite: 800, spaltenBreite: 180, abstand: 8)
        #expect(w.spalten.count == 4 && w.rahmen.count == 500)
        #expect(w.rahmen.allSatisfy { $0.minX >= 8 && $0.maxX <= 792.5 && $0.maxY <= w.hoehe })
        for s in w.spalten {
            for (a, b) in zip(s, s.dropFirst()) { #expect(w.rahmen[b].minY == w.rahmen[a].maxY + 8) }
        }
        // Echtes Seitenverhältnis: ein doppelt so breites Bild ist halb so hoch.
        #expect(abs(w.rahmen[1].height - w.rahmen[1].width) <= 1)
        #expect(abs(w.rahmen[0].height - w.rahmen[0].width * 2) <= 1)
        let ausschnitt = CGRect(x: 0, y: 3000, width: 800, height: 600)
        #expect(w.sichtbar(ausschnitt) == w.rahmen.indices.filter { w.rahmen[$0].maxY >= ausschnitt.minY && w.rahmen[$0].minY <= ausschnitt.maxY })
        #expect(w.oberUnter(w.spalten[0][1], schritt: -1) == w.spalten[0][0])
        #expect(Betrachter.wasserfall(verhaeltnisse: [1], breite: 50, spaltenBreite: 400, abstand: 8).spalten.count == 1)
    }

    @Test func wegImBaum() {
        #expect(Betrachter.vorfahren(von: "/Users/a/Bilder/x", ab: "/Users/a") == ["/Users/a", "/Users/a/Bilder"])
        #expect(Betrachter.vorfahren(von: "/Volumes/nas", ab: "/") == ["/", "/Volumes"])
        #expect(Betrachter.vorfahren(von: "/Users/a", ab: "/Users/a").isEmpty)
        #expect(Betrachter.vorfahren(von: "/Users/ab/c", ab: "/Users/a").isEmpty)
    }
}

@MainActor @Suite struct BetrachterModellTests {
    private func vorgaben() -> UserDefaults { UserDefaults(suiteName: "btr-\(UUID())")! }

    /// Wartet, bis eine Bedingung gilt (das Lesen läuft im Hintergrund).
    private func warte(_ b: () -> Bool) async {
        for _ in 0..<500 where !b() { try? await Task.sleep(for: .milliseconds(10)) }
    }

    @Test func ordnerZeigenMerkenUndGroesse() async throws {
        let t = try baum(); defer { try? FileManager.default.removeItem(at: t) }
        let v = vorgaben()
        let m = BetrachterModell(vorgaben: v)
        m.groesse = 300
        m.zeige(ordner: t)
        await m.aufgabe?.value
        #expect(m.dateien.count == 4 && !m.liest && !m.gross && m.aktuell == nil)
        #expect(m.verhaeltnisse[m.dateien[0].url] == 0.5)
        m.mitUnterordnern = true
        await m.aufgabe?.value
        #expect(m.dateien.count == 7)
        let neu = BetrachterModell(vorgaben: v)
        #expect(neu.groesse == 300 && !neu.mitUnterordnern)
        neu.beginnen()
        await warte { neu.ordner != nil }
        #expect(neu.ordner?.path == t.path)
    }

    @Test func gemerkterOrdnerDerFehltBleibtGemerkt() async throws {
        let v = vorgaben(); v.set("/gibt/es/nicht", forKey: BetrachterModell.merkSchluessel)
        let m = BetrachterModell(vorgaben: v)
        m.beginnen()
        await warte { m.ordner != nil }
        #expect(m.ordner?.path != "/gibt/es/nicht" && v.string(forKey: BetrachterModell.merkSchluessel) == "/gibt/es/nicht")
    }

    @Test func abgelegtesGewinntGegenDasBeginnen() async throws {
        let t = try baum(); defer { try? FileManager.default.removeItem(at: t) }
        let v = vorgaben(); v.set(t.path, forKey: BetrachterModell.merkSchluessel)
        let m = BetrachterModell(vorgaben: v)
        #expect(m.ablegen([t.appendingPathComponent("a-unter")]))
        m.beginnen()
        await warte { m.ordner?.lastPathComponent == "a-unter" }
        try await Task.sleep(for: .milliseconds(100))
        #expect(m.ordner?.lastPathComponent == "a-unter")
    }

    @Test func grossBlaetternUndZurueck() async throws {
        let t = try baum(); defer { try? FileManager.default.removeItem(at: t) }
        let m = BetrachterModell(vorgaben: vorgaben())
        m.zeige(ordner: t)
        await m.aufgabe?.value
        m.oeffneGross(m.dateien[1].url)
        #expect(m.gross && m.position! == (2, 4))
        m.blaettern(1)
        #expect(m.aktuell == m.dateien[2].url)
        m.schliesseGross()
        #expect(!m.gross && m.aktuell == m.dateien[2].url, "die Auswahl bleibt")
        m.zeige(ordner: t.appendingPathComponent("a-unter"))
        #expect(m.aktuell == nil && !m.gross)
    }

    @Test func ablegenOrdnerUndDatei() async throws {
        let t = try baum(); defer { try? FileManager.default.removeItem(at: t) }
        let m = BetrachterModell(vorgaben: vorgaben())
        #expect(m.ablegen([t.appendingPathComponent("bild10.png")]))
        await warte { m.ordner != nil }
        #expect(m.ordner?.lastPathComponent == t.lastPathComponent && m.gross && m.aktuell?.lastPathComponent == "bild10.png")
        #expect(m.ablegen([t.appendingPathComponent("a-unter")]))
        await warte { m.ordner?.lastPathComponent == "a-unter" }
        #expect(!m.gross)
        #expect(!m.ablegen([URL(string: "https://example.com/a.png")!]))
    }
}
