import Testing
import Foundation
import Darwin
@testable import Ordnerwerk

/// Block 5c: Tests, die 5b offen ließ (Entwurf 18): Änderung ohne Größen-/Zeitänderung, fremder Besitzer, `fchmod`-Fehler,
/// Attribute nach dem Austausch, ACL der Sicherung erst nach dem Austausch, Begleitdatei mit echtem ExifTool.
@Suite("Metadaten: 5b-Nachholer")
struct MetadatenNachholTests {

    @Test("M-8: Inhaltsänderung ohne Größen- oder Zeitänderung im Swap-Fenster liegt danach in der Sicherung, nichts geht verloren")
    func aenderungOhneGroesseOderZeitLiegtInSicherung() throws {
        let w = try PWelt(.swapKlon)
        let pfad = w.bildPfad
        var vor = Darwin.stat(); lstat(pfad, &vor)
        let zeiten = [vor.st_atimespec, vor.st_mtimespec]
        let gleichLang = String(repeating: "X", count: w.original.utf8.count)
        w.ds.hookVor["tauschen"] = {
            try? Data(gleichLang.utf8).write(to: URL(fileURLWithPath: pfad))
            var t = zeiten
            utimensat(AT_FDCWD, pfad, &t, 0)
        }
        let r = try w.lauf()
        // Die Pipeline darf die Änderung bemerken (Rückkehr) oder durchlaufen: in jedem Fall bleibt jede Fassung erhalten.
        // Der Austausch läuft durch (Größe und Zeit sind gleich geblieben): die neue Fassung entstand aus dem Stand vor der Änderung …
        guard case .geaendert = r else { Issue.record("\(r)"); return }
        #expect(w.inhalt(w.zielPfad) == w.neueFassung)
        // … aber die zwischendurch geschriebenen Bytes gehen nicht verloren: Das Original liegt als Ganzes in der Sicherung.
        #expect(w.alleDateien().contains { $0.inhalt == gleichLang && $0.pfad.contains("/.ordnerwerk-sicherung/") }, "geänderte Fassung liegt in der Sicherung")
    }

    @Test("fremderBesitzerUebersprungen: Datei gehört nicht dem Benutzer → übersprungen, nichts verändert")
    func fremderBesitzerUebersprungen() throws {
        let w = try PWelt(.swapKlon)
        let d = try w.planDatei()
        var k = w.kontext()
        k.merkmale = { p, u in var m = MetadatenDateiMerkmale.lesen(URL(fileURLWithPath: p.text), umgebung: u); m.gehoertBenutzer = false; return m }
        let r = try MetadatenDatei(datei: d, nr: 1, kontext: k).ausfuehren()
        #expect(r == .uebersprungen(.fremderBesitzer), "\(r)")
        #expect(w.inhalt(w.zielPfad) == w.original)
        #expect(!w.gibtEs(w.ordner + "/.ordnerwerk-tmp"))
        #expect(!w.gibtEs(w.journalURL.path) || !w.journalInhalt.zeilen.contains { $0.t == "absicht" })
    }

    @Test("fchmodFehlerVerwirftDatei: Rechte nicht übernehmbar → Datei verworfen, Original unverändert, keine Reste")
    func fchmodFehlerVerwirftDatei() throws {
        for m in [PWelt.Modus.swapKlon, .swapKopie, .ersetzenKlon, .ersetzenKopie] {
            let w = try PWelt(m)
            w.ds.fehlerBei["rechte"] = Commander.DateiFehler.sys(EPERM)
            let r = try w.lauf()
            guard case .fehlgeschlagen(let code, _, _, _, _) = r else { Issue.record("\(m): \(r)"); continue }
            #expect(code.hasPrefix("rechte"), "\(m): \(code)")
            #expect(w.inhalt(w.zielPfad) == w.original, "\(m)")
            #expect(!w.gibtEs(w.ordner + "/.ordnerwerk-tmp"), "\(m): Arbeitsordner entfernt")
            #expect(w.invariante().isEmpty, "\(m)")
        }
    }

    @Test("attributeNachAustausch: Quarantäne, Finder-Tags und Erstelldatum bleiben erhalten")
    func attributeNachAustausch() throws {
        for m in [PWelt.Modus.swapKlon, .swapKopie, .ersetzenKlon, .ersetzenKopie] {
            let w = try PWelt(m)
            func setze(_ n: String, _ b: [UInt8]) { #expect(setxattr(w.bildPfad, n, b, b.count, 0, 0) == 0, "\(n)") }
            func lies(_ p: String, _ n: String) -> [UInt8]? {
                let g = getxattr(p, n, nil, 0, 0, 0); guard g >= 0 else { return nil }
                var b = [UInt8](repeating: 0, count: g); return getxattr(p, n, &b, g, 0, 0) == g ? b : nil
            }
            let tags = Array("bplist-tags".utf8), fi = [UInt8](repeating: 7, count: 32)
            setze("com.apple.metadata:_kMDItemUserTags", tags)
            setze("com.apple.FinderInfo", fi)
            let ns: Int64 = 1_300_000_000_000_000_000   // Jahr 2011
            try w.ds.echt.erstelldatumSetzen(Commander.Pfad(w.bildPfad), ns: ns)
            _ = try w.lauf()
            #expect(w.inhalt(w.zielPfad) == w.neueFassung, "\(m)")
            #expect(lies(w.zielPfad, "com.apple.metadata:_kMDItemUserTags") == tags, "\(m): Tags")
            #expect(lies(w.zielPfad, "com.apple.FinderInfo")?.prefix(32).elementsEqual(fi) == true, "\(m): FinderInfo")
            var a = attrlist(); a.bitmapcount = u_short(ATTR_BIT_MAP_COUNT); a.commonattr = attrgroup_t(ATTR_CMN_CRTIME)
            var buf = [UInt8](repeating: 0, count: 64)
            #expect(getattrlist(w.zielPfad, &a, &buf, 64, UInt32(FSOPT_NOFOLLOW)) == 0)
            let ts = buf.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4, as: timespec.self) }
            #expect(Int64(ts.tv_sec) == ns / 1_000_000_000, "\(m): Erstelldatum")
        }
    }

    @Test("sicherungAclErstNachAustausch: Kopie-Betriebsart überträgt die ACL auf die Sicherung erst nach dem Austausch (9.5)")
    func sicherungAclErstNachAustausch() throws {
        let w = try PWelt(.ersetzenKopie)
        let t = Process(); t.executableURL = URL(fileURLWithPath: "/bin/chmod"); t.arguments = ["+a", "everyone allow read", w.bildPfad]
        try t.run(); t.waitUntilExit()
        let d = try w.planDatei()
        _ = try w.pipeline(d).ausfuehren()
        let namen = w.ds.namen
        let uebertragungen = namen.indices.filter { namen[$0] == "attributeOhneZeiten" }
        let austausch = try #require(namen.lastIndex(of: "umbenennen"))
        #expect(uebertragungen.count == 2, "ACL und Attribute: einmal auf W (8b), einmal auf S (9.5): \(namen)")
        #expect(uebertragungen.first.map { $0 < austausch } == true, "8b vor dem Austausch")
        #expect(uebertragungen.last.map { $0 > austausch } == true, "9.5 erst nach dem Austausch")
        #expect(w.inhalt(w.zielPfad) == w.neueFassung)
    }

    @Test("Begleitdatei mit echtem ExifTool: neue XMP-Datei mit Rahmen, FileType XMP, nie 0 Byte")
    func begleitdateiEchtesExifTool() throws {
        let w = try PWelt(.neu)
        w.echt = ExifToolWerkzeug()
        let d = try w.planDatei { $0.titel = .setzen("Haus am See") }
        let r = try w.pipeline(d).ausfuehren()
        guard case .geaendert = r else { Issue.record("\(r)"); return }
        let a = try MetadatenLeser.lesenSynchron([URL(fileURLWithPath: w.zielPfad)]).get()[0]
        func werte(_ k: String) -> [String] { a.felder.filter { "\($0.gruppe0):\($0.gruppe1):\($0.name)" == k }.flatMap(\.werte) }
        #expect(werte("File:File:FileType") == ["XMP"])
        #expect(werte("XMP:XMP-dc:Title") == ["Haus am See"])
        #expect((w.stat(w.zielPfad)?.st_size ?? 0) > 0)
        #expect(w.alleDateien().filter { $0.pfad.contains("/.ordnerwerk-tmp/") }.isEmpty)
    }
}
