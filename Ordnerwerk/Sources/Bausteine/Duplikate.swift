import Foundation

/// Baustein „Duplikate finden“: gleiche Dateien auf einem Ordner oder Volume.
/// Ablauf: nach Größe gruppieren → Teil-Hash (Anfang) → volle SHA-256. Gelöscht wird hier nichts.
enum Duplikate {
    /// So viele Bytes vom Anfang lesen, bevor die ganze Datei gelesen wird.
    static let teilHashBytes: Int64 = 64 * 1024

    struct Datei: Sendable, Equatable, Hashable {
        let pfad: String
        let groesse: Int64
        let geaendertNs: Int64
        let inode: UInt64
        let geraet: Int32

        var datum: Date { Date(timeIntervalSince1970: Double(geaendertNs) / 1e9) }
    }

    struct Gruppe: Sendable, Identifiable, Equatable {
        let id: Int
        let groesse: Int64
        var dateien: [Datei]
        /// Kopien mit gleichem Inhalt, aber anderem Namen, die wegen „Nur bei gleichem Namen“ nicht in diesem Block stehen.
        var ausgeblendet = 0
        /// Speicher, der frei würde, wenn nur eine Kopie bliebe.
        var ersparnis: Int64 { Int64(dateien.count - 1) * groesse }
    }

    struct Fortschritt: Sendable, Equatable {
        enum Phase: Sendable { case suchen, vergleichen }
        var phase: Phase
        var erledigt: Int
        /// 0, solange unbekannt (beim Suchen).
        var gesamt: Int
    }

    struct Ergebnis: Sendable, Equatable {
        var gruppen: [Gruppe]
        var dateienGesehen: Int
        var nichtLesbar: Int
        /// Dateien, die zu einem Layoutprojekt gehören (siehe `LayoutProjekt`). Sie werden nie von allein markiert.
        var layoutPfade: Set<String> = []
        var ersparnis: Int64 { gruppen.reduce(0) { $0 + $1.ersparnis } }
        var anzahlDateien: Int { gruppen.reduce(0) { $0 + $1.dateien.count } }
    }

    struct Optionen: Sendable {
        var versteckte = false
        var teilHashBytes = Duplikate.teilHashBytes
    }

    /// Sucht Duplikate unterhalb von `wurzel`. Läuft synchron (im Hintergrund aufrufen), bricht mit
    /// `CancellationError` ab. Symlinks, Pakete, leere Dateien und Hardlinks auf dieselbe Inode zählen nie als Duplikat.
    static func suche(in wurzel: URL, optionen: Optionen = .init(),
                      abbruch: () -> Bool = { Task.isCancelled },
                      fortschritt: @Sendable (Fortschritt) -> Void = { _ in }) throws -> Ergebnis {
        let fm = FileManager.default
        var optionenEnum: FileManager.DirectoryEnumerationOptions = [.skipsPackageDescendants]
        if !optionen.versteckte { optionenEnum.insert(.skipsHiddenFiles) }
        guard let e = fm.enumerator(at: wurzel, includingPropertiesForKeys: nil, options: optionenEnum,
                                    errorHandler: { _, _ in true }) else { throw CocoaError(.fileReadUnknown) }

        // 1. Alles nach Größe gruppieren (nur Metadaten, nichts wird gelesen).
        var nachGroesse: [Int64: [Datei]] = [:]
        var gesehen = 0
        var takt = ContinuousClock.now
        while let url = e.nextObject() as? URL {
            if abbruch() { throw CancellationError() }
            gesehen += 1
            if gesehen % 128 == 0, takt.duration(to: .now) > .milliseconds(120) {
                takt = .now
                fortschritt(Fortschritt(phase: .suchen, erledigt: gesehen, gesamt: 0))
            }
            guard let s = DateiStat.lese(url.path), s.art == .datei, s.groesse > 0 else { continue }
            nachGroesse[s.groesse, default: []].append(
                Datei(pfad: url.path, groesse: s.groesse, geaendertNs: s.geaendertNs, inode: s.inode, geraet: s.geraet))
        }
        fortschritt(Fortschritt(phase: .suchen, erledigt: gesehen, gesamt: 0))

        // 2. Hardlinks entfernen (gleiche Inode = dieselbe Datei) und Größen mit nur einer Datei verwerfen.
        var kandidaten: [(groesse: Int64, dateien: [Datei])] = []
        for (groesse, liste) in nachGroesse where liste.count > 1 {
            var gesehenInodes = Set<InodeSchluessel>()
            var einzigartig: [Datei] = []
            for d in liste.sorted(by: { $0.pfad < $1.pfad }) where gesehenInodes.insert(.init(d)).inserted {
                einzigartig.append(d)
            }
            if einzigartig.count > 1 { kandidaten.append((groesse, einzigartig)) }
        }
        nachGroesse = [:]
        let zuPruefen = kandidaten.reduce(0) { $0 + $1.dateien.count }
        var erledigt = 0
        var nichtLesbar = 0
        var gruppen: [Gruppe] = []
        takt = .now
        func melde(_ n: Int = 0) {
            erledigt += n
            if takt.duration(to: .now) > .milliseconds(120) {
                takt = .now
                fortschritt(Fortschritt(phase: .vergleichen, erledigt: erledigt, gesamt: zuPruefen))
            }
        }

        for k in kandidaten {
            // 3. Teil-Hash, 4. volle Prüfsumme nur für Dateien, die bis hierher gleich sind.
            let kurz = k.groesse <= optionen.teilHashBytes
            var teil: [Data: [Datei]] = [:]
            for d in k.dateien {
                if abbruch() { throw CancellationError() }
                if let h = try Pruefsumme.sha256(pfad: d.pfad, bis: kurz ? nil : optionen.teilHashBytes, abbruch: abbruch) {
                    teil[h, default: []].append(d)
                } else { nichtLesbar += 1 }
                melde(1)
            }
            for (_, gleich) in teil where gleich.count > 1 {
                if kurz {
                    gruppen.append(Gruppe(id: 0, groesse: k.groesse, dateien: gleich))
                    continue
                }
                var voll: [Data: [Datei]] = [:]
                for d in gleich {
                    if let h = try Pruefsumme.sha256(pfad: d.pfad, abbruch: abbruch, gelesen: { _ in melde() }) {
                        voll[h, default: []].append(d)
                    } else { nichtLesbar += 1 }
                }
                for (_, g) in voll where g.count > 1 {
                    gruppen.append(Gruppe(id: 0, groesse: k.groesse, dateien: g))
                }
            }
        }
        fortschritt(Fortschritt(phase: .vergleichen, erledigt: zuPruefen, gesamt: zuPruefen))
        return Ergebnis(gruppen: nummerieren(gruppen), dateienGesehen: gesehen, nichtLesbar: nichtLesbar,
                        layoutPfade: LayoutProjekt.betroffene(gruppen.flatMap { $0.dateien.map(\.pfad) }))
    }

    private struct InodeSchluessel: Hashable {
        let geraet: Int32, inode: UInt64
        init(_ d: Datei) { geraet = d.geraet; inode = d.inode }
    }

    /// Sortiert einmal (größte Ersparnis zuerst, Dateien nach Pfad) und vergibt Nummern 0…n-1.
    static func nummerieren(_ gruppen: [Gruppe]) -> [Gruppe] {
        var sortiert = gruppen.map { g -> Gruppe in
            var g = g; g.dateien.sort { $0.pfad < $1.pfad }; return g
        }
        sortiert.sort { $0.ersparnis != $1.ersparnis ? $0.ersparnis > $1.ersparnis : $0.dateien[0].pfad < $1.dateien[0].pfad }
        return sortiert.enumerated().map {
            Gruppe(id: $0.offset, groesse: $0.element.groesse, dateien: $0.element.dateien, ausgeblendet: $0.element.ausgeblendet)
        }
    }

    /// Schlüssel für „gleicher Name“: ohne Unterschied bei Groß-/Kleinschreibung und Unicode-Schreibweise.
    static func namensSchluessel(_ pfad: String) -> String {
        Zusammenfuehren.namensSchluessel((pfad as NSString).lastPathComponent)
    }

    /// Teilt jede Gruppe nach dem Dateinamen: Ein Block enthält nur Dateien, die auch gleich heißen.
    /// Was danach allein steht, ist kein Block mehr und kann so auch nie markiert oder gelöscht werden.
    static func nachNamen(_ gruppen: [Gruppe]) -> [Gruppe] {
        var neu: [Gruppe] = []
        for g in gruppen {
            for (_, dateien) in Dictionary(grouping: g.dateien, by: { namensSchluessel($0.pfad) }) where dateien.count > 1 {
                neu.append(Gruppe(id: 0, groesse: g.groesse, dateien: dateien, ausgeblendet: g.dateien.count - dateien.count))
            }
        }
        return nummerieren(neu)
    }

    /// Was der Vorschlag markiert: Von den freien Dateien (nicht in einem Layoutprojekt) bleibt die älteste,
    /// die übrigen freien sind markiert. Dateien eines Layoutprojekts werden nie von allein markiert.
    static func vorschlag(_ g: Gruppe, layout: Set<String>) -> Set<String> {
        let frei = g.dateien.filter { !layout.contains($0.pfad) }
        guard frei.count > 1 else { return [] }
        let behalten = standardBehalten(Gruppe(id: g.id, groesse: g.groesse, dateien: frei)).pfad
        return Set(frei.map(\.pfad).filter { $0 != behalten })
    }

    /// Vorschlag, welche Kopie bleibt: die älteste, bei Gleichstand der kürzeste Pfad, dann alphabetisch.
    static func standardBehalten(_ g: Gruppe) -> Datei {
        g.dateien.min { a, b in
            if a.geaendertNs != b.geaendertNs { return a.geaendertNs < b.geaendertNs }
            let la = a.pfad.utf8.count, lb = b.pfad.utf8.count
            return la != lb ? la < lb : a.pfad < b.pfad
        }!
    }
}

/// Erkennt Ordner von Layoutprojekten: `Links`, `Document fonts` und ähnliche Ordner, die neben
/// InDesign- oder QuarkXPress-Dateien liegen. Dort braucht jedes Projekt seine eigene Kopie.
enum LayoutProjekt {
    static let ordnerNamen: Set<String> = ["links", "fonts", "document fonts", "verknüpfungen", "schriften"]
    static let layoutEndungen: Set<String> = ["indd", "indb", "idml", "indt", "qxp", "afpub"]

    /// Die Pfade, die in einem solchen Ordner (auch tiefer darin) liegen. Liest nur Ordnerinhalte.
    static func betroffene(_ pfade: [String]) -> Set<String> {
        var merker: [String: Bool] = [:]
        func hatLayoutDatei(_ ordner: String) -> Bool {
            if let w = merker[ordner] { return w }
            let w = (try? FileManager.default.contentsOfDirectory(atPath: ordner))?
                .contains { !$0.hasPrefix(".") && layoutEndungen.contains(($0 as NSString).pathExtension.lowercased()) } ?? false
            merker[ordner] = w
            return w
        }
        return Set(pfade.filter { pfad in
            var ordner = (pfad as NSString).deletingLastPathComponent
            while ordner.count > 1 {
                let name = (ordner as NSString).lastPathComponent.precomposedStringWithCanonicalMapping.lowercased()
                let eltern = (ordner as NSString).deletingLastPathComponent
                if ordnerNamen.contains(name), hatLayoutDatei(eltern) { return true }
                ordner = eltern
            }
            return false
        })
    }
}

/// Die geplante Löschung: nach Gruppe geprüft, mit Summen für die Bestätigung.
struct DuplikatPlan: Sendable, Equatable {
    struct Eintrag: Sendable, Equatable {
        let gruppe: Int
        let datei: Duplikate.Datei
    }
    enum Fehler: Error, Equatable {
        /// Alle Kopien einer Gruppe wären markiert: Es bliebe nichts übrig.
        case alleMarkiert(gruppe: Int)
        case unbekannt(pfad: String)
    }

    let gruppen: [Duplikate.Gruppe]
    let markiert: [Int: Set<String>]
    let eintraege: [Eintrag]
    var anzahl: Int { eintraege.count }
    var bytes: Int64 { eintraege.reduce(0) { $0 + $1.datei.groesse } }
    var anzahlGruppen: Int { Set(eintraege.map(\.gruppe)).count }

    /// Prüft, dass in jeder Gruppe mindestens eine Kopie unmarkiert bleibt und nur bekannte Dateien markiert sind.
    static func erstellen(gruppen: [Duplikate.Gruppe], markiert: [Int: Set<String>]) throws -> DuplikatPlan {
        var eintraege: [Eintrag] = []
        let nachId = Dictionary(uniqueKeysWithValues: gruppen.map { ($0.id, $0) })
        for (id, pfade) in markiert where !pfade.isEmpty {
            guard let g = nachId[id] else { throw Fehler.unbekannt(pfad: pfade.first!) }
            let bekannt = Set(g.dateien.map(\.pfad))
            if let fremd = pfade.first(where: { !bekannt.contains($0) }) { throw Fehler.unbekannt(pfad: fremd) }
            if bekannt.isSubset(of: pfade) { throw Fehler.alleMarkiert(gruppe: id) }
            for d in g.dateien where pfade.contains(d.pfad) { eintraege.append(Eintrag(gruppe: id, datei: d)) }
        }
        eintraege.sort { ($0.gruppe, $0.datei.pfad) < ($1.gruppe, $1.datei.pfad) }
        return DuplikatPlan(gruppen: gruppen, markiert: markiert, eintraege: eintraege)
    }

    /// Ohne Bestätigung gibt es keine Löschung: Das Ausführen verlangt dieses Objekt, und es entsteht nur,
    /// wenn Anzahl und Größe, die der Nutzer sah, zum Plan passen.
    struct Bestaetigung: Sendable {
        fileprivate init() {}
    }
    func bestaetigen(angezeigteAnzahl: Int, angezeigteBytes: Int64) -> Bestaetigung? {
        guard anzahl > 0, angezeigteAnzahl == anzahl, angezeigteBytes == bytes else { return nil }
        return Bestaetigung()
    }
}

/// Legt die markierten Duplikate in den macOS-Papierkorb, nie endgültig löschen.
enum DuplikatPapierkorb {
    enum Grund: Sendable, Equatable {
        case fehlt
        case geaendert
        case keineUnveraenderteKopie
        case fehler(String)
    }
    struct Ergebnis: Sendable, Equatable {
        var verschoben: [Duplikate.Datei] = []
        var uebersprungen: [(pfad: String, grund: Grund)] = []
        var bytes: Int64 { verschoben.reduce(0) { $0 + $1.groesse } }

        static func == (a: Ergebnis, b: Ergebnis) -> Bool {
            a.verschoben == b.verschoben && a.uebersprungen.map(\.pfad) == b.uebersprungen.map(\.pfad)
                && a.uebersprungen.map(\.grund) == b.uebersprungen.map(\.grund)
        }
    }

    static let systemPapierkorb: @Sendable (URL) throws -> Void = { url in
        try FileManager.default.trashItem(at: url, resultingItemURL: nil)
    }

    private static func unveraendert(_ d: Duplikate.Datei) -> Bool {
        guard let s = DateiStat.lese(d.pfad) else { return false }
        return s.art == .datei && s.groesse == d.groesse && s.geaendertNs == d.geaendertNs && s.inode == d.inode
    }

    /// Prüft je Gruppe direkt vor dem Verschieben noch einmal: Mindestens eine Kopie, die bleibt, muss noch
    /// existieren und dieselbe Größe und Änderungszeit haben wie beim Suchen; jede Datei, die geht, ebenfalls.
    static func ausfuehren(plan: DuplikatPlan, bestaetigung: DuplikatPlan.Bestaetigung,
                           papierkorb: (URL) throws -> Void = systemPapierkorb) -> Ergebnis {
        var ergebnis = Ergebnis()
        let nachId = Dictionary(uniqueKeysWithValues: plan.gruppen.map { ($0.id, $0) })
        var nachGruppe: [Int: [Duplikate.Datei]] = [:]
        for e in plan.eintraege { nachGruppe[e.gruppe, default: []].append(e.datei) }
        for id in nachGruppe.keys.sorted() {
            guard let g = nachId[id], let weg = nachGruppe[id] else { continue }
            let wegPfade = Set(weg.map(\.pfad))
            let bleibt = g.dateien.filter { !wegPfade.contains($0.pfad) }
            let bleibtOK = !bleibt.isEmpty && bleibt.contains(where: unveraendert)
            for d in weg {
                guard bleibtOK else { ergebnis.uebersprungen.append((d.pfad, .keineUnveraenderteKopie)); continue }
                guard let s = DateiStat.lese(d.pfad) else { ergebnis.uebersprungen.append((d.pfad, .fehlt)); continue }
                guard s.art == .datei, s.groesse == d.groesse, s.geaendertNs == d.geaendertNs, s.inode == d.inode else {
                    ergebnis.uebersprungen.append((d.pfad, .geaendert)); continue
                }
                do {
                    try papierkorb(URL(fileURLWithPath: d.pfad))
                    ergebnis.verschoben.append(d)
                } catch {
                    ergebnis.uebersprungen.append((d.pfad, .fehler(error.localizedDescription)))
                }
            }
        }
        return ergebnis
    }
}
