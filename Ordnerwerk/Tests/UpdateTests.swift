import Testing
import Foundation
import Sparkle
@testable import Ordnerwerk

private let projektWurzel = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

/// Startet ein Programm mit sauberer Umgebung (die Testumgebung würde `xcrun` stören).
private func starte(_ argumente: [String], pfadVorne: String? = nil, ordner: URL = projektWurzel) throws -> (status: Int32, ausgabe: String) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/bash")
    p.arguments = argumente
    p.currentDirectoryURL = ordner
    var pfad = "/usr/bin:/bin:/usr/sbin:/sbin"
    if let pfadVorne { pfad = pfadVorne + ":" + pfad }
    p.environment = ["PATH": pfad, "HOME": NSHomeDirectory(), "TMPDIR": NSTemporaryDirectory()]
    let pipe = Pipe(); p.standardOutput = pipe; p.standardError = pipe
    p.standardInput = FileHandle.nullDevice
    try p.run()
    let ausgabe = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    p.waitUntilExit()
    return (p.terminationStatus, ausgabe)
}

private func gemeinsam(_ befehl: String) throws -> (status: Int32, ausgabe: String) {
    try starte(["-c", "source Tools/update-gemeinsam.sh; " + befehl])
}

private func ausYml(_ name: String) throws -> String {
    try gemeinsam("aus_yml \(name)").ausgabe.trimmingCharacters(in: .newlines)
}

private let gueltigerSchluessel = Data(repeating: 7, count: 32).base64EncodedString()

@Suite struct UpdateVersionTests {
    @Test(arguments: [("0.5.5", 50500), ("0.5.6", 50600), ("0.6.0", 60000), ("0.10.0", 100000), ("1.0.0", 1_000_000), ("1.2.3", 1_020_300)])
    func nummer(version: String, erwartet: Int) throws {
        #expect(UpdateKonfig.buildNummer(version) == erwartet)
        #expect(try gemeinsam("build_nummer \(version)").ausgabe == "\(erwartet)\n")
    }

    @Test(arguments: ["1.0", "1.0.0.1", "1.100.0", "1.0.100", "a.b.c", "1..0", "-1.0.0", "1.0.0-beta", ""])
    func ungueltig(version: String) throws {
        #expect(UpdateKonfig.buildNummer(version) == nil)
        #expect(try gemeinsam("build_nummer '\(version)'").status != 0)
    }

    @Test func reihenfolgeSteigtStreng() {
        let folge = ["0.5.9", "0.5.10", "0.6.0", "0.9.99", "0.10.0", "0.99.99", "1.0.0"].map { UpdateKonfig.buildNummer($0)! }
        #expect(zip(folge, folge.dropFirst()).allSatisfy { $0 < $1 })
    }

    @Test func buildNummerImProjektPasstZurVersion() throws {
        let version = try ausYml("MARKETING_VERSION")
        let nummer = try #require(UpdateKonfig.buildNummer(version))
        #expect(try ausYml("CURRENT_PROJECT_VERSION") == "\(nummer)")
        #expect(Bundle.main.infoDictionary?["CFBundleVersion"] as? String == "\(nummer)")
    }
}

@Suite struct UpdateKonfigTests {
    private var info: [String: Any] { Bundle.main.infoDictionary ?? [:] }

    @Test func paketHatDieSicherenEinstellungen() throws {
        let feed = try #require(info["SUFeedURL"] as? String)
        #expect(feed.hasPrefix("https://"))
        #expect(info["SUEnableSystemProfiling"] as? Bool == false)
        #expect(info["SUVerifyUpdateBeforeExtraction"] as? Bool == true)
        #expect(info["SURequireSignedFeed"] as? Bool == true)
        #expect(info["SUAutomaticallyUpdate"] as? Bool == false)
        #expect(info["SUAllowsAutomaticUpdates"] as? Bool == false)
        #expect(info["SUPromptUserOnFirstLaunch"] as? Bool == true)
        #expect(info["SUScheduledCheckInterval"] as? Int == 86400)
        for verboten in ["SUEnableAutomaticChecks", "SUEnableInstallerLauncherService", "SUEnableDownloaderService", "NSAppTransportSecurity"] {
            #expect(info[verboten] == nil, "\(verboten) darf nicht gesetzt sein")
        }
    }

    /// Entweder noch der Platzhalter oder ein echter Schlüssel, nichts dazwischen.
    @Test func schluesselIstPlatzhalterOderGueltig() throws {
        let schluessel = try #require(info["SUPublicEDKey"] as? String)
        #expect(schluessel == UpdateKonfig.platzhalter || UpdateKonfig.schluesselGueltig(schluessel))
        #expect(try ausYml("SUPublicEDKey") == schluessel)
        #expect(try gemeinsam("echo \"$PLATZHALTER\"").ausgabe == UpdateKonfig.platzhalter + "\n")
    }

    @Test(arguments: [UpdateKonfig.platzhalter, "", "kurz", Data(repeating: 1, count: 31).base64EncodedString(), Data(repeating: 1, count: 33).base64EncodedString()])
    func ungueltigerSchluessel(schluessel: String) throws {
        #expect(!UpdateKonfig.schluesselGueltig(schluessel))
        #expect(try gemeinsam("schluessel_gueltig '\(schluessel)'").status != 0)
    }

    @Test func gueltigerSchluesselWirdErkannt() throws {
        #expect(UpdateKonfig.schluesselGueltig(gueltigerSchluessel))
        #expect(try gemeinsam("schluessel_gueltig '\(gueltigerSchluessel)'").status == 0)
    }

    @Test func eingerichtetNurMitSchluesselUndHttps() {
        let gut: [String: Any] = ["SUPublicEDKey": gueltigerSchluessel, "SUFeedURL": "https://example.org/appcast.xml"]
        #expect(UpdateKonfig.eingerichtet(gut))
        #expect(!UpdateKonfig.eingerichtet([:]))
        #expect(!UpdateKonfig.eingerichtet(gut.merging(["SUPublicEDKey": UpdateKonfig.platzhalter]) { $1 }))
        #expect(!UpdateKonfig.eingerichtet(gut.merging(["SUFeedURL": "http://example.org/appcast.xml"]) { $1 }))
    }

    @Test func ortDerApp() {
        func passt(_ p: String) -> Bool { UpdateKonfig.liegtInProgramme(URL(fileURLWithPath: p), benutzerordner: "/Users/x") }
        #expect(passt("/Applications/Ordnerwerk.app"))
        #expect(passt("/Users/x/Applications/Ordnerwerk.app"))
        #expect(!passt("/Users/x/Downloads/Ordnerwerk.app"))
        #expect(!passt("/Volumes/Stick/Ordnerwerk.app"))
        #expect(!passt("/private/var/folders/a/AppTranslocation/B/d/Ordnerwerk.app"))
    }

    @Test func sparkleIstUnveraendertUndMitLizenzImPaket() throws {
        let r = try gemeinsam("sparkle_unveraendert")
        #expect(r.status == 0, "\(r.ausgabe)")
        #expect(Bundle.main.url(forResource: "Sparkle-LICENSE", withExtension: "txt") != nil)
    }

    @Test func geheimeSchluesseldateienWerdenNichtEingecheckt() throws {
        for datei in ["ordnerwerk-update.eddsa", "sparkle_private_key", "sparkle-key.txt", "Tools/probe-schluessel"] {
            #expect(try starte(["-c", "git check-ignore -q '\(datei)'"]).status == 0, "\(datei)")
        }
        #expect(try starte(["-c", "git check-ignore -q Tools/updates-schluessel.sh"]).status != 0)
    }
}

@MainActor @Suite struct UpdateSteuerungTests {
    @Test func unterTestWirdSparkleNichtGestartet() {
        let s = UpdateSteuerung(info: ["SUPublicEDKey": gueltigerSchluessel, "SUFeedURL": "https://example.org/a.xml"])
        #expect(s.eingerichtet)
        #expect(!s.kannSuchen)
        s.suchen()   // tut ohne Sparkle nichts
        #expect(!UpdateSteuerung(info: [:]).eingerichtet)
    }

    /// Stimmt die Schreibweise nicht, ruft Sparkle die Methode stillschweigend nie auf.
    @Test func delegatHatGenauDieGewolltenMethoden() {
        let d = UpdateDelegat(nil)
        #expect(d.responds(to: NSSelectorFromString("updater:shouldPostponeRelaunchForUpdate:untilInvokingBlock:")))
        #expect(d.responds(to: NSSelectorFromString("updater:didFinishUpdateCycleForUpdateCheck:error:")))
        #expect(!d.responds(to: NSSelectorFromString("versionComparatorForUpdater:")))
        #expect(!d.responds(to: NSSelectorFromString("feedURLStringForUpdater:")))
    }

    @Test func nurEchteFehlerWerdenGemeldet() {
        for code in [1001, 4007, 4008] {
            #expect(UpdateSteuerung.meldung(zu: NSError(domain: SUSparkleErrorDomain, code: code)) == nil)
        }
        #expect(UpdateSteuerung.meldung(zu: NSError(domain: NSURLErrorDomain, code: -1009)) != nil)
        #expect(UpdateSteuerung.meldung(zu: NSError(domain: SUSparkleErrorDomain, code: 3001)) != nil)
    }
}

@MainActor @Suite struct UpdateWacheTests {
    private func ordner() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("wache-\(UUID().uuidString)")
    }
    private func frei(_ o: URL) -> Bool {
        guard let s = try? CommanderSperre.nehmen(in: o) else { return false }
        s.freigeben(); return true
    }
    private func warteBis(_ bedingung: () -> Bool) async {
        for _ in 0..<200 where !bedingung() { try? await Task.sleep(for: .milliseconds(10)) }
    }

    @Test func ohneLaufSofortUndNeueLaeufeGesperrt() {
        let o = ordner(), w = UpdateWache(ordner: o)
        var gerufen = false
        #expect(!w.aufschieben { gerufen = true })
        #expect(!w.wartet)
        #expect(!gerufen, "ohne Aufschub installiert Sparkle selbst")
        #expect(!frei(o))
        w.zuruecksetzen()
        #expect(frei(o))
    }

    @Test func wartetBisDerLaufFertigIst() async throws {
        let o = ordner(), lauf = try CommanderSperre.nehmen(in: o)
        let w = UpdateWache(ordner: o, takt: .milliseconds(10))
        var gerufen = 0
        #expect(w.aufschieben { gerufen += 1 })
        #expect(w.wartet)
        try await Task.sleep(for: .milliseconds(60))
        #expect(gerufen == 0)
        lauf.freigeben()
        await warteBis { gerufen > 0 }
        try await Task.sleep(for: .milliseconds(40))
        #expect(gerufen == 1)
        #expect(!w.wartet)
        #expect(!frei(o))
        w.zuruecksetzen()
    }

    @Test func abbruchBeendetDasWarten() async throws {
        let o = ordner(), lauf = try CommanderSperre.nehmen(in: o)
        let w = UpdateWache(ordner: o, takt: .milliseconds(10))
        var gerufen = false
        #expect(w.aufschieben { gerufen = true })
        w.zuruecksetzen()
        lauf.freigeben()
        try await Task.sleep(for: .milliseconds(60))
        #expect(!gerufen)
        #expect(!w.wartet)
        #expect(frei(o))
    }

    @Test func sperreBleibtNichtHaengenWennDerNeustartAusbleibt() async {
        let o = ordner(), w = UpdateWache(ordner: o, hoechstensGehalten: .milliseconds(30))
        #expect(!w.aufschieben {})
        await warteBis { frei(o) }
        #expect(frei(o))
    }

    /// Lässt sich die Sperre gar nicht prüfen (Ordner nicht anlegbar), wird NICHT sofort installiert.
    @Test func beiFehlerWirdGewartetStattInstalliert() throws {
        let datei = ordner()
        try Data("x".utf8).write(to: datei)
        defer { try? FileManager.default.removeItem(at: datei) }
        let w = UpdateWache(ordner: datei.appendingPathComponent("unmoeglich"), takt: .seconds(60))
        var gerufen = false
        #expect(w.aufschieben { gerufen = true })
        #expect(w.wartet)
        #expect(!w.haeltSperre)
        #expect(!gerufen)
        w.zuruecksetzen()
    }

    @Test func beendenFragtNurBeiFremdemLauf() throws {
        let o = ordner()
        #expect(!OrdnerwerkAppDelegate.laeuftEinAuftrag(ordner: o, wacheHaeltSperre: false), "frei")
        let lauf = try CommanderSperre.nehmen(in: o)
        #expect(OrdnerwerkAppDelegate.laeuftEinAuftrag(ordner: o, wacheHaeltSperre: false), "ein Lauf hält die Sperre")
        #expect(!OrdnerwerkAppDelegate.laeuftEinAuftrag(ordner: o, wacheHaeltSperre: true), "die Wache selbst hält sie")
        lauf.freigeben()
        #expect(!OrdnerwerkAppDelegate.laeuftEinAuftrag(ordner: o, wacheHaeltSperre: false))
    }

    /// Verschwindet die Ansicht mitten im Lauf, hält der laufende Prozess die Sperre weiter, bis er fertig ist.
    @Test func laufHaeltDieSperreAuchOhneAnsicht() async throws {
        let o = ordner()
        weak var schwach: AktionsSperrenHalter?
        do {
            let halter = AktionsSperrenHalter(ordner: o)
            #expect(halter.nehmen(grund: "Test"))
            schwach = halter
            let runner = RsyncRunner()
            runner.starte(rsync: RsyncInfo(pfad: "/bin/sleep", versionsZeile: "", art: .openrsync), argumente: ["0.4"], halten: halter)
        }
        try await Task.sleep(for: .milliseconds(150))
        #expect(!frei(o), "Runner und Ansicht sind weg, sleep läuft noch")
        #expect(schwach != nil)
        await warteBis { frei(o) }
        #expect(frei(o), "nach dem Ende des Prozesses frei")
    }
}

@MainActor @Suite struct UpdateErsteFrageTests {
    @Test func ersteFrageNurOhneAntwort() throws {
        let name = "ordnerwerk-test-\(UUID().uuidString)"
        let d = try #require(UserDefaults(suiteName: name))
        defer { d.removePersistentDomain(forName: name) }
        #expect(UpdateSteuerung.ersteFrageNoetig(d))
        d.set(false, forKey: UpdateSteuerung.antwortSchluessel)
        #expect(!UpdateSteuerung.ersteFrageNoetig(d), "„Nein“ ist auch eine Antwort")
    }

    /// Sparkles eigene Erstfrage hat „Ja“ als Standard; der Delegat schaltet sie ab.
    @Test func sparklesErstfrageIstAus() {
        let d = UpdateDelegat(nil)
        let sel = NSSelectorFromString("updaterShouldPromptForPermissionToCheckForUpdates:")
        #expect(d.responds(to: sel), "sonst fragt Sparkle selbst, mit „Ja“ vorgewählt")
    }
}

@Suite struct UpdateSkriptHelferTests {
    private func pfad(_ eingabe: String) throws -> String {
        let q = eingabe.replacingOccurrences(of: "'", with: "'\\''")
        return try gemeinsam("pfad_aus_eingabe '\(q)'").ausgabe.trimmingCharacters(in: .newlines)
    }

    @Test func hineingezogenePfade() throws {
        #expect(try pfad(#"/a/Ordner\ mit\ Leer/test\ \(1\).eddsa "#) == "/a/Ordner mit Leer/test (1).eddsa")
        #expect(try pfad(#"/a/it\'s.eddsa"#) == "/a/it's.eddsa")
        #expect(try pfad(#"/a/a\&b.eddsa  "#) == "/a/a&b.eddsa")
        #expect(try pfad(#""/a/b c.eddsa""#) == "/a/b c.eddsa")
        #expect(try pfad("'/a/b c.eddsa'") == "/a/b c.eddsa")
        #expect(try pfad("~/x y.eddsa") == NSHomeDirectory() + "/x y.eddsa")
        #expect(try pfad("") == "")
    }

    @Test(arguments: [("ja", true), ("Ja", true), ("J", true), ("JA", true), ("nein", false), ("", false), ("jaa", false)])
    func rueckfrage(antwort: String, ja: Bool) throws {
        let r = try gemeinsam("printf '%s\\n' '\(antwort)' | ja_gefragt Frage")
        #expect((r.status == 0) == ja, "\(r.ausgabe)")
        if !ja { #expect(r.ausgabe.contains("nicht bestätigt")) }
    }

    @Test func ymlMitKommentar() throws {
        let yml = FileManager.default.temporaryDirectory.appendingPathComponent("yml-\(UUID().uuidString).yml")
        defer { try? FileManager.default.removeItem(at: yml) }
        try "  MARKETING_VERSION: \"0.6.0\"   # erste mit Updater\n  X: abc # k\n".write(to: yml, atomically: true, encoding: .utf8)
        #expect(try gemeinsam("YML='\(yml.path)'; aus_yml MARKETING_VERSION; aus_yml X").ausgabe == "0.6.0\nabc\n")
    }
}

/// Probelauf der Skripte mit Wegwerf-Schlüssel. Der Schlüsselbund wird dabei nicht benutzt.
@Suite struct UpdateSkriptTests {
    @Test func probelaufUndAppcast() throws {
        let aus = FileManager.default.temporaryDirectory.appendingPathComponent("probe-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: aus) }
        let r = try starte(["Tools/update-vorbereiten.sh", "--probe", aus.path])
        #expect(r.status == 0, "\(r.ausgabe)")
        #expect(r.ausgabe.contains("PROBE OK"))
        #expect(r.ausgabe.components(separatedBy: "abgelehnt: ").count == 9, "acht Gegenproben")

        let doc = try XMLDocument(contentsOf: aus.appendingPathComponent("appcast.xml"))
        let items = try doc.nodes(forXPath: "/rss/channel/item").compactMap { $0 as? XMLElement }
        #expect(items.count == 2)
        let nummern = items.compactMap { $0.elements(forName: "sparkle:version").first?.stringValue.flatMap { Int($0) } }
        #expect(nummern == [90000, 80000], "neueste zuerst")
        for item in items {
            let anlage = try #require(item.elements(forName: "enclosure").first)
            #expect(anlage.attribute(forName: "url")?.stringValue?.hasPrefix("https://") == true)
            #expect((anlage.attribute(forName: "length")?.stringValue.flatMap { Int($0) } ?? 0) > 0)
            #expect(anlage.attribute(forName: "sparkle:edSignature")?.stringValue?.isEmpty == false)
        }
    }

    @Test(arguments: [["Tools/update-vorbereiten.sh", "0.6.0"], ["Tools/updates-schluessel.sh"], ["Tools/updates-schluessel.sh", "--pruefen", "x"]])
    func echterSchluesselNurVonHand(aufruf: [String]) throws {
        let r = try starte(aufruf)   // ohne Terminal
        #expect(r.status != 0)
        #expect(r.ausgabe.contains("selbst in der Terminal-App"), "\(r.ausgabe)")
    }

    /// In einer Kopie mit Attrappen statt der Bau- und Signierprogramme: Mit Platzhalter bricht release.sh
    /// ab, bevor irgendetwas gebaut, signiert oder der Schlüsselbund gefragt wird.
    @Test func releaseBrichtMitPlatzhalterAb() throws {
        let fm = FileManager.default
        let kopie = fm.temporaryDirectory.appendingPathComponent("release-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: kopie) }
        try fm.createDirectory(at: kopie.appendingPathComponent("Tools"), withIntermediateDirectories: true)
        try fm.createDirectory(at: kopie.appendingPathComponent("Ordnerwerk"), withIntermediateDirectories: true)
        try fm.createDirectory(at: kopie.appendingPathComponent("attrappen"), withIntermediateDirectories: true)
        for datei in ["release.sh", "update-gemeinsam.sh"] {
            try fm.copyItem(at: projektWurzel.appendingPathComponent("Tools/\(datei)"), to: kopie.appendingPathComponent("Tools/\(datei)"))
        }
        try fm.createSymbolicLink(at: kopie.appendingPathComponent("Vendor"), withDestinationURL: projektWurzel.appendingPathComponent("Vendor"))
        try """
            MARKETING_VERSION: "0.6.0"
            CURRENT_PROJECT_VERSION: "60000"
            SUPublicEDKey: "\(UpdateKonfig.platzhalter)"
        """.write(to: kopie.appendingPathComponent("Ordnerwerk/project.yml"), atomically: true, encoding: .utf8)
        for name in ["security", "codesign", "xcodebuild", "xcodegen"] {
            let a = kopie.appendingPathComponent("attrappen/\(name)")
            try "#!/bin/bash\necho ATTRAPPE-\(name)\nexit 99\n".write(to: a, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: a.path)
        }
        let r = try starte(["Tools/release.sh"], pfadVorne: kopie.appendingPathComponent("attrappen").path, ordner: kopie)
        #expect(r.status == 1, "\(r.ausgabe)")
        #expect(r.ausgabe.contains("kein öffentlicher Update-Schlüssel"))
        #expect(!r.ausgabe.contains("ATTRAPPE"))
    }
}
