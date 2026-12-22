import Testing
import Foundation
import Darwin
@testable import Ordnerwerk

/// Block 5b: Rechte, Zeiten, Attribute, Vorabprüfungen, ACL, Volumes, Journal und der Lauf über mehrere Dateien.
@Suite("Metadaten: Pipeline-Eigenschaften und Lauf")
struct MetadatenPipelineEigenschaftenTests {

    private func modus(_ p: String) -> UInt16 { var s = Darwin.stat(); lstat(p, &s); return UInt16(s.st_mode & 0o7777) }
    private func mtimeNs(_ p: String) -> Int64 { var s = Darwin.stat(); lstat(p, &s); return Int64(s.st_mtimespec.tv_sec) * 1_000_000_000 + Int64(s.st_mtimespec.tv_nsec) }
    private func altern(_ p: String, tage: Int = 30) {
        let t = Date().addingTimeInterval(-Double(tage) * 86400).timeIntervalSince1970
        var tv = [timeval(tv_sec: Int(t), tv_usec: 0), timeval(tv_sec: Int(t), tv_usec: 0)]
        utimes(p, &tv)
    }
    private func bleibtOriginal(_ w: PWelt, _ r: MetadatenDateiAusgang, _ tag: String) {
        if case .geaendert = r { Issue.record("\(tag): hätte nicht ändern dürfen") }
        #expect(w.invariante().isEmpty, "\(tag)")
        if w.modus != .neu { #expect(w.inhalt(w.zielPfad) == w.original, "\(tag)") }
    }

    // MARK: Rechte und Zeiten

    @Test("Rechte bleiben (0644/0664/0600/0640), Klon und Kopie")
    func rechteBleiben() throws {
        for m in [PWelt.Modus.swapKlon, .swapKopie, .ersetzenKlon, .ersetzenKopie] {
            for rechte: UInt16 in [0o644, 0o664, 0o600, 0o640] {
                let w = try PWelt(m)
                chmod(w.bildPfad, rechte)
                let r = try w.lauf()
                #expect(r.istGeaendert, "\(m) \(String(rechte, radix: 8)): \(r)")
                #expect(modus(w.zielPfad) == rechte, "\(m) \(String(rechte, radix: 8)) war \(String(modus(w.zielPfad), radix: 8))")
            }
        }
    }

    @Test("Private Datei ist nie offen: die Arbeitskopie hat nie weitere Rechte als das Original")
    func privateDateiNieOffen() throws {
        let w = try PWelt(.swapKopie)
        chmod(w.bildPfad, 0o600)
        w.werkzeug.imSchreiben = { a in
            var s = Darwin.stat(); lstat(a.arbeitsordner + "/" + a.arbeitsname, &s)
            #expect(s.st_mode & 0o077 == 0, "Arbeitskopie beim Schreiben für andere lesbar")
        }
        #expect(try w.lauf().istGeaendert)
    }

    @Test("Änderungsdatum: aktualisieren (Standard) und beibehalten")
    func zeiten() throws {
        let a = try PWelt(.swapKlon)
        altern(a.bildPfad)
        let vorher = mtimeNs(a.bildPfad)
        _ = try a.lauf()
        #expect(mtimeNs(a.zielPfad) > vorher + 86_400_000_000_000, "Standard: aktualisiert")

        let b = try PWelt(.swapKlon)
        altern(b.bildPfad)
        let v = mtimeNs(b.bildPfad)
        _ = try b.lauf(beibehalten: true)
        #expect(abs(mtimeNs(b.zielPfad) - v) < 2_000_000_000, "beibehalten")
    }

    @Test("Attribute nach dem Austausch: Erweiterte Attribute kommen mit (Klon und Kopie)")
    func attributeNachAustausch() throws {
        for m in [PWelt.Modus.swapKlon, .swapKopie, .ersetzenKlon, .ersetzenKopie] {
            let w = try PWelt(m)
            let wert = Array("tag-wert".utf8)
            #expect(setxattr(w.bildPfad, "com.example.ordnerwerktest", wert, wert.count, 0, 0) == 0)
            _ = try w.lauf()
            let n = getxattr(w.zielPfad, "com.example.ordnerwerktest", nil, 0, 0, 0)
            #expect(n == wert.count, "\(m)")
        }
    }

    // MARK: Vorabprüfungen

    @Test("Schreibgeschützt, Schutzflag, zu wenig Platz: übersprungen, nichts verändert")
    func vorabpruefungen() throws {
        let w1 = try PWelt(.swapKlon)
        let d1 = try w1.planDatei()
        chmod(w1.bildPfad, 0o444)
        bleibtOriginal(w1, try w1.pipeline(d1).ausfuehren(), "schreibgeschützt")

        let w2 = try PWelt(.swapKlon)
        let d2 = try w2.planDatei()
        chflags(w2.bildPfad, UInt32(UF_IMMUTABLE))
        bleibtOriginal(w2, try w2.pipeline(d2).ausfuehren(), "uchg")
        chflags(w2.bildPfad, 0)

        let w3 = try PWelt(.ersetzenKopie)
        w3.ds.platzJe = { _ in 1024 }
        bleibtOriginal(w3, try w3.lauf(), "zu wenig Platz")
        #expect(!w3.gibtEs(w3.ordner + "/.ordnerwerk-tmp"))
    }

    @Test("Datei zwischen Plan und Lauf verändert: übersprungen")
    func dateiVerändert() throws {
        let w = try PWelt(.swapKlon)
        let d = try w.planDatei()
        try Data("etwas-anderes-lang-genug".utf8).write(to: URL(fileURLWithPath: w.bildPfad))
        let r = try w.pipeline(d).ausfuehren()
        #expect(r == .uebersprungen(.hatSichGeaendert), "\(r)")
        #expect(w.inhalt(w.bildPfad) == "etwas-anderes-lang-genug")
    }

    // MARK: ACL

    private func aclAn(_ p: String, _ regel: String) throws {
        let t = Process(); t.executableURL = URL(fileURLWithPath: "/bin/chmod"); t.arguments = ["+a", regel, p]
        try t.run(); t.waitUntilExit()
    }

    @Test("Deny-delete-ACL am Original: Datei geht nie verloren, Reste lassen sich entfernen")
    func aclDenyDelete() throws {
        for m in [PWelt.Modus.swapKlon, .ersetzenKopie] {
            let w = try PWelt(m)
            // Plan zeigt die Datei schon als übersprungen …
            try aclAn(w.bildPfad, "everyone deny delete")
            #expect(throws: (any Error).self) { _ = try w.planDatei() }
            // … und die frische Vorabprüfung im Lauf fängt eine ACL, die erst nach dem Plan kam.
            let w2 = try PWelt(m)
            let d = try w2.planDatei()
            try aclAn(w2.bildPfad, "everyone deny delete")
            let r = try w2.pipeline(d).ausfuehren()
            #expect(w2.invariante().isEmpty, "\(m): \(r)")
            #expect(r == .uebersprungen(.aclVerbietet) || r == .uebersprungen(.hatSichGeaendert), "\(m): \(r)")  // die ACL ändert auch die ctime
        }
    }

    @Test("Verwerfen entfernt die ACL zuerst: deny-delete an der Arbeitskopie blockiert das Aufräumen nicht")
    func verwerfenEntferntAclZuerst() throws {
        let w = try PWelt(.swapKlon)
        // Die Arbeitskopie bekommt beim Schreiben eine ACL; das Journal scheitert bei „absicht tausch“ → die Datei wird verworfen.
        w.werkzeug.imSchreiben = { a in
            let t = Process(); t.executableURL = URL(fileURLWithPath: "/bin/chmod")
            t.arguments = ["+a", "everyone deny delete", a.arbeitsordner + "/" + a.arbeitsname]
            try? t.run(); t.waitUntilExit()
        }
        let senke = SpeicherSenke()
        let w2 = try PWelt(.swapKlon, journalSenke: senke)
        w2.werkzeug.imSchreiben = w.werkzeug.imSchreiben
        senke.fehlerAbAnhaengen = 3
        let r = try w2.lauf()
        if case .geaendert = r { Issue.record("Austausch trotz kaputtem Journal") }
        #expect(w2.inhalt(w2.zielPfad) == w2.original)
        #expect(w2.invariante().isEmpty)
        #expect(!w2.gibtEs(w2.ordner + "/.ordnerwerk-tmp"), "Arbeitsordner aufgeräumt trotz ACL")
    }

    // MARK: Volumes

    @Test("SMB-Volume ohne POSIX-Modi: Arbeitsordner wird nicht auf 0700 geprüft")
    func smbOrdner() throws {
        let w = try PWelt(.ersetzenKopie, dateisystem: "smbfs")
        let r = try w.lauf()
        #expect(r.istGeaendert, "\(r)")
    }

    @Test("Volume ohne Papierkorb: Verwerfen lässt die Sicherungskopie liegen statt zu löschen")
    func ohnePapierkorb() throws {
        let w = try PWelt(.ersetzenKopie, papierkorb: false)
        w.ds.papierkorbVorhanden = false
        let r = try w.lauf()
        #expect(r.istGeaendert, "\(r)")
        #expect(w.alleDateien().filter { $0.inhalt == w.original }.count == 1)
    }

    // MARK: Journal und Sync

    @Test("Journal nicht schreibbar bei „absicht tausch“: kein Austausch")
    func journalNichtSchreibbarKeinAustausch() throws {
        for m in [PWelt.Modus.swapKlon, .ersetzenKopie, .neu] {
            let senke = SpeicherSenke()
            senke.fehlerAbAnhaengen = m == .ersetzenKopie ? 5 : 3
            let w = try PWelt(m, journalSenke: senke)
            let r = try w.lauf()
            if case .geaendert = r { Issue.record("\(m): Austausch trotz kaputtem Journal") }
            #expect(w.invariante().isEmpty, "\(m)")
            if m != .neu { #expect(w.inhalt(w.zielPfad) == w.original, "\(m)") }
        }
    }

    @Test("Sync-Reihenfolge: Arbeitskopie voll vor dem Austausch")
    func syncReihenfolge() throws {
        let w = try PWelt(.swapKlon)
        _ = try w.lauf()
        let n = w.ds.namen
        let voll = try #require(n.firstIndex(of: "syncVoll") ?? n.firstIndex(of: "sync"))
        let tausch = try #require(n.firstIndex(of: "tauschen"))
        #expect(voll < tausch)
        #expect(n[(tausch + 1)...].contains { $0 == "sync" || $0 == "syncVoll" }, "nach dem Austausch wird P synchronisiert")
    }

    @Test("Pfad mit NFD, Leerzeichen und Umlaut")
    func pfadNFD() throws {
        let w = try PWelt(.swapKlon, name: "Bro\u{0308}tchen mit Leerzeichen.jpg")
        let r = try w.lauf()
        #expect(r.istGeaendert, "\(r)")
        #expect(w.inhalt(w.zielPfad) == w.neueFassung)
    }

    // MARK: Lauf

    private func lauf(_ w: PWelt, anzahl: Int, optionen: ((inout MetadatenLauf.Optionen) -> Void)? = nil,
                      nachPlan: ((MetadatenPlan) -> MetadatenPlan.Bestaetigung?)? = nil) throws -> (MetadatenLauf, [String]) {
        var pfade = [w.bildPfad]
        for i in 1..<max(anzahl, 1) { pfade.append(try w.zusaetzlich("zusatz\(i).jpg")) }
        let plan = w.planMehrere(pfade)
        let tok = try #require(plan.bestaetigen(angezeigteAnzahl: plan.zuAendern))
        var o = MetadatenLauf.Optionen()
        o.sperreOrdner = URL(fileURLWithPath: w.b.p("sperre")); try FileManager.default.createDirectory(atPath: o.sperreOrdner.path, withIntermediateDirectories: true)
        o.journalOrdner = URL(fileURLWithPath: w.b.p("lauf-journal"))
        o.umgebung = w.umgebung
        o.gruendlich = false
        o.journalMindestPlatz = 0
        #if DEBUG
        o.testFreigabeOrdner = w.b.pfad
        #endif
        optionen?(&o)
        return (MetadatenLauf(plan: plan, bestaetigung: tok, fs: w.ds, volumes: w.vol, werkzeug: w.werkzeug, optionen: o), pfade)
    }

    @Test("Lauf über drei Dateien: alle geändert, Journal hat ende")
    func laufNormal() throws {
        let w = try PWelt(.swapKlon)
        let (l, _) = try lauf(w, anzahl: 3)
        let r = try l.start().get()
        #expect(r.geaendert == 3, "\(r)")
        let j = try Commander.Journal.lesen(url: try #require(r.journal))
        #expect(j.zeilen.contains { $0.t == "ende" })
    }

    @Test("schreibenFreigegeben ist im Release aus: ohne Test-Freigabe gesperrt, Ziel außerhalb gesperrt")
    func schreibenFreigegebenAusImRelease() throws {
        #expect(MetadatenSchalter.schreibenFreigegeben == false)
        let w = try PWelt(.swapKlon)
        let (l, pfade) = try lauf(w, anzahl: 1) { $0.testFreigabeOrdner = nil }
        #expect(try l.start() == .failure(.gesperrt))
        #expect(w.inhalt(pfade[0]) == w.original)
        let (l2, _) = try lauf(w, anzahl: 1) { $0.testFreigabeOrdner = "/private/var/nirgends" }
        #expect(try l2.start() == .failure(.gesperrt))
    }

    @Test("Sperre ist die des Commanders; gehaltene Sperre → läuft schon")
    func sperreIstDieDesCommanders() throws {
        #expect(MetadatenLauf.Optionen().sperreOrdner == Commander.Journal.standardOrdner)
        let w = try PWelt(.swapKlon)
        let ordner = w.b.p("sperre"); try FileManager.default.createDirectory(atPath: ordner, withIntermediateDirectories: true)
        let gehalten = try CommanderSperre.nehmen(in: URL(fileURLWithPath: ordner))
        defer { gehalten.freigeben() }
        let (l, _) = try lauf(w, anzahl: 1)
        #expect(try l.start() == .failure(.laeuftSchon))
    }

    @Test("Token: einmalig, und nur für den eigenen Plan")
    func token() throws {
        let w = try PWelt(.swapKlon)
        let (l, pfade) = try lauf(w, anzahl: 2)
        _ = try l.start().get()
        #expect(try l.start() == .failure(.tokenVerbraucht))
        // Token eines anderen Plans
        let anderer = w.planMehrere([pfade[0]]) { $0.titel = .setzen("Anders") }
        let fremd = try #require(anderer.bestaetigen(angezeigteAnzahl: anderer.zuAendern))
        let plan = w.planMehrere(pfade)
        var o = MetadatenLauf.Optionen(); o.testFreigabeOrdner = w.b.pfad; o.umgebung = w.umgebung
        o.sperreOrdner = URL(fileURLWithPath: w.b.p("sperre")); o.journalOrdner = URL(fileURLWithPath: w.b.p("lauf-journal"))
        let l2 = MetadatenLauf(plan: plan, bestaetigung: fremd, fs: w.ds, volumes: w.vol, werkzeug: w.werkzeug, optionen: o)
        #expect(try l2.start() == .failure(.tokenUngueltig))
    }

    @Test("Drei Fehler hintereinander: Notbremse, Rest bleibt offen")
    func dreiFehlerHintereinander() throws {
        let w = try PWelt(.swapKlon)
        w.werkzeug.schreibenErgebnis = .success(.fehlgeschlagen(code: "x", meldung: "y"))
        let (l, _) = try lauf(w, anzahl: 5)
        let r = try l.start().get()
        #expect(r.notbremse == "dreiFehler", "\(String(describing: r.notbremse))")
        #expect(r.fehlgeschlagen == 3)
        #expect(r.offen == 2)
        #expect(w.invariante().isEmpty)
    }

    @Test("ENOSPC beim Austausch: Notbremse sofort")
    func enospc() throws {
        let w = try PWelt(.swapKlon)
        w.ds.fehlerBei["tauschen"] = Commander.DateiFehler.sys(ENOSPC)
        let (l, _) = try lauf(w, anzahl: 3)
        let r = try l.start().get()
        #expect(r.notbremse == "ENOSPC", "\(String(describing: r.notbremse))")
        #expect(r.offen == 2)
        #expect(w.inhalt(w.bildPfad) == w.original)
    }

    @Test("Journal nicht schreibbar beim Start: kein Schreiben")
    func journalStart() throws {
        let w = try PWelt(.swapKlon)
        let senke = SpeicherSenke(); senke.fehlerAbAnhaengen = 1
        let (l, pfade) = try lauf(w, anzahl: 2) { $0.senke = { _ in senke } }
        guard case .failure(.journalNichtSchreibbar) = try l.start() else { Issue.record("erwartet journalNichtSchreibbar"); return }
        #expect(w.inhalt(pfade[0]) == w.original)
    }

    @Test("Swap meldet ENOTSUP: Lauf schaltet auf Kopie um und wiederholt die Datei")
    func swapUmschalten() throws {
        let w = try PWelt(.swapKopie)
        w.ds.fehlerBei["tauschen"] = Commander.DateiFehler.sys(ENOTSUP)
        let (l, pfade) = try lauf(w, anzahl: 2)
        let r = try l.start().get()
        #expect(r.geaendert == 2, "\(r)")
        for p in pfade { #expect(w.inhalt(p) == (w.inhalt(p)?.hasSuffix(FakeWerkzeug.marke) == true ? w.inhalt(p) : "x")) }
        #expect(w.invariante().isEmpty)
    }

    @Test("Abbruch: nichts geschrieben, alles offen")
    func abbruch() throws {
        let w = try PWelt(.swapKlon)
        let (l, pfade) = try lauf(w, anzahl: 3)
        let r = try l.start(abbruch: { true }).get()
        #expect(r.geaendert == 0)
        #expect(r.offen == 3)
        #expect(w.inhalt(pfade[0]) == w.original)
    }
}
