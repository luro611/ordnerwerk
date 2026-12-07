// Prüfwerkzeug der Update-Skripte: Appcast bauen und Unterschriften mit dem ÖFFENTLICHEN Schlüssel prüfen.
// Unterschreiben kann es nur mit einem frisch erzeugten Probe-Schlüssel; den echten benutzt allein sign_update.
import CryptoKit
import Foundation

struct Fehler: Error { let text: String; init(_ t: String) { text = t } }

let sparkleNS = "http://www.andymatuschak.org/xml-namespaces/sparkle"
let marke = Data("<!-- sparkle-signatures:".utf8)

func schluessel(_ s: String) throws -> Curve25519.Signing.PublicKey {
    guard let d = Data(base64Encoded: s), d.count == 32 else { throw Fehler("Der öffentliche Schlüssel ist ungültig.") }
    return try Curve25519.Signing.PublicKey(rawRepresentation: d)
}

func gueltig(_ signatur: String, _ daten: Data, _ oeffentlich: String) throws -> Bool {
    guard let s = Data(base64Encoded: signatur) else { return false }
    return try schluessel(oeffentlich).isValidSignature(s, for: daten)
}

/// Sparkle hängt die Unterschrift als Kommentar an; sie gilt für alles davor. Danach darf nichts mehr kommen.
func pruefeFeed(_ pfad: String, _ oeffentlich: String) throws {
    let daten = try Data(contentsOf: URL(fileURLWithPath: pfad))
    guard let ort = daten.range(of: marke, options: .backwards) else { throw Fehler("Die Liste ist nicht unterschrieben.") }
    let kommentar = String(decoding: daten[ort.lowerBound...], as: UTF8.self)
    let zeilen = kommentar.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
    guard zeilen.count == 4, zeilen[1].hasPrefix("edSignature: "), zeilen[2].hasPrefix("length: "), zeilen[3] == "-->",
          let laenge = Int(zeilen[2].dropFirst("length: ".count)), laenge == ort.lowerBound
    else { throw Fehler("Die Unterschrift der Liste hat nicht die erwartete Form.") }
    guard try gueltig(String(zeilen[1].dropFirst("edSignature: ".count)), daten.prefix(laenge), oeffentlich)
    else { throw Fehler("Die Unterschrift der Liste ist falsch.") }
}

struct Eintrag {
    let element: XMLElement
    let build: Int
    let version: String
    let url: String
    let signatur: String
    let laenge: Int
}

func lesen(_ pfad: String) throws -> [Eintrag] {
    let daten = try Data(contentsOf: URL(fileURLWithPath: pfad))
    let doc = try XMLDocument(data: daten, options: [.nodePreserveCDATA, .nodeLoadExternalEntitiesNever])
    guard doc.dtd == nil, let kanal = doc.rootElement()?.elements(forName: "channel").first
    else { throw Fehler("Die Liste ist kein Appcast.") }
    return try kanal.elements(forName: "item").map { item in
        func kind(_ name: String) -> String? { item.elements(forName: "sparkle:\(name)").first?.stringValue }
        guard let anlage = item.elements(forName: "enclosure").first,
              let build = kind("version").flatMap({ Int($0) }),
              let version = kind("shortVersionString"),
              let url = anlage.attribute(forName: "url")?.stringValue,
              let signatur = anlage.attribute(forName: "sparkle:edSignature")?.stringValue, !signatur.isEmpty,
              let laenge = anlage.attribute(forName: "length")?.stringValue.flatMap({ Int($0) }), laenge > 0
        else { throw Fehler("Ein Eintrag der Liste ist unvollständig.") }
        return Eintrag(element: item, build: build, version: version, url: url, signatur: signatur, laenge: laenge)
    }
}

/// Neueste zuerst, Nummern streng fallend, nur HTTPS.
func ordnungPruefen(_ eintraege: [Eintrag]) throws {
    guard !eintraege.isEmpty else { throw Fehler("Die Liste ist leer.") }
    for (a, b) in zip(eintraege, eintraege.dropFirst()) where a.build <= b.build {
        throw Fehler("Die Reihenfolge stimmt nicht: \(a.build) steht über \(b.build).")
    }
    for e in eintraege {
        guard let u = URL(string: e.url), u.scheme == "https", u.host != nil else { throw Fehler("Keine HTTPS-Adresse: \(e.url)") }
    }
}

func esc(_ s: String) -> String {
    s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
        .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
}

/// Release-Notizen: nur Text und einfaches HTML, nichts, was nachlädt oder ausgeführt wird.
func notizen(_ pfad: String) throws -> String {
    let text = try String(contentsOfFile: pfad, encoding: .utf8)
    let klein = text.lowercased()
    for verboten in ["<script", "<iframe", "<img", "<object", "<embed", "<link", "<style", "<form", "<meta",
                     "src=", "javascript:", "data:", "]]>"] where klein.contains(verboten) {
        throw Fehler("In den Release-Notizen ist „\(verboten)“ nicht erlaubt.")
    }
    if klein.range(of: #"\son[a-z]+\s*="#, options: .regularExpression) != nil {
        throw Fehler("In den Release-Notizen sind keine on…-Angaben erlaubt.")
    }
    // Zusätzlich eine Erlaubnisliste: Eine Liste des Verbotenen ist nie vollständig (svg, style=, srcset, Zeichen-
    // Codes …). Erlaubt sind nur einfache Text-Elemente; Angaben nur als href="https://…" an Links.
    let erlaubt: Set<String> = ["h1", "h2", "h3", "h4", "h5", "h6", "p", "br", "hr", "ul", "ol", "li", "b", "i", "em",
                                "strong", "code", "pre", "blockquote", "small", "sub", "sup", "span", "div", "a"]
    if klein.contains("<!") || klein.contains("<?") {
        throw Fehler("In den Release-Notizen sind keine Kommentare oder Sonderangaben erlaubt.")
    }
    let tag = try NSRegularExpression(pattern: #"<\s*(/?)\s*([a-z0-9]*)([^>]*)(>?)"#)
    for m in tag.matches(in: klein, range: NSRange(klein.startIndex..., in: klein)) {
        let teil = { (i: Int) in Range(m.range(at: i), in: klein).map { String(klein[$0]) } ?? "" }
        let name = teil(2), rest = teil(3)
        guard teil(4) == ">", erlaubt.contains(name) else {
            throw Fehler("In den Release-Notizen ist das Element „<\(teil(1))\(name)“ nicht erlaubt.")
        }
        let angaben = rest.trimmingCharacters(in: .whitespaces)
        if angaben.isEmpty || angaben == "/" { continue }
        guard name == "a", teil(1).isEmpty,
              angaben.range(of: #"^href\s*=\s*"https://[^"<>&\s]+"$"#, options: .regularExpression) != nil else {
            throw Fehler("In den Release-Notizen ist die Angabe „\(angaben)“ nicht erlaubt (nur href=\"https://…\" an Links).")
        }
    }
    return text
}

// baue <alte Liste oder -> <Ziel> <Version> <Build> <URL> <Signatur> <Länge> <Mindest-macOS> [Notizen]
func baue(_ a: [String]) throws {
    guard a.count == 8 || a.count == 9, let build = Int(a[3]), let laenge = Int(a[6]) else { throw Fehler("baue: falsche Angaben") }
    let alte = a[0] == "-" ? [] : try lesen(a[0])
    if a[0] != "-" { try ordnungPruefen(alte) }
    if let hoechste = alte.map(\.build).max(), build <= hoechste {
        throw Fehler("Die Build-Nummer \(build) ist nicht größer als die bisher höchste (\(hoechste)).")
    }
    var beschreibung = ""
    if a.count == 9 { beschreibung = "\n      <description><![CDATA[\(try notizen(a[8]))]]></description>" }
    var items = ["""
        <item>
              <title>Version \(esc(a[2]))</title>
              <sparkle:version>\(build)</sparkle:version>
              <sparkle:shortVersionString>\(esc(a[2]))</sparkle:shortVersionString>
              <sparkle:minimumSystemVersion>\(esc(a[7]))</sparkle:minimumSystemVersion>\(beschreibung)
              <enclosure url="\(esc(a[4]))" sparkle:edSignature="\(esc(a[5]))" length="\(laenge)" type="application/octet-stream"/>
            </item>
        """]
    items += alte.map { $0.element.xmlString(options: [.nodePreserveCDATA]) }
    let xml = """
    <?xml version="1.0" encoding="utf-8"?>
    <rss version="2.0" xmlns:sparkle="\(sparkleNS)">
      <channel>
        <title>Ordnerwerk</title>
        \(items.joined(separator: "\n    "))
      </channel>
    </rss>

    """
    try xml.write(toFile: a[1], atomically: true, encoding: .utf8)
    try ordnungPruefen(try lesen(a[1]))
}

do {
    var a = Array(CommandLine.arguments.dropFirst())
    guard !a.isEmpty else { throw Fehler("Befehl fehlt.") }
    let befehl = a.removeFirst()
    switch (befehl, a.count) {
    case ("probeschluessel", 1):   // nur für den Probelauf: neuer Wegwerf-Schlüssel als Datei
        let k = Curve25519.Signing.PrivateKey()
        guard FileManager.default.createFile(atPath: a[0], contents: Data(k.rawRepresentation.base64EncodedString().utf8),
                                             attributes: [.posixPermissions: 0o600]) else { throw Fehler("Datei nicht schreibbar.") }
        print(k.publicKey.rawRepresentation.base64EncodedString())
    case ("pruefe", 3):            // <öffentlich> <Signatur> <Datei>
        guard try gueltig(a[1], Data(contentsOf: URL(fileURLWithPath: a[2])), a[0]) else { throw Fehler("Die Unterschrift der Datei ist falsch.") }
    case ("pruefe-feed", 2):       // <öffentlich> <Liste>
        try pruefeFeed(a[1], a[0])
    case ("oberster", 1):          // <Liste> → Version, Build, URL, Signatur, Länge (je eine Zeile)
        let e = try lesen(a[0]); try ordnungPruefen(e)
        print(e[0].version, e[0].build, e[0].url, e[0].signatur, e[0].laenge, separator: "\n")
    case ("baue", _):
        try baue(a)
    default:
        throw Fehler("Unbekannter Befehl: \(befehl)")
    }
} catch let f as Fehler {
    FileHandle.standardError.write(Data("FEHLER: \(f.text)\n".utf8)); exit(1)
} catch {
    FileHandle.standardError.write(Data("FEHLER: \(error.localizedDescription)\n".utf8)); exit(1)
}
