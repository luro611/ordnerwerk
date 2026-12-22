import Foundation

/// Texte des Rückgängig (Block 5e) in fünf Sprachen. Die Oberfläche (Knopf, Vorschau, Bericht) kommt mit 5f; hier nur die Gründe.
enum MetadatenRueckgaengigTexte {
    static func grund(_ g: MetadatenRueckgaengig.Grund) -> String {
        switch g {
        case .geaendertSeitdem: tr("mrg.g.geaendertSeitdem")
        case .sicherungFehlt: tr("mrg.g.sicherungFehlt")
        case .sicherungNichtEindeutig: tr("mrg.g.sicherungNichtEindeutig")
        case .sicherungImPapierkorb: tr("mrg.g.sicherungImPapierkorb")
        case .nichtGetauscht: tr("mrg.g.nichtGetauscht")
        case .schonZurueck: tr("mrg.g.schonZurueck")
        case .unterbrochen: tr("mrg.g.unterbrochen")
        case .zielFehlt: tr("mrg.g.zielFehlt")
        case .laufwerkNichtAngeschlossen: tr("mrg.g.laufwerkNichtAngeschlossen")
        case .laufwerkUnklar: tr("mrg.g.laufwerkUnklar")
        case .keinPapierkorb: tr("mrg.g.keinPapierkorb")
        case .nichtPruefbar: tr("mrg.g.nichtPruefbar")
        case .sicherungsordnerFehlt: tr("mrg.g.sicherungsordnerFehlt")
        }
    }

    /// Hinweise zu einem erfolgreichen Rückgängig (je Datei, im Bericht).
    static func hinweise(_ i: MetadatenRueckgaengig.Info) -> [String] {
        var h: [String] = []
        if let s = i.dateiBleibtInSicherung { h.append(tr("mrg.i.bleibtInSicherung \(s.text)")) }
        if i.sicherungBleibt { h.append(tr("mrg.i.sicherungBleibt")) }
        if i.schwaechererPruefung { h.append(tr("mrg.i.schwaecher")) }
        return h
    }
}
