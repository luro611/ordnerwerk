import Testing
import Foundation
import Darwin
import AppKit
@testable import Ordnerwerk

/// Schritt 8 (ENTWURF 10.13): Öffnen mit Rückfrage, Ordnergröße mit Abbruch, Tastenregeln (Enter-Wiederholung, Type-ahead,
/// Schnellsuche), ⌘Z nur Sitzung, Kürzel gegen Systemkürzel, Kontextmenü, F-Leiste. Alles auf temporären Ordnern.

@MainActor final class TestOeffner: CommanderOeffner {
    var geoeffnet: [String] = []
    var imFinder: [[String]] = []
    var kopiert: [String] = []
    var ergebnis = true
    func oeffne(_ pfad: String) -> Bool { geoeffnet.append(pfad); return ergebnis }
    func zeigeImFinder(_ pfade: [String]) { imFinder.append(pfade) }
    var terminal: [String] = []
    func oeffneTerminal(in ordner: String) { terminal.append(ordner) }
    func kopiere(text: String) { kopiert.append(text) }
}

// MARK: Einstufung (Programm/Skript), Info, Ordnergröße: reine Logik

@Suite struct CommanderAnsehenLogikTests {
    @Test func einstufungErkenntProgrammeUndSkripte() throws {
        let b = try TestBaum()
        try b.ordner("Foo.app/Contents")
        try b.datei("notiz.txt", "hallo")
        try b.datei("tool.sh", "echo")
        try b.datei("ohneendung", "#!/bin/sh\necho hi\n")
        try b.datei("binaer", "\u{cf}\u{fa}\u{ed}\u{fe}")                    // nur die Magic-Bytes zählen, hier als Text geschrieben
        let macho = b.p("echtmacho")
        try Data([0xcf, 0xfa, 0xed, 0xfe, 0, 0, 0, 0]).write(to: URL(fileURLWithPath: macho))
        try b.datei("ausfuehrbar.txt", "nur ein Dokument"); chmod(b.p("ausfuehrbar.txt"), 0o755)
        try b.ordner("Ordner")
        try b.datei("Ordner/x.txt")
        try b.link("zumProgramm", auf: b.p("Foo.app"))
        try b.link("zumOrdner", auf: b.p("Ordner"))
        try b.link("kaputt", auf: b.p("gibtEsNicht"))

        #expect(Commander.Oeffnen.einstufen(pfad: b.p("Foo.app")) == .programm)
        #expect(Commander.Oeffnen.einstufen(pfad: b.p("notiz.txt")) == .normal)
        #expect(Commander.Oeffnen.einstufen(pfad: b.p("tool.sh")) == .skript)
        #expect(Commander.Oeffnen.einstufen(pfad: b.p("ohneendung")) == .skript, "Shebang zählt als Skript")
        #expect(Commander.Oeffnen.einstufen(pfad: macho) == .programm, "Mach-O zählt als Programm")
        #expect(Commander.Oeffnen.einstufen(pfad: b.p("ausfuehrbar.txt")) == .normal, "ein x-Bit allein macht kein Programm")
        #expect(Commander.Oeffnen.einstufen(pfad: b.p("Ordner")) == .ordner)
        #expect(Commander.Oeffnen.einstufen(pfad: b.p("zumProgramm")) == .programm, "ein Link auf ein Programm ist ein Programm")
        #expect(Commander.Oeffnen.einstufen(pfad: b.p("zumOrdner")) == .ordner)
        #expect(Commander.Oeffnen.einstufen(pfad: b.p("kaputt")) == .nichtOeffenbar)
        #expect(Commander.Oeffnen.einstufen(pfad: b.p("fehlt")) == .nichtOeffenbar)
    }

    /// Opus-Prüfung 6–8: Eine ausführbare Datei ohne Endung und ohne „#!“ startet macOS im Terminal (die Shell führt sie aus).
    /// Sie darf nie ohne Rückfrage geöffnet werden. Ohne Ausführen-Bit bleibt sie ein gewöhnliches Dokument.
    @Test func ausfuehrbareDateiOhneEndungFragtVorDemOeffnen() throws {
        let b = try TestBaum()
        try b.datei("befehle", "echo hallo\n"); chmod(b.p("befehle"), 0o755)
        try b.datei("nurlesen", "echo hallo\n"); chmod(b.p("nurlesen"), 0o644)
        try b.link("zumBefehl", auf: b.p("befehle"))
        #expect(Commander.Oeffnen.einstufen(pfad: b.p("befehle")) == .skript)
        #expect(Commander.Oeffnen.einstufen(pfad: b.p("zumBefehl")) == .skript, "auch über einen Link")
        #expect(Commander.Oeffnen.einstufen(pfad: b.p("nurlesen")) == .normal)
    }

    @Test func infoLiestOhneLinksZuFolgen() throws {
        let b = try TestBaum()
        try b.datei("a.txt", "12345")
        chmod(b.p("a.txt"), 0o640)
        try b.link("l", auf: b.p("a.txt"))
        let i = try #require(Commander.Info.lese(pfad: b.p("a.txt")))
        #expect(i.art == .datei && i.groesse == 5 && i.name == "a.txt" && i.rechteText == "rw-r-----")
        let l = try #require(Commander.Info.lese(pfad: b.p("l")))
        #expect(l.art == .symlink && l.linkZiel == b.p("a.txt"))
        #expect(Commander.Info.lese(pfad: b.p("fehlt")) == nil)
        #expect(Commander.rechteText(0o755) == "rwxr-xr-x")
    }

    @Test func ordnergroesseZaehltOhneLinksZuFolgenUndOhneZuAendern() throws {
        let b = try TestBaum()
        try b.datei("a.txt", String(repeating: "a", count: 100))
        try b.datei("u/b.txt", String(repeating: "b", count: 50))
        try b.datei("u/v/c.txt", String(repeating: "c", count: 7))
        try b.ordner("leer")
        let aussen = try TestBaum()
        try aussen.datei("riesig.bin", String(repeating: "x", count: 100_000))
        try b.link("zumAussen", auf: aussen.p("riesig.bin"))
        try b.link("zumAussenOrdner", auf: aussen.pfad)
        let vorher = (try? FileManager.default.contentsOfDirectory(atPath: b.pfad).sorted()) ?? []

        let r = Commander.Groesse.berechne(b.pfad, abbruch: { false })
        #expect(r.dateien == 3 && r.bytes == 157, "Dateien \(r.dateien), Bytes \(r.bytes)")
        #expect(r.ordner == 4, "Wurzel, u, v, leer: \(r.ordner)")   // Wurzel zählt mit
        #expect(r.links == 2 && !r.abgebrochen && r.belegt >= r.bytes - 1)
        #expect((try? FileManager.default.contentsOfDirectory(atPath: b.pfad).sorted()) == vorher, "Berechnen darf nichts ändern")
    }

    @Test func ordnergroesseLaesstSichAbbrechen() throws {
        let b = try TestBaum()
        for i in 0..<200 { try b.datei("d\(i % 10)/f\(i).txt", "x") }
        nonisolated(unsafe) var aufrufe = 0
        let r = Commander.Groesse.berechne(b.pfad, abbruch: { aufrufe += 1; return aufrufe > 30 })
        #expect(r.abgebrochen && r.dateien < 200, "abgebrochen nach \(r.dateien) Dateien")
        let sofort = Commander.Groesse.berechne(b.pfad, abbruch: { true })
        #expect(sofort.abgebrochen && sofort.dateien == 0)
    }

    @Test func einzelneDateiHatGroesseOhneOrdner() throws {
        let b = try TestBaum()
        try b.datei("a.txt", "1234")
        let r = Commander.Groesse.berechne(b.p("a.txt"), abbruch: { false })
        #expect(r.dateien == 1 && r.bytes == 4 && r.ordner == 0)
    }
}

// MARK: Tasten: reine Entscheidung (10.9)

@Suite struct CommanderTastenTests {
    func deute(_ code: UInt16, _ mods: NSEvent.ModifierFlags = [], _ z: String = "", wiederholung: Bool = false, suche: Bool = false, zeile: Int = 3)
        -> CommanderTasten.Ergebnis {
        CommanderTasten.deute(keyCode: code, mods: mods, zeichen: z, zeile: zeile, wiederholung: wiederholung, sucheLaeuft: suche)
    }

    @Test func enterWiederholungTutNieEtwas() {
        #expect(deute(36, [], "\r") == .befehl(.betreten(zeile: 3), beendetSuche: true))
        #expect(deute(36, [], "\r", wiederholung: true) == .ignorieren, "gehaltenes Enter")
        #expect(deute(76, [], "\r", wiederholung: true) == .ignorieren, "gehaltenes Enter am Ziffernblock")
    }

    @Test func gehalteneFunktionstastenLoesenNichtsAus() {
        for code in [CommanderTasten.Code.f2, CommanderTasten.Code.f3, CommanderTasten.Code.f4, CommanderTasten.Code.f5, CommanderTasten.Code.f6,
                     CommanderTasten.Code.f7, CommanderTasten.Code.f8, CommanderTasten.Code.f9, CommanderTasten.Code.f10] {
            #expect(deute(code) != .ignorieren, "erste Betätigung von \(code)")
            #expect(deute(code, wiederholung: true) == .ignorieren, "Wiederholung von \(code)")
        }
    }

    @Test func funktionstastenZuBefehlen() {
        #expect(deute(99) == .befehl(.ansehen, beendetSuche: true))
        #expect(deute(118) == .befehl(.oeffnen, beendetSuche: true))
        #expect(deute(96) == .befehl(.kopieren, beendetSuche: true))
        #expect(deute(97) == .befehl(.verschieben, beendetSuche: true))
        #expect(deute(97, .shift) == .befehl(.umbenennen, beendetSuche: true))
        #expect(deute(120) == .befehl(.umbenennen, beendetSuche: true))
        #expect(deute(100) == .befehl(.papierkorb, beendetSuche: true))
        #expect(deute(109) == .befehl(.rueckgaengig, beendetSuche: true))
        // Mit ⌘ ist F8 keine Papierkorb-Taste des Commanders (kein versehentlicher Befehl).
        #expect(deute(100, .command) == .system(sucheZeichen: false))
    }

    @Test func schnellsucheNimmtLeerzeichenPlusMinusUndStern() {
        // Ohne Suche sind es Befehle …
        #expect(deute(49, [], " ") == .befehl(.markierenUndWeiter, beendetSuche: false))
        #expect(deute(24, [], "+") == .befehl(.musterMarkieren, beendetSuche: false))
        #expect(deute(27, [], "-") == .befehl(.musterAufheben, beendetSuche: false))
        #expect(deute(28, .shift, "*") == .befehl(.umkehren, beendetSuche: false), "deutsches Layout: * ist ⇧+")
        #expect(deute(51) == .befehl(.hoch, beendetSuche: false))
        // … in einer laufenden Schnellsuche („Mein Foto“, „A-B“, „a+b“) sind es Zeichen der Suche.
        for z in [" ", "+", "-", "*"] {
            #expect(deute(0, [], z, suche: true) == .system(sucheZeichen: true), "\(z) in der Suche")
        }
        #expect(deute(51, suche: true) == .system(sucheZeichen: false), "Rück geht in der Suche nicht nach oben")
        #expect(deute(53, suche: true) == .beendeSuche)
        // Buchstaben lösen nie eine Aktion aus.
        #expect(deute(0, [], "d") == .system(sucheZeichen: true))
        #expect(deute(0, [], "é") == .system(sucheZeichen: true), "Tottasten und Eingabemethoden gehen ans System")
        // Pfeil- und Funktionszeichen des Systems zählen nicht als Suchzeichen.
        #expect(deute(0, [], "\u{f728}") == .system(sucheZeichen: false))
    }

    @Test func blattVerschluckGehalteneBestaetigungstasten() {
        for code: UInt16 in [36, 76, 49] {
            #expect(CommanderTasten.blattVerschluckt(keyCode: code, wiederholung: true))
            #expect(!CommanderTasten.blattVerschluckt(keyCode: code, wiederholung: false))
        }
        #expect(!CommanderTasten.blattVerschluckt(keyCode: 53, wiederholung: true), "Esc darf immer")
    }
}

// MARK: Kürzel gegen Systemkürzel (10.9)

@Suite struct CommanderKuerzelTests {
    private func schluessel(_ code: UInt16, _ m: NSEvent.ModifierFlags) -> String {
        "\(code)-\(m.intersection([.command, .option, .control, .shift]).rawValue)"
    }

    @Test func keinKuerzelKollidiertMitEinemSystemkuerzel() {
        let system = Set(CommanderKuerzel.systemKuerzel.map { schluessel($0.keyCode, $0.mods) })
        for k in CommanderKuerzel.tabelle {
            #expect(!system.contains(schluessel(k.keyCode, k.mods)), "\(k.name) kollidiert mit einem Systemkürzel")
        }
        for k in CommanderKuerzel.menue {
            #expect(!system.contains(schluessel(k.keyCode, k.mods)), "\(k.name) kollidiert mit einem Systemkürzel")
        }
    }

    @Test func keinKuerzelIstDoppeltBelegt() {
        var gesehen: [String: String] = [:]
        let alle = CommanderKuerzel.tabelle.map { ($0.name, $0.keyCode, $0.mods) } + CommanderKuerzel.menue.map { ($0.name, $0.keyCode, $0.mods) }
        for (name, code, m) in alle {
            let s = schluessel(code, m)
            #expect(gesehen[s] == nil, "\(name) und \(gesehen[s] ?? "") teilen sich eine Taste")
            gesehen[s] = name
        }
    }

    @Test func sortierenLiegtAufOptionBefehlNichtAufControl() {
        let sort = CommanderKuerzel.tabelle.filter { $0.name.hasPrefix("⌥⌘") }
        #expect(sort.count == 4)
        #expect(sort.allSatisfy { $0.mods == [.command, .option] })
        #expect(!CommanderKuerzel.tabelle.contains { $0.mods.contains(.control) }, "⌃-Kürzel sind Systemkürzel (Spaces)")
    }

    @Test func rueckgaengigIstBefehlZUndNurDort() {
        let z = CommanderKuerzel.finde(keyCode: 6, mods: .command, zeichenOhneMods: "z")
        #expect(z?.befehl(0) == .rueckgaengig)
        #expect(CommanderKuerzel.finde(keyCode: 6, mods: [.command, .shift], zeichenOhneMods: "z") == nil, "⇧⌘Z ist Wiederholen, nicht unseres")
        #expect(CommanderKuerzel.finde(keyCode: 6, mods: [], zeichenOhneMods: "z") == nil)
        #expect(CommanderKuerzel.finde(keyCode: 16, mods: .command, zeichenOhneMods: "y")?.befehl(0) == .ansehen)
        #expect(CommanderKuerzel.finde(keyCode: 125, mods: .command, zeichenOhneMods: nil)?.befehl(7) == .betretenAuchPaket(zeile: 7))
    }
}

// MARK: Kontextmenü und F-Leiste

@Suite struct CommanderMenueTests {
    private func eintrag(_ name: String, art: Commander.Art = .datei, paket: Bool = false) -> Commander.Zeile {
        .eintrag(Commander.Eintrag(bytes: Commander.rohbytes(name), name: name, art: art, groesse: 1, geaendertNs: 1, inode: 1, geraet: 1,
                                   modus: 0o644, flags: 0, istPaket: paket))
    }

    @Test func kontextmenueNennenDieErwartetenBefehle() {
        let p = CommanderKontextmenue.punkte(zeile: eintrag("a.txt"), imPapierkorb: false, hatAnderesPanel: true, nurLesen: false)
        let b = p.compactMap(\.befehl)
        #expect(b == [.oeffnen, .ansehen, .betrachter, .kopieren, .verschieben, .umbenennen, .papierkorb, .komprimieren, .imFinder, .pfadKopieren, .pruefsummen, .terminalHier, .info])
        #expect(p.filter(\.aktiv).count == p.count)
        #expect(p.filter(\.istTrenner).count == 2)
        // Ordner: kein Ansehen (Quick Look), Info zeigt die Größe.
        let o = CommanderKontextmenue.punkte(zeile: eintrag("Ordner", art: .ordner), imPapierkorb: false, hatAnderesPanel: true, nurLesen: false)
        #expect(!o.compactMap(\.befehl).contains(.ansehen) && o.compactMap(\.befehl).contains(.info))
    }

    @Test func kontextmenueFuerPunktPunktIstLeer() {
        #expect(CommanderKontextmenue.punkte(zeile: .hoch, imPapierkorb: false, hatAnderesPanel: true, nurLesen: false).isEmpty)
        #expect(CommanderKontextmenue.punkte(zeile: nil, imPapierkorb: false, hatAnderesPanel: true, nurLesen: false).isEmpty)
    }

    @Test func kontextmenueSperrtSchreibendesImPapierkorbUndAufNurLeseOrten() {
        let pk = CommanderKontextmenue.punkte(zeile: eintrag("a.txt"), imPapierkorb: true, hatAnderesPanel: true, nurLesen: false)
        #expect(!pk.compactMap(\.befehl).contains(.papierkorb), "F8 im Papierkorb gibt es nicht")
        #expect(pk.first { $0.befehl == .verschieben }?.aktiv == false)
        #expect(pk.first { $0.befehl == .umbenennen }?.aktiv == false)
        #expect(pk.first { $0.befehl == .kopieren }?.aktiv == true, "Herausholen (Kopieren) bleibt erlaubt")
        let ro = CommanderKontextmenue.punkte(zeile: eintrag("a.txt"), imPapierkorb: false, hatAnderesPanel: true, nurLesen: true)
        for b in [CommanderBefehl.verschieben, .umbenennen, .papierkorb] { #expect(ro.first { $0.befehl == b }?.aktiv == false, "\(b)") }
        #expect(ro.first { $0.befehl == .kopieren }?.aktiv == true && ro.first { $0.befehl == .info }?.aktiv == true)
        let ohne = CommanderKontextmenue.punkte(zeile: eintrag("a.txt"), imPapierkorb: false, hatAnderesPanel: false, nurLesen: false)
        #expect(ohne.first { $0.befehl == .kopieren }?.aktiv == false)
    }

    @Test func fLeisteHatNeunZellenMitEindeutigenTastenUndBefehlen() {
        let z = CommanderFTaste.allCases
        #expect(z.map(\.taste) == ["F2", "F3", "F4", "F5", "F6", "F7", "F8", "F9", "F10"])
        #expect(Set(z.map(\.taste)).count == z.count)
        #expect(z.map(\.befehl) == [.umbenennen, .ansehen, .oeffnen, .kopieren, .verschieben, .ordnerAnlegen, .papierkorb, .vergleichen, .rueckgaengig])
    }

    // Layout im Mindestmaß (1020 × 620): Inhaltsbreite 789 pt, neun Zellen à ~87 pt, davon die Taste (~22 pt) und Ränder.
    private static let sprachen = ["de", "en", "fr", "es", "it"]
    private func katalog() throws -> [String: Any] {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../Resources/Localizable.xcstrings").standardized
        return (try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any])["strings"] as! [String: Any]
    }
    private func text(_ k: [String: Any], _ schluessel: String, _ sprache: String) -> String? {
        let l = (k[schluessel] as? [String: Any])?["localizations"] as? [String: Any]
        return ((l?[sprache] as? [String: Any])?["stringUnit"] as? [String: Any])?["value"] as? String
    }

    @Test func fLeistenBeschriftungenPassenInDenMindestplatzInAllenSprachen() throws {
        let k = try katalog()
        let schrift = NSFont.systemFont(ofSize: 13, weight: .medium)
        let zelle = (1020.0 - 230 - 8) / 9            // Haarlinien abgezogen
        let frei = zelle - 8                 // Ränder; die Taste steht über der Beschriftung
        for t in CommanderFTaste.allCases {
            for s in Self.sprachen {
                let w = try #require(text(k, t.kurz, s), "\(t.kurz) fehlt in \(s)")
                #expect(w.count <= 11, "\(t.kurz) \(s): \(w.count) Zeichen")
                let breite = (w as NSString).size(withAttributes: [.font: schrift]).width
                // Die Zelle darf bis auf 75 % verkleinern (`minimumScaleFactor`).
                #expect(breite * 0.75 <= frei, "\(t.kurz) \(s) „\(w)“: \(breite) pt, frei \(frei) pt")
            }
        }
    }

    @Test func blaetterPassenInsMindestmassHoehe() throws {
        // Die Blätter haben feste Breite (520/600 pt) und scrollen oder kürzen; sie sind schmaler als das Mindestfenster (1020 pt).
        // Die längsten Texte der neuen Blätter dürfen nicht mehr als drei Zeilen brauchen (lineLimit/fixedSize im Blatt).
        let k = try katalog()
        let schrift = NSFont.systemFont(ofSize: 13)
        for schluessel in ["cmd.open.prog.text", "cmd.open.skript.text"] {
            for s in Self.sprachen {
                let w = try #require(text(k, schluessel, s))
                let r = (w as NSString).boundingRect(with: NSSize(width: 520 - 48, height: 1000), options: .usesLineFragmentOrigin,
                                                     attributes: [.font: schrift])
                #expect(r.height <= 13 * 1.4 * 4, "\(schluessel) \(s): \(r.height) pt")
            }
        }
    }
}

// MARK: Steuerung: Öffnen mit Rückfrage, Info, ⌘Z nur Sitzung, Type-ahead

@MainActor @Suite struct CommanderAnsehenSteuerungTests {
    func steuerung(_ w: SWelt, _ o: TestOeffner) -> CommanderSteuerung {
        let d = UserDefaults(suiteName: "cmd-test-\(UUID().uuidString)")!
        return CommanderSteuerung(defaults: d, volumes: w.vol, umgebung: { w.umgebung }, dateisystem: w.ds, journalOrdner: w.journal, oeffner: o)
    }
    func warte(_ bedingung: () -> Bool, _ sek: Double = 8) async throws {
        let ende = Date().addingTimeInterval(sek)
        while !bedingung(), Date() < ende { try await Task.sleep(for: .milliseconds(20)) }
    }
    func bereit(_ s: CommanderSteuerung, _ w: SWelt) async throws {
        s.links.gehe(zu: w.src); s.rechts.gehe(zu: w.dst)
        try await warte { s.links.zustand == .fertig && s.rechts.zustand == .fertig && s.links.pfad == w.src && s.rechts.pfad == w.dst }
        s.aktiviere(.links)
    }
    func setzeCursor(_ s: CommanderSteuerung, _ name: String) throws {
        s.links.cursor = try #require(s.links.zeile(fuerName: Commander.rohbytes(name)), "\(name) nicht in der Liste")
    }

    @Test func komprimierenGibtAuswahlWeiter() async throws {
        let w = try SWelt(); try w.datei("src/notiz.txt", "x"); try w.datei("src/unter/y.txt", "y")
        let s = steuerung(w, TestOeffner())
        var erhalten: [[String]] = []
        var frei = true
        s.anKomprimieren = { urls in erhalten.append(urls.map(\.path)); return frei }
        try await bereit(s, w)
        // Ohne Markierung der Eintrag unter dem Cursor, mit Markierung die markierten; „..“ nie.
        try setzeCursor(s, "unter")
        #expect(s.kannKomprimieren)
        s.fuehreAus(.komprimieren, in: .links)
        s.links.markiereAlle()
        s.komprimierenOeffnen()
        s.links.keineMarkierung(); s.links.cursor = 0
        #expect(!s.kannKomprimieren)
        s.komprimierenOeffnen()
        #expect(erhalten.count == 2 && erhalten[0] == [w.b.p("src/unter")])
        #expect(Set(erhalten[1]) == [w.b.p("src/notiz.txt"), w.b.p("src/unter")])
        #expect(s.hinweisText == nil)
        frei = false; try setzeCursor(s, "unter"); s.komprimierenOeffnen()
        #expect(s.hinweisText != nil)
        // Solange etwas läuft, wird nichts übergeben (der Seitenwechsel nähme den Vorgang mit).
        frei = true; s.hinweisText = nil
        for setze in [{ s.rueckgaengigLaeuft = true }, { s.vergleichLaeuft = true }] {
            setze()
            #expect(!s.kannKomprimieren)
            s.komprimierenOeffnen()
            s.rueckgaengigLaeuft = false; s.vergleichLaeuft = false
        }
        #expect(erhalten.count == 3 && s.hinweisText != nil)
    }

    @Test func komprimierenUebernimmtAuswahlFrisch() throws {
        let t = try TempOrdner(); try t.ordner("fotos"); try t.ordner("ziel")
        let k = KomprimierenSteuerung(speicher: .init(ordner: t.url.appendingPathComponent("p")),
                                      sperreOrdner: t.url.appendingPathComponent("s"))
        k.waehleZiel(t.url.appendingPathComponent("ziel")); k.archivName = "Alt"; k.passwort = "x"
        #expect(!k.uebernehmen([]))
        #expect(k.uebernehmen([t.url.appendingPathComponent("fotos")]))
        #expect(k.zielBasis == nil && k.archivName.isEmpty && k.passwort.isEmpty && k.quellen.map(\.lastPathComponent) == ["fotos"])
    }

    @Test func normaleDateiOeffnetOhneRueckfrage() async throws {
        let w = try SWelt(); try w.datei("src/notiz.txt", "x")
        let o = TestOeffner(); let s = steuerung(w, o)
        try await bereit(s, w); try setzeCursor(s, "notiz.txt")
        s.oeffnen()
        #expect(o.geoeffnet == [w.b.p("src/notiz.txt")] && s.oeffnenFrage == nil)
    }

    @Test func enterAufDateiOeffnetUndAufOrdnerBetritt() async throws {
        let w = try SWelt(); try w.datei("src/notiz.txt", "x"); try w.datei("src/unter/y.txt", "y")
        let o = TestOeffner(); let s = steuerung(w, o)
        try await bereit(s, w)
        try setzeCursor(s, "notiz.txt")
        s.fuehreAus(.betreten(zeile: s.links.cursor), in: .links)
        #expect(o.geoeffnet == [w.b.p("src/notiz.txt")])
        try setzeCursor(s, "unter")
        s.fuehreAus(.betreten(zeile: s.links.cursor), in: .links)
        try await warte { s.links.pfad == w.b.p("src/unter") && s.links.zustand == .fertig }
        #expect(s.links.pfad == w.b.p("src/unter") && o.geoeffnet.count == 1)
    }

    @Test func programmUndSkriptFragenVorherUndStartenErstNachFreigabe() async throws {
        let w = try SWelt(); try w.datei("src/tool.sh", "echo"); try w.b.ordner("src/Foo.app/Contents")
        let o = TestOeffner(); let s = steuerung(w, o)
        try await bereit(s, w)
        try setzeCursor(s, "tool.sh")
        s.oeffnen()
        let f = try #require(s.oeffnenFrage)
        #expect(f.art == .skript && o.geoeffnet.isEmpty, "vor der Antwort wird nichts geöffnet")
        s.oeffnenBestaetigen()                                           // Type-ahead „F4, Enter“: zu früh
        #expect(s.oeffnenFrage != nil && o.geoeffnet.isEmpty, "bestätigt nie sofort")
        try await warte { f.freigegeben }
        s.oeffnenAbbrechen()
        #expect(s.oeffnenFrage == nil && o.geoeffnet.isEmpty, "Abbrechen öffnet nie")

        s.oeffnen()
        let g = try #require(s.oeffnenFrage)
        try await warte { g.freigegeben }
        s.oeffnenBestaetigen()
        #expect(o.geoeffnet == [w.b.p("src/tool.sh")] && s.oeffnenFrage == nil)

        try setzeCursor(s, "Foo.app")
        s.fuehreAus(.betreten(zeile: s.links.cursor), in: .links)     // Enter auf ein Programm: dieselbe Rückfrage
        #expect(s.oeffnenFrage?.art == .programm && o.geoeffnet.count == 1)
    }

    @Test func kaputterLinkWirdNichtGeoeffnetSondernGemeldet() async throws {
        let w = try SWelt(); try w.b.link("src/kaputt", auf: w.b.p("gibtEsNicht"))
        let o = TestOeffner(); let s = steuerung(w, o)
        try await bereit(s, w); try setzeCursor(s, "kaputt")
        s.oeffnen()
        #expect(o.geoeffnet.isEmpty && s.oeffnenFrage == nil && s.hinweisText == tr("cmd.open.nicht"))
    }

    @Test func nichtsOeffnetSichBeiOffenemBlatt() async throws {
        let w = try SWelt(); try w.datei("src/notiz.txt", "x")
        let o = TestOeffner(); let s = steuerung(w, o)
        try await bereit(s, w); try setzeCursor(s, "notiz.txt")
        s.links.markiereAlle()
        s.papierkorbVorbereiten()
        #expect(s.anfrage != nil)
        s.oeffnen(); s.ansehen(); s.infoOeffnen()
        #expect(o.geoeffnet.isEmpty && s.info == nil && s.oeffnenFrage == nil, "während eines Blatts öffnet F3/F4 nichts")
    }

    @Test func f8BestaetigtNieSofortAuchNichtMitTypeAhead() async throws {
        let w = try SWelt(); try w.datei("src/a.txt", "A")
        let o = TestOeffner(); let s = steuerung(w, o)
        try await bereit(s, w); s.links.markiereAlle()
        s.papierkorbVorbereiten()
        let a = try #require(s.anfrage)
        try await warte { !a.plant }
        s.bestaetigen()                                                  // „F8, Enter“ sofort hintereinander
        #expect(s.anfrage != nil && !s.lauf.aktiv && w.gibtEs(w.b.p("src/a.txt")), "es wurde vor Ablauf der 400 ms bestätigt")
        try await warte { a.freigegeben }
        s.bestaetigen()
        try await warte { s.bericht != nil }
        #expect(!w.gibtEs(w.b.p("src/a.txt")) && w.inhaltErhalten().isEmpty)
    }

    @Test func ordnerSchnellansichtZeigtInfoMitGroesseUndLaesstSichAbbrechen() async throws {
        let w = try SWelt(); try w.datei("src/unter/a.txt", "12345"); try w.datei("src/unter/v/b.txt", "123")
        let o = TestOeffner(); let s = steuerung(w, o)
        try await bereit(s, w); try setzeCursor(s, "unter")
        s.ansehen()                                                      // F3 auf Ordner: Info, Größe läuft los
        let i = try #require(s.info)
        try await warte { !i.rechnet && i.groesse != nil }
        #expect(i.groesse?.dateien == 2 && i.groesse?.bytes == 8 && i.groesse?.abgebrochen == false)
        #expect(s.schnellblickZaehler == 0, "Ordner gehen nicht in die Schnellansicht")
        // Abbrechen und Schließen setzen das Abbruchzeichen.
        let zeichen = i.abbruch
        s.groesseAbbrechen()
        #expect(zeichen.gesetzt)
        s.infoSchliessen()
        #expect(s.info == nil)
    }

    @Test func betrachterZeigtDieDateiUnterDemCursorUndFolgtIhm() async throws {
        let w = try SWelt(); try w.datei("src/a.txt", "A"); try w.datei("src/b.png", "B")
        let s = steuerung(w, TestOeffner())
        try await bereit(s, w); try setzeCursor(s, "a.txt")
        let m = BetrachterModell(vorgaben: UserDefaults(suiteName: "btr-\(UUID())")!)
        m.oeffnen(s)
        #expect(m.folgtCommander && m.gross && m.aktuell?.path == w.b.p("src/a.txt") && m.ordner?.path == w.b.p("src"))
        #expect(m.position! == (1, 2))
        let vorher = m.kennung
        try setzeCursor(s, "b.png")
        #expect(m.kennung != vorher)
        m.uebernehmen()
        #expect(m.aktuell?.path == w.b.p("src/b.png"))
        m.schliesseGross()
        try setzeCursor(s, "a.txt")
        m.uebernehmen()
        #expect(!m.folgtCommander && m.aktuell?.path == w.b.p("src/b.png"), "nach Esc folgt er nicht mehr")
    }

    @Test func betrachterFolgtAuchWennDerCursorZuerstAufEinemOrdnerSteht() async throws {
        let w = try SWelt(); try w.ordner("src/unter"); try w.datei("src/b.png", "B")
        let s = steuerung(w, TestOeffner())
        try await bereit(s, w); try setzeCursor(s, "unter")
        let m = BetrachterModell(vorgaben: UserDefaults(suiteName: "btr-\(UUID())")!)
        m.oeffnen(s)
        #expect(m.folgtCommander && !m.gross)
        try setzeCursor(s, "b.png")
        m.uebernehmen()
        #expect(m.gross && m.aktuell?.path == w.b.p("src/b.png"))
    }

    @Test func betrachterFolgtWeiterWennDerGemerkteOrdnerErstSpaeterKommt() async throws {
        let w = try SWelt(); try w.ordner("src/unter"); try w.datei("src/b.png", "B")
        let s = steuerung(w, TestOeffner())
        try await bereit(s, w); try setzeCursor(s, "unter")
        let v = UserDefaults(suiteName: "btr-\(UUID())")!
        v.set(w.b.p("src"), forKey: BetrachterModell.merkSchluessel)
        let m = BetrachterModell(vorgaben: v)
        m.oeffnen(s)
        for _ in 0..<500 where m.ordner == nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(m.ordner != nil && m.folgtCommander)
    }

    @Test func dateiSchnellansichtSchaltetNurDenZaehlerUndVerandertNichts() async throws {
        let w = try SWelt(); try w.datei("src/a.txt", "A")
        let o = TestOeffner(); let s = steuerung(w, o)
        try await bereit(s, w); try setzeCursor(s, "a.txt")
        s.ansehen()
        #expect(s.schnellblickZaehler == 1 && s.info == nil && o.geoeffnet.isEmpty)
        #expect(s.schnellblickURL()?.path == w.b.p("src/a.txt"))
        #expect(w.lies(w.b.p("src/a.txt")) == "A")
    }

    @Test func imFinderZeigenUndPfadKopierenWirkenAufDieMarkierung() async throws {
        let w = try SWelt(); try w.datei("src/a.txt", "A"); try w.datei("src/b.txt", "B")
        let o = TestOeffner(); let s = steuerung(w, o)
        try await bereit(s, w); s.links.markiereAlle()
        s.fuehreAus(.pfadKopieren, in: .links)
        #expect(Set((o.kopiert.first ?? "").split(separator: "\n").map(String.init)) == [w.b.p("src/a.txt"), w.b.p("src/b.txt")])
        s.fuehreAus(.imFinder, in: .links)
        #expect(Set(o.imFinder.first ?? []) == [w.b.p("src/a.txt"), w.b.p("src/b.txt")])
    }

    @Test func terminalHierOeffnetOrdnerUnterCursorSonstPanelOrdner() async throws {
        let w = try SWelt(); try w.datei("src/a.txt", "A"); try w.datei("src/unter/b.txt", "B")
        let o = TestOeffner(); let s = steuerung(w, o)
        try await bereit(s, w)
        try setzeCursor(s, "unter")
        s.fuehreAus(.terminalHier, in: .links)
        try setzeCursor(s, "a.txt")
        s.fuehreAus(.terminalHier, in: .links)
        #expect(o.terminal == [w.b.p("src/unter"), w.b.p("src")])
        #expect(w.lies(w.b.p("src/a.txt")) == "A")
    }

    @Test func rechtsklickAufUnmarkierteZeileHebtFremdeMarkierungAuf() async throws {
        let w = try SWelt(); try w.datei("src/a.txt", "A"); try w.datei("src/b.txt", "B")
        let o = TestOeffner(); let s = steuerung(w, o)
        try await bereit(s, w)
        s.links.cursor = try #require(s.links.zeile(fuerName: Commander.rohbytes("a.txt")))
        s.links.umschalten(zeile: s.links.cursor)                        // a.txt markiert
        #expect(s.links.markAnzahl == 1)
        let zb = try #require(s.links.zeile(fuerName: Commander.rohbytes("b.txt")))
        s.vorKontextmenue(seite: .links, zeile: zb)
        #expect(s.links.markAnzahl == 0 && s.links.cursor == zb, "das Menü gilt nur für die angeklickte Zeile")
        // Auf eine markierte Zeile geklickt: die Markierung bleibt.
        s.links.umschalten(zeile: zb)
        s.vorKontextmenue(seite: .links, zeile: zb)
        #expect(s.links.markAnzahl == 1)
        let p = s.kontextPunkte(seite: .links, zeile: zb)
        #expect(p.compactMap(\.befehl).contains(.papierkorb))
    }

    @Test func fLeisteGrautAusWasNichtGeht() async throws {
        let w = try SWelt(); try w.datei("src/a.txt", "A")
        let o = TestOeffner(); let s = steuerung(w, o)
        try await bereit(s, w); try setzeCursor(s, "a.txt")
        for t in [CommanderFTaste.f2, .f3, .f4, .f5, .f6, .f7, .f8, .f9] { #expect(s.istMoeglich(t), "\(t.taste)") }
        #expect(!s.istMoeglich(.f10), "nichts zum Rückgängigmachen")
        s.links.markiereAlle(); s.papierkorbVorbereiten()
        for t in CommanderFTaste.allCases { #expect(!s.istMoeglich(t), "\(t.taste) bei offenem Blatt") }
    }

    @Test func rueckgaengigGiltNurFuerAktionenDieserSitzung() async throws {
        let w = try SWelt(); try w.datei("src/a.txt", "A")
        let o = TestOeffner()
        // Sitzung 1 kopiert.
        let s1 = steuerung(w, o)
        try await bereit(s1, w); s1.links.markiereAlle(); s1.kopierenVorbereiten()
        let a = try #require(s1.anfrage)
        try await warte { !a.plant && a.freigegeben }
        s1.bestaetigen()
        try await warte { s1.bericht != nil }
        #expect(w.lies(w.b.p("dst/a.txt")) == "A" && s1.letzteAktion != nil)
        // Sitzung 2 (nach einem App-Neustart) kennt die Aktion nur im Verlauf: ⌘Z/F10 tut nichts.
        let s2 = steuerung(w, o)
        try await bereit(s2, w)
        #expect(s2.letzteAktion == nil && !s2.istMoeglich(.f10))
        s2.fuehreAus(CommanderKuerzel.finde(keyCode: 6, mods: .command, zeichenOhneMods: "z")!.befehl(0), in: .links)
        #expect(s2.hinweisText == tr("cmd.undo.keine"))
        #expect(w.lies(w.b.p("dst/a.txt")) == "A", "⌘Z in einer neuen Sitzung nimmt nichts zurück")
    }
}

// MARK: Papierkorb: gemerkter Ort bei anderem Laufwerksnamen (Opus-Befund f)

@Suite struct CommanderPapierkorbOrtTests {
    @Test func gemerkterOrtMitAltemLaufwerksnamenFindetDieDateiImHeutigenPapierkorb() throws {
        let w = try SWelt()
        try w.datei("trash/a.txt", "xx"); try w.datei("trash/a 2.txt", "xx")
        // Beide Dateien gleich groß und gleich alt: ohne gemerkten Ort ist ohne dauerhafte IDs nichts eindeutig.
        var t = timeval(tv_sec: 1_700_000_000, tv_usec: 0)
        var tv = [t, t]
        for n in ["a.txt", "a 2.txt"] { utimes(w.b.p("trash/" + n), &tv) }
        t = timeval()
        let k = try #require(try w.ds.kennung(Commander.Pfad(w.b.p("trash/a.txt"))))
        let alt = Commander.Pfad("/Volumes/ALT/.Trashes/501/a.txt")
        let ohne = CommanderPapierkorb.suchen(kennung: k, name: Commander.rohbytes("a.txt"), gemerkt: nil,
                                             aufVolume: Commander.Pfad(w.b.p("dst")), dauerhafteIDs: false, fs: w.ds)
        #expect(ohne == .nichtEindeutig)
        let mit = CommanderPapierkorb.suchen(kennung: k, name: Commander.rohbytes("a.txt"), gemerkt: alt,
                                            aufVolume: Commander.Pfad(w.b.p("dst")), dauerhafteIDs: false, fs: w.ds)
        #expect(mit == .gefunden(Commander.Pfad(w.b.p("trash/a.txt"))))
        // Eine andere Datei gleichen Namens (andere Größe) wird nicht für die gesuchte gehalten.
        try w.datei("trash/b.txt", "länger als zwei")
        let kb = try #require(try w.ds.kennung(Commander.Pfad(w.b.p("trash/b.txt"))))
        var falsch = kb; falsch.groesse = 99
        let nein = CommanderPapierkorb.suchen(kennung: falsch, name: Commander.rohbytes("b.txt"),
                                              gemerkt: Commander.Pfad("/Volumes/ALT/.Trashes/501/b.txt"),
                                              aufVolume: Commander.Pfad(w.b.p("dst")), dauerhafteIDs: false, fs: w.ds)
        #expect(nein == .nichtGefunden)
    }
}
