import Foundation
import Darwin
@testable import Ordnerwerk

/// Temporäre Ordner für die Commander-Tests. Alles liegt unter einem eigenen Wurzelordner und wird danach entfernt.
final class TestBaum {
    let wurzel: URL
    init() throws {
        let t = FileManager.default.temporaryDirectory.appendingPathComponent("cmd-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: t, withIntermediateDirectories: true)
        // kanonisch (der Tempordner liegt unter /var → /private/var)
        wurzel = URL(fileURLWithPath: CommanderSchutz.kanonisieren(t.path))
    }
    var pfad: String { wurzel.path }
    func p(_ teil: String) -> String { pfad + "/" + teil }
    @discardableResult func datei(_ name: String, _ inhalt: String = "x") throws -> String {
        let u = wurzel.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(inhalt.utf8).write(to: u)
        return u.path
    }
    @discardableResult func ordner(_ name: String) throws -> String {
        let u = wurzel.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u.path
    }
    func link(_ name: String, auf ziel: String) throws {
        try FileManager.default.createSymbolicLink(atPath: p(name), withDestinationPath: ziel)
    }
    func aufraeumen() {
        // Alles wieder anfassbar machen, dann entfernen.
        if let e = FileManager.default.enumerator(atPath: pfad) {
            for case let r as String in e { chmod(p(r), 0o755) }
        }
        chmod(pfad, 0o755)
        try? FileManager.default.removeItem(at: wurzel)
    }
    deinit { aufraeumen() }
}

/// Volume-Auskunft für Tests: feste Mountpunkte und Fähigkeiten.
struct TestVolumes: VolumeAuskunft {
    var mounts: Set<String> = []
    var f = VolumeFaehigkeiten.unbekannt()
    func mountpunkte() -> Set<String> { mounts }
    func faehigkeiten(fuer pfad: String) -> VolumeFaehigkeiten { f }
}
