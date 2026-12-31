import Foundation
import SwiftUI

/// Zustand des Blatts „Metadaten bearbeiten“: Eingabe, Lesen der Dateien, Plan. Schreibt nichts (Block 5).
@MainActor @Observable
final class MetadatenBlattSteuerung {
    enum Schritt: Equatable { case eingabe, liest, vorschau }

    let urls: [URL]
    var eingabe = MetadatenEingabe() { didSet { fehler = eingabe.pruefen() } }
    /// Einmal je Änderung der Eingabe ermittelt, nicht bei jedem Zugriff der Oberfläche.
    private(set) var fehler: [MetadatenEingabeFehler] = []
    @ObservationIgnored private var sortierteUrls: [String]?
    private(set) var schritt = Schritt.eingabe
    private(set) var plan: MetadatenPlan?
    private(set) var lesefehler: String?
    private(set) var satzHinweis: [MetadatenSatzAufloesung.Bereich] = []
    /// Ergebnis von „Als neuen Satz sichern“.
    private(set) var satzGesichert: SatzGesichert?

    enum SatzGesichert: Equatable {
        case ja(name: String, luecken: [MetadatenSatzLuecke])
        case nein
    }
    @ObservationIgnored private var aufgabe: Task<Void, Never>?

    init(urls: [URL], einstellungen: MetadatenSchreibEinstellungen = .shared) {
        self.urls = Array(urls)
        // Einstellungen → Metadaten: „Immer nur Begleitdatei“ belegt die Option im Blatt vor (änderbar).
        eingabe.optionen.nurBegleitdatei = einstellungen.immerNurBegleitdatei
        fehler = eingabe.pruefen()
    }

    /// „Vorschau“ bleibt gesperrt, bis alle Felder gültig sind und mindestens eines geändert wird.
    var vorschauMoeglich: Bool { !eingabe.istLeer && fehler.isEmpty && schritt != .liest }
    var zuViele: Bool { urls.count > MetadatenPlan.obergrenze }

    /// Die Zeilen der Tabelle: nach Dateiname sortiert, wie die Nummern des Titelmusters.
    var tabellenPfade: [String] {
        if let s = sortierteUrls { return s }
        let s = MetadatenTitelmuster.sortiert(urls.map(\.path))
        sortierteUrls = s
        return s
    }

    /// Sichert die Felder als neuen Satz. Ein vorhandener Name bekommt eine Zahl, nichts wird überschrieben.
    func satzSichern(name: String, in vorrat: MetadatenVoreinstellungenSteuerung) {
        let basis = MetadatenSchreibText.bereinigen(name).text
        guard !basis.isEmpty else { return }
        guard vorrat.darfSpeichern else { satzGesichert = .nein; return }
        var frei = basis, n = 2
        while vorrat.daten.saetze.contains(where: { $0.name == frei }) { frei = "\(basis) \(n)"; n += 1 }
        let (satz, luecken) = eingabe.alsSatz(name: frei)
        vorrat.aendern { $0.saetze.append(satz) }
        if vorrat.meldung == .speichernFehlt {
            // Nicht gespeichert: der Satz darf nicht in der Liste stehen, als gäbe es ihn.
            vorrat.daten.saetze.removeAll { $0.id == satz.id }
            satzGesichert = .nein
        } else {
            satzGesichert = .ja(name: frei, luecken: luecken)
        }
    }

    /// Übernimmt einen Satz; die Optionen des Blatts, die Tabelle und das Titelmuster bleiben.
    func satzUebernehmen(_ satz: MetadatenSatz, vorrat: MetadatenVoreinstellungen) {
        let alt = eingabe
        let (e, fehlend) = MetadatenEingabe.aus(satz: satz, vorrat: vorrat)
        eingabe = e
        eingabe.optionen = alt.optionen
        eingabe.einzelwerte = alt.einzelwerte
        eingabe.titelmuster = alt.titelmuster
        satzGesichert = nil
        satzHinweis = fehlend
    }

    /// Liest die Dateien (ein ExifTool-Lauf je 200) und rechnet den Plan. Verändert nichts.
    func vorschauBerechnen() {
        guard vorschauMoeglich, !zuViele else { return }
        schritt = .liest
        lesefehler = nil
        let e = eingabe, liste = urls
        aufgabe?.cancel()
        aufgabe = Task { [weak self] in
            let nurBegleit = e.optionen.nurBegleitdatei
            let (merkmale, ergebnis) = await MetadatenBlattSteuerung.identitaetDannLesen(liste, lesen: { await MetadatenLeser.lesen($0) })
            guard !Task.isCancelled, let self else { return }
            switch ergebnis {
            case .failure(let f):
                self.lesefehler = Self.text(f)
                self.schritt = .eingabe
            case .success(let ansichten):
                var quellen: [MetadatenPlaner.Quelle] = []
                for (i, m) in merkmale.enumerated() where i < ansichten.count { quellen.append(.init(ansicht: ansichten[i], merkmale: m)) }
                // 5d (F6): vorhandene Begleitdateien lesen, der Plan rechnet „alt → neu“ und Listen aus ihnen.
                let mitBegleit = await Task.detached(priority: .userInitiated) {
                    MetadatenBegleitQuellen.ergaenzen(quellen, nurBegleitdatei: nurBegleit, umgebung: .system())
                }.value
                guard !Task.isCancelled else { return }
                self.plan = MetadatenPlaner.planen(e, quellen: mitBegleit)
                self.schritt = .vorschau
            }
        }
    }

    /// Erst die Identität, dann die Werte (Gegenprüfung): Eine Änderung während des Lesens fällt so bei der Vorabprüfung auf.
    nonisolated static func identitaetDannLesen(_ liste: [URL], lesen: @Sendable ([URL]) async -> Result<[MetadatenAnsicht], ExifToolFehler>)
        async -> ([MetadatenDateiMerkmale], Result<[MetadatenAnsicht], ExifToolFehler>) {
        let merkmale = await Task.detached(priority: .userInitiated) { () -> [MetadatenDateiMerkmale] in
            let umgebung = CommanderSchutz.Umgebung.system()
            return liste.map { MetadatenDateiMerkmale.lesen($0, umgebung: umgebung) }
        }.value
        return (merkmale, await lesen(liste))
    }

    func zurueck() {
        aufgabe?.cancel()
        schritt = .eingabe
        plan = nil
    }

    func abbrechen() { aufgabe?.cancel() }

    static func text(_ f: ExifToolFehler) -> String {
        switch f {
        case .perlFehlt: return String(localized: "meta.perlFehlt")
        case .zeitgrenze: return String(localized: "mbl.fehler.zeit")
        default: return String(localized: "mbl.fehler.lesen")
        }
    }
}
