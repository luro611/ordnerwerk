import Testing
import Foundation
@testable import Ordnerwerk

/// Schritt 0: Der Baustein „Commander“ ist da, der Platzhalter „Ordner vergleichen“ ist weg, nichts verweist ins Leere.
@Suite struct CommanderGeruestTests {
    private func katalog() throws -> [String: Any] {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../Resources/Localizable.xcstrings").standardized
        let d = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        return d["strings"] as! [String: Any]
    }

    @Test func commanderIstEinBausteinUndVergleichenIstEntfernt() {
        #expect(Baustein.allCases.contains(.commander))
        #expect(Baustein.commander.verfuegbar)
        #expect(!Baustein.allCases.map(\.rawValue).contains("vergleichen"))
        #expect(Baustein.commander.symbol == "rectangle.split.2x1")
    }

    @Test func jederBausteinHatEinenTitelImKatalog() throws {
        let k = try katalog()
        for b in Baustein.allCases {
            #expect(k["nav.\(b.rawValue)"] != nil, "nav.\(b.rawValue) fehlt")
        }
        #expect(k["nav.vergleichen"] == nil, "toter Schlüssel des Platzhalters")
    }

    @Test func commanderHeisstInAllenSprachenCommander() throws {
        let l = ((try katalog())["nav.commander"] as! [String: Any])["localizations"] as! [String: Any]
        for s in SprachenTests.sprachen {
            let t = (((l[s] as! [String: Any])["stringUnit"]) as! [String: Any])["value"] as! String
            #expect(t == "Commander", "\(s)")
            #expect(!t.localizedCaseInsensitiveContains("norton"))
        }
    }

    @Test func keinSchluesselNenntNorton() throws {
        let k = try katalog()
        for (schluessel, wert) in k {
            let l = (wert as! [String: Any])["localizations"] as! [String: Any]
            for (_, v) in l {
                let t = (((v as! [String: Any])["stringUnit"]) as! [String: Any])["value"] as! String
                #expect(!t.localizedCaseInsensitiveContains("norton"), "\(schluessel)")
            }
        }
    }
}
