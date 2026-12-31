import Foundation

/// Text, warum eine Datei übersprungen wird (Vorschau und Bericht); die Schlüssel `mbl.skip.…` stehen in `Localizable.xcstrings`.
enum MetadatenUebersprungenTexte {
    static func text(_ g: MetadatenUebersprungen) -> String {
        switch g {
        case .nichtLesbar(let t): tr("mbl.skip.nichtLesbar \(t)")
        case .nichtGefunden: tr("mbl.skip.nichtGefunden")
        case .keineDatei: tr("mbl.skip.keineDatei")
        case .verknuepfung: tr("mbl.skip.verknuepfung")
        case .mehrfachVerlinkt: tr("mbl.skip.mehrfach")
        case .paket: tr("mbl.skip.paket")
        case .nurLesen(let t): tr("mbl.skip.nurLesen \(t)")
        case .endungPasstNicht: tr("mbl.skip.endung")
        case .iimZeichensatz: tr("mbl.skip.zeichensatz")
        case .geschuetzterOrt: tr("mbl.skip.geschuetzterOrt")
        case .schutzflag: tr("mbl.skip.schutzflag")
        case .schreibgeschuetzt: tr("mbl.skip.schreibgeschuetzt")
        case .ordnerNichtBeschreibbar: tr("mbl.skip.ordnerNichtBeschreibbar")
        case .laufwerkNichtUnterstuetzt(let t): tr("mbl.skip.laufwerk \(t)")
        case .nurInICloud: tr("mbl.skip.nurInICloud")
        case .fremderBesitzer: tr("mbl.skip.fremderBesitzer")
        case .begleitdateiVorhanden: tr("mbl.skip.begleitVorhanden")
        case .begleitdateiMehrdeutig: tr("mbl.skip.begleitMehrdeutig")
        case .begleitdateiKeinXMP: tr("mbl.skip.begleitKeinXMP")
        case .begleitdateiDoppelt: tr("mbl.skip.begleitDoppelt")
        case .dateiDoppelt: tr("mbl.skip.dateiDoppelt")
        case .zielWerteVerschieden: tr("mbl.skip.zielWerte")
        case .aclVerbietet: tr("mbl.skip.acl")
        case .hatSichGeaendert: tr("mbl.skip.geaendert")
        case .bigTIFF: tr("mbl.skip.bigtiff")
        case .namenZuLang: tr("mbl.skip.namenZuLang")
        case .zuWenigPlatz: tr("mbl.skip.platz")
        }
    }
}
