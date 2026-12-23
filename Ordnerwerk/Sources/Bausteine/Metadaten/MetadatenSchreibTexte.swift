import Foundation
import SwiftUI

/// Texte von Bestätigung, Fortschritt und Bericht (Block 5f), fünf Sprachen in `Localizable.xcstrings` (Schlüssel `mbs.…`).
/// **Keine** Aussage „auf Platte geprüft“ (Entwurf 11 Nr. 4, Befund H1): der Bericht sagt, was geschah, nicht, was auf der Platte steht.
enum MetadatenSchreibTexte {
    static func hinweis(_ h: MetadatenSchreibSteuerung.Hinweis) -> String {
        switch h {
        case .nichtFreigeschaltet: tr("mbs.h.nichtFreigeschaltet")
        case .tokenUngueltig: tr("mbs.h.tokenUngueltig")
        case .laeuftSchon: tr("mbs.h.laeuftSchon")
        case .unterbrochenerLauf: tr("mbs.h.unterbrochen")
        case .exifToolFehlt: tr("mbs.h.exifToolFehlt")
        case .journalPlatz: tr("mbs.h.journalPlatz")
        case .journalNichtSchreibbar: tr("mbs.h.journalNichtSchreibbar")
        case .unerwartet: tr("mbs.h.unerwartet")
        }
    }

    /// Notbremse des Laufs (Code aus `MetadatenBericht.notbremse`).
    static func notbremse(_ code: String) -> String {
        switch code {
        case "dreiFehler": tr("mbs.nb.dreiFehler")
        case "ENOSPC": tr("mbs.nb.platz")
        case "journal": tr("mbs.nb.journal")
        case "laufwerk": tr("mbs.nb.laufwerk")
        default: tr("mbs.nb.sonst \(code)")
        }
    }

    /// Grund einer fehlgeschlagenen Datei (Code der Pipeline, nie ein Text aus den Metadaten).
    static func fehlerGrund(_ code: String) -> String {
        if code.hasPrefix("exiftool.") { return tr("mbs.f.exiftool") }
        if code.hasPrefix("pruefung") || code.hasPrefix("lesen.") || code.hasPrefix("typ.") { return tr("mbs.f.pruefung") }
        if code == "original.geaendert" || code == "ordner.geaendert" || code == "ziel.geaendert" || code == "sicherung.geaendert" {
            return tr("mbs.f.geaendert")
        }
        if code.hasPrefix("journal.") { return tr("mbs.f.journal") }
        if code.hasPrefix("sicherung") { return tr("mbs.f.sicherung") }
        if code.hasPrefix("tausch.") { return tr("mbs.f.tausch") }
        if code.hasPrefix("arbeit") || code.hasPrefix("ordner.") || code.hasPrefix("rechte.") || code.hasPrefix("acl.") {
            return tr("mbs.f.arbeitsordner")
        }
        if code == "abbruch" { return tr("mbs.f.abbruch") }
        return tr("mbs.f.sonst")
    }

    /// ExifTool-Meldungen bleiben Englisch (Entwurf 11 Nr. 6), höchstens 300 Zeichen, Steuerzeichen ersetzt.
    static func meldungVonExifTool(_ m: String) -> String? {
        let t = String(m.unicodeScalars.map { $0.value < 0x20 || $0.value == 0x7f ? " " : Character($0) }.map(String.init).joined())
            .trimmingCharacters(in: .whitespaces)
        if t.isEmpty { return nil }
        return t.count > 300 ? String(t.prefix(300)) + "…" : t
    }

    /// Eine Zeile des Berichts: Ergebnis (kurz) und ein Zusatz (Grund, Hinweise).
    struct Ergebnis: Equatable {
        enum Art { case geaendert, unveraendert, uebersprungen, fehlgeschlagen, offen }
        var art: Art
        var text: String
        var zusatz: [String] = []
        /// „Meldung von ExifTool“ (Englisch).
        var exifTool: String?
    }

    static func ergebnis(_ a: MetadatenDateiAusgang) -> Ergebnis {
        switch a {
        case .geaendert(let i):
            var z: [String] = []
            if i.quarantaeneErneuert { z.append(tr("mbs.z.quarantaene")) }
            if i.attributeNichtGesetzt > 0 { z.append(tr("mbs.z.attribute \(i.attributeNichtGesetzt)")) }
            if i.betriebsart == .neu { z.append(tr("mbs.z.neueBegleit")) }
            if !i.reste.isEmpty { z.append(tr("mbs.z.reste \(i.reste.count)")) }
            return Ergebnis(art: .geaendert, text: tr("mbs.e.geaendert"), zusatz: z)
        case .unveraendert:
            return Ergebnis(art: .unveraendert, text: tr("mbs.e.unveraendert"))
        case .uebersprungen(let g):
            return Ergebnis(art: .uebersprungen, text: tr("mbs.e.uebersprungen"), zusatz: [uebersprungenText(g)])
        case .uebersprungenIntern(let c):
            return Ergebnis(art: .uebersprungen, text: tr("mbs.e.uebersprungen"), zusatz: [tr("mbs.e.intern \(c)")])
        case .fehlgeschlagen(let code, let meldung, _, _, let reste):
            var z = [fehlerGrund(code)]
            if !reste.isEmpty { z.append(tr("mbs.z.reste \(reste.count)")) }
            return Ergebnis(art: .fehlgeschlagen, text: tr("mbs.e.fehlgeschlagen"), zusatz: z, exifTool: meldungVonExifTool(meldung))
        case .abgebrochen, .gestoppt, .swapUnbrauchbar:
            return Ergebnis(art: .offen, text: tr("mbs.e.offen"))
        }
    }

    static func uebersprungenText(_ g: MetadatenUebersprungen) -> String { MetadatenUebersprungenTexte.text(g) }

    /// Eine Datei im Rückgängig-Bericht.
    static func rueckErgebnis(_ a: MetadatenRueckgaengig.Ausgang) -> Ergebnis {
        switch a {
        case .zurueckgenommen(let i):
            var z = MetadatenRueckgaengigTexte.hinweise(i)
            if let p = i.dateiImPapierkorb { _ = p; z.append(tr("mbs.r.imPapierkorb")) }
            if let p = i.dateiAbgelegt { z.append(tr("mbs.r.abgelegt \(p.text)")) }
            if i.sicherungAusPapierkorbGeholt { z.append(tr("mbs.r.geholt")) }
            if i.attributeNichtGesetzt > 0 { z.append(tr("mbs.z.attribute \(i.attributeNichtGesetzt)")) }
            return Ergebnis(art: .geaendert, text: tr("mbs.r.zurueck"), zusatz: z)
        case .uebersprungen(let g):
            return Ergebnis(art: .uebersprungen, text: tr("mbs.e.uebersprungen"), zusatz: [MetadatenRueckgaengigTexte.grund(g)])
        case .fehlgeschlagen(let code, _):
            return Ergebnis(art: .fehlgeschlagen, text: tr("mbs.e.fehlgeschlagen"), zusatz: [fehlerGrund(code)])
        case .gestoppt(_, let h):
            return Ergebnis(art: .fehlgeschlagen, text: tr("mbs.r.gestoppt"), zusatz: [h])
        case .offen:
            return Ergebnis(art: .offen, text: tr("mbs.e.offen"))
        }
    }

    /// Eine Zeile der Rückgängig-Vorschau.
    static func rueckVorschau(_ e: MetadatenRueckgaengig.Eintrag) -> (text: String, moeglich: Bool) {
        switch e.status {
        case .moeglich: return (e.schwaechererPruefung ? tr("mbs.rv.schwaecher") : tr("mbs.rv.moeglich"), true)
        case .sicherungImPapierkorb: return (tr("mbs.rv.papierkorb"), true)
        case .nein(let g): return (MetadatenRueckgaengigTexte.grund(g), false)
        }
    }
}
