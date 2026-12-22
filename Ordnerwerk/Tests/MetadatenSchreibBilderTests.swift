import Testing
import SwiftUI
import AppKit
@testable import Ordnerwerk

/// Zeigt die Oberfläche des Schreibens (5f) als PNG, wenn `ORDNERWERK_BILDER_ORDNER` gesetzt ist (Xcode: Umgebungsvariable
/// `TEST_RUNNER_ORDNERWERK_BILDER_ORDNER`). Ohne die Variable tut der Test nichts. Erfundene Bilder, nichts davon gehört ins Repository.
@Suite("Metadaten: Bilder der Oberfläche (nur auf Wunsch)", .serialized)
@MainActor
struct MetadatenSchreibBilderTests {
    private var ordner: String? { ProcessInfo.processInfo.environment["ORDNERWERK_BILDER_ORDNER"] }

    private func rendern<V: View>(_ v: V, _ name: String, breite: CGFloat = 680, hoehe: CGFloat = 560, dunkel: Bool = false) {
        guard let ordner else { return }
        let host = NSHostingView(rootView: v.frame(width: breite, height: hoehe).background(Color(nsColor: .windowBackgroundColor)))
        let fenster = NSWindow(contentRect: NSRect(x: 0, y: 0, width: breite, height: hoehe), styleMask: [.titled], backing: .buffered, defer: false)
        fenster.appearance = NSAppearance(named: dunkel ? .darkAqua : .aqua)
        fenster.contentView = host
        host.frame = NSRect(x: 0, y: 0, width: breite, height: hoehe)
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? FileManager.default.createDirectory(atPath: ordner, withIntermediateDirectories: true)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: ordner + "/" + name + (dunkel ? "-dunkel" : "") + ".png"))
    }

    @Test func bilder() async throws {
        guard ordner != nil else { return }
        let w = try PWelt(.swapKlon)
        let pfade = [w.bildPfad] + (1...4).map { try! w.zusaetzlich("Scan_\($0).jpg") }
        let plan = w.planMehrere(pfade) { $0.beschreibung = .setzen("Zeile 1\nZeile 2"); $0.stichworte = .setzen(["Müller", "Łódź"]) }
        let register = CommanderLaufRegister()
        let e = MetadatenSchreibEinstellungen(vorgaben: UserDefaults(suiteName: "ordnerwerk-bilder-\(UUID().uuidString)")!)
        let schranke = DispatchSemaphore(value: 0)
        let bericht = Box<MetadatenBericht?>(nil)
        var b = MetadatenBericht()
        b.journal = URL(fileURLWithPath: w.b.p("lauf-journal/x.jsonl"))
        let namen = pfade.map { Commander.Pfad($0) }
        b.eintraege = [
            .init(pfad: namen[0], ausgang: .geaendert(MetadatenAusgangInfo(betriebsart: .swap, sicherung: nil, attributeNichtGesetzt: 0, quarantaeneErneuert: true))),
            .init(pfad: namen[1], ausgang: .geaendert(MetadatenAusgangInfo(betriebsart: .swap))),
            .init(pfad: namen[2], ausgang: .uebersprungen(.schreibgeschuetzt)),
            .init(pfad: namen[3], ausgang: .fehlgeschlagen(code: "exiftool.exit", meldung: "Error: Not a valid JPG (looks more like a TIFF) - Scan_3.jpg", errno: nil, journal: false, reste: [])),
            .init(pfad: namen[4], ausgang: .unveraendert)]
        b.geaendert = 2; b.uebersprungen = 1; b.fehlgeschlagen = 1; b.unveraendert = 1; b.quarantaeneErneuert = 1
        bericht.wert = b
        let anb = MetadatenLaufAnbindung(
            freigegeben: { _, _ in true },
            schreiben: { _, _, _, _, fortschritt in
                fortschritt(2, 5, "Scan_2.jpg"); schranke.wait()
                return .success(bericht.wert!)
            },
            rueckVorschau: { _ in .success([
                .init(nr: 2, ziel: namen[1], weg: .swap, status: .moeglich),
                .init(nr: 1, ziel: namen[0], weg: .swap, status: .nein(.geaendertSeitdem))]) },
            rueckAusfuehren: { _, _, _ in .success(MetadatenRueckgaengig.Bericht()) })
        let s = MetadatenSchreibSteuerung(plan: plan, anbindung: anb, einstellungen: e, register: register)
        rendern(MetadatenSchreibPhasen(steuerung: s, zurueck: {}, fertig: {}), "1-bestaetigung")
        rendern(MetadatenSchreibPhasen(steuerung: s, zurueck: {}, fertig: {}), "1-bestaetigung", dunkel: true)
        s.schreiben()
        try await Task.sleep(for: .milliseconds(300))
        rendern(MetadatenSchreibPhasen(steuerung: s, zurueck: {}, fertig: {}), "2-fortschritt", hoehe: 300)
        schranke.signal()
        await s.warten()
        rendern(MetadatenSchreibPhasen(steuerung: s, zurueck: {}, fertig: {}), "3-bericht", hoehe: 640)
        rendern(MetadatenSchreibPhasen(steuerung: s, zurueck: {}, fertig: {}), "3-bericht", hoehe: 640, dunkel: true)
        s.rueckgaengigVorschau()
        await s.warten()
        rendern(MetadatenSchreibPhasen(steuerung: s, zurueck: {}, fertig: {}), "4-rueckgaengig", hoehe: 560)
        rendern(MetadatenSchreibEinstellungenView(), "5-einstellungen", breite: 640, hoehe: 520)
    }
}
