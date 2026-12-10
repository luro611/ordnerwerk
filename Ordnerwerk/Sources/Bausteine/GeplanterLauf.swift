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

    /// Startet den Lauf und beendet den Prozess danach (`exit`). Kehrt nie zurück.
    nonisolated static func starteUndBeende(id: UUID, vonHand: Bool) -> Never {
        Task { @MainActor in
            let code = await ausfuehren(auftragID: id, ausloeser: vonHand ? .hand : .zeitplan)
            exit(code)
        }
        dispatchMain()
    }

    /// Gibt 0 zurück, wenn alles gut ging oder bewusst nichts zu tun war, sonst 1.
    static func ausfuehren(
        auftragID: UUID, ausloeser: LaufEintrag.Ausloeser,
        speicher: AuftragsSpeicher = AuftragsSpeicher(), verlauf: VerlaufSpeicher = VerlaufSpeicher(),
        sperreOrdner: URL = Commander.Journal.standardOrdner, meldungen: Bool = true
    ) async -> Int32 {
        guard let a = speicher.auftraege.first(where: { $0.id == auftragID }) else { return 2 }
        let start = Date()

        func fertig(_ ergebnis: LaufEintrag.Ergebnis, code: Int32? = nil, runner: RsyncRunner? = nil, protokoll: String? = nil) async -> Int32 {
            let datei = protokoll.flatMap { verlauf.schreibeProtokoll($0, auftragID: a.id, stempel: Papierkorb.stempel()) }
            let e = LaufEintrag(
                auftragID: a.id, auftragName: a.name, art: .kopie, ausloeser: ausloeser, start: start, ende: Date(),
                exitCode: code, ergebnis: ergebnis,
                neu: runner?.zaehler[.neu] ?? 0, geaendert: runner?.zaehler[.geaendert] ?? 0,
                bytes: runner?.uebertragungsBytes ?? 0, protokoll: datei)
            try? verlauf.schreibe(e)
            verlauf.bereinige(tage: VerlaufSpeicher.gewaehlteTage)
            if meldungen { await Mitteilungen.sende(fuer: e, modus: a.zeitplan.mitteilung) }
            return ergebnis == .ok || ergebnis == .uebersprungen ? 0 : 1
        }

        var istOrdner: ObjCBool = false
        // Ziel nicht da (Platte nicht angeschlossen, Netzlaufwerk getrennt): nichts anlegen, nichts kopieren.
        guard FileManager.default.fileExists(atPath: a.ziel, isDirectory: &istOrdner), istOrdner.boolValue else {
            return await fertig(.zielFehlt)
        }
        guard FileManager.default.fileExists(atPath: a.quelle, isDirectory: &istOrdner), istOrdner.boolValue else {
            return await fertig(.fehler)
        }
        if !Notbremse.pruefeKopie(quelle: a.quelle, ziel: a.ziel).isEmpty { return await fertig(.fehler) }

        guard let pfad = RsyncLocator.bevorzugterPfad(), case .success(let rsync) = await RsyncLocator.pruefen(pfad: pfad),
              let ausnahmen = try? Ausnahmen.lesen(a.ausnahmen),
              let args = try? RsyncArguments.bauen(.kopie, RsyncArguments.Eingabe(
                quelle: a.quelle, ziel: a.ziel, ausnahmen: ausnahmen, gesamtfortschritt: false, art: rsync.art,
                papierkorbStempel: Papierkorb.stempel()))
        else { return await fertig(.fehler) }

        let sperre = AktionsSperrenHalter(ordner: sperreOrdner)
        guard sperre.nehmen(grund: "Ordnerwerk Zeitplan") else { return await fertig(.uebersprungen) }
        defer { sperre.freigeben() }
        do { try Notbremse.markiere(ziel: a.ziel, auftragsID: a.id) } catch { return await fertig(.fehler) }

        let runner = RsyncRunner()
        let (code, abgebrochen): (Int32, Bool) = await withCheckedContinuation { c in
            runner.nachLauf = { code, abg in c.resume(returning: (code, abg)) }
            runner.starte(rsync: rsync, argumente: args, halten: sperre)
            if case .nichtGestartet = runner.zustand { c.resume(returning: (-1, false)) }
        }
        return await fertig(abgebrochen ? .abgebrochen : (code == 0 ? .ok : .fehler), code: code >= 0 ? code : nil,
                            runner: runner, protokoll: runner.protokoll)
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
