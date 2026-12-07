import AppKit
import Combine
import Observation
import Sparkle

/// Verbindet die Oberfläche mit Sparkle. Ohne eingetragenen Schlüssel (und in Tests) wird Sparkle gar nicht erst gestartet.
@MainActor
@Observable
final class UpdateSteuerung {
    static let shared = UpdateSteuerung()

    let eingerichtet: Bool
    let wache = UpdateWache()
    /// Grau, solange Sparkle gerade prüft.
    private(set) var kannSuchen = false
    private(set) var sucheAutomatisch = false
    private(set) var letzteSuche: Date?
    /// Kurze Fehlerangabe der letzten Suche oder Installation (nur in den Einstellungen sichtbar,
    /// eine Suche im Hintergrund meldet sich nie von selbst).
    private(set) var fehler: String?

    @ObservationIgnored private var controller: SPUStandardUpdaterController?
    @ObservationIgnored private var delegat: UpdateDelegat?
    @ObservationIgnored private var abos: Set<AnyCancellable> = []

    private static var laeuftUnterTest: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil || NSClassFromString("XCTestCase") != nil
    }

    init(info: [String: Any] = Bundle.main.infoDictionary ?? [:]) {
        eingerichtet = UpdateKonfig.eingerichtet(info)
        guard eingerichtet, !Self.laeuftUnterTest else { return }
        let delegat = UpdateDelegat(self)
        let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: delegat, userDriverDelegate: nil)
        self.delegat = delegat
        self.controller = controller
        let updater = controller.updater
        // Die Adresse kommt nur aus dem signierten Paket, nie aus gespeicherten Einstellungen.
        updater.clearFeedURLFromUserDefaults()
        letzteSuche = updater.lastUpdateCheckDate
        updater.publisher(for: \.canCheckForUpdates)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] wert in MainActor.assumeIsolated { self?.kannSuchen = wert } }
            .store(in: &abos)
        updater.publisher(for: \.automaticallyChecksForUpdates)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] wert in MainActor.assumeIsolated { self?.sucheAutomatisch = wert } }
            .store(in: &abos)
    }

    func setzeAutomatisch(_ an: Bool) {
        controller?.updater.automaticallyChecksForUpdates = an
        if controller != nil { sucheAutomatisch = an }
    }

    /// Suche von Hand (Menü und Einstellungen).
    func suchen() {
        guard let controller else { return }
        hinweisZumOrt()
        controller.checkForUpdates(nil)
    }

    /// Einmalig, wenn die App nicht in „Programme“ liegt: dann kann Sparkle sie nicht sauber ersetzen.
    private func hinweisZumOrt() {
        let schluessel = "updates.ortHinweisGezeigt"
        guard !UpdateKonfig.liegtInProgramme(Bundle.main.bundleURL),
              !UserDefaults.standard.bool(forKey: schluessel) else { return }
        UserDefaults.standard.set(true, forKey: schluessel)
        let a = NSAlert()
        a.messageText = tr("update.ort.titel")
        a.informativeText = tr("update.ort")
        a.addButton(withTitle: "OK")
        a.runModal()
    }

    fileprivate func zyklusBeendet(_ error: Error?) {
        letzteSuche = controller?.updater.lastUpdateCheckDate
        guard let error else { fehler = nil; return }
        wache.zuruecksetzen()
        fehler = Self.meldung(zu: error)
    }

    /// `nil` für alles, was kein Fehler ist: „keine neue Version“ und „du hast abgebrochen“.
    static func meldung(zu error: Error) -> String? {
        let f = error as NSError
        let harmlos: Set<Int> = [
            Int(SUError.noUpdateError.rawValue),
            Int(SUError.installationCanceledError.rawValue),
            Int(SUError.installationAuthorizeLaterError.rawValue),
        ]
        if f.domain == SUSparkleErrorDomain && harmlos.contains(f.code) { return nil }
        return f.localizedDescription
    }
}

/// Bewusst ohne eigenen Versionsvergleich und ohne eigene Feed-Adresse: beides würde Sparkles Schutz aushebeln
/// (ENTWURF-Updates.md 4.4).
@MainActor
final class UpdateDelegat: NSObject, SPUUpdaterDelegate {
    private weak var steuerung: UpdateSteuerung?

    init(_ steuerung: UpdateSteuerung?) { self.steuerung = steuerung }

    func updater(_ updater: SPUUpdater, shouldPostponeRelaunchForUpdate item: SUAppcastItem,
                 untilInvokingBlock installHandler: @escaping () -> Void) -> Bool {
        // Sparkle ruft den Block nur auf dem Hauptthread auf; die Wache tut das ebenfalls (MainActor).
        nonisolated(unsafe) let installieren = installHandler
        return steuerung?.wache.aufschieben { installieren() } ?? false
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: (any Error)?) {
        steuerung?.zyklusBeendet(error)
    }
}
