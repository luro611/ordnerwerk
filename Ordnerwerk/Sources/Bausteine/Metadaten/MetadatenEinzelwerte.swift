import Foundation

/// Block 6 (Entwurf 7.3, 7.2 Nr. 1): Werte je Datei aus der Tabelle, Titelmuster und „Als neuen Satz sichern“.
/// Reine Daten und Regeln. Die Einzelwerte werden **vor** dem Planen in eine Eingabe je Datei eingerechnet; Plan, Vorschau,
/// Bestätigung und Schreiben laufen dadurch unverändert.

/// Die Spalten der Tabelle, in Tab-Reihenfolge.
enum MetadatenSpalte: String, CaseIterable, Sendable {
    case blende, brennweite, titel, beschreibung

    var pfad: WritableKeyPath<MetadatenEinzelwerte, String> {
        switch self {
        case .blende: \.blende
        case .brennweite: \.brennweite
        case .titel: \.titel
        case .beschreibung: \.beschreibung
        }
    }

    /// Zelle nach Tab (`rueckwaerts`: ⇧Tab): in der Zeile weiter, am Ende in die nächste Zeile. `nil`: hinter der letzten Zelle.
    static func naechste(zeile: Int, spalte: Int, rueckwaerts: Bool, zeilen: Int) -> (zeile: Int, spalte: Int)? {
        let n = allCases.count
        let i = zeile * n + spalte + (rueckwaerts ? -1 : 1)
        guard i >= 0, i < zeilen * n else { return nil }
        return (i / n, i % n)
    }
}

/// Eine Zeile der Tabelle, so wie getippt. Leere Zelle: es gilt, was bei „Felder“ (oder im Titelmuster) steht.
struct MetadatenEinzelwerte: Sendable, Equatable {
    var blende = ""
    var brennweite = ""
    var titel = ""
    var beschreibung = ""

    var istLeer: Bool { MetadatenSpalte.allCases.allSatisfy { leer($0) } }
    /// Leer ist auch eine Zelle, von der nach der Bereinigung nichts bleibt (Steuerzeichen, Zeilenumbruch): sie leert nie ein Feld.
    func leer(_ s: MetadatenSpalte) -> Bool { MetadatenSchreibText.bereinigen(self[keyPath: s.pfad]).text.isEmpty }

    /// Zahl mit Komma oder Punkt, höchstens zwei Nachkommastellen. Tausenderzeichen gelten als Fehler
    /// („1.000“ würde sonst still zu 1).
    static func zahl(_ text: String) -> Double? {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard t.range(of: #"^[0-9]{1,6}([.,][0-9]{1,2})?$"#, options: .regularExpression) != nil else { return nil }
        return Double(t.replacingOccurrences(of: ",", with: "."))
    }
}

/// Titel aus einem Muster: `{Nr}` (Zähler mit Startwert und Stellen) und `{Dateiname}` (ohne Endung).
struct MetadatenTitelmuster: Sendable, Equatable {
    static let startBereich = 0...999_999
    static let stellenBereich = 1...6

    var muster = ""
    var start = 1
    var stellen = 1

    var aktiv: Bool { !MetadatenSchreibText.bereinigen(muster).text.isEmpty }
    var gueltig: Bool { !aktiv || (Self.startBereich.contains(start) && Self.stellenBereich.contains(stellen)) }

    /// Sortierung für die Nummern und für die Tabelle: Dateiname wie im Finder, bei Gleichstand der Pfad.
    static func sortiert(_ pfade: [String]) -> [String] {
        pfade.sorted {
            let a = ($0 as NSString).lastPathComponent, b = ($1 as NSString).lastPathComponent
            let c = a.localizedStandardCompare(b)
            return c == .orderedSame ? $0 < $1 : c == .orderedAscending
        }
    }

    /// Nummer je Pfad. Dateien derselben Aufnahme (gleicher Ordner und Dateistamm, etwa RAW + JPEG) teilen sich eine Nummer.
    /// Jede gewählte Aufnahme zählt, auch eine, die später übersprungen wird oder einen eigenen Titel hat.
    func nummern(_ pfade: [String]) -> [String: Int] { nummern(sortiert: Self.sortiert(pfade)) }

    /// Wie `nummern`, für schon sortierte Pfade.
    func nummern(sortiert pfade: [String]) -> [String: Int] {
        var aus: [String: Int] = [:], aufnahmen: [String: Int] = [:]
        // Auch ungültige Eingaben (Tippfehler) werden für die Platzhalter gerechnet: nie überlaufen.
        let erste = min(max(start, Self.startBereich.lowerBound), Self.startBereich.upperBound)
        for p in pfade {
            let k = Self.aufnahme(p)
            let n = aufnahmen[k] ?? erste + aufnahmen.count
            aufnahmen[k] = n
            aus[p] = n
        }
        return aus
    }

    /// Verglichen wie das Begleitdatei-Ziel (`MetadatenPlaner`): Ordner und Stamm, NFC, ohne Groß-/Kleinschreibung.
    private static func aufnahme(_ pfad: String) -> String {
        MetadatenPlaner.begleitPfad(Commander.Pfad(pfad)).text.precomposedStringWithCanonicalMapping.lowercased()
    }

    func titel(pfad: String, nummer: Int) -> String {
        let name = ((pfad as NSString).lastPathComponent as NSString).deletingPathExtension
        let roh = String(nummer)
        let nr = String(repeating: "0", count: max(0, min(stellen, Self.stellenBereich.upperBound) - roh.count)) + roh
        // In einem Durchgang: Ein Dateiname, der selbst „{Nr}“ enthält, wird nicht noch einmal ersetzt.
        var aus = "", rest = muster[...]
        while let i = rest.firstIndex(of: "{") {
            aus += rest[..<i]
            rest = rest[i...]
            if rest.hasPrefix("{Nr}") { aus += nr; rest = rest.dropFirst(4) }
            else if rest.hasPrefix("{Dateiname}") { aus += name; rest = rest.dropFirst(11) }
            else { aus += "{"; rest = rest.dropFirst() }
        }
        return aus + rest
    }
}

extension MetadatenEingabe {
    /// Die Eingabe für genau eine Datei. Vorrang: Zelle der Tabelle, dann Titelmuster, dann das Feld.
    func fuer(pfad: String, nummer: Int) -> MetadatenEingabe {
        var e = self
        if titelmuster.aktiv {
            let t = titelmuster.titel(pfad: pfad, nummer: nummer)
            if !MetadatenSchreibText.bereinigen(t).text.isEmpty { e.titel = .setzen(t) }
        }
        if let w = einzelwerte[pfad] {
            if let z = MetadatenEinzelwerte.zahl(w.blende) { e.blende = .setzen(z) }
            if let z = MetadatenEinzelwerte.zahl(w.brennweite) { e.brennweite = .setzen(z) }
            if !w.leer(.titel) { e.titel = .setzen(w.titel) }
            if !w.leer(.beschreibung) { e.beschreibung = .setzen(w.beschreibung) }
        }
        return e
    }

    /// Fehler in der Tabelle und im Titelmuster, je Datei in fester Reihenfolge.
    func einzelwertFehler() -> [MetadatenEingabeFehler] {
        var f: [MetadatenEingabeFehler] = []
        if !titelmuster.gueltig { f.append(.init(feld: "titelmuster", grund: .muster)) }
        var jeDatei: [String: [MetadatenEingabeFehler]] = [:]
        for (pfad, w) in einzelwerte {
            for (spalte, bereich) in [(MetadatenSpalte.blende, Self.blendeBereich), (.brennweite, Self.brennweiteBereich)] where !w.leer(spalte) {
                if let z = MetadatenEinzelwerte.zahl(w[keyPath: spalte.pfad]) {
                    if !bereich.contains(z) {
                        jeDatei[pfad, default: []].append(.init(feld: spalte.rawValue, grund: .ausserhalb(von: bereich.lowerBound, bis: bereich.upperBound), datei: pfad))
                    }
                } else {
                    jeDatei[pfad, default: []].append(.init(feld: spalte.rawValue, grund: .keineZahl, datei: pfad))
                }
            }
        }
        // Sortiert werden nur die Dateien mit Fehler, nicht bei jedem Tastendruck alle.
        for pfad in MetadatenTitelmuster.sortiert(Array(jeDatei.keys)) { f += jeDatei[pfad]! }
        return f
    }
}

// MARK: Als neuen Satz sichern

/// Was ein Satz nicht speichern kann (Entwurf 11): es wird gesagt, nicht still weggelassen.
enum MetadatenSatzLuecke: String, Sendable, CaseIterable {
    case leeren, brennweite, blende, monatTag, entfernen, tabelle, titelmuster
    /// Kein fehlendes Feld, sondern ein zusätzliches: ein Festbrennweiten-Objektiv bringt beim Übernehmen seine Brennweite mit.
    case objektivBrennweite
}

extension MetadatenEingabe {
    /// Baut aus den Feldern einen Satz. Ein Feld, das nicht „setzen“ ist, bleibt im Satz leer („nicht ändern“).
    func alsSatz(name: String) -> (satz: MetadatenSatz, luecken: [MetadatenSatzLuecke]) {
        var luecken: [MetadatenSatzLuecke] = []
        var s = MetadatenSatz(name: name)
        s.kamera = kamera.wert?.id
        s.objektiv = objektiv.wert?.id
        s.film = film.wert?.id
        s.entwicklung = entwicklung.wert?.id
        func text(_ a: MetadatenAktion<String>) -> String? {
            guard let t = a.wert?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
            return t
        }
        var f = MetadatenSatzFelder()
        f.titel = text(titel)
        f.beschreibung = text(beschreibung)
        if let l = stichworte.wert, !l.isEmpty {
            if stichwortModus == .entfernen { luecken.append(.entfernen) }
            else { f.stichworte = l; f.stichwortModus = stichwortModus == .ersetzen ? .ersetzen : .hinzufuegen }
        }
        if let d = datum.wert {
            f.jahr = d.jahr
            if d.monat != nil { luecken.append(.monatTag) }
        }
        let o = MetadatenOrtAngabe(ort: text(ort) ?? "", stadt: text(stadt) ?? "", land: text(land) ?? "",
                                   laenderCode: text(laenderCode) ?? "", bundesland: text(bundesland) ?? "")
        if !o.istLeer { f.ort = o }
        f.urheber = text(urheber)
        f.copyright = text(copyright)
        f.filmAlsStichwort = filmAlsStichwort
        f.entwicklungInBeschreibung = entwicklungInBeschreibung
        s.felder = f

        let leert = [kamera.istLeeren, objektiv.istLeeren, brennweite.istLeeren, blende.istLeeren, film.istLeeren, entwicklung.istLeeren,
                     datum.istLeeren, titel.istLeeren, beschreibung.istLeeren, stichworte.istLeeren, ort.istLeeren, stadt.istLeeren,
                     bundesland.istLeeren, land.istLeeren, laenderCode.istLeeren, urheber.istLeeren, copyright.istLeeren].contains(true)
        if leert { luecken.insert(.leeren, at: 0) }
        // Die Brennweite eines Festbrennweiten-Objektivs kommt beim Übernehmen aus dem Objektiv wieder.
        if let b = brennweite.wert, !(objektiv.wert.map { !$0.istZoom && $0.brennweiteVon == b } ?? false) { luecken.append(.brennweite) }
        if blende.wert != nil { luecken.append(.blende) }
        if let o = objektiv.wert, !o.istZoom, let v = o.brennweiteVon, brennweite.wert != v { luecken.append(.objektivBrennweite) }
        if einzelwerte.values.contains(where: { !$0.istLeer }) { luecken.append(.tabelle) }
        if titelmuster.aktiv { luecken.append(.titelmuster) }
        return (s, luecken)
    }

    /// Steht in den Feldern etwas, das ein Satz behalten kann?
    var hatSatzInhalt: Bool {
        let s = alsSatz(name: "").satz
        var leer = MetadatenSatz(id: s.id, name: "")
        leer.felder.filmAlsStichwort = s.felder.filmAlsStichwort
        leer.felder.entwicklungInBeschreibung = s.felder.entwicklungInBeschreibung
        return s != leer
    }
}
