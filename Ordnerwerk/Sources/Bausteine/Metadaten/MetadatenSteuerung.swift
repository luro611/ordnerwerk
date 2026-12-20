import Foundation
import Observation

/// Gruppen im Inspektor (Entwurf Bild-Metadaten, 3.3).
enum MetadatenGruppe: String, CaseIterable, Sendable {
    case exif, iptc, xmp, hersteller, weitere, datei

    init(_ q: MetadatenQuelle) {
        switch q {
        case .exif: self = .exif
        case .iptc: self = .iptc
        case .xmp: self = .xmp
        case .maker: self = .hersteller
        case .file: self = .datei
        case .icc, .composite, .other: self = .weitere
        }
    }
}

/// Reine Logik des Inspektors: Suchen, Filtern, Gruppieren.
enum MetadatenAnzeige {
    static func passt(_ f: MetadatenFeld, suche: String) -> Bool {
        let s = suche.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return true }
        let opt: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        return [f.name, f.wert, f.gruppe0, f.gruppe1, f.schluessel].contains { $0.range(of: s, options: opt) != nil }
    }

    /// Felder nach Suche und „Technische Felder zeigen“. Ein Suchtreffer in einem technischen Feld zeigt es auch ohne den Schalter.
    static func sichtbar(_ felder: [MetadatenFeld], suche: String, technisch: Bool) -> [MetadatenFeld] {
        let sucht = !suche.trimmingCharacters(in: .whitespaces).isEmpty
        return felder.filter { (technisch || sucht || !$0.technisch) && passt($0, suche: suche) }
    }

    static func gruppiert(_ felder: [MetadatenFeld]) -> [(gruppe: MetadatenGruppe, felder: [MetadatenFeld])] {
        MetadatenGruppe.allCases.compactMap { g in
            let fs = felder.filter { MetadatenGruppe($0.quelle) == g }
            return fs.isEmpty ? nil : (g, fs)
        }
    }
}

/// Zustand des Inspektors. Liest nur die gezeigte Datei, im Hintergrund und abbrechbar; nie einen ganzen Ordner (Entwurf 3.4).
@MainActor @Observable
final class MetadatenSteuerung {
    enum Zustand: Equatable {
        case leer, laedt, fertig
        /// `/usr/bin/perl` fehlt.
        case perlFehlt
        case exifToolFehlt
        case fehler(String)
    }

    private(set) var zustand = Zustand.leer
    private(set) var ansicht: MetadatenAnsicht?
    private(set) var url: URL?
    var suche = ""
    var technischZeigen = false
    var unstimmigkeitenZeigen = false
    private(set) var roh: [String: MetadatenLesen.Rohwert] = [:]
    var rohZeigen = false {
        didSet { if rohZeigen != oldValue { rohLaden() } }
    }

    @ObservationIgnored private var aufgabe: Task<Void, Never>?
    @ObservationIgnored private var rohAufgabe: Task<Void, Never>?
    /// Nur für Tests: wartet, bis der laufende Lesevorgang fertig ist.
    func warten() async { await aufgabe?.value }

    var felder: [MetadatenFeld] { ansicht?.felder ?? [] }

    /// Folgt der gezeigten Datei. `nil` leert. Kurze Wartezeit, damit schnelles Blättern keine Prozesse für übersprungene Bilder startet.
    func folge(_ neu: URL?) {
        aufgabe?.cancel(); rohAufgabe?.cancel()
        url = neu
        roh = [:]
        guard let neu else { zustand = .leer; ansicht = nil; return }
        zustand = .laedt
        aufgabe = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            if Task.isCancelled { return }
            let r = await MetadatenLeser.lesen([neu])
            guard let self, !Task.isCancelled, self.url == neu else { return }
            switch r {
            case .failure(.perlFehlt): self.zustand = .perlFehlt; self.ansicht = nil
            case .failure(.exifToolFehlt): self.zustand = .exifToolFehlt; self.ansicht = nil
            case .failure(let f): self.zustand = .fehler("\(f)"); self.ansicht = nil
            case .success(let l):
                self.ansicht = l.first
                self.zustand = .fertig
                if self.rohZeigen { self.rohLaden() }
            }
        }
    }

    func aus() { aufgabe?.cancel(); rohAufgabe?.cancel(); zustand = .leer; ansicht = nil; url = nil; roh = [:] }

    private func rohLaden() {
        rohAufgabe?.cancel()
        guard rohZeigen, let u = url, ansicht != nil else { roh = [:]; return }
        rohAufgabe = Task { [weak self] in
            let r = await MetadatenLeser.rohwerte(u)
            guard let self, !Task.isCancelled, self.url == u else { return }
            self.roh = r ?? [:]
        }
    }
}
