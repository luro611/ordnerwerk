import Foundation
import Observation

/// Zustand eines Betrachters. Es gibt zwei: die Seite im Hauptfenster und das eigene Fenster (⌥⌘Y, Menüleiste).
/// Alles Lesen läuft im Hintergrund, damit große Ordner und Netzlaufwerke die App nicht aufhängen.
@MainActor @Observable
final class BetrachterModell {
    static let seite = BetrachterModell()
    static let fenster = BetrachterModell()

    static let merkSchluessel = "betrachter.ordner"
    static let groesseSchluessel = "betrachter.groesse"
    static let groessen: ClosedRange<Double> = 90...420

    private(set) var ordner: URL?
    private(set) var dateien: [Betrachter.Datei] = []
    private(set) var liest = false
    private(set) var abgeschnitten = false
    private(set) var fehler = false
    /// Ändert sich, wenn die Übersicht neu aufgebaut werden muss (andere Liste) …
    private(set) var listenStand = 0
    /// … und wenn nur Seitenverhältnisse dazugekommen sind.
    private(set) var massStand = 0

    var mitUnterordnern = false {
        didSet { if mitUnterordnern != oldValue { neuLesen() } }
    }
    /// Gewünschte Spaltenbreite der Vorschauen (Schieberegler).
    var groesse: Double {
        didSet { vorgaben.set(groesse, forKey: Self.groesseSchluessel) }
    }

    /// Die gewählte (und in der Großansicht gezeigte) Datei.
    private(set) var aktuell: URL?
    /// Mehrfachauswahl in der Übersicht (⌘-Klick, ⇧-Klick, ⌘A); gilt nur, solange `aktuell` dazugehört.
    private(set) var auswahl: Set<String> = []
    private(set) var auswahlStand = 0
    @ObservationIgnored private var anker: URL?
    private(set) var gross = false
    var immerVorn = false

    /// Die Commander-Steuerung, deren Cursor der Betrachter folgt.
    @ObservationIgnored weak var commander: CommanderSteuerung?
    private(set) var folgtCommander = false

    @ObservationIgnored private(set) var verhaeltnisse: [URL: Double] = [:]
    @ObservationIgnored private var abbruch = Abbruchzeichen()
    @ObservationIgnored private var lauf = 0
    @ObservationIgnored private var ablageNr = 0
    @ObservationIgnored private var massMeldung = false
    @ObservationIgnored private let vorgaben: UserDefaults
    /// Nur für Tests: läuft, wenn Ordner und Maße fertig gelesen sind.
    @ObservationIgnored private(set) var aufgabe: Task<Void, Never>?

    init(vorgaben: UserDefaults = .standard) {
        self.vorgaben = vorgaben
        let g = vorgaben.double(forKey: Self.groesseSchluessel)
        groesse = Self.groessen.contains(g) ? g : 200
    }

    // MARK: Ordner

    /// Beim Erscheinen: Ist noch nichts gewählt, kommt der zuletzt benutzte Ordner (beim ersten Mal „Bilder“).
    /// Fehlt er (gelöscht, NAS nicht verbunden), kommt „Bilder“, und der gemerkte Ordner bleibt gemerkt.
    func beginnen() {
        guard ordner == nil else { return }
        let bilder = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first
        guard let p = vorgaben.string(forKey: Self.merkSchluessel) else {
            if let bilder { uebernimm(ordner: bilder, merken: false) }
            return
        }
        let wunsch = ablageNr
        let gemerkt = URL(fileURLWithPath: p, isDirectory: true)
        // Nur den Ordner setzen: das Folgen des Commanders bleibt, wie es ist.
        let nimm = { [weak self] (url: URL?) in
            guard let self, let url, self.ordner == nil, self.ablageNr == wunsch else { return }
            self.setzeOrdner(url, merken: false)
        }
        // Die Prüfung liest von der Platte, darum im Hintergrund.
        Task {
            let da = await Self.ordnerArt(gemerkt) != nil
            nimm(da ? gemerkt : bilder)
        }
        // Antwortet ein hängendes Netzlaufwerk nicht, kommt nach drei Sekunden „Bilder“.
        Task {
            try? await Task.sleep(for: .seconds(3))
            nimm(bilder)
        }
    }

    /// Ordner zeigen (Klick im Baum, Ziehen). `datei`: diese gleich groß zeigen.
    func zeige(ordner url: URL, datei: URL? = nil) {
        ablageNr += 1       // eine noch laufende Prüfung (Ziehen, Beginnen) ist damit überholt
        uebernimm(ordner: url, datei: datei)
    }

    private func uebernimm(ordner url: URL, datei: URL? = nil, merken: Bool = true) {
        folgtCommander = false
        setzeOrdner(url, merken: merken)
        aktuell = datei
        gross = datei != nil
    }

    private func setzeOrdner(_ url: URL, merken: Bool = true) {
        ordner = url
        if merken { vorgaben.set(url.path, forKey: Self.merkSchluessel) }
        neuLesen()
    }

    /// `nil`: gibt es nicht; `true`: Ordner; `false`: Datei oder Paket.
    private static func ordnerArt(_ u: URL) async -> Bool? {
        await withCheckedContinuation { weiter in
            schlange.async {
                var d: ObjCBool = false
                guard FileManager.default.fileExists(atPath: u.path, isDirectory: &d) else { return weiter.resume(returning: nil) }
                let paket = (try? u.resourceValues(forKeys: [.isPackageKey]))?.isPackage == true
                weiter.resume(returning: d.boolValue && !paket)
            }
        }
    }

    /// Ordner neu einlesen (auch „Neu laden“).
    func neuLesen() {
        abbruch.setzen()
        abbruch = Abbruchzeichen()
        lauf += 1
        dateien = []; abgeschnitten = false; fehler = false
        verhaeltnisse = [:]
        auswahl = []; anker = nil
        listenStand += 1
        guard let ordner else { liest = false; return }
        liest = true
        let meinLauf = lauf, zeichen = abbruch, mit = mitUnterordnern
        aufgabe = Task { [weak self] in
            let (strom, ende) = AsyncStream.makeStream(of: Nachricht.self)
            // Eigene Schlange: ein hängendes Netzlaufwerk blockiert so nicht den Swift-Aufgabenpool.
            Self.schlange.async {
                var alle: [Betrachter.Datei] = []
                let r = Betrachter.lesen(ordner, unterordner: mit, abbruch: { zeichen.gesetzt }) { teil in
                    alle.append(contentsOf: teil); ende.yield(.teil(teil))
                }
                ende.yield(.gelesen(r))
                // Danach in Ruhe die Seitenverhältnisse (nur der Dateikopf).
                var masse: [URL: Double] = [:]
                var zuletzt = Date()
                for d in alle {
                    if zeichen.gesetzt { break }
                    if let v = autoreleasepool(invoking: { Betrachter.verhaeltnis(d) }) { masse[d.url] = v }
                    if masse.count >= 200 || (!masse.isEmpty && Date().timeIntervalSince(zuletzt) > 0.5) {
                        ende.yield(.masse(masse)); masse = [:]; zuletzt = Date()
                    }
                }
                if !masse.isEmpty { ende.yield(.masse(masse)) }
                ende.finish()
            }
            for await n in strom {
                guard let self, self.lauf == meinLauf else { return }
                switch n {
                case .teil(let t): self.dateien.append(contentsOf: t); self.listenStand += 1
                case .gelesen(let r): self.liest = false; self.abgeschnitten = r.abgeschnitten; self.fehler = r.fehler
                case .masse(let m): self.verhaeltnisse.merge(m) { _, neu in neu }; self.massStand += 1
                }
            }
        }
    }

    private enum Nachricht: Sendable {
        case teil([Betrachter.Datei])
        case gelesen(Betrachter.Ergebnis)
        case masse([URL: Double])
    }

    private static let schlange = DispatchQueue(label: "de.lurohome.ordnerwerk.betrachter", qos: .userInitiated, attributes: .concurrent)

    /// Das Seitenverhältnis aus einer geladenen Vorschau (z. B. bei Videos). Meldungen werden gebündelt.
    func merke(verhaeltnis v: Double, fuer url: URL) {
        if let alt = verhaeltnisse[url], abs(alt - v) / v < 0.03 { return }
        verhaeltnisse[url] = v
        guard !massMeldung else { return }
        massMeldung = true
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            self?.massMeldung = false
            self?.massStand += 1
        }
    }

    // MARK: Auswahl, Großansicht, Blättern

    /// Klick in der Übersicht.
    func waehle(_ url: URL, art: Auswahlart = .einzeln) {
        folgtCommander = false
        let vorher = aktuell
        aktuell = url
        switch art {
        case .einzeln:
            auswahl = [url.path]; anker = url
        case .umschalten:
            // War nur die gezeigte Datei gewählt (Auswahl leer), gehört sie dazu.
            if auswahl.isEmpty, let vorher { auswahl = [vorher.path] }
            if auswahl.contains(url.path) {
                auswahl.remove(url.path)
                // Die gezeigte Datei muss zur Auswahl gehören, sonst gilt die Auswahl nicht mehr: dann die letzte gewählte zeigen.
                if !auswahl.isEmpty, let rest = dateien.map(\.url).last(where: { auswahl.contains($0.path) }) { aktuell = rest }
            } else { auswahl.insert(url.path) }
            anker = url
        case .bereich:
            let liste = dateien.map(\.url.path)
            if let a = anker.flatMap({ p in liste.firstIndex(of: p.path) }), let b = liste.firstIndex(of: url.path) {
                auswahl = Set(liste[min(a, b)...max(a, b)])
            } else { auswahl = [url.path]; anker = url }
        }
        auswahlStand += 1
    }

    enum Auswahlart { case einzeln, umschalten, bereich }

    /// ⌘A: alle Dateien der Übersicht.
    func alleWaehlen() {
        guard !dateien.isEmpty else { return }
        // Ohne gezeigte Datei (oder mit einer aus einem anderen Ordner) gälte die Auswahl nicht: die erste zeigen.
        if aktuell == nil || !dateien.contains(where: { $0.url.path == aktuell?.path }) { aktuell = dateien.first?.url; anker = aktuell }
        auswahl = Set(dateien.map(\.url.path))
        auswahlStand += 1
    }

    func istGewaehlt(_ url: URL) -> Bool {
        auswahl.count > 1 && auswahl.contains(aktuell?.path ?? "") ? auswahl.contains(url.path) : url.path == aktuell?.path
    }

    /// Die Dateien, auf die sich „Metadaten bearbeiten“ bezieht: die Mehrfachauswahl, sonst die gezeigte Datei.
    var gewaehlteDateien: [URL] {
        if auswahl.count > 1, auswahl.contains(aktuell?.path ?? "") {
            return dateien.map(\.url).filter { auswahl.contains($0.path) }
        }
        return aktuell.map { [$0] } ?? []
    }

    /// Blättern und der Commander-Cursor wählen eine einzelne Datei; eine ältere Mehrfachauswahl gilt dann nicht mehr
    /// (sonst käme sie zurück, sobald man wieder auf eine ihrer Dateien trifft).
    private func setzeEinzeln(_ u: URL) {
        aktuell = u
        auswahl = [u.path]; anker = u
        auswahlStand += 1
    }

    func oeffneGross(_ url: URL? = nil) {
        if let url { waehle(url) }
        if aktuell == nil { aktuell = dateien.first?.url }
        gross = aktuell != nil
    }

    func schliesseGross() {
        gross = false
        folgtCommander = false
    }

    /// Die Liste, durch die geblättert wird: beim Folgen die Dateien des Commander-Panels, sonst die der Übersicht.
    var blaetterListe: [URL] {
        if folgtCommander, let c = commander { return Betrachter.dateien(in: c.aktivesPanel) }
        return dateien.map(\.url)
    }

    var position: (nummer: Int, von: Int)? { Betrachter.position(in: blaetterListe, von: aktuell) }

    func blaettern(_ schritt: Int) {
        if let u = Betrachter.nachbar(in: blaetterListe, von: aktuell, schritt: schritt) { setzeEinzeln(u) }
    }

    // MARK: Commander

    /// Ändert sich, wenn im Commander der Cursor wandert, das aktive Panel wechselt oder die Liste neu geladen wird.
    var kennung: String {
        guard folgtCommander, let c = commander else { return "" }
        let p = c.aktivesPanel
        return "\(c.aktiv.rawValue)-\(p.cursorStand)-\(p.stand)"
    }

    /// Aus dem Commander geöffnet (⌥⌘Y, Menü, Kontextmenü): zeigt die Datei unter dem Cursor und folgt ihm.
    func oeffnen(_ c: CommanderSteuerung) {
        commander = c
        ablageNr += 1
        // Erst ein Ordner (falls noch keiner da ist), dann folgen: sonst schaltet das Beginnen das Folgen wieder ab.
        beginnen()
        folgtCommander = true
        uebernehmen()
    }

    /// Nimmt die Datei unter dem Cursor; steht der Cursor auf einem Ordner, bleibt die letzte Datei stehen.
    func uebernehmen() {
        guard folgtCommander, let u = commander?.schnellblickURL() else { return }
        setzeEinzeln(u)
        gross = true
        let eltern = u.deletingLastPathComponent()
        if ordner?.path != eltern.path { setzeOrdner(eltern) }
    }

    // MARK: Ziehen und Ablegen

    /// Abgelegte Ordner oder Dateien: ein Ordner wird gezeigt, bei einer Datei ihr Ordner mit ihr in der Großansicht.
    @discardableResult
    func ablegen(_ urls: [URL]) -> Bool {
        guard let u = urls.first(where: { $0.isFileURL })?.standardizedFileURL else { return false }
        ablageNr += 1
        let wunsch = ablageNr
        Task { [weak self] in
            let art = await Self.ordnerArt(u)
            guard let self, self.ablageNr == wunsch, let istOrdner = art else { return }
            if istOrdner { self.uebernimm(ordner: u) } else { self.uebernimm(ordner: u.deletingLastPathComponent(), datei: u) }
        }
        return true
    }
}
