import Testing
import Foundation
import Darwin
@testable import Ordnerwerk

/// Schutzliste (10.5): jede Stufe mit Beispielpfad, alle Umwege, Quelle ≠ Ziel bei Links.
@Suite struct CommanderSchutzTests {
    /// Ein künstlicher Benutzerordner im Tempordner; Arbeitsordner liegen daneben (nicht im Pfad des Benutzerordners).
    private struct Welt {
        let b: TestBaum
        let home: String
        let work: String
        let u: CommanderSchutz.Umgebung
        init(mounts: Set<String> = []) throws {
            b = try TestBaum()
            home = try b.ordner("home")
            work = try b.ordner("work")
            for o in ["Desktop", "Documents", "Downloads", "Library", ".ssh"] { try b.ordner("home/" + o) }
            u = CommanderSchutz.Umgebung(home: home, datenordner: b.p("home/Library/Application Support/Ordnerwerk"), mountpunkte: mounts)
        }
        func eintrag(_ p: String) -> CommanderSchutz.Einstufung { CommanderSchutz.einstufenEintrag(p, umgebung: u) }
        func ziel(_ p: String) -> CommanderSchutz.Einstufung { CommanderSchutz.einstufenZielordner(p, umgebung: u) }
    }

    // MARK: Stufe A1: Eintrag selbst unantastbar

    @Test func systemwurzelnSindAlsEintragUnantastbar() throws {
        let w = try Welt()
        for p in ["/", "/System", "/Library", "/Applications", "/Users", "/Volumes", "/usr", "/bin", "/sbin", "/etc", "/var", "/private", "/opt", "/cores", "/System/Volumes"] {
            let e = w.eintrag(p)
            #expect(e.unantastbar, "\(p)")
            #expect(!e.erlaubt(.verschiebenAus) && !e.erlaubt(.umbenennen) && !e.erlaubt(.papierkorb), "\(p)")
            #expect(e.erlaubt(.kopierenAus), "\(p): Lesen bleibt erlaubt")
        }
    }

    @Test func benutzerUndStandardordnerSelbstSindUnantastbarIhrInhaltNicht() throws {
        let w = try Welt()
        for o in ["", "/Library", "/Desktop", "/Documents", "/Downloads"] { #expect(w.eintrag(w.home + o).unantastbar, "\(o)") }
        try w.b.datei("home/Documents/bericht.txt")
        let inhalt = w.eintrag(w.home + "/Documents/bericht.txt")
        #expect(!inhalt.unantastbar)
        #expect(inhalt.erlaubt(.papierkorb) && inhalt.erlaubt(.umbenennen) && inhalt.erlaubt(.verschiebenAus))
    }

    @Test func geschuetzteOrteImBenutzerordner() throws {
        let w = try Welt()
        try w.b.ordner("home/Library/Mobile Documents/com~apple~CloudDocs")
        try w.b.ordner("home/Library/CloudStorage/OneDrive")
        try w.b.datei("home/.ssh/id_ed25519")
        #expect(w.eintrag(w.home + "/Library/Mobile Documents").unantastbar)
        #expect(w.eintrag(w.home + "/Library/Mobile Documents/com~apple~CloudDocs").unantastbar)
        #expect(w.eintrag(w.home + "/Library/CloudStorage/OneDrive").unantastbar)
        #expect(w.eintrag(w.home + "/.ssh").unantastbar)
        #expect(w.eintrag(w.home + "/.ssh/id_ed25519").unantastbar)
        #expect(w.eintrag(w.home + "/Library/Keychains").unantastbar)
        #expect(w.eintrag("/Users/Shared").unantastbar)
        #expect(w.eintrag("/Library/Application Support").unantastbar)
        #expect(w.eintrag("/Library/Preferences").unantastbar)
        #expect(w.eintrag("/Volumes/.timemachine").unantastbar)
    }

    @Test func datenordnerVonOrdnerwerkIstGeschuetzt() throws {
        let w = try Welt()
        try w.b.datei("home/Library/Application Support/Ordnerwerk/Commander/x.jsonl")
        #expect(w.eintrag(w.u.datenordner).unantastbar)
        #expect(w.eintrag(w.u.datenordner + "/Commander/x.jsonl").unantastbar)
        #expect(!w.ziel(w.u.datenordner + "/Commander").alsZielErlaubt)
    }

    @Test func systemOrdnerNamenAufJedemVolume() throws {
        let w = try Welt()
        for n in [".Trashes", ".Spotlight-V100", ".fseventsd", ".DocumentRevisions-V100", ".TemporaryItems", ".MobileBackups", "Backups.backupdb"] {
            try w.b.ordner("work/Stick/" + n)
            #expect(w.eintrag(w.work + "/Stick/" + n).unantastbar, "\(n)")
            #expect(!w.ziel(w.work + "/Stick/" + n).alsZielErlaubt, "\(n)")
        }
        #expect(!w.eintrag(w.work + "/Stick").unantastbar)
    }

    @Test func volumeWurzelUndMountpunkteSindAlsEintragUnantastbarAberErlaubtesZiel() throws {
        let stick = try TestBaum()
        let w = try Welt(mounts: [stick.pfad])
        #expect(w.eintrag(stick.pfad).unantastbar)
        #expect(w.ziel(stick.pfad).alsZielErlaubt, "USB-Stick-Wurzel ist ein normales Kopierziel")
        try stick.datei("Fotos/a.jpg")
        #expect(!w.eintrag(stick.pfad + "/Fotos").unantastbar)
    }

    @Test func vorfahrenGeschuetzterOrteSindUnantastbar() throws {
        let w = try Welt()
        // work ist kein Vorfahre; der Tempordner über home und work schon (home ist geschützt).
        #expect(!w.eintrag(w.work).unantastbar)
        #expect(w.eintrag(w.b.pfad).unantastbar)
    }

    // MARK: Stufe A2 und B: Ziel

    @Test func zielOrdnerInSystembereichenSindGesperrt() throws {
        let w = try Welt()
        for p in ["/", "/System", "/System/Library", "/usr", "/usr/bin", "/bin", "/sbin", "/etc", "/private", "/private/etc",
                  "/var/db", "/cores", "/dev", "/Users", "/Volumes", "/System/Volumes/Data"] {
            #expect(!w.ziel(p).alsZielErlaubt, "\(p)")
        }
    }

    @Test func ausnahmenInSystembereichenSindErlaubt() throws {
        let w = try Welt()
        for p in ["/usr/local", "/usr/local/bin", "/private/tmp", "/tmp", NSTemporaryDirectory(), w.work] {
            #expect(w.ziel(p).alsZielErlaubt, "\(p)")
            #expect(!w.ziel(p).systembereich, "\(p)")
        }
    }

    @Test func standardZieleSindErlaubt() throws {
        let w = try Welt()
        for p in [w.home, w.home + "/Desktop", w.home + "/Documents", w.home + "/Downloads"] {
            let z = w.ziel(p)
            #expect(z.alsZielErlaubt, "\(p) muss Kopierziel sein")
            #expect(z.unantastbar, "…aber als Eintrag unantastbar")
        }
        #expect(w.ziel("/Applications").alsZielErlaubt)
        #expect(w.ziel("/Library").alsZielErlaubt)
    }

    @Test func geschuetzteOrteAlsZielGesperrt() throws {
        let w = try Welt()
        try w.b.ordner("home/Library/Mobile Documents/x")
        #expect(!w.ziel(w.home + "/.ssh").alsZielErlaubt)
        #expect(!w.ziel(w.home + "/Library/Mobile Documents").alsZielErlaubt)
        #expect(!w.ziel(w.home + "/Library/Mobile Documents/x").alsZielErlaubt)
        #expect(!w.ziel("/Library/Application Support").alsZielErlaubt)
        #expect(!w.ziel("/Users/Shared").alsZielErlaubt)
    }

    // MARK: Stufe C

    @Test func stufeCWarntImGanzenTeilbaum() throws {
        let w = try Welt()
        try w.b.ordner("home/Library/Containers/com.x/Data/Library")
        for p in ["/Applications", "/Applications/Utilities", "/Library/Fonts", w.home + "/Library", w.home + "/Library/Containers/com.x/Data/Library"] {
            #expect(w.ziel(p).warnung, "\(p)")
        }
        #expect(!w.ziel(w.work).warnung)
        #expect(!w.ziel(w.home + "/Documents").warnung)
        #expect(w.ziel(w.home + "/Library/Containers/com.x").grund == .warnung)
    }

    // MARK: Pakete und Papierkorb

    @Test func paketinneresIstNurLesbar() throws {
        let w = try Welt()
        try w.b.datei("work/Demo.app/Contents/Info.plist")
        let drin = w.eintrag(w.work + "/Demo.app/Contents/Info.plist")
        #expect(drin.imPaket)
        #expect(drin.erlaubt(.kopierenAus), "Herauskopieren bleibt möglich")
        #expect(!drin.erlaubt(.verschiebenAus) && !drin.erlaubt(.umbenennen) && !drin.erlaubt(.papierkorb))
        #expect(!w.ziel(w.work + "/Demo.app/Contents").alsZielErlaubt)
        #expect(!w.ziel(w.work + "/Demo.app").alsZielErlaubt)
        // Das Paket selbst ist ein normaler Eintrag.
        let paket = w.eintrag(w.work + "/Demo.app")
        #expect(!paket.imPaket && paket.erlaubt(.papierkorb))
    }

    @Test func papierkorbNurLesenHerausholenErlaubt() throws {
        let w = try Welt()
        try w.b.datei("home/.Trash/alt.txt")
        let e = w.eintrag(w.home + "/.Trash/alt.txt")
        #expect(e.imPapierkorb)
        #expect(e.erlaubt(.kopierenAus) && e.erlaubt(.verschiebenAus), "Herausholen ist erlaubt")
        #expect(!e.erlaubt(.papierkorb), "F8 im Papierkorb nicht")
        #expect(!e.erlaubt(.umbenennen))
        #expect(!w.ziel(w.home + "/.Trash").alsZielErlaubt, "nichts hineinkopieren")
        #expect(w.eintrag(w.home + "/.Trash").unantastbar)
    }

    // MARK: Umwege

    @Test func symlinkAufSystemIstAlsZielGesperrt() throws {
        let w = try Welt()
        try w.b.link("work/zumSystem", auf: "/System")
        try w.b.link("work/zuEtc", auf: "/etc")
        #expect(!w.ziel(w.work + "/zumSystem").alsZielErlaubt)
        #expect(!w.ziel(w.work + "/zuEtc").alsZielErlaubt)
    }

    @Test func linkAlsQuelleDarfWegLinkAlsZielWirdAufgeloest() throws {
        let w = try Welt()
        // Link auf ~/Documents: als QUELLE ein ganz normaler Eintrag (der Link wird weggelegt, nicht Documents).
        try w.b.link("work/docs", auf: w.home + "/Documents")
        let quelle = w.eintrag(w.work + "/docs")
        #expect(!quelle.unantastbar && quelle.erlaubt(.papierkorb))
        // Als ZIEL wird er zu ~/Documents (erlaubt, aber nicht gesperrt).
        let ziel = w.ziel(w.work + "/docs")
        #expect(ziel.kanonisch == w.home + "/Documents")
        #expect(ziel.alsZielErlaubt)
        // Link auf /System: als Quelle weglegbar, als Ziel gesperrt.
        try w.b.link("work/sys", auf: "/System")
        #expect(w.eintrag(w.work + "/sys").erlaubt(.papierkorb))
        #expect(!w.ziel(w.work + "/sys").alsZielErlaubt)
    }

    @Test func punktPunktWirdAufgeloest() throws {
        let w = try Welt()
        try w.b.ordner("work/a/b")
        #expect(!w.ziel(w.work + "/a/b/../../../../../../../../System").alsZielErlaubt)
        #expect(!w.ziel("/Users/../System/Library").alsZielErlaubt)
        #expect(w.ziel(w.work + "/a/b/..").kanonisch == w.work + "/a")
        #expect(w.eintrag(w.work + "/a/b/../../../home/Documents").unantastbar)
    }

    /// Opus-Prüfung Schritt 0–2: Fehlt der Teil **vor** „..“, hebt „..“ diesen Teil auf, nicht den dahinter.
    @Test func punktPunktNachFehlendemTeil() throws {
        let w = try Welt()
        try w.b.ordner("work/a")
        #expect(CommanderSchutz.kanonisieren(w.work + "/gibtsnicht/../a") == w.work + "/a")
        #expect(CommanderSchutz.kanonisieren(w.work + "/a/x/y/../../neu") == w.work + "/a/neu")
        #expect(CommanderSchutz.kanonisieren(w.work + "/gibtsnicht/../../work/a/neu") == w.work + "/a/neu")
        // Nicht vorhandener Umweg in einen Systembereich wird als Systembereich erkannt.
        let umweg = w.work + "/gibtsnicht" + String(repeating: "/..", count: 40) + "/System/neu"
        #expect(CommanderSchutz.kanonisieren(umweg) == "/System/neu")
        #expect(!w.ziel(umweg).alsZielErlaubt)
    }

    @Test func optIstAlsZielGesperrtSeinInhaltNicht() throws {
        let w = try Welt()
        #expect(!w.ziel("/opt").alsZielErlaubt)
        #expect(!w.ziel("/opt/irgendwas").zielGesperrt)
    }

    @Test func andereGrossKleinschreibungWirdErkannt() throws {
        let w = try Welt()
        // Das Datenvolume ist standardmäßig case-insensitiv; sonst ist der Test sinnlos und wird übersprungen.
        guard FileManager.default.fileExists(atPath: "/SYSTEM") else { return }
        #expect(!w.ziel("/SYSTEM").alsZielErlaubt)
        #expect(!w.ziel("/system/library").alsZielErlaubt)
        #expect(!w.ziel("/users").alsZielErlaubt)
        #expect(w.eintrag("/USERS").unantastbar)
        #expect(w.eintrag("/Library".uppercased()).unantastbar)
    }

    @Test func privateVarianten() throws {
        let w = try Welt()
        #expect(w.eintrag("/private/etc").unantastbar)
        #expect(w.eintrag("/etc").unantastbar)
        #expect(!w.ziel("/etc/hosts").alsZielErlaubt)
        #expect(!w.ziel("/private/etc").alsZielErlaubt)
        #expect(w.ziel("/etc").kanonisch == "/private/etc")
        #expect(w.ziel("/private/var/folders").alsZielErlaubt, "Temp-Ordner der Nutzer")
        #expect(!w.ziel("/private/var/db").alsZielErlaubt)
    }

    @Test func firmlinkDatenvolumeEntsprichtDemOriginal() throws {
        let w = try Welt()
        guard FileManager.default.fileExists(atPath: "/System/Volumes/Data/Users") else { return }
        #expect(!w.ziel("/System/Volumes/Data/Users").alsZielErlaubt)
        #expect(w.eintrag("/System/Volumes/Data/Users").unantastbar)
        #expect(w.eintrag("/System/Volumes/Data/Library").unantastbar)
    }

    @Test func nichtVorhandenerPfadWirdMitVorhandenemAnfangKanonisiert() throws {
        let w = try Welt()
        let z = w.ziel("/System/gibt/es/nicht")
        #expect(!z.alsZielErlaubt)
        #expect(w.ziel(w.work + "/neu/unterordner").alsZielErlaubt)
    }

    @Test func hinweisGrundFuerDieOberflaeche() throws {
        let w = try Welt()
        try w.b.ordner("work/X.app/Contents")
        #expect(w.ziel(w.work + "/X.app/Contents").grund == .paket)
        #expect(w.ziel("/System/Library").grund == .systembereich)
        #expect(w.ziel(w.work).grund == nil)
        #expect(w.ziel("/Applications").grund == .warnung)
    }

    @Test func klassifizierenAendertNichts() throws {
        let w = try Welt()
        try w.b.datei("work/a.txt")
        let vorher = try FileManager.default.contentsOfDirectory(atPath: w.work)
        _ = w.eintrag(w.work + "/a.txt"); _ = w.ziel(w.work)
        #expect(try FileManager.default.contentsOfDirectory(atPath: w.work) == vorher)
    }
}

/// Regression (Release-Test): Home-Unterordner (Desktop, Dokumente, Papierkorb) dürfen nie geöffnet werden,
/// sonst blockiert die Datenschutzabfrage (TCC) das Laden.
@Suite struct CommanderSchutzKeinOeffnenTests {
    @Test func homeUnterordnerWerdenNichtKanonisiert() {
        // Ein Pfad, der nicht existiert: würde kanonisieren() ihn öffnen, käme etwas anderes heraus als der Pfad selbst
        // (nicht vorhandener Rest wird angehängt, das wäre gleich). Daher prüfen wir den Weg: Pfad unter Home bleibt unverändert.
        let home = "/Users/gibtesnicht"
        #expect(CommanderSchutz.kanonischImHome(home + "/Desktop", home: home) == home + "/Desktop")
        #expect(CommanderSchutz.kanonischImHome(home, home: home) == home)
        #expect(CommanderSchutz.kanonischImHome("/etc", home: home) == "/private/etc")
    }
}
