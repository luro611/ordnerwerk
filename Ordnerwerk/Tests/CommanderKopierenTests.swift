import Testing
import Foundation
import Darwin
import AppKit
@testable import Ordnerwerk

/// Muss-Tests Schritt 3: Kopieren ohne Ersetzen, Fortschritt, Abbruch, Klonen, Sperre, Drag (ENTWURF 10.13, 10.15).
/// Alles auf temporären Ordnern; nach `uchg` und ACL räumt der Test selbst auf.
@Suite struct CommanderKopierenTests {
    final class Box<T>: @unchecked Sendable {
        private let l = NSLock()
        private var _v: T
        init(_ v: T) { _v = v }
        var v: T { get { l.lock(); defer { l.unlock() }; return _v } set { l.lock(); _v = newValue; l.unlock() } }
    }

    func zwischenDateien(_ ordner: String) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: ordner)) ?? []).filter { $0.hasPrefix(Commander.zwischenPraefix) }
    }

    func modus(_ p: String) -> UInt16 { var s = stat(); lstat(p, &s); return UInt16(s.st_mode & 0o7777) }

    func schreibe(_ p: String, mb: Int) throws {
        let block = Data(repeating: 0x5a, count: 1 << 20)
        FileManager.default.createFile(atPath: p, contents: nil)
        let h = try FileHandle(forWritingTo: URL(fileURLWithPath: p))
        for _ in 0..<mb { try h.write(contentsOf: block) }
        try h.close()
    }

    // MARK: Datei, Ordner, rekursiv

    @Test func dateiOrdnerUndRekursivKopiertUndQuelleBleibt() throws {
        for klon in [true, false] {
            let w = try SWelt(klonen: klon)
            try w.datei("src/f.txt", "F"); try w.datei("src/t/a.txt", "A"); try w.datei("src/t/sub/b.txt", "B")
            try w.ordner("src/t/leer")
            let b = try w.lauf(try w.plan(.kopieren, quellen: [w.b.p("src/f.txt"), w.b.p("src/t")], ziel: w.dst))
            #expect(b.ende == .fertig)
            #expect(w.lies(w.b.p("dst/f.txt")) == "F")
            #expect(w.lies(w.b.p("dst/t/a.txt")) == "A" && w.lies(w.b.p("dst/t/sub/b.txt")) == "B")
            #expect(w.gibtEs(w.b.p("dst/t/leer")))
            #expect(w.lies(w.b.p("src/t/a.txt")) == "A" && w.lies(w.b.p("src/f.txt")) == "F")
            #expect(zwischenDateien(w.dst).isEmpty && zwischenDateien(w.b.p("dst/t")).isEmpty)
            #expect(w.inhaltErhalten().isEmpty)
        }
    }

    // MARK: Klonen (fclonefileat)

    @Test func gleichesAPFSVolumeKlontStattZuKopieren() throws {
        let w = try SWelt()
        try schreibe(w.b.p("src/gross.bin"), mb: 4)
        _ = try w.lauf(try w.plan(.kopieren, quellen: [w.b.p("src/gross.bin")], ziel: w.dst))
        let a = SystemDateisystem.klonKennung(Commander.Pfad(w.b.p("src/gross.bin")))
        let z = SystemDateisystem.klonKennung(Commander.Pfad(w.b.p("dst/gross.bin")))
        try #require(a != nil && a != 0, "Klon-Kennung nicht lesbar (kein APFS?)")
        #expect(a == z, "Zieldatei ist kein Klon der Quelle")
        // Ohne Klonen sind es getrennte Daten.
        let v = try SWelt(klonen: false)
        try schreibe(v.b.p("src/gross.bin"), mb: 4)
        _ = try v.lauf(try v.plan(.kopieren, quellen: [v.b.p("src/gross.bin")], ziel: v.dst))
        #expect(SystemDateisystem.klonKennung(Commander.Pfad(v.b.p("src/gross.bin"))) != SystemDateisystem.klonKennung(Commander.Pfad(v.b.p("dst/gross.bin"))))
    }

    @Test func klonUndFlagsErlaubenNurPassendeDateien() {
        var k = Commander.Kennung(art: Commander.Art.datei.rawValue, groesse: 1, mtimeNs: 1, inode: 1, geraet: 1)
        #expect(SystemDateisystem.klonbar(k))
        k.flags = UInt32(UF_IMMUTABLE)
        #expect(!SystemDateisystem.klonbar(k))                 // ein Klon würde das Flag mitnehmen: Zwischendatei unumbenennbar
        k.flags = Commander.Eintrag.flagDataless
        #expect(!SystemDateisystem.klonbar(k))                 // iCloud-Datei ohne Inhalt: normal kopieren (lädt herunter)
        k.flags = 0; k.art = Commander.Art.ordner.rawValue
        #expect(!SystemDateisystem.klonbar(k))
    }

    @Test func zwischendateiHat0600UndRechteKommenErstNachDemRename() throws {
        for klon in [true, false] {
            let w = try SWelt(klonen: klon)
            let q = try w.datei("src/a.txt", "A")
            chmod(q, 0o644)
            let dst = w.dst
            let gesehen = Box<[UInt16]>([])
            w.ds.hookNach["zwischendateiKopieren"] = {
                for n in ((try? FileManager.default.contentsOfDirectory(atPath: dst)) ?? []) where n.hasPrefix(Commander.zwischenPraefix) {
                    var s = stat(); lstat(dst + "/" + n, &s); gesehen.v.append(UInt16(s.st_mode & 0o7777))
                }
            }
            _ = try w.lauf(try w.plan(.kopieren, quellen: [q], ziel: w.dst))
            #expect(gesehen.v == [0o600], "Zwischendatei (klonen=\(klon)): \(gesehen.v.map { String($0, radix: 8) })")
            #expect(modus(w.b.p("dst/a.txt")) == 0o644)
        }
    }

    @Test func quelleMitACLDenyDeleteKopiertRenameGelingtACLErstDanach() throws {
        for klon in [true, false] {
            let w = try SWelt(klonen: klon)
            let q = try w.datei("src/a.txt", "A")
            func acl(_ p: String, _ args: [String]) -> Int32 {
                let pr = Process(); pr.executableURL = URL(fileURLWithPath: "/bin/chmod"); pr.arguments = args + [p]
                pr.standardError = FileHandle.nullDevice
                do { try pr.run() } catch { return -1 }
                pr.waitUntilExit(); return pr.terminationStatus
            }
            @Sendable func liste(_ p: String) -> String {
                let pr = Process(); pr.executableURL = URL(fileURLWithPath: "/bin/ls"); pr.arguments = ["-led", p]
                let pipe = Pipe(); pr.standardOutput = pipe
                try? pr.run(); pr.waitUntilExit()
                return String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            }
            guard acl(q, ["+a", "everyone deny delete"]) == 0 else { Issue.record("ACL nicht setzbar"); return }
            let ziel = w.b.p("dst/a.txt")
            defer { _ = acl(q, ["-N"]); _ = acl(ziel, ["-N"]) }
            let dst = w.dst
            let tmpMitACL = Box(false)
            w.ds.hookNach["zwischendateiKopieren"] = {
                for n in ((try? FileManager.default.contentsOfDirectory(atPath: dst)) ?? []) where n.hasPrefix(Commander.zwischenPraefix) {
                    if liste(dst + "/" + n).contains("deny") { tmpMitACL.v = true }
                }
            }
            let b = try w.lauf(try w.plan(.kopieren, quellen: [q], ziel: w.dst))
            #expect(b.ende == .fertig)
            #expect(w.lies(ziel) == "A", "Kopie fehlt (klonen=\(klon))")
            #expect(!tmpMitACL.v, "Zwischendatei trug die ACL schon")
            #expect(liste(ziel).contains("deny"), "ACL kam nicht nach dem rename (klonen=\(klon))")
        }
    }

    // MARK: Konflikte

    @Test func konfliktUeberspringtOderBehaeltBeide() throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "neu"); try w.datei("dst/a.txt", "alt")
        let p0 = try w.plan(.kopieren, quellen: [w.b.p("src/a.txt")], ziel: w.dst)
        #expect(p0.zuege.isEmpty, "Überspringen darf nichts ausführen")
        #expect(w.lies(w.b.p("dst/a.txt")) == "alt" && !w.gibtEs(w.b.p("dst/a 2.txt")))
        let p = try w.plan(.kopieren, quellen: [w.b.p("src/a.txt")], ziel: w.dst, entscheidung: .beideBehalten)
        _ = try w.lauf(p)
        #expect(w.lies(w.b.p("dst/a.txt")) == "alt" && w.lies(w.b.p("dst/a 2.txt")) == "neu")
        #expect(w.inhaltErhalten().isEmpty)
    }

    @Test func ersetzenBleibtOhneFreigabeDesPlanersAusEgalWasGewaehltWird() throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "neu"); try w.datei("dst/a.txt", "alt")
        let p = try w.plan(.kopieren, quellen: [w.b.p("src/a.txt")], ziel: w.dst, entscheidung: .ersetzen)
        #expect(p.zuege.isEmpty)                              // der Plan verwandelt „ersetzen“ in „überspringen“ (Freigabe im Planer nicht gesetzt; die App setzt sie seit Schritt 5b über den Schalter)
        #expect(w.lies(w.b.p("dst/a.txt")) == "alt")
    }

    // MARK: Quelle ändert sich, uchg, 0555, Zusammenführen

    @Test func quelleAendertSichWaehrendDerKopieDannWirdVerworfen() throws {
        let w = try SWelt()
        let q = try w.datei("src/a.txt", "kurz")
        w.ds.hookNach["zwischendateiKopieren"] = { try? "mitten drin geändert und länger".write(toFile: q, atomically: false, encoding: .utf8) }
        let b = try w.lauf(try w.plan(.kopieren, quellen: [q], ziel: w.dst))
        #expect(!w.gibtEs(w.b.p("dst/a.txt")))
        #expect(zwischenDateien(w.dst).isEmpty, "Zwischendatei blieb liegen")
        if case .uebersprungen? = b.ergebnisse.values.first(where: { if case .uebersprungen = $0 { true } else { false } }) {} else {
            Issue.record("Eintrag nicht als übersprungen gemeldet: \(b.ergebnisse)")
        }
        #expect(w.lies(q) == "mitten drin geändert und länger")
    }

    @Test func uchgQuelleKopiertRenameGelingtFlagErstDanach() throws {
        for klon in [true, false] {
            let w = try SWelt(klonen: klon)
            let q = try w.datei("src/a.txt", "gesperrt")
            #expect(chflags(q, UInt32(UF_IMMUTABLE)) == 0)
            defer { chflags(q, 0); chflags(w.b.p("dst/a.txt"), 0) }
            let dst = w.dst
            let flagsAnTmp = Box<[UInt32]>([])
            w.ds.hookNach["zwischendateiKopieren"] = {
                for n in ((try? FileManager.default.contentsOfDirectory(atPath: dst)) ?? []) where n.hasPrefix(Commander.zwischenPraefix) {
                    var s = stat(); lstat(dst + "/" + n, &s); flagsAnTmp.v.append(s.st_flags)
                }
            }
            let b = try w.lauf(try w.plan(.kopieren, quellen: [q], ziel: w.dst))
            #expect(b.ende == .fertig)
            #expect(w.lies(w.b.p("dst/a.txt")) == "gesperrt")
            #expect(flagsAnTmp.v == [0], "Zwischendatei trug schon das Flag: \(flagsAnTmp.v)")
            var s = stat(); lstat(w.b.p("dst/a.txt"), &s)
            #expect(s.st_flags & UInt32(UF_IMMUTABLE) != 0, "Flag kam nicht nach dem rename (klonen=\(klon))")
        }
    }

    @Test func ordnerMit0555LaesstSichBefuellenUndBehaeltDieRechte() throws {
        let w = try SWelt()
        try w.datei("src/t/a.txt", "A"); try w.datei("src/t/sub/b.txt", "B")
        chmod(w.b.p("src/t/sub"), 0o555); chmod(w.b.p("src/t"), 0o555)
        let b = try w.lauf(try w.plan(.kopieren, quellen: [w.b.p("src/t")], ziel: w.dst))
        #expect(b.ende == .fertig)
        #expect(w.lies(w.b.p("dst/t/a.txt")) == "A" && w.lies(w.b.p("dst/t/sub/b.txt")) == "B")
        #expect(modus(w.b.p("dst/t")) == 0o555 && modus(w.b.p("dst/t/sub")) == 0o555)
    }

    @Test func zusammenfuehrenLaesstAttributeDesZielordnersUnberuehrt() throws {
        let w = try SWelt()
        try w.datei("src/t/neu.txt", "N"); try w.datei("dst/t/alt.txt", "O")
        chmod(w.b.p("dst/t"), 0o750); chmod(w.b.p("src/t"), 0o700)
        let b = try w.lauf(try w.plan(.kopieren, quellen: [w.b.p("src/t")], ziel: w.dst))
        #expect(b.ende == .fertig)
        #expect(w.lies(w.b.p("dst/t/neu.txt")) == "N" && w.lies(w.b.p("dst/t/alt.txt")) == "O")
        #expect(modus(w.b.p("dst/t")) == 0o750, "Rechte des vorhandenen Zielordners wurden verändert")
    }

    // MARK: Hardlinks, Symlinks, Mountpunkt, Metadaten

    @Test func hardlinksWerdenGetrennteDateienMitHinweis() throws {
        let w = try SWelt()
        try w.datei("src/h1.txt", "H")
        #expect(link(w.b.p("src/h1.txt"), w.b.p("src/h2.txt")) == 0)
        let p = try w.plan(.kopieren, quellen: [w.b.p("src/h1.txt"), w.b.p("src/h2.txt")], ziel: w.dst)
        #expect(p.hinweise.contains(.hardlinks(2)))
        _ = try w.lauf(p)
        var a = stat(), b = stat()
        lstat(w.b.p("dst/h1.txt"), &a); lstat(w.b.p("dst/h2.txt"), &b)
        #expect(a.st_ino != b.st_ino && a.st_nlink == 1 && b.st_nlink == 1)
    }

    @Test func symlinkWirdNichtVerfolgtAuchAufOrdnerImBaum() throws {
        let w = try SWelt()
        try w.datei("src/anderswo/geheim.txt", "G")
        try w.datei("src/t/a.txt", "A")
        try w.b.link("src/t/zumOrdner", auf: w.b.p("src/anderswo"))
        try w.b.link("src/t/ins-leere", auf: "gibt-es-nicht")
        let p = try w.plan(.kopieren, quellen: [w.b.p("src/t")], ziel: w.dst)
        #expect(p.hinweise.contains(.links(gesamt: 2, insLeere: 1)))
        _ = try w.lauf(p)
        var s = stat()
        #expect(lstat(w.b.p("dst/t/zumOrdner"), &s) == 0 && s.st_mode & S_IFMT == S_IFLNK)
        #expect(lstat(w.b.p("dst/t/ins-leere"), &s) == 0 && s.st_mode & S_IFMT == S_IFLNK)
        #expect(!w.gibtEs(w.b.p("dst/t/zumOrdner/geheim.txt")) || (try? FileManager.default.destinationOfSymbolicLink(atPath: w.b.p("dst/t/zumOrdner"))) == w.b.p("src/anderswo"))
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: w.b.p("dst/t/ins-leere")) == "gibt-es-nicht")
        #expect(w.lies(w.b.p("src/anderswo/geheim.txt")) == "G")
    }

    @Test func mountpunktImBaumWirdNichtBetreten() throws {
        let w = try SWelt()
        try w.datei("src/t/a.txt", "A"); try w.datei("src/t/m/drin.txt", "D")
        let u = CommanderSchutz.Umgebung(home: w.b.p("home"), datenordner: w.b.p("home/Library/Application Support/Ordnerwerk"),
                                         mountpunkte: [w.b.p("src/t/m")])
        var e = Commander.PlanEingabe(aktion: .kopieren, quellen: [Commander.Pfad(w.b.p("src/t"))], zielordner: Commander.Pfad(w.dst))
        e.journalOrdner = w.journal
        let p = try CommanderPlaner.erstellen(e, fs: w.ds, volumes: w.vol, umgebung: u)
        #expect(p.uebersprungen.contains { $0.grund == .mountpunkt })
        _ = try w.lauf(p)
        #expect(w.lies(w.b.p("dst/t/a.txt")) == "A")
        #expect(!w.gibtEs(w.b.p("dst/t/m/drin.txt")))
    }

    @Test func metadatenXattrUndZeitenKommenMit() throws {
        for klon in [true, false] {
            let w = try SWelt(klonen: klon)
            let q = try w.datei("src/a.txt", "meta")
            let wert = Array("tag-wert".utf8)
            #expect(setxattr(q, "de.test.etikett", wert, wert.count, 0, 0) == 0)
            var t = [timeval(tv_sec: 1_500_000_000, tv_usec: 0), timeval(tv_sec: 1_500_000_000, tv_usec: 0)]
            #expect(utimes(q, &t) == 0)
            _ = try w.lauf(try w.plan(.kopieren, quellen: [q], ziel: w.dst))
            let z = w.b.p("dst/a.txt")
            var puffer = [UInt8](repeating: 0, count: 64)
            let n = getxattr(z, "de.test.etikett", &puffer, 64, 0, 0)
            #expect(n == wert.count && Array(puffer[0..<max(0, n)]) == wert, "xattr fehlt (klonen=\(klon))")
            var s = stat(); lstat(z, &s)
            #expect(s.st_mtimespec.tv_sec == 1_500_000_000, "Zeit nicht übernommen (klonen=\(klon))")
        }
    }

    // MARK: Fehler, Abbruch, Fortschritt

    @Test func enospcStopptDenLaufUndLaesstNichtsHalbesLiegen() throws {
        let w = try SWelt()
        for n in ["a", "b", "c"] { try w.datei("src/\(n).txt", n) }
        w.ds.fehlerBei["zwischendateiKopieren"] = Commander.DateiFehler.sys(ENOSPC)
        let b = try w.lauf(try w.plan(.kopieren, quellen: ["a", "b", "c"].map { w.b.p("src/\($0).txt") }, ziel: w.dst))
        #expect(b.ende == .fehler)
        #expect(b.ergebnisse.values.filter { $0 == .nichtAusgefuehrt }.count == 2, "Rest des Laufs wurde nicht angehalten")
        #expect((try FileManager.default.contentsOfDirectory(atPath: w.dst)).isEmpty)
        #expect(w.inhaltErhalten().isEmpty)
    }

    @Test func abbruchMitteninGrosserDateiRaeumtAufUndLaesstDieQuelleStehen() throws {
        let w = try SWelt(klonen: false)
        let q = w.b.p("src/gross.bin")
        try schreibe(q, mb: 96)
        let dst = w.dst
        let abbruch: @Sendable () -> Bool = {
            let fm = FileManager.default
            return ((try? fm.contentsOfDirectory(atPath: dst)) ?? []).contains {
                $0.hasPrefix(Commander.zwischenPraefix) && (((try? fm.attributesOfItem(atPath: dst + "/" + $0))?[.size] as? Int) ?? 0) > 0
            }
        }
        let b = try w.lauf(try w.plan(.kopieren, quellen: [q], ziel: w.dst), abbruch: abbruch)
        #expect(b.ende == .abgebrochen)
        #expect((try FileManager.default.contentsOfDirectory(atPath: dst)).isEmpty, "Zwischendatei oder Zielreste liegen noch da")
        var s = stat(); #expect(lstat(q, &s) == 0 && s.st_size == 96 << 20)
    }

    @Test func bytesFortschrittKommtAuchInnerhalbEinerGrossenDatei() throws {
        let w = try SWelt(klonen: false)
        let q = w.b.p("src/gross.bin")
        try schreibe(q, mb: 48)
        let k = try #require(try w.ds.kennung(Commander.Pfad(q)))
        let werte = Box<[Int64]>([])
        _ = try w.ds.zwischendateiKopieren(von: Commander.Pfad(q), erwartet: k, nach: Commander.Pfad(w.dst).anhaengen(Commander.neuerZwischenname()),
                                           elternZiel: try w.ds.kennung(Commander.Pfad(w.dst)), abbruch: { false }, bytes: { werte.v.append($0) })
        #expect(werte.v.count >= 2, "keine Zwischenstände")
        #expect(werte.v == werte.v.sorted() && (werte.v.last ?? 0) <= Int64(k.groesse))
    }

    @Test func ausfuehrerMeldetEintraegeUndBytesAmEnde() throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "12345"); try w.datei("src/b.txt", "123")
        let p = try w.plan(.kopieren, quellen: [w.b.p("src/a.txt"), w.b.p("src/b.txt")], ziel: w.dst)
        let letzte = Box(CommanderAusfuehrer.Fortschritt())
        var o = CommanderAusfuehrer.Optionen()
        o.detail = { letzte.v = $0 }
        let t = try #require(p.bestaetigen(angezeigteAnzahl: p.anzahl))
        _ = try CommanderAusfuehrer(fs: w.ds, volumes: w.vol, journalOrdner: w.journal, optionen: o).ausfuehren(p, bestaetigung: t)
        #expect(letzte.v.eintraegeErledigt == 2 && letzte.v.eintraegeGesamt == 2)
        #expect(letzte.v.bytesErledigt == 8 && letzte.v.bytesGesamt == 8)
    }

    // MARK: iCloud (E4)

    @Test func iCloudDateienWerdenGemeldetUndNurNachZustimmungGeladen() throws {
        let w = try SWelt()
        let q = try w.datei("src/wolke.txt", "W")
        w.ds.kennungFlags[Commander.Pfad(q)] = Commander.Eintrag.flagDataless
        var e = Commander.PlanEingabe(aktion: .kopieren, quellen: [Commander.Pfad(q)], zielordner: Commander.Pfad(w.dst))
        e.journalOrdner = w.journal
        var p = try CommanderPlaner.erstellen(e, fs: w.ds, volumes: w.vol, umgebung: w.umgebung)
        #expect(p.zuege.count == 1)
        #expect(p.hinweise.contains { if case .iCloud(let n, _) = $0 { n == 1 } else { false } })
        e.iCloudLaden = false
        p = try CommanderPlaner.erstellen(e, fs: w.ds, volumes: w.vol, umgebung: w.umgebung)
        #expect(p.zuege.isEmpty)
        #expect(p.uebersprungen.first?.grund == .nurInICloud)
        #expect(!p.hinweise.contains { if case .iCloud = $0 { true } else { false } })
    }

    // MARK: Drag

    @Test func dragQuelleErlaubtNurKopierenUndDropNimmtNurKopierenAn() {
        // Ab Schritt 4 bietet die Quelle **innerhalb der App** zusätzlich „Verschieben“ an (nur mit ⌘, mit Bestätigung);
        // nach außen bleibt es bei Kopieren. Das Verschieben-Verhalten prüft `CommanderVerschiebenTests`.
        #expect(CommanderDrag.quellOperation(imProgramm: true) == [.copy, .move])
        #expect(CommanderDrag.quellOperation(imProgramm: false) == .copy)
        #expect(CommanderDrag.dropOperation(angeboten: [.copy, .move, .link]) == .copy)
        #expect(CommanderDrag.dropOperation(angeboten: .generic) == .copy)
        #expect(CommanderDrag.dropOperation(angeboten: .move) == [])      // nur „verschieben“ angeboten: abgelehnt, nie verschoben
        #expect(CommanderDrag.dropOperation(angeboten: .link) == [])
        #expect(CommanderDrag.dropOperation(angeboten: []) == [])
    }

    @Test func tabelleUeberschreibtDieZiehmaskeUndErlaubtNurKopieren() throws {
        // Eine echte Ziehsitzung gibt es im Test nicht; geprüft wird, dass die Tabelle die Maske über `CommanderDrag` bestimmt
        // und die Maske für beide Kontexte auf „Kopieren“ setzt.
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../Sources/Bausteine/Commander").standardized
        let tabelle = try String(contentsOf: dir.appendingPathComponent("CommanderTabelle.swift"), encoding: .utf8)
        #expect(tabelle.contains("sourceOperationMaskFor") && tabelle.contains("CommanderDrag.quellOperation"))
        let panel = try String(contentsOf: dir.appendingPathComponent("CommanderPanelTabelle.swift"), encoding: .utf8)
        #expect(panel.contains("setDraggingSourceOperationMask(CommanderDrag.quellOperation(imProgramm: true), forLocal: true)"))
        #expect(panel.contains("setDraggingSourceOperationMask(CommanderDrag.quellOperation(imProgramm: false), forLocal: false)"))
        #expect(panel.contains("CommanderDrag.dropOperation"))
        #expect(!panel.contains(".move"))
    }

    // MARK: Sperre (10.15 O7)

    @MainActor @Test func sperreVerweigertZweitenLaufInBeideRichtungen() throws {
        let w = try SWelt()
        try w.datei("src/a.txt", "A")
        // 1. Ein anderer Baustein hält die Sperre → der Commander-Lauf wird abgewiesen, nichts geschieht.
        let halter = AktionsSperrenHalter(ordner: w.journal)
        #expect(halter.nehmen())
        let p = try w.plan(.kopieren, quellen: [w.b.p("src/a.txt")], ziel: w.dst)
        let t = try #require(p.bestaetigen(angezeigteAnzahl: p.anzahl))
        #expect(throws: CommanderSperre.Fehler.laeuftSchon) { _ = try w.ausfuehrer().ausfuehren(p, bestaetigung: t) }
        #expect(!w.gibtEs(w.b.p("dst/a.txt")))
        halter.freigeben()
        // 2. Der Commander-Lauf hält die Sperre → jeder andere Baustein wird abgewiesen.
        let anderer = AktionsSperrenHalter(ordner: w.journal)
        let abgewiesen = Box(false)
        let jr = w.journal
        w.ds.hookVor["zwischendateiKopieren"] = {
            do { _ = try CommanderSperre.nehmen(in: jr) } catch CommanderSperre.Fehler.laeuftSchon { abgewiesen.v = true } catch {}
        }
        let p2 = try w.plan(.kopieren, quellen: [w.b.p("src/a.txt")], ziel: w.dst)
        _ = try w.lauf(p2)
        #expect(abgewiesen.v, "Während des Commander-Laufs war die Sperre frei")
        #expect(w.lies(w.b.p("dst/a.txt")) == "A")
        // Nach dem Lauf ist sie wieder frei.
        #expect(anderer.nehmen())
        anderer.freigeben()
    }

    @MainActor @Test func zusammenfuehrenDuplikateUndSpiegelnVerweigernDenStartBeiGehaltenerSperre() async throws {
        let sperrOrdner = try TempOrdner()
        let fremd = try CommanderSperre.nehmen(in: sperrOrdner.url)       // „ein Commander-Lauf hält die Sperre“
        defer { fremd.freigeben() }

        // Zusammenführen
        let t = try TempOrdner(), d = try TempOrdner()
        try t.datei("a/1.txt", "1")
        let z = ZusammenfuehrenSteuerung(speicher: .init(ordner: d.url), sperreOrdner: sperrOrdner.url)
        z.waehleOrdner(t.url)
        z.vorschauErstellen()
        while z.vorschau == nil { try await Task.sleep(for: .milliseconds(20)) }
        z.nachfragen(); z.bestaetigen()
        try await Task.sleep(for: .milliseconds(150))
        #expect(t.existiert("a/1.txt") && z.bericht == nil, "Zusammenführen lief trotz gehaltener Sperre")
        #expect(z.meldung == AktionsSperrenHalter.meldung)

        // Duplikate
        let dt = try TempOrdner()
        try dt.datei("x.txt", "gleich"); try dt.datei("y.txt", "gleich")
        let s = DuplikateSteuerung(sperreOrdner: sperrOrdner.url)
        s.suchen(in: dt.url)
        while s.zustand != .fertig { try await Task.sleep(for: .milliseconds(20)) }
        s.nurGleicheNamen = false      // x.txt und y.txt heißen verschieden
        s.vorbereiten()
        #expect(s.anfrage != nil)
        s.bestaetigen()
        try await Task.sleep(for: .milliseconds(150))
        #expect(dt.existiert("x.txt") && dt.existiert("y.txt"), "Duplikate liefen trotz gehaltener Sperre")
        #expect(s.meldung == AktionsSperrenHalter.meldung && s.bericht == nil)

        // Spiegeln
        let v = VergleichsSteuerung(sperreOrdner: sperrOrdner.url, verlauf: nil)
        #expect(!v.nimmSperre())
        #expect(v.meldung == AktionsSperrenHalter.meldung)
        fremd.freigeben()
        #expect(v.nimmSperre())               // frei → geht, und hält sie bis zur Freigabe
        let nochmal = AktionsSperrenHalter(ordner: sperrOrdner.url)
        #expect(!nochmal.nehmen())
        v.gibSperreFrei()
        #expect(nochmal.nehmen())
        nochmal.freigeben()
    }

    @Test func sperreIstNachProzessendeFrei() throws {
        // `flock` gehört dem Prozess: schließt er die Datei (auch durch Absturz), ist die Sperre frei.
        let o = try TempOrdner()
        var s: CommanderSperre? = try CommanderSperre.nehmen(in: o.url)
        #expect(throws: CommanderSperre.Fehler.laeuftSchon) { _ = try CommanderSperre.nehmen(in: o.url) }
        s = nil
        #expect(throws: Never.self) { _ = try CommanderSperre.nehmen(in: o.url) }
        _ = s
    }
}
