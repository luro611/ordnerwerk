import Foundation

/// Freigabe des Schreibens (Block 5, Entwurf 15): eine Konstante im Quelltext, **aus**, bis die Opus-Zwischenprüfung über 5b und 5c
/// abgeschlossen ist. Sie wird erst mit einem eigenen, geprüften Commit auf `true` gesetzt. Die Sperre sitzt in der untersten Schicht
/// des Laufs (`MetadatenLauf.start`), nie nur in der Oberfläche.
enum MetadatenSchalter {
    static let schreibenFreigegeben = false

    #if DEBUG
    /// Nur für Tests (nur in Debug-Bauten, im Release gibt es diesen Weg nicht): Ein Lauf darf auch bei `schreibenFreigegeben == false`
    /// schreiben, wenn (1) der Prozess ein Testlauf ist **und** (2) **jedes** Ziel in einem Wegwerf-Ordner unter dem Temp-Ordner und
    /// unterhalb des angegebenen Präfixes liegt.
    static func testFreigabeGilt(praefix: String?, ziele: [Commander.Pfad]) -> Bool {
        guard let praefix, istTestlauf else { return false }
        let temp = CommanderSchutz.kanonisieren(FileManager.default.temporaryDirectory.path)
        let basis = CommanderSchutz.kanonisieren(praefix)
        guard basis.hasPrefix(temp + "/") || basis == temp, basis.count > temp.count + 1 else { return false }
        return !ziele.isEmpty && ziele.allSatisfy { $0.liegtUnter(Commander.Pfad(basis)) }
    }

    static var istTestlauf: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            || ProcessInfo.processInfo.environment["XCTestBundlePath"] != nil
            || Bundle.allBundles.contains { $0.bundlePath.hasSuffix(".xctest") }
    }
    #endif
}
