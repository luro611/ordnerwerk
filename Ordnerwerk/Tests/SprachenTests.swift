import Testing
import Foundation
@testable import Ordnerwerk

/// Jeder Text gibt es in allen fünf Sprachen, mit denselben Platzhaltern.
@Suite struct SprachenTests {
    static let sprachen = ["de", "en", "fr", "es", "it"]

    /// Alle Texte einer Sprache: der eine Text oder die Mehrzahl-Varianten (Eintrag/Einträge).
    static func texte(_ l: [String: Any], _ sprache: String) -> [String] {
        guard let e = l[sprache] as? [String: Any] else { return [] }
        if let u = (e["stringUnit"] as? [String: Any])?["value"] as? String { return [u] }
        guard let p = (e["variations"] as? [String: Any])?["plural"] as? [String: Any] else { return [] }
        return ["one", "other"].compactMap { ((p[$0] as? [String: Any])?["stringUnit"] as? [String: Any])?["value"] as? String }
    }

    @Test func einzahlHatEigenenText() throws {
        let k = try katalog()
        for schluessel in ["run.status.done %lld", "trash.items %lld %@", "cmd.act.summe %lld %@"] {
            let l = (k[schluessel] as! [String: Any])["localizations"] as! [String: Any]
            for s in Self.sprachen {
                let ts = Self.texte(l, s)
                #expect(ts.count == 2 && ts[0] != ts[1], "\(schluessel): \(s) braucht Einzahl und Mehrzahl")
            }
        }
    }

    private func katalog() throws -> [String: Any] {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../Resources/Localizable.xcstrings").standardized
        let d = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        return d["strings"] as! [String: Any]
    }

    private func platzhalter(_ s: String) -> [String] {
        let rx = try! NSRegularExpression(pattern: "%(lld|@)")
        return rx.matches(in: s, range: NSRange(s.startIndex..., in: s)).map { String(s[Range($0.range, in: s)!]) }.sorted()
    }

    @Test func alleTexteInAllenSprachenMitGleichenPlatzhaltern() throws {
        let k = try katalog()
        #expect(k.count > 100)
        for (schluessel, wert) in k {
            let l = (wert as! [String: Any])["localizations"] as! [String: Any]
            let de = Self.texte(l, "de").first ?? ""
            for s in Self.sprachen {
                let ts = Self.texte(l, s)
                #expect(!ts.isEmpty && ts.allSatisfy { !$0.isEmpty }, "\(schluessel): \(s) fehlt")
                for t in ts { #expect(platzhalter(t) == platzhalter(de), "\(schluessel): Platzhalter in \(s)") }
            }
        }
    }

    @Test func bestaetigungswortIstInJederSpracheAnders() throws {
        let k = try katalog()
        let l = (k["confirm.word"] as! [String: Any])["localizations"] as! [String: Any]
        let worte = Self.sprachen.map { (((l[$0] as! [String: Any])["stringUnit"]) as! [String: Any])["value"] as! String }
        #expect(Set(worte).count == worte.count)
        #expect(worte.allSatisfy { $0 == $0.uppercased() })
    }

    @Test func bestaetigungswortStehtImHinweistext() throws {
        let k = try katalog()
        func text(_ schluessel: String, _ sprache: String) -> String {
            let l = (k[schluessel] as! [String: Any])["localizations"] as! [String: Any]
            return ((l[sprache] as! [String: Any])["stringUnit"] as! [String: Any])["value"] as! String
        }
        for s in Self.sprachen {
            #expect(text("confirm.type %lld", s).contains(text("confirm.word", s)), "\(s): Hinweis nennt das Wort nicht")
        }
    }

    @Test func paketEnthaeltAlleSprachen() {
        let vorhanden = Set(Bundle.main.localizations)
        for s in Self.sprachen { #expect(vorhanden.contains(s), "\(s) fehlt im Paket") }
    }
}
