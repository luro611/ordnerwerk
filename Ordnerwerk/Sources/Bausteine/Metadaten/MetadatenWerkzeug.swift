import Foundation

/// Der ExifTool-Teil der Pipeline (Block 5, Entwurf 3): Vorher/Nachher **lesen** und in der Arbeitskopie **schreiben**. In Tests ersetzbar
/// (Kill-Punkt-Tests brauchen nicht für jeden Punkt einen Perl-Prozess). Die Methoden dürfen nur `SimulierterAbsturz` werfen
/// (Test: „Prozess stirbt mitten im Lauf“); alle anderen Fehler stehen im `Result`.
protocol MetadatenWerkzeug: Sendable {
    /// ExifTool ist da und lauffähig (Version, Perl), sonst verweigert der Lauf den Start (Entwurf 4 Schritt 0).
    func bereit() -> Bool
    func lesen(ordner: String, name: String, mitHash: Bool, abbruch: (@Sendable () -> Bool)?) throws -> Result<MetadatenPruefung.Lesung, ExifToolFehler>
    func schreiben(_ auftrag: MetadatenSchreibAufruf.Auftrag, abbruch: (@Sendable () -> Bool)?) throws -> Result<MetadatenSchreibAufruf.Ergebnis, MetadatenSchreibAufruf.Fehler>
}

/// Das echte ExifTool aus dem App-Paket.
struct ExifToolWerkzeug: MetadatenWerkzeug {
    var technik = MetadatenSchreibAufruf.Technik()
    init() {}

    func bereit() -> Bool {
        if case .success = ExifToolLocator.pruefenSynchron() { return true }
        return false
    }

    func lesen(ordner: String, name: String, mitHash: Bool, abbruch: (@Sendable () -> Bool)?) throws -> Result<MetadatenPruefung.Lesung, ExifToolFehler> {
        MetadatenPruefung.lesen(ordner: ordner, name: name, mitHash: mitHash, abbruch: abbruch)
    }

    func schreiben(_ auftrag: MetadatenSchreibAufruf.Auftrag, abbruch: (@Sendable () -> Bool)?) throws -> Result<MetadatenSchreibAufruf.Ergebnis, MetadatenSchreibAufruf.Fehler> {
        MetadatenSchreibAufruf.schreiben(auftrag, technik: technik, abbruch: abbruch)
    }
}
