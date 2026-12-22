import Testing
import Foundation
import Darwin
@testable import Ordnerwerk

/// Befunde der Gesamtprüfung von Block 5 (Entwurf 18, „Gesamtprüfung Block 5“): verschluckte simulierte Abstürze, Sicherungssuche ohne
/// dauerhafte IDs, Gruppenfehler bei den Rechten, neue Begleitdatei mit anderer Namensform.
@Suite("Metadaten: Gesamtprüfung Block 5", .serialized)
struct MetadatenGesamtpruefungTests {
    typealias WA = MetadatenWiederanlauf
    typealias MR = MetadatenRueckgaengig

    private func sperre(_ w: PWelt) throws -> URL {
        let o = w.b.p("sperre")
        try FileManager.default.createDirectory(atPath: o, withIntermediateDirectories: true)
        return URL(fileURLWithPath: o)
    }

    // MARK: Befund 2: kein simulierter Absturz wird verschluckt

    @Test("Schreiben: Ein simulierter Absturz an jedem verändernden Aufruf kommt beim Aufrufer an (kein `try?` verschluckt ihn); Invariante hält")
    func schreibenKeinVerschlucken() throws {
        for m in PWelt.Modus.allCases {
            let basis = try PWelt(m); try basis.lauf()
            let n = basis.ds.anzahlSchritte
            for i in 1...n {
                for vor in [true, false] {
                    let w = try PWelt(m)
                    if vor { w.ds.absturzVor = i } else { w.ds.absturzNach = i }
                    let d = try w.planDatei()
                    let tag = "\(m) \(vor ? "vor" : "nach") \(i)/\(n) (\(w.ds.namen.prefix(i).last ?? ""))"
                    do { _ = try w.pipeline(d).ausfuehren(); Issue.record("\(tag): Absturz verschluckt") } catch is Commander.SimulierterAbsturz {}
                    #expect(w.invariante().isEmpty, "\(tag): \(w.invariante())")
                }
            }
        }
    }

    @Test("Wiederanlauf: Ein simulierter Absturz in jedem verändernden Aufruf eines Schritts kommt an; Original bleibt, nichts wird überschrieben")
    func wiederanlaufKeinVerschlucken() throws {
        for m in PWelt.Modus.allCases {
            let basis = try PWelt(m); try basis.lauf()
            let n = basis.ds.anzahlSchritte
            for i in stride(from: 1, through: n, by: 1) {
                let w0 = try PWelt(m)
                w0.ds.absturzNach = i
                let d0 = try w0.planDatei()
                do { _ = try w0.pipeline(d0).ausfuehren() } catch is Commander.SimulierterAbsturz {}
                w0.ds.zuruecksetzen()
                let angebote = try WA.analysiere(w0.journalURL, fs: w0.ds, volumes: w0.vol).angebote
                for a in angebote {
                    // Wie viele Aufrufe macht der Schritt? (Probelauf in einer eigenen Welt)
                    func neu() throws -> PWelt {
                        let w = try PWelt(m); w.ds.absturzNach = i
                        do { _ = try w.pipeline(try w.planDatei()).ausfuehren() } catch is Commander.SimulierterAbsturz {}
                        w.ds.zuruecksetzen(); return w
                    }
                    let trocken = try neu()
                    _ = try WA.fuehreAus(.aktion(a), journal: trocken.journalURL, fs: trocken.ds, volumes: trocken.vol, sperreOrdner: try sperre(trocken))
                    let k = trocken.ds.anzahlSchritte
                    guard k >= 1 else { continue }
                    for j in 1...k {
                        let w = try neu()
                        w.ds.absturzNach = j
                        let tag = "\(m) Absturz \(i), \(a), Aufruf \(j)/\(k) (\(w.ds.namen.last ?? ""))"
                        do {
                            _ = try WA.fuehreAus(.aktion(a), journal: w.journalURL, fs: w.ds, volumes: w.vol, sperreOrdner: try sperre(w))
                            Issue.record("\(tag): Absturz verschluckt")
                        } catch is Commander.SimulierterAbsturz {}
                        w.ds.zuruecksetzen()
                        #expect(w.invariante().isEmpty, "\(tag): \(w.invariante())")
                    }
                }
            }
        }
    }

    // MARK: Befund 3: Sicherung ohne dauerhafte IDs nur im Sicherungsordner, mit gleichem Namen

    @Test("Ohne dauerhafte IDs (exFAT/SMB) gilt eine fremde Datei mit gleicher Größe und Zeit im Bildordner nicht als Sicherung")
    func sicherungOhneIDsNurSicherungsordner() throws {
        let w = try PWelt(.ersetzenKopie, dateisystem: "exfat")
        w.vol.volumes[0].dauerhafteIDs = false   // wie SMB
        let r = try w.lauf()
        #expect(r.istGeaendert, "\(r)")
        try w.journal.fest(Commander.JournalZeile(t: "ende"))
        w.ds.zuruecksetzen()
        func vorschau() -> MR.Eintrag.Status? {
            if case .success(let e) = MR.vorschau(journal: w.journalURL, fs: w.ds, volumes: w.vol) { return e.first?.status }
            return nil
        }
        guard case .moeglich = vorschau() else { Issue.record("Ausgangslage nicht möglich: \(String(describing: vorschau()))"); return }
        // Die Sicherung wandert unter anderem Namen in den Bildordner (gleiche Größe, gleiche Zeit): sie ist dort keine Sicherung mehr.
        let s = try #require(w.journalInhalt.zeilen.last { $0.t == "fertig" && $0.s == "tausch" }?.pfade?["sicherung"]?.text)
        let fremd = w.ordner + "/fremd.jpg"
        #expect(rename(s, fremd) == 0)
        if case .nein = vorschau() {} else { Issue.record("fremde Datei im Bildordner wurde als Sicherung gewertet: \(String(describing: vorschau()))") }
    }

    // MARK: Befund 4: Gruppenfehler bei den Rechten

    @Test("Scheitert die Gruppe und hat das Original Gruppen- oder Welt-Bits, wird die Datei verworfen und der Modus vorher gekürzt; sonst nichts")
    func gruppenFehler() throws {
        let b = try TestBaum()
        let p = try b.datei("g.bin", "x")
        chmod(p, 0o664)
        let fd = open(p, O_RDONLY)
        defer { close(fd) }
        let f = SystemDateisystem.gruppeFehlgeschlagen(fd: fd, modus: 0o664, errno: EPERM)
        #expect(f != nil, "Gruppen-Bits ≠ 0: verwerfen")
        var s = stat(); lstat(p, &s)
        #expect(s.st_mode & 0o077 == 0, "nie weiter offen als vorher: \(String(s.st_mode & 0o777, radix: 8))")
        chmod(p, 0o600)
        #expect(SystemDateisystem.gruppeFehlgeschlagen(fd: fd, modus: 0o600, errno: EPERM) == nil, "ohne Gruppen-/Welt-Bits ändert die Gruppe nichts")
        lstat(p, &s)
        #expect(s.st_mode & 0o777 == 0o600)
    }

    // MARK: Befund 9: neue Begleitdatei, inzwischen andere Namensform

    @Test("Neue Begleitdatei: Entsteht vor dem Austausch eine andere Namensform (Name.<Endung>.xmp), wird übersprungen; nichts wird geschrieben")
    func andereNamensform() throws {
        let w = try PWelt(.neu)
        let d = try w.planDatei()
        let andere = w.bildPfad + ".xmp"
        try Data("FREMD".utf8).write(to: URL(fileURLWithPath: andere))
        let r = try w.pipeline(d).ausfuehren()
        #expect(r == .uebersprungen(.begleitdateiVorhanden), "\(r)")
        #expect(!w.gibtEs(w.zielPfad), "keine zweite Begleitdatei")
        #expect(w.inhalt(andere) == "FREMD")
        #expect(w.inhalt(w.bildPfad) == w.original)
    }
}
