import Testing
import Foundation
@testable import Ordnerwerk

struct ArchiveGrossTests {
    /// Viele lange Namen mit Umlauten: Die Liste von bsdtar kommt in Blöcken, die mitten in einem Zeichen enden.
    @Test func umlauteUeberBlockgrenzen() throws {
        let fm = FileManager.default
        let basis = fm.temporaryDirectory.appendingPathComponent("ow-umlaut-\(UUID().uuidString)").path
        defer { try? fm.removeItem(atPath: basis) }
        try fm.createDirectory(atPath: basis + "/q", withIntermediateDirectories: true)
        let lang = String(repeating: "äöü€", count: 20)
        for i in 0..<3000 { fm.createFile(atPath: basis + "/q/\(i)-\(lang)", contents: Data()) }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: Archive.bsdtar)
        p.arguments = ["--format", "zip", "-c", "-f", basis + "/a.zip", "-C", basis, "q"]
        p.environment = ["LC_ALL": "en_US.UTF-8"]
        try p.run(); p.waitUntilExit()
        let i = try Archive.lesen(archiv: basis + "/a.zip")
        #expect(i.eintraege.count == 3001)
        #expect(!i.eintraege.contains { $0.pfad.contains("\u{FFFD}") })
    }

    @Test func auswahlBringtUnterordnerMitAberKeineNamensvettern() {
        func e(_ p: String) -> Archive.Eintrag { .init(pfad: p, istOrdner: false, istLink: false, linkZiel: nil, groesse: 1, datum: "") }
        var i = Archive.Inhalt()
        i.eintraege = [e("a"), e("a/b"), e("a/c/d"), e("ab"), e("x/a")]
        #expect(Archive.gewaehlt(i, auswahl: ["a"]).map(\.pfad) == ["a", "a/b", "a/c/d"])
        #expect(Archive.gewaehlt(i, auswahl: ["a/c", "x/a"]).map(\.pfad) == ["a/c/d", "x/a"])
    }
}
