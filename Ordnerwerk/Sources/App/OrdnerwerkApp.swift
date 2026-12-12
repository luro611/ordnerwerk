import SwiftUI

/// Einstieg: Mit `--auftrag <ID>` läuft ein Auftrag ohne Fenster (Zeitplan), sonst startet die App.
@main
enum OrdnerwerkStart {
    static func main() {
        let a = CommandLine.arguments
        if let id = GeplanterLauf.auftragID(aus: a) { GeplanterLauf.starteUndBeende(id: id, vonHand: GeplanterLauf.vonHand(a), nachholen: GeplanterLauf.nachholen(a)) }
        OrdnerwerkApp.main()
    }
}

struct OrdnerwerkApp: App {
    @State private var speicher = AuftragsSpeicher()
    @NSApplicationDelegateAdaptor(OrdnerwerkAppDelegate.self) private var appDelegate
    @FocusedValue(\.commanderSteuerung) private var commander
    @State private var menue = MenueLeisteEinstellung.shared

    init() {
        AppOrdner.einstellungenUebernehmen()
        // Nur für die Wortmarke (Logo): Instrument Serif.
        if let urls = Bundle.main.urls(forResourcesWithExtension: "otf", subdirectory: nil) {
            CTFontManagerRegisterFontURLs(urls as CFArray, .process, true, nil)
        }
        _ = Sprachwahl.beimStart
        #if DEBUG
        // Nur für die Handprüfung: ORDNERWERK_DUNKEL=1 erzwingt den Dunkelmodus, ohne den Mac umzustellen.
        if ProcessInfo.processInfo.environment["ORDNERWERK_DUNKEL"] == "1" { NSApplication.shared.appearance = NSAppearance(named: .darkAqua) }
        if ProcessInfo.processInfo.environment["ORDNERWERK_HELL"] == "1" { NSApplication.shared.appearance = NSAppearance(named: .aqua) }
        #endif
        // Zuletzt: Sparkle liest die gespeicherten Einstellungen. Hier beginnt auch die tägliche Suche.
        _ = UpdateSteuerung.shared
    }

    var body: some Scene {
        WindowGroup(id: "haupt") {
            ContentView()
                .environment(speicher)
                .frame(minWidth: 1020, minHeight: 620)
        }
        .commands {
            CommandGroup(replacing: .appInfo) {
                InfoMenueKnopf()
            }
            CommandGroup(replacing: .help) {
                UpdateMenueKnopf()
                Divider()
                AnleitungMenueKnopf()
            }
            CommandMenu("nav.commander") {
                Button("cmd.menu.ansehen") { commander?.ansehen() }
                    .keyboardShortcut(KeyEquivalent(Character(UnicodeScalar(NSF3FunctionKey)!)), modifiers: [])
                    .disabled(commander == nil || commander?.blattOffen == true)
                Button("cmd.menu.betrachter") { commander?.betrachterOeffnen() }
                    .keyboardShortcut("y", modifiers: [.command, .option])
                    .disabled(commander == nil)
                Button("cmd.menu.oeffnen") { commander?.oeffnen() }
                    .keyboardShortcut(KeyEquivalent(Character(UnicodeScalar(NSF4FunctionKey)!)), modifiers: [])
                    .disabled(commander == nil || commander?.blattOffen == true)
                Button("cmd.menu.info") { commander?.infoOeffnen() }
                    .keyboardShortcut("i", modifiers: .command)
                    .disabled(commander == nil || commander?.blattOffen == true)
                Button("cmd.menu.suchen") { commander?.sucheOeffnen() }
                    .keyboardShortcut("f", modifiers: .command)
                    .disabled(commander == nil || commander?.blattOffen == true)
                Button("cmd.menu.finder") { commander?.imFinderZeigen() }
                    .disabled(commander == nil)
                Button("cmd.menu.pfadkopieren") { commander?.pfadKopieren() }
                    .disabled(commander == nil)
                Button("cmd.menu.pruefsummen") { commander?.pruefsummenOeffnen() }
                    .disabled(commander == nil || commander?.blattOffen == true)
                Button("cmd.menu.terminal") { commander?.terminalHierOeffnen() }
                    .disabled(commander == nil)
                Divider()
                Button("cmd.menu.kopieren") { commander?.kopierenVorbereiten() }
                    .keyboardShortcut(KeyEquivalent(Character(UnicodeScalar(NSF5FunctionKey)!)), modifiers: [])
                    .disabled(commander == nil || commander?.lauf.aktiv == true || commander?.anfrage != nil)
                Button("cmd.menu.verschieben") { commander?.verschiebenVorbereiten() }
                    .keyboardShortcut(KeyEquivalent(Character(UnicodeScalar(NSF6FunctionKey)!)), modifiers: [])
                    .disabled(commander == nil || commander?.lauf.aktiv == true || commander?.anfrage != nil)
                Button("cmd.menu.umbenennen") { commander?.umbenennenVorbereiten() }
                    .keyboardShortcut(KeyEquivalent(Character(UnicodeScalar(NSF2FunctionKey)!)), modifiers: [])
                    .disabled(commander == nil || commander?.lauf.aktiv == true || commander?.anfrage != nil)
                Button("cmd.menu.ordneranlegen") { commander?.ordnerAnlegenVorbereiten() }
                    .keyboardShortcut(KeyEquivalent(Character(UnicodeScalar(NSF7FunctionKey)!)), modifiers: [])
                    .disabled(commander == nil || commander?.lauf.aktiv == true || commander?.anfrage != nil)
                Button("cmd.menu.papierkorb") { commander?.papierkorbVorbereiten() }
                    .keyboardShortcut(KeyEquivalent(Character(UnicodeScalar(NSF8FunctionKey)!)), modifiers: [])
                    .disabled(commander == nil || commander?.lauf.aktiv == true || commander?.anfrage != nil)
                Divider()
                Button("cmd.menu.vergleichen") { commander?.vergleichen(.standard) }
                    .keyboardShortcut(KeyEquivalent(Character(UnicodeScalar(NSF9FunctionKey)!)), modifiers: [])
                    .disabled(commander == nil || commander?.lauf.aktiv == true || commander?.anfrage != nil || commander?.vergleichLaeuft == true)
                Button("cmd.menu.vergleichen.nurhier") { commander?.vergleichen(.nurHier) }
                    .disabled(commander == nil || commander?.lauf.aktiv == true || commander?.anfrage != nil || commander?.vergleichLaeuft == true)
                Button("cmd.menu.vergleichen.neuere") { commander?.vergleichen(.neuere) }
                    .disabled(commander == nil || commander?.lauf.aktiv == true || commander?.anfrage != nil || commander?.vergleichLaeuft == true)
                Button("cmd.menu.vergleichen.unterschiede") { commander?.vergleichen(.unterschiede) }
                    .disabled(commander == nil || commander?.lauf.aktiv == true || commander?.anfrage != nil || commander?.vergleichLaeuft == true)
                if let c = commander {
                    Toggle("cmd.menu.vergleichen.pruefsumme", isOn: Binding(get: { c.vergleichPruefsumme }, set: { c.vergleichPruefsumme = $0 }))
                }
                Divider()
                Button("cmd.menu.rueckgaengig") { commander?.rueckgaengig() }
                    .keyboardShortcut(KeyEquivalent(Character(UnicodeScalar(NSF10FunctionKey)!)), modifiers: [])
                    .disabled(commander == nil || commander?.letzteAktion == nil || commander?.lauf.aktiv == true || commander?.anfrage != nil)
                Button("cmd.menu.verlauf") { commander?.verlaufOeffnen() }
                    .disabled(commander == nil)
            }
        }

        MenuBarExtra(isInserted: Binding(get: { menue.an }, set: { menue.an = $0 })) {
            MenueLeisteInhalt().environment(speicher)
        } label: {
            MenueLeisteSymbol().environment(speicher)
        }
        .menuBarExtraStyle(.menu)

        Window("about.title", id: "info") {
            InfoView()
        }
        .windowResizability(.contentSize)

        Window("btr.titel", id: "betrachter") {
            BetrachterFenster()
        }
        .defaultSize(width: 1000, height: 680)
        .restorationBehavior(.disabled)

        Window("help.title", id: "anleitung") {
            AnleitungView()
        }

        Settings {
            EinstellungenView()
        }
    }
}

private struct InfoMenueKnopf: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button("about.menu") { openWindow(id: "info") }
    }
}


/// ⌘Q mitten in einem Lauf: erst fragen, dann sauber abbrechen (nie einfach beenden, 10.11).
@MainActor
final class OrdnerwerkAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        UpdateSteuerung.shared.ersteFrageWennNoetig()
        zeigeOffenenLoeschlauf()
    }

    /// Ein Löschlauf, der nicht zu Ende ging (Absturz, Stromausfall): sagen, wie weit er kam.
    private func zeigeOffenenLoeschlauf() {
        let journal = PackenLoeschen.JournalSpeicher.standard
        guard !journal.offene().isEmpty, let s = try? CommanderSperre.nehmen(in: Commander.Journal.standardOrdner) else { return }
        defer { s.freigeben() }
        for l in journal.offene() {
            let n = journal.geloescht(l.id)
            let a = NSAlert()
            a.messageText = tr("pl.offen.titel")
            a.informativeText = tr("pl.offen.text \(n) \(l.dateien.count - n) \(l.zip)")
            a.addButton(withTitle: tr("pl.offen.ok"))
            a.runModal()
            journal.alsGesehen(l)
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if PackenLoeschenRegister.shared.laeuft {
            let a = NSAlert()
            a.messageText = tr("quit.lauf.titel")
            a.informativeText = tr("pl.quit.text")
            a.addButton(withTitle: tr("cmd.quit.weiter"))
            a.addButton(withTitle: tr("quit.lauf.beenden"))
            guard a.runModal() == .alertSecondButtonReturn else { return .terminateCancel }
            guard PackenLoeschenRegister.shared.laeuft else { return .terminateNow }
            PackenLoeschenRegister.shared.abbrechenUndMelden { NSApp.reply(toApplicationShouldTerminate: true) }
            return .terminateLater
        }
        let register = CommanderLaufRegister.shared
        if let st = register.stand {
            let a = NSAlert()
            a.messageText = tr("cmd.quit.titel \(st.erledigt) \(st.gesamt)")
            a.addButton(withTitle: tr("cmd.quit.weiter"))
            a.addButton(withTitle: tr("cmd.quit.beenden"))
            guard a.runModal() == .alertSecondButtonReturn else { return .terminateCancel }
            register.abbrechenUndMelden { NSApp.reply(toApplicationShouldTerminate: true) }
            return .terminateLater
        }
        // Die übrigen Läufe (Spiegeln, Duplikate, Zusammenführen, Papierkorb) halten nur die app-weite Sperre.
        // Auch Sparkle beendet die App manchmal, ohne die Update-Wache zu fragen (Installieren beim Beenden,
        // erneuter Versuch). Darum wird hier noch einmal geschaut (Opus-Prüfung 07.12.2026).
        guard Self.laeuftEinAuftrag(wacheHaeltSperre: UpdateSteuerung.shared.wache.haeltSperre) else { return .terminateNow }
        let a = NSAlert()
        a.messageText = tr("quit.lauf.titel")
        a.informativeText = tr("quit.lauf.text")
        a.addButton(withTitle: tr("cmd.quit.weiter"))
        a.addButton(withTitle: tr("quit.lauf.beenden"))
        return a.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
    }

    /// Hält gerade ein Auftrag die app-weite Sperre? Hält die Update-Wache sie selbst, läuft keiner.
    /// Lässt sich die Sperre aus einem anderen Grund nicht prüfen, wird nicht gefragt (sonst ließe sich die App nie beenden).
    nonisolated static func laeuftEinAuftrag(ordner: URL = Commander.Journal.standardOrdner, wacheHaeltSperre: Bool) -> Bool {
        if wacheHaeltSperre { return false }
        do {
            try CommanderSperre.nehmen(in: ordner).freigeben()
            return false
        } catch CommanderSperre.Fehler.laeuftSchon {
            return true
        } catch {
            return false
        }
    }
}
