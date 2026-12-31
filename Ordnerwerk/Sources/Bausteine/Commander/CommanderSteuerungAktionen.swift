import Foundation
import AppKit

/// Kopieren im Commander (Schritt 3): F5 und Drop starten sofort, wenn der Plan keine Entscheidung braucht; sonst öffnet das Bestätigungsblatt.
/// Plan, Journal, Sperre und Ausführung stecken im Ausführer (Schritt S); hier liegt nur der Ablauf zwischen Oberfläche und Logik.
extension CommanderSteuerung {

    // MARK: Vorbereiten (F5, Drop)

    /// Die Einträge, auf die F5 wirkt: die markierten des aktiven Panels, sonst der Eintrag unter dem Cursor. „..“ nie.
    func quellenFuerAktion(in p: CommanderPanel) -> [CommanderQuelle] {
        let eintraege: [Commander.Eintrag]
        if !p.markierte.isEmpty { eintraege = p.markierte }
        else if let e = p.eintrag(zeile: p.cursor) { eintraege = [e] }
        else { eintraege = [] }
        let basis = Commander.Pfad(p.pfad)
        return eintraege.map { CommanderQuelle(pfad: basis.anhaengen($0.bytes), inode: $0.inode, geraet: $0.geraet, name: $0.name) }
    }

    /// F5: markierte Einträge des aktiven Panels in den Ordner des anderen Panels kopieren.
    func kopierenVorbereiten(von seite: CommanderPanel.Seite? = nil) { vorbereiten(.kopieren, von: seite) }

    /// F6: markierte Einträge des aktiven Panels in den Ordner des anderen Panels verschieben (immer mit Bestätigungsblatt).
    func verschiebenVorbereiten(von seite: CommanderPanel.Seite? = nil) { vorbereiten(.verschieben, von: seite) }

    /// F8: markierte Einträge des aktiven Panels in den Papierkorb (immer mit Bestätigungsblatt). Im Papierkorb selbst gesperrt.
    func papierkorbVorbereiten(von seite: CommanderPanel.Seite? = nil) { vorbereiten(.papierkorb, von: seite) }

    /// Liegt einer der Einträge im Papierkorb (irgendeines Volumes)? Dort ist F8 gesperrt (10.5: Herausholen ja, Weglegen nein).
    func imPapierkorb(_ quellen: [CommanderQuelle]) -> Bool {
        quellen.contains { CommanderSchutz.einstufenEintrag($0.pfad.text, umgebung: umgebungQuelle()).imPapierkorb }
    }

    /// F2 / ⇧F6: den Eintrag unter dem Cursor umbenennen (immer nur einen; „..“ nie). Das Blatt fragt nach dem neuen Namen.
    func umbenennenVorbereiten(von seite: CommanderPanel.Seite? = nil) {
        let von = panel(seite ?? aktiv)
        guard anfrage == nil, metadatenAuftrag == nil, !lauf.aktiv, von.zustand == .fertig, !von.pfad.isEmpty, let e = von.eintrag(zeile: von.cursor) else { return }
        let q = CommanderQuelle(pfad: Commander.Pfad(von.pfad).anhaengen(e.bytes), inode: e.inode, geraet: e.geraet, name: e.name)
        starteAnfrage(.umbenennen, quellen: [q], ziel: "", basis: von.pfad, quellSeite: von.seite, neuerName: e.name)
    }

    /// F7: einen Ordner im Ordner des aktiven Panels anlegen. Das Blatt fragt nach dem Namen.
    func ordnerAnlegenVorbereiten(von seite: CommanderPanel.Seite? = nil) {
        let von = panel(seite ?? aktiv)
        guard anfrage == nil, metadatenAuftrag == nil, !lauf.aktiv, von.zustand == .fertig, !von.pfad.isEmpty else { return }
        starteAnfrage(.ordnerAnlegen, quellen: [], ziel: von.pfad, basis: von.pfad, quellSeite: von.seite, neuerName: "")
    }

    private func vorbereiten(_ aktion: Commander.Aktion, von seite: CommanderPanel.Seite?) {
        let von = panel(seite ?? aktiv)
        if aktion == .papierkorb {
            guard anfrage == nil, metadatenAuftrag == nil, !lauf.aktiv, von.zustand == .fertig, !von.pfad.isEmpty else { return }
            let quellen = quellenFuerAktion(in: von)
            guard !quellen.isEmpty else { return }
            if imPapierkorb(quellen) { hinweisText = tr("cmd.trash.gesperrt"); return }
            starteAnfrage(.papierkorb, quellen: quellen, ziel: "", basis: von.pfad, quellSeite: von.seite)
            return
        }
        let nach = (von.seite == .links) ? rechts : links
        guard anfrage == nil, metadatenAuftrag == nil, !lauf.aktiv, von.zustand == .fertig, !nach.pfad.isEmpty else { return }
        let quellen = quellenFuerAktion(in: von)
        guard !quellen.isEmpty else { return }
        starteAnfrage(aktion, quellen: quellen, ziel: nach.pfad, basis: nach.pfad, quellSeite: von.seite)
    }

    /// Drop (aus dem anderen Panel oder von außen): immer Kopieren, immer mit Bestätigungsblatt, nie sofort.
    /// `ordner` ist der Zielordner (eine Ordnerzeile oder der Ordner des Panels).
    func ablegen(quellen urls: [Commander.Pfad], nach ordner: String, quellSeite: CommanderPanel.Seite? = nil) {
        guard anfrage == nil, metadatenAuftrag == nil, !lauf.aktiv, !urls.isEmpty else { return }
        let quellen = urls.map { CommanderQuelle(pfad: $0, inode: nil, geraet: nil, name: String(decoding: $0.name, as: UTF8.self)) }
        starteAnfrage(.kopieren, quellen: quellen, ziel: ordner, basis: ordner, quellSeite: quellSeite)
    }

    /// Drop aus dem anderen Panel: die Quellen sind die der Ziehbewegung (Inode der Anzeige inklusive). Verschieben nur mit ⌘
    /// (entscheidet `CommanderDrag.dropAktion`), und auch dann erst nach der Bestätigung im Blatt.
    func ablegenAusPanel(nach ordner: String, quellSeite: CommanderPanel.Seite?, aktion: Commander.Aktion = .kopieren) {
        let q = ziehQuellen
        ziehQuellen = []
        guard anfrage == nil, metadatenAuftrag == nil, !lauf.aktiv, !q.isEmpty else { return }
        starteAnfrage(aktion == .verschieben ? .verschieben : .kopieren, quellen: q, ziel: ordner, basis: ordner, quellSeite: quellSeite)
    }

    private func starteAnfrage(_ aktion: Commander.Aktion, quellen: [CommanderQuelle], ziel: String, basis: String,
                               quellSeite: CommanderPanel.Seite?, neuerName: String = "") {
        bericht = nil
        hinweisText = nil
        let a = CommanderAnfrage(aktion: aktion, quellen: quellen, zielText: ziel, basisPfad: basis)
        a.neuerName = neuerName
        a.quellSeite = quellSeite
        a.direkt = aktion == .kopieren || aktion == .verschieben || aktion == .papierkorb
        anfrage = a
        planNeu()
        // 10.9: Enter und Leertaste wirken erst nach 400 ms.
        Task { [weak a] in
            try? await Task.sleep(for: .milliseconds(400))
            a?.freigegeben = true
        }
    }

    // MARK: Plan

    /// Berechnet den Plan neu (nach Änderung von Ziel, Konfliktwahl oder iCloud-Schalter). Das Token des alten Plans ist damit hinfällig.
    func planNeu() {
        guard let a = anfrage else { return }
        a.abbruch.setzen()                       // einen laufenden Plan beenden
        let zeichen = Abbruchzeichen()
        a.abbruch = zeichen
        a.generation += 1
        let g = a.generation
        a.beginnePlanung()
        a.geplanterName = a.neuerName
        let ziel = (a.aktion == .papierkorb || a.aktion == .umbenennen) ? nil
            : Commander.Pfad(CommanderPanel.aufloesen(a.zielText, relativZu: a.basisPfad))
        let eingabe = PlanAuftrag(aktion: a.aktion, quellen: a.quellen, ziel: ziel, standard: a.standard, einzeln: a.einzeln,
                                  iCloudLaden: a.iCloudLaden, journalOrdner: journalOrdner, neuerName: Commander.rohbytes(a.neuerName))
        let fs = self.fs, vol = volumen, umg = umgebungQuelle()
        planAufgabe?.cancel()
        planAufgabe = Task { [weak self, weak a] in
            let r = await Task.detached(priority: .userInitiated) { () -> Result<(Commander.Plan, Int), Error> in
                Result { try Self.erstellePlan(eingabe, fs: fs, volumes: vol, umgebung: umg, abbruch: { zeichen.gesetzt }) }
            }.value
            guard let self, let a, a.generation == g, self.anfrage === a else { return }
            switch r {
            case .success(let (plan, veraltet)):
                a.uebernehme(plan: plan, veraltet: veraltet)
                if a.direkt {
                    if Self.startetDirekt(plan, veraltet: veraltet) { a.freigegeben = true; self.bestaetigen() }
                    else { a.direkt = false }       // Entscheidung nötig: jetzt erst das Blatt zeigen
                }
            case .failure(Commander.DateiFehler.abgebrochen): break
            case .failure(let e): a.direkt = false; a.scheitere(CommanderTexte.fehler(e))
            }
        }
    }

    /// Ein Plan ohne Konflikt, Fehler und Warnung läuft sofort: der Tastendruck (F5, F6, F8) oder der Drop ist die Bestätigung.
    /// Alles, was eine Entscheidung braucht (Konflikt, iCloud, Systemordner, Platz), zeigt das Blatt.
    nonisolated static func startetDirekt(_ plan: Commander.Plan, veraltet: Int) -> Bool {
        guard plan.fehler.isEmpty, !plan.zuege.isEmpty, plan.konflikte.isEmpty, veraltet == 0 else { return false }
        return !plan.hinweise.contains {
            switch $0 {
            case .warnungSystemordner, .iCloud, .platzErstNachLeerenDesPapierkorbs, .quelleEndgueltig: true
            default: false
            }
        }
    }

    struct PlanAuftrag: Sendable {
        var aktion: Commander.Aktion = .kopieren
        var quellen: [CommanderQuelle]
        var ziel: Commander.Pfad?
        var standard: Commander.Entscheidung
        var einzeln: [Commander.Pfad: Commander.Entscheidung]
        var iCloudLaden: Bool
        var journalOrdner: URL
        /// Rohbytes des Namens bei Umbenennen und Ordner anlegen.
        var neuerName: [UInt8] = []
    }

    /// Baut den Plan aus frischen Daten. Quellen, die sich seit der Anzeige geändert haben (anderer Inode oder anderes Gerät),
    /// kommen nicht hinein: „Liste war veraltet“ (10.11). Verändert nichts.
    nonisolated static func erstellePlan(_ a: PlanAuftrag, fs: CommanderDateisystem, volumes: VolumeAuskunft,
                                         umgebung: CommanderSchutz.Umgebung, abbruch: @escaping @Sendable () -> Bool) throws -> (Commander.Plan, Int) {
        var gueltig: [Commander.Pfad] = []
        var veraltet = 0
        for q in a.quellen {
            if let i = q.inode, let g = q.geraet {
                guard let k = try fs.kennung(q.pfad), k.inode == i, k.geraet == g else { veraltet += 1; continue }
            }
            gueltig.append(q.pfad)
        }
        let art: Commander.Aktion = a.aktion
        var e = Commander.PlanEingabe(aktion: art, quellen: gueltig, zielordner: a.ziel)
        if a.aktion == .umbenennen || a.aktion == .ordnerAnlegen { e.neuerName = a.neuerName }
        // Ersetzen nur, wenn der Planer es für den Eintrag erlaubt (Volume, Dateiart, Aktion); sonst wird daraus „Überspringen“.
        e.standard = a.standard
        for (k, v) in a.einzeln { e.entscheidungen[k] = v }
        e.iCloudLaden = a.iCloudLaden
        e.journalOrdner = a.journalOrdner
        let plan = try CommanderPlaner.erstellen(e, fs: fs, volumes: volumes, umgebung: umgebung, abbruch: abbruch)
        return (plan, veraltet)
    }

    /// „Alle ersetzen“: erst die Rückfrage. Gesetzt wird `.ersetzen` für alle erst in `alleErsetzenBestaetigen`.
    func alleErsetzenFragen() {
        guard let a = anfrage, a.plan?.ersetzenMoeglich == true else { return }
        a.alleErsetzenFrage = true
    }

    func alleErsetzenBestaetigen() {
        guard let a = anfrage, a.alleErsetzenFrage else { return }
        a.alleErsetzenFrage = false
        a.standard = .ersetzen
        a.einzeln = [:]
        planNeu()
    }

    func alleErsetzenAbbrechen() { anfrage?.alleErsetzenFrage = false }

    func anfrageVerwerfen() {
        anfrage?.abbruch.setzen()
        planAufgabe?.cancel()
        anfrage = nil
        fokusZurueck()
    }

    // MARK: Ausführen

    func bestaetigen() {
        guard let a = anfrage, a.kannStarten, let plan = a.plan, !lauf.aktiv,
              let ok = plan.bestaetigen(angezeigteAnzahl: plan.anzahl) else { return }
        anfrage = nil
        bericht = nil
        hinweisText = nil
        let zeichen = Abbruchzeichen()
        abbruchLauf = zeichen
        let start = CommanderAusfuehrer.Fortschritt.anfang(plan)
        let register = CommanderLaufRegister.shared
        register.beginne(abbruch: zeichen, gesamt: start.eintraegeGesamt)
        let kurz = plan.aktion == .umbenennen || plan.aktion == .ordnerAnlegen
        lauf.starte(titel: plan.aktion == .papierkorb ? tr("cmd.trash.run.titel") : (plan.aktion == .verschieben ? tr("cmd.mov.run.titel") : tr("cmd.run.titel")),
                    gesamt: start, still: kurz)
        let anzeige = lauf
        var opt = CommanderAusfuehrer.Optionen()
        opt.abbruch = { zeichen.gesetzt }
        opt.detail = { f in
            register.melde(erledigt: f.eintraegeErledigt, gesamt: f.eintraegeGesamt)
            Task { @MainActor in anzeige.fortschritt = f }
        }
        let fs = self.fs, vol = volumen, jo = journalOrdner, quellSeite = a.quellSeite
        let optionen = opt
        Task { [weak self] in
            let r = await Task.detached(priority: .userInitiated) { () -> Result<CommanderAusfuehrer.Bericht, Error> in
                Result { try CommanderAusfuehrer(fs: fs, volumes: vol, journalOrdner: jo, optionen: optionen).ausfuehren(plan, bestaetigung: ok) }
            }.value
            self?.laufBeendet(r, plan: plan, quellSeite: quellSeite)
        }
    }

    func abbrechenLauf() {
        guard lauf.aktiv else { return }
        lauf.abbrechend = true
        abbruchLauf?.setzen()
    }

    private func laufBeendet(_ r: Result<CommanderAusfuehrer.Bericht, Error>, plan: Commander.Plan, quellSeite: CommanderPanel.Seite?) {
        lauf.ende()
        abbruchLauf = nil
        switch r {
        case .success(let b):
            bericht = Self.baueBericht(b, plan: plan)
            sitzungsJournale.insert(b.journal)
            letzteAktion = (bericht?.rueckgaengigMoeglich ?? false) ? b.journal : nil     // nur die letzte, nur seit App-Start (E5)
            if let s = quellSeite, plan.aktion != .ordnerAnlegen { panel(s).keineMarkierung() }
            if b.journalOffen {
                // Ersetzen blieb zwischen „alte Datei im Papierkorb“ und „neue eingesetzt“ stehen: nichts ist verloren, aber der
                // Wiederanlauf muss gezeigt werden (zwei Wege, 10.2).
                hinweisText = tr("cmd.exec.ersetzenoffen")
                sucheUnterbrochene()
            }
        case .failure(let e):
            hinweisText = (e as? CommanderSperre.Fehler) == .laeuftSchon ? AktionsSperrenHalter.meldung : CommanderTexte.fehler(e)
        }
        // Nach Umbenennen und Ordner anlegen steht der Cursor auf dem neuen Namen (7.5), im Panel, in dem es geschah.
        var cursorNach: (CommanderPanel.Seite, [UInt8])?
        if case .success(let b) = r, let s = quellSeite, plan.aktion == .umbenennen || plan.aktion == .ordnerAnlegen,
           let z = plan.zuege.first, b.ergebnisse[z.nr] == .erledigt, let n = z.ziel?.name { cursorNach = (s, n) }
        aktualisiereAlleWennGeladen(cursorNach: cursorNach)
        CommanderLaufRegister.shared.ende()
        fokusZurueck()
    }

    func aktualisiereAlleWennGeladen(cursorNach: (CommanderPanel.Seite, [UInt8])? = nil) {
        for p in [links, rechts] where !p.pfad.isEmpty {
            if let c = cursorNach, c.0 == p.seite { p.neuLesen(cursorAuf: c.1) } else { p.neuLesen() }
        }
    }

    nonisolated static func baueBericht(_ b: CommanderAusfuehrer.Bericht, plan: Commander.Plan) -> CommanderBericht {
        var r = CommanderBericht(aktion: plan.aktion, journal: b.journal)
        r.abgebrochen = b.ende == .abgebrochen
        r.erledigtVonGesamt = b.erledigtVonGesamt
        r.attributeNichtGesetzt = b.attributeNichtGesetzt
        // Verschieben: Quelle einer Wurzel wirklich entfernt (Papierkorb bzw. `rename`)? Sonst gilt der Eintrag nur als kopiert.
        var quelleEntfernt = Set<Int>()
        for z in plan.zuege where z.art == .quelleEntfernen || z.art == .quelleLeerRaeumen {
            if b.ergebnisse[z.nr] == .erledigt { quelleEntfernt.insert(z.wurzel) }
        }
        for z in plan.zuege {
            guard let erg = b.ergebnisse[z.nr] else { continue }
            let name = String(decoding: (z.quelle ?? z.ziel)?.name ?? [], as: UTF8.self)
            if z.art == .papierkorb {
                switch erg {
                case .erledigt: r.weggelegt += 1
                case .uebersprungen(let t):
                    r.uebersprungen += 1
                    r.zeilen.append(.init(name: name, grund: CommanderTexte.ausfuehrung(t), fehler: false))
                case .fehler(let t):
                    r.fehler += 1
                    r.zeilen.append(.init(name: name, grund: CommanderTexte.ausfuehrung(t), fehler: true))
                case .identisch, .nichtAusgefuehrt: break
                }
                continue
            }
            if (z.art == .umbenennen || z.art == .ordnerAnlegen) && (plan.aktion == .umbenennen || plan.aktion == .ordnerAnlegen) {
                switch erg {
                case .erledigt: if z.art == .umbenennen { r.umbenannt += 1 } else { r.angelegt += 1 }
                case .uebersprungen(let t):
                    r.uebersprungen += 1
                    r.zeilen.append(.init(name: name, grund: CommanderTexte.ausfuehrung(t), fehler: false))
                case .fehler(let t):
                    r.fehler += 1
                    r.zeilen.append(.init(name: name, grund: CommanderTexte.ausfuehrung(t), fehler: true))
                case .identisch, .nichtAusgefuehrt: break
                }
                continue
            }
            let istEintrag = CommanderAusfuehrer.Fortschritt.zaehltAlsEintrag(z.art)
            if z.art == .quelleEntfernen || z.art == .quelleLeerRaeumen {
                // Die Quelle blieb stehen: kein „übersprungen“, sondern ein eigener Hinweis mit Grund (10.3 Phase C).
                if case .uebersprungen(let t) = erg {
                    r.quelleBleibt += 1
                    r.zeilen.append(.init(name: name, grund: CommanderTexte.ausfuehrung(t), fehler: false))
                }
                if case .fehler(let t) = erg {
                    r.fehler += 1
                    r.zeilen.append(.init(name: name, grund: CommanderTexte.ausfuehrung(t), fehler: true))
                }
                continue
            }
            switch erg {
            case .erledigt:
                if z.art == .kopieren && z.entscheidung == .ersetzen { r.ersetzt += 1 }
                if istEintrag {
                    if plan.aktion == .verschieben && (z.art == .verschiebenGleich || quelleEntfernt.contains(z.wurzel)) { r.verschoben += 1 }
                    else { r.kopiert += 1 }
                }
            case .identisch: if istEintrag { r.uebersprungen += 1; r.zeilen.append(.init(name: name, grund: tr("cmd.skip.identisch"), fehler: false)) }
            case .uebersprungen(let t):
                r.uebersprungen += 1
                r.zeilen.append(.init(name: name, grund: CommanderTexte.ausfuehrung(t), fehler: false))
            case .fehler(let t):
                r.fehler += 1
                r.zeilen.append(.init(name: name, grund: CommanderTexte.ausfuehrung(t), fehler: true))
            case .nichtAusgefuehrt: break
            }
        }
        for u in plan.uebersprungen {
            r.uebersprungen += 1
            r.zeilen.append(.init(name: String(decoding: u.pfad.name, as: UTF8.self), grund: CommanderTexte.grund(u.grund), fehler: false))
        }
        if r.zeilen.count > 500 { r.zeilen = Array(r.zeilen.prefix(500)) }
        r.rueckgaengigMoeglich = ((try? Commander.Journal.lesen(url: b.journal)).map { !CommanderRueckgaengig.schritte(aus: $0).isEmpty }) ?? false
        return r
    }

    // MARK: Rückgängig (⌘Z, F10, Karte): nur die letzte Aktion dieser Sitzung

    /// Nimmt die letzte Aktion seit dem Start der App zurück (E5, 10.9). Ältere Aktionen nur über den Verlauf.
    /// Kopien, Verschobenes, Weggelegtes: unverändert → zurück, geändert oder belegt → bleibt stehen, mit Grund.
    func rueckgaengig() {
        guard !lauf.aktiv, anfrage == nil, metadatenAuftrag == nil, !rueckgaengigLaeuft else { return }
        guard let url = letzteAktion else { hinweisText = tr("cmd.undo.keine"); return }
        nimmZurueck(url) { [weak self] e in
            guard let self else { return }
            if self.letzteAktion == url { self.letzteAktion = nil }
            if self.bericht?.journal == url {
                self.bericht?.zurueck = (e.zurueck.count, e.nichtZurueck.count)
                self.bericht?.zurueckZeilen = e.nichtZurueck.map { .init(name: "#\($0.nr)", grund: $0.grund, fehler: true) }
            } else {
                self.hinweisText = tr("cmd.rep.zurueck \(e.zurueck.count) \(e.nichtZurueck.count)")
            }
        }
    }

    /// Gemeinsamer Weg für Karte, ⌘Z/F10 und Verlauf: Rückgängig-Motor im Hintergrund, Sperre und Aktivität inklusive.
    func nimmZurueck(_ url: URL, fertig: @escaping @MainActor (CommanderRueckgaengig.Ergebnis) -> Void) {
        guard !rueckgaengigLaeuft, !lauf.aktiv, metadatenAuftrag == nil else { return }
        rueckgaengigLaeuft = true
        let fs = self.fs, vol = volumen, jo = journalOrdner
        Task { [weak self] in
            let r = await Task.detached(priority: .userInitiated) { () -> Result<CommanderRueckgaengig.Ergebnis, Error> in
                let aktiv = CommanderAktivitaet("Ordnerwerk Commander Rückgängig")
                defer { withExtendedLifetime(aktiv) {} }
                return Result { try CommanderRueckgaengig(fs: fs, volumes: vol, sperreOrdner: jo).ausfuehren(journal: url) }
            }.value
            guard let self else { return }
            self.rueckgaengigLaeuft = false
            switch r {
            case .success(let e): fertig(e)
            case .failure(let f):
                self.hinweisText = (f as? CommanderSperre.Fehler) == .laeuftSchon ? AktionsSperrenHalter.meldung : CommanderTexte.fehler(f)
            }
            self.aktualisiereAlleWennGeladen()
        }
    }
}

/// Lesbare Texte für Gründe, Fehler und Hinweise (alle in fünf Sprachen im Katalog).
enum CommanderTexte {
    static func grund(_ g: Commander.UebersprungenGrund) -> String {
        switch g {
        case .geschuetzt: tr("cmd.skip.geschuetzt")
        case .systembereich: tr("cmd.skip.systembereich")
        case .paket: tr("cmd.skip.paket")
        case .papierkorb: tr("cmd.skip.papierkorb")
        case .nichtGefunden: tr("cmd.skip.nichtgefunden")
        case .sonderdatei: tr("cmd.skip.sonderdatei")
        case .keinZugriff: tr("cmd.skip.keinzugriff")
        case .mountpunkt: tr("cmd.skip.mountpunkt")
        case .mountpunktImOrdner: tr("cmd.skip.mountpunktordner")
        case .keinPapierkorb: tr("cmd.skip.keinpapierkorb")
        case .konflikt: tr("cmd.skip.konflikt")
        case .dieselbeDatei: tr("cmd.skip.dieselbe")
        case .identisch: tr("cmd.skip.identisch")
        case .artPasstNicht: tr("cmd.skip.art")
        case .nurInICloud: tr("cmd.skip.icloud")
        }
    }

    /// Texte des Ausführers (deutsche Kurztexte aus der Logik) auf Katalogtexte abbilden; Unbekanntes bleibt wie es ist.
    static func ausfuehrung(_ t: String) -> String {
        if t.hasPrefix("Liste war veraltet") { return tr("cmd.exec.veraltet") }
        if t.hasPrefix("Quelle hat sich während") { return tr("cmd.exec.geaendert") }
        if t.hasPrefix("Ziel ist inzwischen belegt") { return tr("cmd.exec.belegt") }
        if t.hasPrefix("Zielordner fehlt") { return tr("cmd.exec.zielordner") }
        if t.hasPrefix("abgebrochen") { return tr("cmd.exec.abgebrochen") }
        if t.hasPrefix("Quelle bleibt") || t.hasPrefix("Quellordner ist nicht leer") || t.hasPrefix("Quellordner hat sich") {
            return tr("cmd.exec.quellebleibt")
        }
        if t.hasPrefix("Ordner enthält ein eingebundenes Laufwerk") { return tr("cmd.exec.exdevordner") }
        if t.hasPrefix("Ersetzen ist auf diesem Laufwerk gesperrt") { return tr("cmd.exec.ersetzengesperrt") }
        if t.hasPrefix("Ziel hat sich geändert") { return tr("cmd.exec.zielgeaendert") }
        if t.hasPrefix("Name ist belegt") { return tr("cmd.pf.namebelegt") }
        return t
    }

    static func fehler(_ e: Error) -> String {
        if let s = e as? CommanderSperre.Fehler, s == .laeuftSchon { return AktionsSperrenHalter.meldung }
        return tr("cmd.err.lauf") + " " + String(describing: e)
    }

    static func planFehler(_ f: Commander.PlanFehler) -> String {
        switch f {
        case .keineQuellen: tr("cmd.pf.keinequellen")
        case .zielFehlt: tr("cmd.pf.zielfehlt")
        case .zielKeinOrdner: tr("cmd.pf.zielkeinordner")
        case .zielGesperrt: tr("cmd.pf.zielgesperrt")
        case .zielNichtSchreibbar: tr("cmd.pf.zielnichtschreibbar")
        case .zielInQuelle(let p): tr("cmd.pf.zielinquelle \(String(decoding: p.name, as: UTF8.self))")
        case .zuWenigPlatz(let n, let f): tr("cmd.pf.platz \(Anzeige.bytes(n)) \(Anzeige.bytes(f))")
        case .journalVolumeVoll(let f): tr("cmd.pf.journalvoll \(Anzeige.bytes(f))")
        case .nameUngueltig: tr("cmd.pf.nameungueltig")
        case .nameBelegt: tr("cmd.pf.namebelegt")
        case .quelleFehlt: tr("cmd.pf.quellefehlt")
        case .geschuetzt(let g):
            switch g {
            case "paket": tr("cmd.skip.paket")
            case "papierkorb": tr("cmd.skip.papierkorb")
            case "systembereich": tr("cmd.skip.systembereich")
            default: tr("cmd.skip.geschuetzt")
            }
        }
    }

    static func hinweis(_ h: Commander.Hinweis) -> String? {
        switch h {
        case .warnungSystemordner: tr("cmd.hint.sysfrage")
        case .quelleBleibt: nil     // wird in `hinweise(_:)` gezählt
        case .iCloud(let n, let b): tr("cmd.hint.icloud \(n) \(Anzeige.bytes(b))")
        case .hardlinks(let n): tr("cmd.hint.hardlinks \(n)")
        case .links(let g, let leer): tr("cmd.hint.links \(g) \(leer)")
        case .platzErstNachLeerenDesPapierkorbs: tr("cmd.hint.platzpapierkorb")
        case .volumeOhneAtomaresAnlegen: tr("cmd.hint.atomar")
        case .attributeGehenVerloren: tr("cmd.hint.attribute")
        case .quelleEndgueltig: tr("cmd.hint.endgueltig")   // F8: siehe `hinweise(_:)`
        }
    }

    /// Alle Hinweise des Plans als Texte: gleiche zusammengefasst, „Quelle bleibt“ gezählt (eine Zeile, nicht je Eintrag).
    static func hinweise(_ plan: Commander.Plan) -> [String] {
        var texte: [String] = []
        for h in plan.hinweise {
            if h == .quelleEndgueltig, plan.aktion == .papierkorb { texte.append(tr("cmd.hint.endgueltig.f8")); continue }
            guard let t = hinweis(h), !texte.contains(t) else { continue }
            texte.append(t)
        }
        let bleibt = plan.hinweise.filter { if case .quelleBleibt = $0 { true } else { false } }.count
        if bleibt > 0 { texte.append(tr("cmd.hint.quellebleibt \(bleibt)")) }
        return texte
    }
}
