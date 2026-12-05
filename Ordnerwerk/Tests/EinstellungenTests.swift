import Testing
import Foundation
@testable import Ordnerwerk

/// Sprachwahl: Setzen und Entfernen von `AppleLanguages`, nur in einer eigenen Test-Suite.
@Suite struct EinstellungenTests {
    private func neueSuite() -> (UserDefaults, String) {
        let name = "ordnerwerk.test.\(UUID().uuidString)"
        return (UserDefaults(suiteName: name)!, name)
    }

    @Test func setzenSchreibtNurDieGewaehlteSprache() {
        let (d, name) = neueSuite()
        defer { d.removePersistentDomain(forName: name) }
        Sprachwahl.fr.speichern(in: d)
        #expect(d.persistentDomain(forName: name)?["AppleLanguages"] as? [String] == ["fr"])
        #expect(Sprachwahl.gespeichert(in: d, domain: name) == .fr)
    }

    @Test func systemspracheEntferntDenEintrag() {
        let (d, name) = neueSuite()
        defer { d.removePersistentDomain(forName: name) }
        Sprachwahl.es.speichern(in: d)
        Sprachwahl.system.speichern(in: d)
        #expect(d.persistentDomain(forName: name)?["AppleLanguages"] == nil)
        #expect(Sprachwahl.gespeichert(in: d, domain: name) == .system)
    }

    @Test func nichtsGespeichertIstSystemsprache() {
        let (d, name) = neueSuite()
        defer { d.removePersistentDomain(forName: name) }
        #expect(Sprachwahl.gespeichert(in: d, domain: name) == .system)
    }

    @Test func regionscodeUndUnbekanntes() {
        let (d, name) = neueSuite()
        defer { d.removePersistentDomain(forName: name) }
        d.set(["de-DE"], forKey: "AppleLanguages")
        #expect(Sprachwahl.gespeichert(in: d, domain: name) == .de)
        d.set(["ja"], forKey: "AppleLanguages")
        #expect(Sprachwahl.gespeichert(in: d, domain: name) == .system)
    }

    @Test func alleSprachenSindImPaketUndImKatalog() {
        let vorhanden = Set(Bundle.main.localizations)
        for s in Sprachwahl.allCases where s != .system { #expect(vorhanden.contains(s.rawValue)) }
        #expect(Sprachwahl.allCases.count == SprachenTests.sprachen.count + 1)
    }

    @Test func neueSchluesselSindInAllenSprachenVorhanden() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../Resources/Localizable.xcstrings").standardized
        let d = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        let k = d["strings"] as! [String: Any]
        let schluessel = ["einstellungen.lead", "einstellungen.accent", "einstellungen.sprache", "einstellungen.sprache.system",
                          "einstellungen.sprache.hinweis", "einstellungen.neustart.text", "einstellungen.neustart.knopf"]
        for sl in schluessel {
            let l = try #require((k[sl] as? [String: Any])?["localizations"] as? [String: Any], "\(sl) fehlt")
            for s in SprachenTests.sprachen {
                let t = ((l[s] as? [String: Any])?["stringUnit"] as? [String: Any])?["value"] as? String
                #expect(t?.isEmpty == false, "\(sl): \(s) fehlt")
            }
        }
    }
}
