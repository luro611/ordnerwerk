import Foundation
import UserNotifications

/// Ein Lauf ohne Fenster: wird von launchd (Zeitplan) oder von „Jetzt ausführen“ mit `--auftrag <ID>` gestartet.
/// Es wird nur kopiert, nie gelöscht. Alle Schutzregeln des Kopierens gelten (Notbremse, Aktionssperre, Ziel muss da sein).
@MainActor
enum GeplanterLauf {
    /// `--auftrag <ID>` in den Programmargumenten; `--hand` markiert „Jetzt ausführen“.
    nonisolated static func auftragID(aus argumente: [String]) -> UUID? {
        guard let i = argumente.firstIndex(of: "--auftrag"), argumente.indices.contains(i + 1) else { return nil }
        return UUID(uuidString: argumente[i + 1])
    }

    nonisolated static func vonHand(_ argumente: [String]) -> Bool { argumente.contains("--hand") }

    /// `--nachholen`: Start durch den Zeitplan mit Nachholen; die App prüft selbst, ob ein Termin fehlt (siehe `Nachholen`).
    nonisolated static func nachholen(_ argumente: [String]) -> Bool { argumente.contains("--nachholen") }

    /// Startet den Lauf und beendet den Prozess danach (`exit`). Kehrt nie zurück.
    nonisolated static func starteUndBeende(id: UUID, vonHand: Bool, nachholen: Bool = false) -> Never {
        Task { @MainActor in
            let code = await ausfuehren(auftragID: id, ausloeser: vonHand ? .hand : .zeitplan, nachholen: nachholen && !vonHand)
            // Läuft ein Lauf, prüfen wir nebenbei, ob irgendwo etwas überfällig ist (höchstens eine Mitteilung je Auftrag und Tag).
            await Ueberfaellig.melden(auftraege: AuftragsSpeicher().auftraege, eintraege: VerlaufSpeicher().lade())
            exit(code)
        }
        dispatchMain()
    }

    /// Gibt 0 zurück, wenn alles gut ging oder bewusst nichts zu tun war, sonst 1.
    static func ausfuehren(
        auftragID: UUID, ausloeser: LaufEintrag.Ausloeser,
        speicher: AuftragsSpeicher = AuftragsSpeicher(), verlauf: VerlaufSpeicher = VerlaufSpeicher(),
        sperreOrdner: URL = Commander.Journal.standardOrdner, meldungen: Bool = true, nachholen: Bool = false
    ) async -> Int32 {
        await ausfuehrenMitErgebnis(auftragID: auftragID, ausloeser: ausloeser, speicher: speicher, verlauf: verlauf, sperreOrdner: sperreOrdner, meldungen: meldungen, nachholen: nachholen).code
    }

    /// Wie `ausfuehren`, nennt aber auch das Ergebnis (die Folge braucht den Unterschied zwischen „fertig“ und „übersprungen“).
    static func ausfuehrenMitErgebnis(
        auftragID: UUID, ausloeser: LaufEintrag.Ausloeser,
        speicher: AuftragsSpeicher = AuftragsSpeicher(), verlauf: VerlaufSpeicher = VerlaufSpeicher(),
        sperreOrdner: URL = Commander.Journal.standardOrdner, meldungen: Bool = true, nachholen: Bool = false,
        netzVerbinden: @Sendable (String) async -> NetzLaufwerk.Ergebnis = { await NetzLaufwerk.verbinden($0) }
    ) async -> (code: Int32, ergebnis: LaufEintrag.Ergebnis?) {
        guard let a = speicher.auftraege.first(where: { $0.id == auftragID }) else { return (2, nil) }
        let start = Date()

        // Nachhol-Start: Fehlt wirklich ein Lauf? Sonst still beenden (kein Eintrag, keine Mitteilung).
        var bekannt: Set<LaufEintrag.Ergebnis> = []
        if nachholen {
            switch Nachholen.entscheide(plan: a.zeitplan, jetzt: start, eintraege: verlauf.lade().filter { $0.auftragID == a.id }) {
            case .nichtsTun: return (0, nil)
            case .laufen(_, let b): bekannt = b
            }
        }

        func fertig(_ ergebnis: LaufEintrag.Ergebnis, code: Int32? = nil, runner: RsyncRunner? = nil, protokoll: String? = nil, stand: String? = nil) async -> (code: Int32, ergebnis: LaufEintrag.Ergebnis?) {
            // Stille Wiederholung (Nachholen): derselbe Fehlschlag steht schon im Verlauf, nichts Neues eintragen.
            if bekannt.contains(ergebnis) { return (0, ergebnis) }
            let datei = protokoll.flatMap { verlauf.schreibeProtokoll($0, auftragID: a.id, stempel: Papierkorb.stempel()) }
            let zahlen = LaufBericht(eintraege: runner?.eintraege ?? [], exakt: false, ergebnis: .ok, dauer: 0)
            let e = LaufEintrag(
                auftragID: a.id, auftragName: a.name, art: .kopie, ausloeser: ausloeser, start: start, ende: Date(),
                exitCode: code, ergebnis: ergebnis,
                neu: zahlen.neu, geaendert: zahlen.geaendert,
                bytes: zahlen.bytes, protokoll: datei, stand: stand)
            try? verlauf.schreibe(e)
            verlauf.bereinige(tage: VerlaufSpeicher.gewaehlteTage)
            if meldungen { await Mitteilungen.sende(fuer: e, modus: a.zeitplan.mitteilung) }
            return (ergebnis == .ok || ergebnis == .uebersprungen ? 0 : 1, ergebnis)
        }

        var istOrdner: ObjCBool = false
        let server = a.ssh != nil
        // Netzlaufwerk vor dem Lauf verbinden, wenn Quelle oder Ziel fehlt (ohne Fenster, Anmeldung aus dem Schlüsselbund).
        if !a.netzlaufwerk.isEmpty, !FileManager.default.fileExists(atPath: a.quelle) || (!server && !FileManager.default.fileExists(atPath: a.ziel)) {
            _ = await netzVerbinden(a.netzlaufwerk)
        }
        if !server {
            // Ziel nicht da (Platte nicht angeschlossen, Netzlaufwerk getrennt): nichts anlegen, nichts kopieren.
            guard FileManager.default.fileExists(atPath: a.ziel, isDirectory: &istOrdner), istOrdner.boolValue else {
                return await fertig(.zielFehlt)
            }
        }
        guard FileManager.default.fileExists(atPath: a.quelle, isDirectory: &istOrdner), istOrdner.boolValue else {
            // Liegt die Quelle auf einem Netzlaufwerk, das sich nicht verbinden ließ, heißt das „nicht erreichbar“ (wird später nachgeholt).
            return await fertig(a.netzlaufwerk.isEmpty ? .fehler : .zielFehlt)
        }
        if !server, !Notbremse.pruefeKopie(quelle: a.quelle, ziel: a.ziel).isEmpty { return await fertig(.fehler) }

        guard let pfad = RsyncLocator.bevorzugterPfad(), case .success(let rsync) = await RsyncLocator.pruefen(pfad: pfad),
              let ausnahmen = try? Ausnahmen.lesen(a.ausnahmen)
        else { return await fertig(.fehler) }

        let sperre = AktionsSperrenHalter(ordner: sperreOrdner)
        guard sperre.nehmen(grund: "Ordnerwerk Zeitplan") else { return await fertig(.uebersprungen) }
        defer { sperre.freigeben() }
        if !server { do { try Notbremse.markiere(ziel: a.ziel, auftragsID: a.id) } catch { return await fertig(.fehler) } }
        // Beide Modi: Spiegel kopiert ins Ziel, „Mit Ständen“ in einen neuen Stand. Nie mit Löschen.
        guard let args = try? Staende.kopierArgumente(a, rsync: rsync, ausnahmen: ausnahmen, fortschritt: false) else { return await fertig(.fehler) }

        let runner = RsyncRunner()
        let waechter = ZielWaechter()
        let (code, abgebrochen): (Int32, Bool) = await withCheckedContinuation { c in
            runner.nachLauf = { code, abg in c.resume(returning: (code, abg)) }
            runner.starte(rsync: rsync, argumente: args, halten: sperre)
            if case .nichtGestartet = runner.zustand { c.resume(returning: (-1, false)) } else if !server { waechter.starte(ziel: a.ziel, runner: runner) }
        }
        waechter.beende()
        // Server: ssh (255), Zeitüberschreitung (30) oder Protokollabbruch (12) heißt: Verbindung weg oder Anmeldung abgelehnt.
        let zielWeg = server ? (!abgebrochen && SSHDateien.verbindungsCodes.contains(code))
            : (waechter.verloren || (code != 0 && !abgebrochen && !ZielWaechter.zielNochDa(a.ziel)))
        var standName: String?
        var ergebnis: LaufEintrag.Ergebnis = zielWeg ? .zielFehlt : (abgebrochen ? .abgebrochen : (code == 0 ? .ok : .fehler))
        if a.modus == .staende, ergebnis == .ok {
            standName = Staende.abschliessen(ziel: a.ziel)
            if standName == nil { ergebnis = .fehler }
        }
        return await fertig(ergebnis, code: code >= 0 ? code : nil, runner: runner, protokoll: runner.protokoll, stand: standName)
    }
}

/// Mitteilungen der Mitteilungszentrale (nur für geplante und „Jetzt ausführen“-Läufe).
enum Mitteilungen {
    /// Einmal beim Einschalten eines Plans aus der Oberfläche: macOS fragt dann nach der Erlaubnis.
    static func erlaubnisErfragen() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func soll(_ ergebnis: LaufEintrag.Ergebnis, modus: Zeitplan.Mitteilung) -> Bool {
        switch modus {
        case .nie: false
        case .immer: true
        case .fehler: ergebnis != .ok && ergebnis != .uebersprungen
        }
    }

    static func titel(_ e: LaufEintrag) -> String {
        switch e.ergebnis {
        case .ok: tr("notify.ok \(e.auftragName)")
        case .fehler: tr("notify.fehler \(e.auftragName)")
        case .abgebrochen: tr("notify.abgebrochen \(e.auftragName)")
        case .zielFehlt: tr("notify.zielfehlt \(e.auftragName)")
        case .uebersprungen: tr("notify.uebersprungen \(e.auftragName)")
        }
    }

    static func sende(fuer e: LaufEintrag, modus: Zeitplan.Mitteilung) async {
        guard soll(e.ergebnis, modus: modus) else { return }
        let c = UNUserNotificationCenter.current()
        let s = await c.notificationSettings()
        guard s.authorizationStatus == .authorized || s.authorizationStatus == .provisional else { return }
        let inhalt = UNMutableNotificationContent()
        inhalt.title = titel(e)
        if e.ergebnis == .ok {
            inhalt.body = tr("notify.zahlen \(e.neu) \(e.geaendert)")
        } else if let code = e.exitCode {
            inhalt.body = tr("notify.code \(Int(code))")
        }
        try? await c.add(UNNotificationRequest(identifier: e.id.uuidString, content: inhalt, trigger: nil))
    }
}
