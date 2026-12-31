import Foundation
import AppKit

/// Verlauf und Wiederanlauf in der Oberfläche (Schritt 5). Alles, was hier etwas an Nutzerdateien ändert, geschieht nur
/// nach einem ausdrücklichen Klick und über dieselben Motoren wie ⌘Z (Rückgängig-Motor, Wiederanlauf-Werkzeug).
extension CommanderSteuerung {

    // MARK: Verlauf (Aufbewahrung 50 Journale / 30 Tage, ältere Aktionen zurücknehmen)

    func verlaufOeffnen() {
        guard metadatenAuftrag == nil else { return }
        verlaufOffen = true
        ladeVerlauf()
    }

    func ladeVerlauf() {
        let jo = journalOrdner
        verlaufLaedt = true
        Task { [weak self] in
            let e = await Task.detached(priority: .userInitiated) { CommanderVerlauf.eintraege(in: jo) }.value
            self?.verlauf = e
            self?.verlaufLaedt = false
        }
    }

    /// Beim Start: alte Journale (über 30 Tage oder jenseits der letzten 50) entfernen. Ein Journal ohne `ende` bleibt immer.
    func raeumeVerlaufAuf() {
        let jo = journalOrdner
        // Befund c: unter der Aktionssperre aufräumen. Läuft gerade eine Aktion (Sperre gehalten), wird nicht aufgeräumt, damit das
        // Journal einer laufenden Aktion nie als „beendet und alt“ entfernt wird; beim nächsten Start geschieht es nachträglich.
        Task.detached(priority: .utility) { CommanderVerlauf.aufraeumenUnterSperre(in: jo) }
    }

    /// Eine ältere Aktion aus dem Verlauf zurücknehmen (die Rückfrage stellt die Oberfläche).
    func verlaufZuruecknehmen(_ e: CommanderVerlauf.Eintrag) {
        guard !lauf.aktiv, anfrage == nil, metadatenAuftrag == nil else { return }
        nimmZurueck(e.url) { [weak self] r in
            guard let self else { return }
            self.verlaufErgebnis[e.url] = tr("cmd.rep.zurueck \(r.zurueck.count) \(r.nichtZurueck.count)")
            if self.letzteAktion == e.url { self.letzteAktion = nil }
            if self.bericht?.journal == e.url {
                self.bericht?.zurueck = (r.zurueck.count, r.nichtZurueck.count)
                self.bericht?.zurueckZeilen = r.nichtZurueck.map { .init(name: "#\($0.nr)", grund: $0.grund, fehler: true) }
            }
            self.ladeVerlauf()
        }
    }

    // MARK: Wiederanlauf („Unterbrochene Aktion“)

    /// Beim Start: Journale ohne `ende` einordnen. **Verändert nichts.** Läuft gerade eine Aktion (Sperre gehalten), wird
    /// nicht gesucht, damit deren Journal nicht als unterbrochen erscheint.
    func sucheUnterbrochene() {
        let fs = self.fs, vol = volumen, jo = journalOrdner
        Task { [weak self] in
            let b = await Task.detached(priority: .userInitiated) { () -> [CommanderWiederanlauf.Befund] in
                // Das Aufräumen alter Journale hält die Sperre kurz: ein paar Mal kurz warten, bevor „läuft eine Aktion“ gilt.
                var halter: CommanderSperre?
                for _ in 0..<20 { halter = try? CommanderSperre.nehmen(in: jo); if halter != nil { break }; usleep(100_000) }
                guard let sperre = halter else { return [] }
                defer { withExtendedLifetime(sperre) {} }
                return CommanderWiederanlauf.offeneAktionen(in: jo, fs: fs, volumes: vol)
            }.value
            self?.unterbrochene = b
        }
    }

    func wiederanlaufOeffnen() {
        wiederanlaufMeldung = nil
        wiederanlaufOffen = true
    }

    /// Führt **einen** Schritt für **eine** unterbrochene Aktion aus, nachdem der Nutzer ihn bestätigt hat.
    func wiederanlauf(_ schritt: CommanderWiederanlauf.Schritt, fuer url: URL) {
        guard !wiederanlaufArbeitet, !lauf.aktiv, !rueckgaengigLaeuft else { return }
        wiederanlaufArbeitet = true
        wiederanlaufMeldung = nil
        let fs = self.fs, vol = volumen, jo = journalOrdner
        Task { [weak self] in
            let r = await Task.detached(priority: .userInitiated) { () -> Result<CommanderWiederanlauf.Befund?, Error> in
                let aktiv = CommanderAktivitaet("Ordnerwerk Commander Wiederanlauf")
                defer { withExtendedLifetime(aktiv) {} }
                return Result { try CommanderWiederanlauf.fuehreAus(schritt, journal: url, fs: fs, volumes: vol, journalOrdner: jo) }
            }.value
            guard let self else { return }
            self.wiederanlaufArbeitet = false
            switch r {
            case .success(let neu):
                if let neu, let i = self.unterbrochene.firstIndex(where: { $0.url == url }) { self.unterbrochene[i] = neu }
                else { self.unterbrochene.removeAll { $0.url == url } }
                self.wiederanlaufMeldung = tr("cmd.wa.ok")
                if self.unterbrochene.isEmpty { self.wiederanlaufOffen = false }
            case .failure(let e):
                if let s = e as? CommanderSperre.Fehler, s == .laeuftSchon { self.wiederanlaufMeldung = AktionsSperrenHalter.meldung }
                else if case CommanderWiederanlauf.Fehler.nichtMoeglich(let t) = e { self.wiederanlaufMeldung = tr("cmd.wa.nein \(t)") }
                else { self.wiederanlaufMeldung = tr("cmd.wa.nein \(String(describing: e))") }
                // Der Zustand kann sich geändert haben: neu einordnen.
                self.sucheUnterbrochene()
            }
            self.aktualisiereAlleWennGeladen()
        }
    }
}

/// Lesbare Texte für Verlauf und Wiederanlauf (alle in fünf Sprachen im Katalog).
enum CommanderVerlaufTexte {
    static func aktion(_ roh: String) -> String {
        switch roh {
        case "kopieren": tr("cmd.akt.kopieren")
        case "verschieben": tr("cmd.akt.verschieben")
        case "papierkorb": tr("cmd.akt.papierkorb")
        case "umbenennen": tr("cmd.akt.umbenennen")
        case "ordnerAnlegen": tr("cmd.akt.ordnerAnlegen")
        default: tr("cmd.akt.sonst")
        }
    }

    static func status(_ s: CommanderWiederanlauf.Status) -> String {
        switch s {
        case .nichtBegonnen: tr("cmd.wa.st.nichtBegonnen")
        case .vollendet: tr("cmd.wa.st.vollendet")
        case .halb: tr("cmd.wa.st.halb")
        case .halbRueckgaengig: tr("cmd.wa.st.halbrueck")
        case .unklar: tr("cmd.wa.st.unklar")
        case .nichtAngeschlossen: tr("cmd.wa.st.nichtAngeschlossen")
        case .zwischendatei: tr("cmd.wa.st.zwischendatei")
        }
    }

    /// Kurztext zum Ende eines Verlaufseintrags.
    static func ende(_ e: CommanderVerlauf.Eintrag) -> String {
        switch e.ende {
        case "abgebrochen": tr("cmd.verlauf.abgebrochen")
        case "unterbrochen": tr("cmd.verlauf.unterbrochen")
        case "fehler": tr("cmd.verlauf.fehler")
        default: ""
        }
    }
}
