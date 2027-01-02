import Foundation
import Observation

/// Verbindet Auftrag, rsync und Sicherheitsprüfungen: vergleichen → kopieren / exakt kopieren.
@MainActor
@Observable
final class VergleichsSteuerung {
    enum LaufArt { case vergleich, vorpruefung, kopie, exakteKopie }

    struct ExaktPruefung: Equatable {
        var verstoesse: [Notbremse.Verstoss]
        var vergleichGueltig: Bool
        var loeschungen: Int
        var zielEintraege: Int
        var tippenNoetig: Bool
        var erlaubt: Bool { verstoesse.isEmpty && vergleichGueltig }
    }

    let runner = RsyncRunner()
    private(set) var stand: VergleichsStand?
    private(set) var laufArt: LaufArt?
    private(set) var meldung: String?
    /// In der Vorschau abgewählte Pfade (nur Modus „Spiegel“): Sie werden beim Kopieren ausgelassen.
    private(set) var abgewaehlt: Set<String> = []

    /// Zahlen des letzten echten Laufs, bis neu verglichen oder der Auftrag gewechselt wird.
    private(set) var bericht: LaufBericht?
    /// Im Ziel fehlt die Markierung dieses Auftrags: Die Exakte Kopie geht erst nach einem „Kopieren“.
    private(set) var markierungFehlt = false

    private var startSchluessel: VergleichsSchluessel?
    private var startZeit = Date()
    /// Exakte Kopie wartet auf den Prüflauf direkt vor dem Start.
    private var wartende: (auftrag: Auftrag, rsync: RsyncInfo, args: [String], erwartet: Set<String>)?
    private var laufAuftrag: Auftrag?
    /// Temporärer leerer Ordner als Vergleichsziel, solange es noch keinen Stand gibt.
    private var leererVergleichsOrdner: URL?
    /// Name des Standes, den der letzte Lauf angelegt hat.
    private(set) var letzterStand: String?
    /// App-weite Aktionssperre (10.15 O7): gehalten von der Vorprüfung bis zum Ende des echten Laufs.
    @ObservationIgnored private let sperre: AktionsSperrenHalter

    /// Verlauf und Protokolle; `nil` (Tests): nichts wird geschrieben.
    @ObservationIgnored private let verlauf: VerlaufSpeicher?
    private var laufStart = Date()
    @ObservationIgnored private let waechter = ZielWaechter()
    /// Das Ziel ist während des letzten echten Laufs verschwunden.
    private var zielWeg = false

    init(sperreOrdner: URL = Commander.Journal.standardOrdner, verlauf: VerlaufSpeicher? = VerlaufSpeicher()) {
        self.verlauf = verlauf
        sperre = AktionsSperrenHalter(ordner: sperreOrdner)
        runner.nachLauf = { [weak self] code, abgebrochen in
            self?.laufBeendet(code: code, abgebrochen: abgebrochen)
        }
    }

    var laeuft: Bool { runner.laeuft }

    /// Ein Kopier- oder Exakte-Kopie-Lauf ist ohne Fehler zu Ende: Die Liste des Vergleichs gilt nicht mehr.
    var kopieAbgeschlossen: Bool {
        (laufArt == .kopie || laufArt == .exakteKopie) && runner.zustand == .fertig
    }

    /// Ist dieser Pfad abgewählt, oder liegt er in einem abgewählten Ordner?
    func istAbgewaehlt(_ pfad: String) -> Bool {
        let p = Self.ohneSchraege(pfad)
        if abgewaehlt.contains(p) { return true }
        return abgewaehlt.contains { p.hasPrefix($0 + "/") }
    }

    /// Nur der Eintrag selbst ist abgewählt (nicht über einen Ordner darüber).
    func istSelbstAbgewaehlt(_ pfad: String) -> Bool { abgewaehlt.contains(Self.ohneSchraege(pfad)) }

    func schalteAbwahl(_ pfad: String) {
        guard !laeuft else { return }
        let p = Self.ohneSchraege(pfad)
        if abgewaehlt.contains(p) { abgewaehlt.remove(p) } else { abgewaehlt.insert(p) }
    }

    func alleWiederAnwaehlen() { abgewaehlt = [] }

    private static func ohneSchraege(_ s: String) -> String {
        var r = s
        while r.hasSuffix("/") { r.removeLast() }
        return r
    }

    func meldungLoeschen() { meldung = nil }
    func melde(_ text: String) { meldung = text }

    // MARK: Vergleichen

    func vergleichen(_ a: Auftrag, rsync: RsyncInfo) {
        meldung = nil
        abgewaehlt = []
        bericht = nil
        markierungFehlt = false
        guard let ausnahmen = lese(a) else { return }
        var eingabe = eingabeFuer(a, ausnahmen: ausnahmen, rsync: rsync)
        if a.ssh != nil {
            guard let v = sshVorbereiten(a, rsync) else { return }
            eingabe.ssh = v
        } else if a.modus == .staende {
            // Gegen den neuesten Stand vergleichen; ohne Stand gegen einen leeren Ordner (alles ist neu).
            guard rsync.art == .rsync else { meldung = tr("err.staende.rsync3"); return }
            let (pfad, leer) = Staende.vergleichsZiel(ziel: a.ziel)
            eingabe.ziel = pfad; eingabe.staende = true
            leererVergleichsOrdner = leer
        }
        guard let args = baue(.vergleich, eingabe) else { raeumeLeerenOrdnerAuf(); return }
        guard istOrdner(a.quelle) else { meldung = tr("err.sourcenotdir"); raeumeLeerenOrdnerAuf(); return }
        stand = nil
        startZeit = Date()
        startSchluessel = VergleichsSchluessel.erstellen(auftragsID: a.id, quelle: a.quelle, ziel: a.ziel, ausnahmen: ausnahmen, rsync: rsync, vergleichsart: a.vergleichsKennung)
        laufArt = .vergleich
        laufAuftrag = a
        runner.starte(rsync: rsync, argumente: args)
    }

    /// Gilt der letzte Vergleich noch für genau diese Eingaben?
    func vergleichGueltig(_ a: Auftrag, rsync: RsyncInfo?) -> Bool {
        guard let stand, let rsync, let ausnahmen = try? Ausnahmen.lesen(a.ausnahmen) else { return false }
        let jetzt = VergleichsSchluessel.erstellen(auftragsID: a.id, quelle: a.quelle, ziel: a.ziel, ausnahmen: ausnahmen, rsync: rsync, vergleichsart: a.vergleichsKennung)
        return stand.istGueltig(fuer: jetzt)
    }

    // MARK: Kopieren (ohne Löschen)

    func kopieren(_ a: Auftrag, rsync: RsyncInfo) {
        meldung = nil
        guard vergleichGueltig(a, rsync: rsync) else { meldung = tr("err.stale"); return }
        guard let ausnahmen = lese(a) else { return }
        var kopierEingabe = eingabeFuer(a, ausnahmen: ausnahmen, rsync: rsync)
        if a.modus == .spiegel { kopierEingabe.abgewaehlt = Array(abgewaehlt) }
        if a.ssh != nil {
            guard let v = sshVorbereiten(a, rsync) else { return }
            kopierEingabe.ssh = v
        }
        guard let args = baue(.kopie, kopierEingabe) else { return }
        if a.ssh == nil, let v = Notbremse.pruefeKopie(quelle: a.quelle, ziel: a.ziel).first { meldung = Self.text(fuer: v); return }
        guard nimmSperre() else { return }
        if a.ssh == nil {
            do { try Notbremse.markiere(ziel: a.ziel, auftragsID: a.id) }
            catch { meldung = tr("err.marker") + " " + error.localizedDescription; sperre.freigeben(); return }
        }
        var echteArgs = args
        if a.modus == .staende {
            do { echteArgs = try Staende.kopierArgumente(a, rsync: rsync, ausnahmen: ausnahmen) }
            catch Staende.Fehler.rsyncZuAlt { meldung = tr("err.staende.rsync3"); sperre.freigeben(); return }
            catch Staende.Fehler.keineHardlinks { meldung = tr("err.staende.hardlinks"); sperre.freigeben(); return }
            catch { meldung = tr("err.staende.vorbereiten"); sperre.freigeben(); return }
        }
        letzterStand = nil
        starteEchtenLauf(.kopie, a, rsync, echteArgs)
    }

    // MARK: Exakte Kopie (mit --delete)

    func pruefeExakt(_ a: Auftrag, rsync: RsyncInfo) async -> ExaktPruefung {
        let ausnahmen = (try? Ausnahmen.lesen(a.ausnahmen)) ?? []
        var verstoesse = Notbremse.pruefeExakteKopie(quelle: a.quelle, ziel: a.ziel, ausnahmen: ausnahmen, auftragsID: a.id)
        if rsync.art == .openrsync { verstoesse.insert(.rsyncZuAlt, at: 0) }
        let loeschungen = stand?.loeschungen ?? 0
        let ziel = a.ziel
        let eintraege = await Task.detached { Notbremse.zaehleZielEintraege(ziel: ziel, ausnahmen: ausnahmen) }.value
        return ExaktPruefung(
            verstoesse: verstoesse,
            vergleichGueltig: vergleichGueltig(a, rsync: rsync),
            loeschungen: loeschungen,
            zielEintraege: eintraege,
            tippenNoetig: Notbremse.erfordertTippen(loeschungen: loeschungen, zielEintraege: eintraege)
        )
    }

    func exakteKopie(_ a: Auftrag, rsync: RsyncInfo) {
        meldung = nil
        guard a.ssh == nil else { meldung = tr("err.ssh.nurkopie"); return }
        guard a.modus == .spiegel else { meldung = tr("err.staende.exakt"); return }
        guard abgewaehlt.isEmpty else { meldung = tr("sel.exact"); return }
        guard vergleichGueltig(a, rsync: rsync), let stand else { meldung = tr("err.stale"); return }
        guard let ausnahmen = lese(a) else { return }
        // Sicherheitsprüfung direkt vor dem Start noch einmal, nicht nur beim Vergleich.
        var verstoesse = Notbremse.pruefeExakteKopie(quelle: a.quelle, ziel: a.ziel, ausnahmen: ausnahmen, auftragsID: a.id)
        if rsync.art == .openrsync { verstoesse.insert(.rsyncZuAlt, at: 0) }
        guard verstoesse.isEmpty else { meldung = Self.text(fuer: verstoesse.first!); return }
        let eingabe = eingabeFuer(a, ausnahmen: ausnahmen, rsync: rsync)
        guard let args = baue(.exakteKopie(maxLoeschungen: stand.loeschungen), eingabe),
              let pruefArgs = baue(.vergleich, eingabe) else { return }
        guard nimmSperre() else { return }
        // Prüflauf direkt vor dem Löschen: Die Löschliste muss genau die sein, die Lutz gesehen hat.
        wartende = (a, rsync, args, stand.loeschPfade)
        laufArt = .vorpruefung
        laufAuftrag = a
        startSchluessel = nil
        runner.starte(rsync: rsync, argumente: pruefArgs, halten: sperre)
        gibSperreFreiWennNichtGestartet()
    }

    /// Wechsel des Auftrags: Liste, Protokoll und Vergleich des vorigen Auftrags verschwinden.
    func zuruecksetzen() {
        if laufArt == .vorpruefung {
            // Auftragswechsel mitten im Prüflauf: Der echte Lauf darf nicht mehr folgen.
            wartende = nil
            runner.abbrechen()
        }
        guard !laeuft else { return }
        runner.zuruecksetzen()
        stand = nil
        abgewaehlt = []
        bericht = nil
        meldung = nil
        laufArt = nil
        wartende = nil
    }

    func abbrechen() { runner.abbrechen() }

    private func raeumeLeerenOrdnerAuf() {
        if let u = leererVergleichsOrdner { try? FileManager.default.removeItem(at: u) }
        leererVergleichsOrdner = nil
    }

    // MARK: Intern

    private func starteEchtenLauf(_ art: LaufArt, _ a: Auftrag, _ rsync: RsyncInfo, _ args: [String]) {
        laufArt = art
        laufAuftrag = a
        startSchluessel = nil
        bericht = nil
        laufStart = Date()
        zielWeg = false
        runner.starte(rsync: rsync, argumente: args, halten: sperre)
        gibSperreFreiWennNichtGestartet()
        if runner.laeuft, a.ssh == nil { waechter.starte(ziel: a.ziel, runner: runner) }
    }

    /// Nimmt die Sperre für einen verändernden Lauf; sonst Meldung „Es läuft schon eine Aktion.“.
    func nimmSperre() -> Bool {
        guard sperre.nehmen(grund: "Ordnerwerk Spiegeln") else { meldung = AktionsSperrenHalter.meldung; return false }
        return true
    }

    func gibSperreFrei() { sperre.freigeben() }

    private func gibSperreFreiWennNichtGestartet() {
        if case .nichtGestartet = runner.zustand { sperre.freigeben() }
    }

    private func laufBeendet(code: Int32, abgebrochen: Bool) {
        guard let art = laufArt else { return }
        switch art {
        case .vergleich:
            raeumeLeerenOrdnerAuf()
            if let schluessel = startSchluessel, !abgebrochen {
                let pfade = Set(runner.eintraege.filter { $0.zustand == .nurImZiel }.map(\.pfad))
                // Alter zählt ab dem Ende des Vergleichs; vor dem Löschen läuft ohnehin ein Prüflauf.
                stand = VergleichsStand(schluessel: schluessel, zeitpunkt: Date(), exitCode: code, loeschPfade: pfade)
                if code == 0, let a = laufAuftrag, a.ssh == nil {
                    markierungFehlt = !Notbremse.hatMarke(ziel: a.ziel, auftragsID: a.id)
                }
                if code != 0 { meldung = (laufAuftrag?.ssh != nil && SSHDateien.verbindungsCodes.contains(code) ? tr(String.LocalizationValue(SSHDateien.meldungsSchluessel(code: code, protokoll: runner.protokoll))) : tr("err.compare")) + " (rsync \(code))" }
            }
        case .vorpruefung:
            guard let w = wartende else { sperre.freigeben(); return }
            wartende = nil
            guard laufAuftrag?.id == w.auftrag.id else { sperre.freigeben(); return }
            let jetzt = Set(runner.eintraege.filter { $0.zustand == .nurImZiel }.map(\.pfad))
            if code == 0, !abgebrochen, jetzt == w.erwartet {
                starteEchtenLauf(.exakteKopie, w.auftrag, w.rsync, w.args)
            } else {
                sperre.freigeben()
                stand = nil
                if !abgebrochen { meldung = tr("err.changed") }
            }
        case .kopie, .exakteKopie:
            // Modus „Mit Ständen“: erst nach einem fehlerfreien Lauf wird aus `laufend.unfertig` ein Stand.
            if art == .kopie, let a = laufAuftrag, a.modus == .staende, code == 0, !abgebrochen {
                letzterStand = Staende.abschliessen(ziel: a.ziel)
                if letzterStand == nil { meldung = tr("err.staende.abschluss") }
            }
            waechter.beende()
            if laufAuftrag?.ssh != nil { zielWeg = !abgebrochen && SSHDateien.verbindungsCodes.contains(code) }
            else { zielWeg = waechter.verloren || (code != 0 && !abgebrochen && !ZielWaechter.zielNochDa(laufAuftrag?.ziel ?? "")) }
            sperre.freigeben()
            abgewaehlt = []
            stand = nil   // Ziel hat sich geändert: neu vergleichen
            if code == 25 { meldung = tr("err.maxdelete") }
            else if zielWeg { meldung = tr(String.LocalizationValue(laufAuftrag?.ssh != nil ? SSHDateien.meldungsSchluessel(code: code, protokoll: runner.protokoll) : "err.zielweg")) }
            else if !abgebrochen, code == 23 || code == 24, runner.fehlerZeilen.contains(where: { $0.contains("Device not configured") || $0.contains("Input/output error") || $0.contains("Socket is not connected") }) { meldung = tr("err.quellweg") }
            else if code != 0 && !abgebrochen { meldung = tr("err.run") + " (rsync \(code))" }
            // Ein Stand, der sich nicht abschließen ließ, ist trotz rsync-Code 0 kein Erfolg.
            let standFehlt = art == .kopie && laufAuftrag?.modus == .staende && letzterStand == nil
            bericht = LaufBericht(
                eintraege: runner.eintraege, exakt: art == .exakteKopie,
                ergebnis: zielWeg ? .zielFehlt : (abgebrochen ? .abgebrochen : (code == 0 && !standFehlt ? .ok : .fehler)),
                dauer: Date().timeIntervalSince(laufStart), ssh: laufAuftrag?.ssh != nil)
            speichereVerlauf(art: art, code: code, abgebrochen: abgebrochen)
        }
    }

    /// Protokoll und Verlaufseintrag eines echten Laufs.
    private func speichereVerlauf(art: LaufArt, code: Int32, abgebrochen: Bool) {
        guard let a = laufAuftrag, let verlauf else { return }
        let datei = verlauf.schreibeProtokoll(runner.protokoll, auftragID: a.id, stempel: Self.stempel())
        let e = LaufEintrag(
            auftragID: a.id, auftragName: a.name, art: art == .exakteKopie ? .exakteKopie : .kopie, ausloeser: .hand,
            start: laufStart, ende: Date(), exitCode: code,
            ergebnis: zielWeg ? .zielFehlt : (abgebrochen ? .abgebrochen : (code == 0 ? .ok : .fehler)),
            neu: bericht?.neu ?? 0, geaendert: bericht?.geaendert ?? 0,
            geloescht: bericht?.geloescht ?? 0, bytes: bericht?.bytes ?? 0, protokoll: datei, stand: letzterStand)
        try? verlauf.schreibe(e)
        verlauf.bereinige(tage: VerlaufSpeicher.gewaehlteTage)
    }

    /// Schreibt die ssh-Konfiguration und prüft Schlüssel und Vertrauen; sonst Meldung für die Oberfläche.
    private func sshVorbereiten(_ a: Auftrag, _ rsync: RsyncInfo) -> RsyncArguments.SSHVerbindung? {
        guard rsync.art == .rsync else { meldung = tr("err.ssh.rsync3"); return nil }
        do { return try SSHDateien.vorbereiten(a) }
        catch SSHZiel.Fehler.schluesselFehlt { meldung = tr("err.ssh.key") }
        catch SSHZiel.Fehler.nichtVertraut { meldung = tr("err.ssh.trust") }
        catch { meldung = tr("err.ssh.input") }
        return nil
    }

    private func lese(_ a: Auftrag) -> [String]? {
        do { return try Ausnahmen.lesen(a.ausnahmen) }
        catch Ausnahmen.Fehler.ungueltig(let z) { meldung = tr("err.exclude") + " " + z; return nil }
        catch { meldung = error.localizedDescription; return nil }
    }

    private func eingabeFuer(_ a: Auftrag, ausnahmen: [String], rsync: RsyncInfo) -> RsyncArguments.Eingabe {
        RsyncArguments.Eingabe(
            quelle: a.quelle, ziel: a.ziel, ausnahmen: ausnahmen,
            gesamtfortschritt: rsync.kannGesamtfortschritt, art: rsync.art, papierkorbStempel: Self.stempel(),
            pruefsumme: a.pruefsumme, zeittoleranz: a.zeittoleranz
        )
    }

    private func baue(_ modus: RsyncArguments.Modus, _ e: RsyncArguments.Eingabe) -> [String]? {
        do { return try RsyncArguments.bauen(modus, e) }
        catch RsyncArguments.Fehler.leererPfad { meldung = tr("err.nopaths") }
        catch { meldung = tr("err.absolute") }
        return nil
    }

    private func istOrdner(_ pfad: String) -> Bool {
        var d: ObjCBool = false
        return FileManager.default.fileExists(atPath: pfad, isDirectory: &d) && d.boolValue
    }

    static func stempel() -> String { Papierkorb.stempel() }

    static func text(fuer v: Notbremse.Verstoss) -> String {
        switch v {
        case .pfadUngueltig: tr("verstoss.pfad")
        case .zielGesperrt: tr("verstoss.ziel")
        case .gleicherOrdner: tr("verstoss.gleich")
        case .ineinander: tr("verstoss.ineinander")
        case .quelleNichtLesbar: tr("verstoss.lesbar")
        case .quelleLeer: tr("verstoss.leer")
        case .markierungFehlt: tr("verstoss.marker")
        case .rsyncZuAlt: tr("verstoss.oldrsync")
        }
    }
}

func tr(_ key: String.LocalizationValue) -> String { String(localized: key) }
