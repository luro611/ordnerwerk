import Foundation
import Observation

/// Verbindet Auftrag, Stand, Auswahl, Vorschau (`--dry-run`) und den eigentlichen Lauf für den Baustein „Wiederherstellen“.
@MainActor
@Observable
final class WiederherstellenSteuerung {
    enum ZielArt: Hashable { case neuerOrdner, altOrt }
    /// `vorschau`: nur Liste, nichts wird kopiert. `echt`: es wird wiederhergestellt.
    enum LaufArt { case vorschau, echt }

    let runner = RsyncRunner()
    private(set) var auftrag: Auftrag?
    private(set) var staende: [Staende.Stand] = []
    private(set) var stand: Staende.Stand?
    private(set) var unterordner = ""
    private(set) var eintraege: [Wiederherstellen.Eintrag] = []
    var auswahl: Set<String> = [] { didSet { if auswahl != oldValue { vorschauGueltig = false } } }
    var zielArt: ZielArt = .neuerOrdner { didSet { if zielArt != oldValue { vorschauGueltig = false; wort = "" } } }
    var neuerOrdnerBasis: URL? { didSet { vorschauGueltig = false } }
    var wort = ""
    private(set) var meldung: String?
    private(set) var vorschauGueltig = false
    private(set) var laufArt: LaufArt?
    private(set) var ergebnisText: String?

    @ObservationIgnored private let sperre: AktionsSperrenHalter
    @ObservationIgnored private let verlauf: VerlaufSpeicher?
    @ObservationIgnored private var listeURL: URL?
    @ObservationIgnored private var laufStart = Date()
    @ObservationIgnored private var laufStempel = ""
    @ObservationIgnored private var laufRsync: RsyncInfo?

    init(sperreOrdner: URL = Commander.Journal.standardOrdner, verlauf: VerlaufSpeicher? = VerlaufSpeicher()) {
        sperre = AktionsSperrenHalter(ordner: sperreOrdner)
        self.verlauf = verlauf
        runner.nachLauf = { [weak self] code, abgebrochen in self?.laufBeendet(code: code, abgebrochen: abgebrochen) }
    }

    var laeuft: Bool { runner.laeuft }
    /// Das Wort, das für „an den alten Ort“ getippt werden muss.
    static var bestaetigungswort: String { String(localized: "wh.word") }
    var wortOk: Bool { wort.trimmingCharacters(in: .whitespaces) == Self.bestaetigungswort }

    // MARK: Auswahl

    func waehle(_ a: Auftrag?) {
        guard !laeuft else { return }
        auftrag = a
        auswahl = []; wort = ""; meldung = nil; ergebnisText = nil; vorschauGueltig = false
        runner.zuruecksetzen()
        guard let a, !a.ziel.isEmpty else { staende = []; stand = nil; eintraege = []; unterordner = ""; return }
        ladeStaende(a)
        waehleStand(staende.first)
    }

    /// Spiegel: Das Ziel selbst ist der einzige Stand. Mit Ständen: die Ordner in `Staende/`.
    private func ladeStaende(_ a: Auftrag) {
        if a.modus == .staende { staende = Staende.liste(ziel: a.ziel) }
        else {
            var istOrdner: ObjCBool = false
            let da = FileManager.default.fileExists(atPath: a.ziel, isDirectory: &istOrdner) && istOrdner.boolValue
            staende = da ? [Staende.Stand(name: Wiederherstellen.aktuellName, url: URL(fileURLWithPath: a.ziel, isDirectory: true), datum: nil)] : []
        }
    }

    func waehleStand(_ s: Staende.Stand?) {
        guard !laeuft else { return }
        stand = s; unterordner = ""; auswahl = []; vorschauGueltig = false
        ergebnisText = nil
        eintraege = s.map { Wiederherstellen.inhalt(stand: $0.url, unterordner: "") } ?? []
    }

    func oeffne(_ e: Wiederherstellen.Eintrag) {
        guard e.istOrdner, !e.istLink, let s = stand, !laeuft else { return }
        unterordner = e.rel
        eintraege = Wiederherstellen.inhalt(stand: s.url, unterordner: e.rel)
    }

    func eineEbeneHoch() {
        guard let s = stand, !unterordner.isEmpty, !laeuft else { return }
        var teile = unterordner.split(separator: "/").map(String.init)
        teile.removeLast()
        unterordner = teile.joined(separator: "/")
        eintraege = Wiederherstellen.inhalt(stand: s.url, unterordner: unterordner)
    }

    func neuLadenDerStaende() {
        guard let a = auftrag, !laeuft else { return }
        let alt = stand?.name
        ladeStaende(a)
        waehleStand(staende.first { $0.name == alt } ?? staende.first)
    }

    // MARK: Läufe

    var kannVorschau: Bool { !laeuft && stand != nil && !auswahl.isEmpty && zielOk }
    var kannStarten: Bool { kannVorschau && vorschauGueltig && runner.zustand == .fertig && (zielArt == .neuerOrdner || wortOk) }
    /// Ist das Ziel gewählt (neuer Ordner) oder vorhanden (alter Ort = Quelle des Auftrags)?
    var zielOk: Bool {
        switch zielArt {
        case .neuerOrdner:
            return neuerOrdnerBasis != nil
        case .altOrt:
            var d: ObjCBool = false
            guard let q = auftrag?.quelle, !q.isEmpty else { return false }
            return FileManager.default.fileExists(atPath: q, isDirectory: &d) && d.boolValue
        }
    }

    func vorschau(rsync: RsyncInfo) { starte(.vorschau, rsync: rsync) }
    func wiederherstellen(rsync: RsyncInfo) { if kannStarten { starte(.echt, rsync: rsync) } }
    func abbrechen() { runner.abbrechen() }

    private func zielWert() -> Wiederherstellen.Ziel? {
        switch zielArt {
        case .neuerOrdner: neuerOrdnerBasis.map { .neuerOrdner($0) }
        case .altOrt: auftrag.map { .altOrt(URL(fileURLWithPath: $0.quelle, isDirectory: true)) }
        }
    }

    private func starte(_ art: LaufArt, rsync: RsyncInfo) {
        meldung = nil; ergebnisText = nil
        guard !laeuft, let s = stand, let ziel = zielWert(), zielOk else { return }
        if art == .echt { guard nimmSperre() else { return } }
        // Die Vorschau (`--dry-run`) verändert nichts und braucht keine Sperre.
        let pfade = auswahl.sorted()
        // Alles, was gewählt ist, muss es im Stand wirklich geben.
        for p in pfade {
            var st = stat()
            guard Wiederherstellen.sicherRelativ(p), lstat(s.url.appendingPathComponent(p).path, &st) == 0 else {
                meldung = tr("wh.err.fehlt"); if art == .echt { sperre.freigeben() }; return
            }
        }
        laufStempel = Papierkorb.stempel()
        do {
            let liste = try Wiederherstellen.listeSchreiben(pfade)
            listeURL = liste
            let args = try Wiederherstellen.argumente(stand: s.url, pfade: pfade, ziel: ziel, liste: liste, trocken: art == .vorschau,
                                                      art: rsync.art, stempel: laufStempel)
            laufArt = art; laufStart = Date(); laufRsync = rsync
            runner.starte(rsync: rsync, argumente: args, halten: art == .echt ? sperre : nil)
            if case .nichtGestartet = runner.zustand { aufraeumen(); if art == .echt { sperre.freigeben() }; meldung = tr("wh.err.start") }
        } catch Wiederherstellen.Fehler.zielImStand {
            meldung = tr("wh.err.zielimstand"); aufraeumen(); if art == .echt { sperre.freigeben() }
        } catch Wiederherstellen.Fehler.rsyncZuAlt {
            meldung = tr("err.staende.rsync3"); aufraeumen(); if art == .echt { sperre.freigeben() }
        } catch {
            meldung = tr("wh.err.start"); aufraeumen(); if art == .echt { sperre.freigeben() }
        }
    }

    private func nimmSperre() -> Bool {
        guard sperre.nehmen(grund: "Ordnerwerk Wiederherstellen") else { meldung = AktionsSperrenHalter.meldung; return false }
        return true
    }

    private func aufraeumen() {
        if let l = listeURL { try? FileManager.default.removeItem(at: l) }
        listeURL = nil
    }

    private func laufBeendet(code: Int32, abgebrochen: Bool) {
        aufraeumen()
        guard let art = laufArt else { return }
        if art == .vorschau {
            if code == 0, !abgebrochen { vorschauGueltig = true }
            else if !abgebrochen { meldung = tr("wh.err.vorschau") + " (rsync \(code))" }
            return
        }
        sperre.freigeben()
        vorschauGueltig = false
        if code == 0, !abgebrochen {
            ergebnisText = tr("wh.fertig \(runner.zaehler[.neu] ?? 0) \(runner.zaehler[.geaendert] ?? 0)")
        } else if !abgebrochen { meldung = tr("wh.err.lauf") + " (rsync \(code))" }
        if let a = auftrag, let verlauf {
            let datei = verlauf.schreibeProtokoll(runner.protokoll, auftragID: a.id, stempel: laufStempel)
            let e = LaufEintrag(
                auftragID: a.id, auftragName: a.name, art: .wiederherstellen, ausloeser: .hand, start: laufStart, ende: Date(),
                exitCode: code, ergebnis: abgebrochen ? .abgebrochen : (code == 0 ? .ok : .fehler),
                neu: runner.zaehler[.neu] ?? 0, geaendert: runner.zaehler[.geaendert] ?? 0, bytes: runner.uebertragungsBytes,
                protokoll: datei, stand: stand?.name)
            try? verlauf.schreibe(e)
            verlauf.bereinige(tage: VerlaufSpeicher.gewaehlteTage)
        }
        wort = ""
    }
}

extension Wiederherstellen {
    /// Anzeigename des einzigen „Standes“ eines Spiegel-Auftrags (nur für die Oberfläche).
    static let aktuellName = "Aktuell"
}
