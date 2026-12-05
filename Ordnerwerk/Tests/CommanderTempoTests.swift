import Testing
import Foundation
import AppKit
import SwiftUI
import Darwin
@testable import Ordnerwerk

/// Gate G1 (10.8): 100.000 Einträge in einem Ordner. Die Messwerte stehen in der Ausgabe („G1: …“) und im Entwurf.
/// Grenzen sind großzügig (Richtwert, kein Pass/Fail der Zielgröße); sie fangen nur grobe Rückschritte.
@MainActor @Suite(.serialized) struct CommanderTempoTests {
    static let anzahl = 100_000

    private func baum() throws -> TestBaum {
        let b = try TestBaum()
        for i in 0..<Self.anzahl {
            let name = b.pfad + "/Datei \((i &* 7919) % 100_003) \(i).txt"
            let fd = open(name, O_CREAT | O_WRONLY, 0o644)
            if fd >= 0 { if i % 3 == 0 { _ = write(fd, "x", 1) }; close(fd) }
        }
        return b
    }

    private func dauer(_ f: () -> Void) -> Double {
        let t = ContinuousClock.now
        f()
        let d = t.duration(to: .now)
        return Double(d.components.seconds) + Double(d.components.attoseconds) / 1e18
    }

    @Test func logikMit100000Eintraegen() throws {
        let b = try baum()
        var r: CommanderVerzeichnis.Ergebnis!
        let lesen = dauer { r = try? CommanderVerzeichnis.lese(b.pfad) }
        #expect(r.eintraege.count == Self.anzahl)
        var index: [Int] = []
        let nachName = dauer { index = Commander.aufbereiten(r.eintraege, sortierung: .init(), versteckte: false) }
        let nachGroesse = dauer { _ = Commander.aufbereiten(r.eintraege, sortierung: .init(spalte: .groesse), versteckte: false) }
        let nachDatum = dauer { _ = Commander.aufbereiten(r.eintraege, sortierung: .init(spalte: .datum, aufsteigend: false), versteckte: true) }
        var m = Commander.Markierung()
        let markieren = dauer { m.alle(index.lazy.map { r.eintraege[$0] }) }
        let muster = dauer { m.nachMuster("*7*.txt", markieren: false, in: r.eintraege) }
        let bereinigen = dauer { m.bereinigen(sichtbar: index.lazy.map { r.eintraege[$0] }) }
        let summe = dauer { _ = m.summe(in: index.lazy.map { r.eintraege[$0] }) }
        print(String(format: "G1: lesen %.2f s · sortieren Name %.2f s, Größe %.2f s, Datum %.2f s · markieren alle %.3f s, Muster %.2f s, bereinigen %.3f s, Summe %.3f s",
                     lesen, nachName, nachGroesse, nachDatum, markieren, muster, bereinigen, summe))
        #expect(index.count == Self.anzahl)
        #expect(lesen < 10 && nachName < 10 && nachGroesse < 10 && nachDatum < 10)
        #expect(markieren < 2 && bereinigen < 2 && summe < 2 && muster < 5)
    }

    /// `NSTableView` mit 100.000 Zeilen und Tastatur-Cursorbewegung, wie die echte Panelliste.
    @Test func tabelleMit100000Zeilen() async throws {
        let b = try baum()
        let u = CommanderSchutz.Umgebung(home: b.p("home"), datenordner: b.p("daten"), mountpunkte: [])
        let panel = CommanderPanel(seite: .links, volumes: TestVolumes(), umgebung: { u })
        let start = ContinuousClock.now
        panel.gehe(zu: b.pfad)
        while panel.zustand != .fertig { try await Task.sleep(for: .milliseconds(10)) }
        let ladenUndSortieren = start.duration(to: .now)

        let steuerung = CommanderSteuerung(defaults: UserDefaults(suiteName: "cmd-test-\(UUID().uuidString)")!)
        let k = CommanderPanelTabelle.Koordinator(panel: panel, steuerung: steuerung)
        let tabelle = CommanderTabelle()
        let spalte = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("zeile"))
        tabelle.addTableColumn(spalte)
        tabelle.headerView = nil
        tabelle.rowHeight = CommanderMasse.zeilenhoehe
        tabelle.intercellSpacing = .zero
        tabelle.allowsEmptySelection = false
        tabelle.dataSource = k; tabelle.delegate = k
        k.tabelle = tabelle
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 500, height: 600))
        scroll.documentView = tabelle
        let fenster = NSWindow(contentRect: scroll.frame, styleMask: [.titled], backing: .buffered, defer: false)
        fenster.contentView = scroll
        fenster.alphaValue = 0
        fenster.orderFrontRegardless()
        defer { fenster.close() }

        let erst = dauer { k.aktualisiere(stand: 1, markStand: 1, aktiv: true); scroll.layoutSubtreeIfNeeded(); scroll.displayIfNeeded() }
        #expect(tabelle.numberOfRows == Self.anzahl + 1)

        // 2000 Cursorschritte nach unten (wie gedrückt gehaltene ↓), jedes Mal mit Zeichnen.
        let schritte = dauer {
            for z in 1...2000 { tabelle.selectRowIndexes([z], byExtendingSelection: false); tabelle.scrollRowToVisible(z); scroll.displayIfNeeded() }
        }
        // Ans Ende und zurück springen (Ende/Pos1).
        let sprung = dauer {
            for z in [Self.anzahl, 0, Self.anzahl / 2, Self.anzahl] { tabelle.selectRowIndexes([z], byExtendingSelection: false); tabelle.scrollRowToVisible(z); scroll.displayIfNeeded() }
        }
        // Markierung: neu zeichnen der sichtbaren Zeilen nach „alle markieren“.
        panel.markiereAlle()
        let marken = dauer { k.aktualisiere(stand: 1, markStand: panel.markStand, aktiv: true); scroll.displayIfNeeded() }
        // Sortierwechsel auf der ganzen Liste, bis die Ansicht neu ist.
        let sortStart = ContinuousClock.now
        panel.sortiere(nach: .groesse)
        let alterStand = panel.stand
        while panel.stand == alterStand { try await Task.sleep(for: .milliseconds(5)) }
        let sortierwechsel = sortStart.duration(to: .now)
        let neu = dauer { k.aktualisiere(stand: panel.stand, markStand: panel.markStand, aktiv: true); scroll.displayIfNeeded() }

        func sek(_ d: Duration) -> Double { Double(d.components.seconds) + Double(d.components.attoseconds) / 1e18 }
        print(String(format: "G1 NSTableView: Laden+Sortieren (Hintergrund) %.2f s · erstes Anzeigen %.3f s · 2000 Cursorschritte %.2f s (%.2f ms je Schritt) · 4 Sprünge %.3f s · Markierung neu zeichnen %.3f s · Sortierwechsel %.2f s, Neuaufbau %.3f s",
                     sek(ladenUndSortieren), erst, schritte, schritte / 2000 * 1000, sprung, marken, sek(sortierwechsel), neu))
        #expect(schritte / 2000 < 0.05, "ein Cursorschritt dauert über 50 ms")
        #expect(erst < 2 && sprung < 2 && marken < 1 && neu < 2)
    }

    /// Zum Vergleich: SwiftUI `LazyVStack` in einem `ScrollView` mit 100.000 Zeilen (nur Aufbau und Sprung ans Ende).
    @Test func swiftUILazyVStackZumVergleich() async throws {
        final class Merker { var letzteZeileErschienen = false; var ersteZeileErschienen = false }
        let merker = Merker()
        struct Liste: View {
            let n: Int; let merker: Merker; @State var ziel: Int? = nil
            var body: some View {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(0..<n, id: \.self) { i in
                                Text("Datei \(i).txt").frame(height: 22).onAppear {
                                    if i == 0 { merker.ersteZeileErschienen = true }
                                    if i == n - 1 { merker.letzteZeileErschienen = true }
                                }.id(i)
                            }
                        }
                    }
                    .task(id: ziel) { if let z = ziel { proxy.scrollTo(z, anchor: .bottom) } }
                    .onAppear { ziel = nil }
                    .onChange(of: merker.ersteZeileErschienen) { _, _ in }
                }
            }
        }
        let host = NSHostingView(rootView: Liste(n: Self.anzahl, merker: merker))
        host.frame = NSRect(x: 0, y: 0, width: 500, height: 600)
        let fenster = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
        fenster.contentView = host
        fenster.alphaValue = 0
        fenster.orderFrontRegardless()
        defer { fenster.close() }
        let t = ContinuousClock.now
        while !merker.ersteZeileErschienen && t.duration(to: .now) < .seconds(30) { try await Task.sleep(for: .milliseconds(10)) }
        let aufbau = t.duration(to: .now)
        host.rootView = Liste(n: Self.anzahl, merker: merker, ziel: Self.anzahl - 1)
        let t2 = ContinuousClock.now
        while !merker.letzteZeileErschienen && t2.duration(to: .now) < .seconds(30) { try await Task.sleep(for: .milliseconds(10)) }
        let sprung = t2.duration(to: .now)
        func sek(_ d: Duration) -> Double { Double(d.components.seconds) + Double(d.components.attoseconds) / 1e18 }
        print(String(format: "G1 LazyVStack (Vergleich, nur Text-Zeilen): erste Zeile nach %.2f s · Sprung ans Ende %.2f s (erreicht: %@)",
                     sek(aufbau), sek(sprung), merker.letzteZeileErschienen ? "ja" : "nein, Abbruch nach 30 s"))
        #expect(merker.ersteZeileErschienen)
    }
}
