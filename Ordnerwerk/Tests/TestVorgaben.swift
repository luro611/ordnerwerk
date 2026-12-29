import Testing
import Foundation

/// Einstellungen für Tests. Ein Suite-Name, der ein absoluter Pfad ist, legt die `.plist` genau dort ab:
/// im Temp-Ordner, nie in `~/Library/Preferences` (dort blieben sie sonst liegen, auch nach `removePersistentDomain`).
enum TestVorgaben {
    static let ordner: String = {
        let pfad = NSTemporaryDirectory() + "ordnerwerk-testvorgaben-\(getpid())"
        try? FileManager.default.createDirectory(atPath: pfad, withIntermediateDirectories: true)
        atexit { try? FileManager.default.removeItem(atPath: TestVorgaben.ordner) }
        return pfad
    }()

    /// Neuer, leerer Suite-Name (für Tests, die auch `persistentDomain(forName:)` brauchen).
    static func name(_ praefix: String) -> String { "\(ordner)/\(praefix)-\(UUID().uuidString)" }

    static func neu(_ praefix: String) -> UserDefaults { UserDefaults(suiteName: name(praefix))! }
}

@Suite struct TestVorgabenTests {
    /// Wächter: Tests legen Einstellungen nur über `TestVorgaben` an.
    @Test func keinTestLegtEigeneSuiteAn() throws {
        let tests = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let muster = "UserDefaults(" + "suiteName:"
        for datei in try FileManager.default.contentsOfDirectory(at: tests, includingPropertiesForKeys: nil)
        where datei.pathExtension == "swift" && datei.lastPathComponent != "TestVorgaben.swift" {
            for zeile in try String(contentsOf: datei, encoding: .utf8).split(separator: "\n") where zeile.contains(muster) {
                let sicher = zeile.contains(muster + " name)") || zeile.contains(muster + " n)")
                #expect(sicher, "\(datei.lastPathComponent): \(zeile)")
            }
        }
        for datei in try FileManager.default.contentsOfDirectory(at: tests, includingPropertiesForKeys: nil)
        where datei.pathExtension == "swift" {
            let text = try String(contentsOf: datei, encoding: .utf8)
            if text.contains(muster + " name)") || text.contains(muster + " n)") {
                #expect(text.contains("TestVorgaben.name("), "\(datei.lastPathComponent): Suite-Name nicht aus TestVorgaben")
            }
        }
    }
}
