import Testing
import Foundation
@testable import Ordnerwerk

/// Schritt 2: Markieren.
@Suite struct CommanderMarkierungTests {
    private func e(_ name: String, art: Commander.Art = .datei, groesse: Int64 = 10, inode: UInt64 = 0, bytes: [UInt8]? = nil) -> Commander.Eintrag {
        Commander.Eintrag(bytes: bytes ?? Commander.rohbytes(name), name: name, art: art, groesse: groesse, geaendertNs: 0,
                          inode: inode == 0 ? UInt64(name.utf8.reduce(7) { $0 &* 31 &+ UInt64($1) }) : inode,
                          geraet: 1, modus: 0o644, flags: 0)
    }

    @Test func musterStarUndFragezeichenOhneGrossKlein() {
        let m = Commander.Muster("*.JPG")
        #expect(m.passt("foto.jpg") && m.passt("FOTO.Jpg") && m.passt(".jpg"))
        #expect(!m.passt("foto.jpeg") && !m.passt("foto.jpg.bak"))
        #expect(Commander.Muster("IMG_????.jpg").passt("img_0001.JPG"))
        #expect(!Commander.Muster("IMG_????.jpg").passt("IMG_001.jpg"))
        #expect(Commander.Muster("*").passt("") && Commander.Muster("*").passt("egal"))
        #expect(Commander.Muster("a*b*c").passt("aXXbYYc") && !Commander.Muster("a*b*c").passt("aXXbYY"))
        #expect(Commander.Muster("*foto*").passt("Mein Foto 2"))
        #expect(Commander.Muster("").istLeer)
    }

    @Test func musterIgnoriertUnicodeFormUndEszett() {
        #expect(Commander.Muster("Äpfel*").passt("A\u{308}pfel.txt"))        // NFC-Muster, NFD-Name
        #expect(Commander.Muster("*straße*").passt("STRASSE.txt"))
    }

    @Test func musterMarkiertNurDateienNichtOrdner() {
        let alle = [e("a.jpg"), e("b.JPG"), e("c.png"), e("d.jpg", art: .ordner), e("e.jpg", art: .symlink)]
        var m = Commander.Markierung()
        m.nachMuster("*.jpg", markieren: true, in: alle)
        #expect(m.markierte(in: alle).map(\.name) == ["a.jpg", "b.JPG", "e.jpg"])
        m.nachMuster("b*", markieren: false, in: alle)
        #expect(m.markierte(in: alle).map(\.name) == ["a.jpg", "e.jpg"])
    }

    @Test func rohbytesSchluesselTrenntGrossKleinUndNormalisierung() {
        let a = e("a"), gross = e("A")
        let nfc = e("é", bytes: Array("\u{e9}".utf8)), nfd = e("é", bytes: Array("e\u{301}".utf8))
        var m = Commander.Markierung()
        m.umschalten(a)
        #expect(m.istMarkiert(a) && !m.istMarkiert(gross), "a und A sind verschiedene Dateien")
        m.umschalten(nfc)
        #expect(m.istMarkiert(nfc) && !m.istMarkiert(nfd), "NFC und NFD sind verschiedene Dateien")
        #expect(m.anzahlGesamt == 2)
    }

    @Test func alleUmkehrenUndSumme() {
        let alle = [e("a", groesse: 100), e("b", groesse: 200), e("c", art: .ordner, groesse: 0)]
        var m = Commander.Markierung()
        m.alle(alle)
        #expect(m.summe(in: alle) == (3, 300))
        m.umschalten(alle[0])
        m.umkehren(alle)
        #expect(m.markierte(in: alle).map(\.name) == ["a"])
        m.alleLoeschen()
        #expect(m.istLeer && m.summe(in: alle) == (0, 0))
    }

    @Test func unsichtbareMarkierungenEntfallenUndWirkenNicht() {
        let sichtbar = e("sichtbar"), versteckt = e(".versteckt")
        var m = Commander.Markierung()
        m.alle([sichtbar, versteckt])
        #expect(m.anzahlGesamt == 2)
        // „Versteckte“ aus: nur das Sichtbare bleibt in der Liste.
        m.bereinigen(sichtbar: [sichtbar])
        #expect(m.anzahlGesamt == 1)
        #expect(m.markierte(in: [sichtbar, versteckt]).map(\.name) == ["sichtbar"] , "auch bei erneutem Einschalten nicht wieder markiert")
        #expect(m.summe(in: [sichtbar]).anzahl == 1)
    }

    @Test func geaenderterInodeLaesstMarkierungFallen() {
        let alt = e("datei", inode: 100), ersetzt = e("datei", inode: 200)
        var m = Commander.Markierung()
        m.umschalten(alt)
        #expect(!m.istMarkiert(ersetzt))
        m.bereinigen(sichtbar: [ersetzt])
        #expect(m.istLeer)
    }

    @Test func markierungBleibtBeimNeusortierenDemNamenNach() {
        let alle = [e("b"), e("a"), e("c")]
        var m = Commander.Markierung()
        m.umschalten(alle[0])
        let anders = [alle[2], alle[0], alle[1]]      // andere Reihenfolge, gleiche Einträge
        m.bereinigen(sichtbar: anders)
        #expect(m.markierte(in: anders).map(\.name) == ["b"])
    }

    @Test func hochZeileIstKeinEintragUndNieMarkierbar() {
        #expect(Commander.Zeile.hoch.eintrag == nil)
    }
}

@MainActor @Suite struct CommanderPanelTests {
    private func panel(_ b: TestBaum, mounts: Set<String> = []) -> CommanderPanel {
        let u = CommanderSchutz.Umgebung(home: b.p("home"), datenordner: b.p("daten"), mountpunkte: mounts)
        return CommanderPanel(seite: .links, volumes: TestVolumes(mounts: mounts), umgebung: { u })
    }
    private func warte(_ p: CommanderPanel, bis: @escaping () -> Bool) async {
        for _ in 0..<400 { if bis() { return }; try? await Task.sleep(for: .milliseconds(10)) }
    }

    @Test func ladenSortiertZeigtHochUndCursor() async throws {
        let b = try TestBaum()
        try b.ordner("Ordner"); try b.datei("b.txt"); try b.datei("a.txt"); try b.datei(".versteckt")
        let p = panel(b)
        p.gehe(zu: b.pfad)
        await warte(p) { p.zustand == .fertig }
        #expect(p.pfad == b.pfad)
        #expect(p.hatHoch)
        #expect(p.zeilenAnzahl == 4)                  // „..“ + Ordner + a + b (versteckte aus)
        #expect(p.zeile(0) == .hoch)
        #expect(p.zeile(1)?.eintrag?.name == "Ordner")
        #expect(p.zeile(3)?.eintrag?.name == "b.txt")
        p.setzeVersteckte(true)
        await warte(p) { p.eintragsAnzahl == 4 }
        #expect(p.zeilenAnzahl == 5)
    }

    @Test func navigierenHochUndHistorie() async throws {
        let b = try TestBaum()
        try b.datei("a/b/x.txt")
        let p = panel(b)
        p.gehe(zu: b.p("a")); await warte(p) { p.pfad == b.p("a") && p.zustand == .fertig }
        p.betrete(zeile: 1)                              // „b“
        await warte(p) { p.pfad == b.p("a/b") && p.zustand == .fertig }
        #expect(p.pfad == b.p("a/b"))
        p.hoch()
        await warte(p) { p.pfad == b.p("a") && p.zustand == .fertig }
        #expect(p.pfad == b.p("a"))
        #expect(p.eintrag(zeile: p.cursor)?.name == "b", "Cursor steht auf dem Ordner, aus dem man kam")
        p.zurueck()
        await warte(p) { p.pfad == b.p("a/b") && p.zustand == .fertig }
        #expect(p.pfad == b.p("a/b"))
        p.vor()
        await warte(p) { p.pfad == b.p("a") && p.zustand == .fertig }
        #expect(p.pfad == b.p("a"))
    }

    @Test func symlinkOrdnerZeigtAufgeloestenPfad() async throws {
        let b = try TestBaum()
        try b.ordner("echt"); try b.datei("echt/x"); try b.link("link", auf: "echt")
        let p = panel(b)
        p.gehe(zu: b.pfad); await warte(p) { p.zustand == .fertig }
        let z = try #require(p.zeile(fuerName: Commander.rohbytes("link")))
        p.betrete(zeile: z)
        await warte(p) { p.pfad == b.p("echt") }
        #expect(p.pfad == b.p("echt"))
    }

    @Test func keinZugriffZeigtKarteStattListe() async throws {
        let b = try TestBaum()
        try b.ordner("zu"); chmod(b.p("zu"), 0)
        let p = panel(b)
        p.gehe(zu: b.p("zu"))
        await warte(p) { p.zustand == .keinZugriff }
        #expect(p.zustand == .keinZugriff && p.zugriffVerweigert)
        #expect(p.zeilenAnzahl == 1 && p.zeile(0) == .hoch)
    }

    @Test func fehlenderOrdnerBleibtImAlten() async throws {
        let b = try TestBaum()
        try b.ordner("da")
        let p = panel(b)
        p.gehe(zu: b.p("da")); await warte(p) { p.zustand == .fertig }
        p.gehe(zu: b.p("gibtsnicht"))
        await warte(p) { p.meldung != nil }
        #expect(p.meldung == .nichtGefunden)
        #expect(p.pfad == b.p("da"))
    }

    @Test func verschwundenerOrdnerGehtEineStufeHoch() async throws {
        let b = try TestBaum()
        try b.ordner("a/b")
        let p = panel(b)
        p.gehe(zu: b.p("a/b")); await warte(p) { p.pfad == b.p("a/b") && p.zustand == .fertig }
        try FileManager.default.removeItem(atPath: b.p("a/b"))
        p.neuLesen()
        await warte(p) { p.pfad == b.p("a") && p.zustand == .fertig }
        #expect(p.pfad == b.p("a"))
    }

    @Test func markierenSpaceBereichUndVersteckteNurSichtbares() async throws {
        let b = try TestBaum()
        for n in ["a", "b", "c", "d", ".h"] { try b.datei(n) }
        let p = panel(b)
        p.gehe(zu: b.pfad); await warte(p) { p.zustand == .fertig }
        p.cursor = 0
        #expect(p.umschaltenUndWeiter() == 1)          // „..“ ist nicht markierbar, Cursor wandert weiter
        #expect(p.cursor == 1, "Leertaste setzt den Cursor wirklich eine Zeile weiter")
        #expect(p.markAnzahl == 0)
        _ = p.umschaltenUndWeiter()
        #expect(p.markAnzahl == 1)
        #expect(p.cursor == 2)
        p.cursor = 4; _ = p.umschaltenUndWeiter()          // „d“ ist die letzte Zeile
        #expect(p.cursor == 4, "bleibt auf der letzten Zeile stehen")
        p.umschalten(zeile: 4)                             // zurück auf den Stand davor (nur „a“ markiert)
        #expect(p.markierte.map(\.name) == ["a"])
        p.cursor = 2; p.bereich(bis: 4)                // b…d
        #expect(p.markierte.map(\.name) == ["a", "b", "c", "d"])
        p.bereich(bis: 3)                              // schrumpft
        #expect(p.markierte.map(\.name) == ["a", "b", "c"])
        p.endeBereich()
        p.markiereAlle()
        #expect(p.markAnzahl == 4, "„..“ und Versteckte zählen nicht")
        // Versteckte an: markieren, dann wieder aus → die Markierung der Versteckten entfällt.
        p.setzeVersteckte(true); await warte(p) { p.eintragsAnzahl == 5 }
        p.nachMuster(".h", markieren: true)
        #expect(p.markAnzahl == 5)
        p.setzeVersteckte(false); await warte(p) { p.eintragsAnzahl == 4 }
        #expect(p.markAnzahl == 4)
        #expect(p.markierte.allSatisfy { !$0.name.hasPrefix(".") })
        p.setzeVersteckte(true); await warte(p) { p.eintragsAnzahl == 5 }
        #expect(p.markAnzahl == 4, "wieder eingeblendet, aber nicht wieder markiert")
    }

    /// Opus-Prüfung: Enter betritt ein Paket nicht (es ist ein Eintrag), ⌘↓ schon (3.4).
    @Test func enterBetrittKeinPaketBefehlPfeilSchon() async throws {
        let b = try TestBaum()
        try b.ordner("Demo.app/Contents")
        let p = panel(b)
        p.gehe(zu: b.pfad); await warte(p) { p.pfad == b.pfad && p.zustand == .fertig }
        #expect(p.eintrag(zeile: 1)?.name == "Demo.app")
        p.betrete(zeile: 1)
        try await Task.sleep(for: .milliseconds(100))
        #expect(p.pfad == b.pfad, "Enter bleibt im Ordner")
        p.betreteAuchPaket(zeile: 1)
        await warte(p) { p.pfad == b.p("Demo.app") && p.zustand == .fertig }
        #expect(p.pfad == b.p("Demo.app"))
        #expect(p.einstufung?.imPaket == true, "Inneres eines Pakets ist nur lesbar")
    }

    /// Opus-Prüfung: Ein überholtes Lesen wird abgebrochen und überschreibt den neuen Ort nicht.
    @Test func schnellerOrtswechselZeigtDenLetztenOrt() async throws {
        let b = try TestBaum()
        for i in 0..<3000 { try b.datei("gross/d\(i)") }
        try b.datei("klein/x")
        let p = panel(b)
        p.gehe(zu: b.p("gross"))
        p.gehe(zu: b.p("klein"))
        await warte(p) { p.pfad == b.p("klein") && p.zustand == .fertig }
        try await Task.sleep(for: .milliseconds(200))
        #expect(p.pfad == b.p("klein"))
        #expect(p.eintragsAnzahl == 1)
    }

    @Test func markierungUeberlebtNeulesenAberNichtOrtswechsel() async throws {
        let b = try TestBaum()
        try b.datei("a"); try b.datei("b"); try b.ordner("u")
        let p = panel(b)
        p.gehe(zu: b.pfad); await warte(p) { p.zustand == .fertig }
        p.markiereAlle()
        let n = p.markAnzahl
        try b.datei("c")
        p.neuLesen(); await warte(p) { p.eintragsAnzahl == 4 }
        #expect(p.markAnzahl == n)
        try FileManager.default.removeItem(atPath: b.p("a"))
        try b.datei("a", "neu")                            // andere Datei gleichen Namens (neuer Inode)
        p.neuLesen(); await warte(p) { p.eintragsAnzahl == 4 && p.zustand == .fertig }
        try await Task.sleep(for: .milliseconds(50))
        #expect(!p.markierte.contains { $0.name == "a" }, "ersetzte Datei (neuer Inode) ist nicht mehr markiert")
        p.gehe(zu: b.p("u")); await warte(p) { p.pfad == b.p("u") && p.zustand == .fertig }
        #expect(p.markAnzahl == 0)
    }

    @Test func sortierungWechselnBehaeltCursorUndMarkierung() async throws {
        let b = try TestBaum()
        try b.datei("a", "1"); try b.datei("b", "123456"); try b.datei("c", "12")
        let p = panel(b)
        p.gehe(zu: b.pfad); await warte(p) { p.zustand == .fertig }
        p.cursor = 2                                       // „b“
        p.umschalten(zeile: 2)
        p.sortiere(nach: .groesse)
        await warte(p) { p.eintrag(zeile: 1)?.name == "a" && p.sortierung.spalte == .groesse }
        await warte(p) { p.eintrag(zeile: p.cursor)?.name == "b" }
        #expect(p.eintrag(zeile: p.cursor)?.name == "b")
        #expect(p.markierte.map(\.name) == ["b"])
        p.sortiere(nach: .groesse)                         // nochmal: absteigend
        await warte(p) { !p.sortierung.aufsteigend }
        #expect(p.sortierung.aufsteigend == false)
    }
}
