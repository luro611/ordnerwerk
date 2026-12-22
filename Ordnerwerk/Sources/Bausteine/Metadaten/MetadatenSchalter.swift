import Foundation

/// Freigabe des Schreibens (Block 5, Entwurf 15): eine Konstante im Quelltext, **aus**, bis die Opus-Zwischenprüfung über 5b und 5c
/// abgeschlossen ist. Sie wird erst mit einem eigenen, geprüften Commit auf `true` gesetzt; die Sperre sitzt später in der untersten
/// Schicht des Laufs (`MetadatenLauf.start`), nie nur in der Oberfläche. 5a schreibt keine Nutzerdatei und ändert sie nicht.
enum MetadatenSchalter {
    static let schreibenFreigegeben = false
}
