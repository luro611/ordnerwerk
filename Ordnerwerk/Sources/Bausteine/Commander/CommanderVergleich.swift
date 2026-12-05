import Foundation

/// Vergleichen (F9, ENTWURF 7.7, 10.13 Schritt 7): zwei Ordner, **eine Ebene**, Namen gegeneinander. Reine Leselogik:
/// nichts hier ändert etwas am Dateisystem (nur `eintraege`, `pruefsumme`, `linkInhalt`); das Ergebnis sind Namen, die die Panels
/// markieren. Erst F5/F6 danach geht über den normalen Plan.
///
/// - Gleich heißt: gleicher Name, gleiche Größe, Änderungszeit innerhalb der Toleranz (Standard 2 s, FAT-Zeiten).
/// - Mit Prüfsumme: bei **gleich großen** Dateien entscheidet der Inhalt (gleich, auch bei anderer Zeit; ungleich, auch bei gleicher
///   Zeit). Dateien, die nur in iCloud liegen, werden dafür nie gelesen (das würde sie herunterladen, E4).
/// - Ordner und Pakete werden nur nach Namen verglichen (kein Eintauchen, rekursiv später). Symlinks nach ihrem Linkinhalt.
extension Commander {
    enum VergleichModus: String, Sendable, CaseIterable {
        /// F9: nur hier vorhanden oder neuer, dazu alles, was sich nicht nach „neuer“ ordnen lässt (andere Art, andere Größe bei
        /// gleicher Zeit, anderer Inhalt).
        case standard
        /// Nur, was im anderen Ordner fehlt.
        case nurHier
        /// Nur gleichnamige Dateien, die neuer sind als drüben.
        case neuere
        /// Alles, was nicht gleich ist (beide Seiten).
        case unterschiede
    }

    enum VergleichUrteil: String, Sendable, Equatable {
        case gleich
        case nurLinks, nurRechts
        case linksNeuer, rechtsNeuer
        /// Gleichnamig, nicht gleich, aber nicht nach Zeit zu ordnen (Größe oder Inhalt verschieden bei gleicher Zeit, anderer Link).
        case ungleich
        /// Datei gegen Ordner, Link gegen Datei usw.
        case artVerschieden
    }

    struct VergleichOptionen: Sendable {
        var toleranzSekunden: Double = 2
        var pruefsumme = false
        /// Namen gelten nur dann als verschieden, wenn sie sich in der Schreibweise unterscheiden, wenn **beide** Volumes
        /// Groß-/Kleinschreibung unterscheiden. Normalisierung (NFC/NFD) wird immer ausgeglichen.
        var grossKleinUnterscheidend = false
        var abbruch: @Sendable () -> Bool = { false }
    }

    struct VergleichZeile: Sendable, Equatable {
        /// Rohbytes des Namens links bzw. rechts (`nil` = fehlt dort).
        var links: [UInt8]?
        var rechts: [UInt8]?
        var urteil: VergleichUrteil
    }

    struct VergleichErgebnis: Sendable, Equatable {
        var zeilen: [VergleichZeile] = []
        /// Dateien, deren Inhalt nicht gelesen werden konnte (zählen als ungleich).
        var nichtLesbar = 0

        func anzahl(_ u: VergleichUrteil) -> Int { zeilen.filter { $0.urteil == u }.count }
        var gleich: Int { anzahl(.gleich) }

        /// Welche Namen links bzw. rechts zu markieren sind.
        func markierungen(_ modus: VergleichModus) -> (links: Set<[UInt8]>, rechts: Set<[UInt8]>) {
            var l = Set<[UInt8]>(), r = Set<[UInt8]>()
            for z in zeilen {
                let (mitL, mitR): (Bool, Bool)
                switch (modus, z.urteil) {
                case (_, .gleich): (mitL, mitR) = (false, false)
                case (.nurHier, .nurLinks): (mitL, mitR) = (true, false)
                case (.nurHier, .nurRechts): (mitL, mitR) = (false, true)
                case (.nurHier, _): (mitL, mitR) = (false, false)
                case (.neuere, .linksNeuer): (mitL, mitR) = (true, false)
                case (.neuere, .rechtsNeuer): (mitL, mitR) = (false, true)
                case (.neuere, _): (mitL, mitR) = (false, false)
                case (.standard, .nurLinks), (.standard, .linksNeuer): (mitL, mitR) = (true, false)
                case (.standard, .nurRechts), (.standard, .rechtsNeuer): (mitL, mitR) = (false, true)
                case (.standard, .ungleich), (.standard, .artVerschieden): (mitL, mitR) = (true, true)
                case (.unterschiede, _): (mitL, mitR) = (true, true)
                }
                if mitL, let n = z.links { l.insert(n) }
                if mitR, let n = z.rechts { r.insert(n) }
            }
            return (l, r)
        }
    }

    enum Vergleich {
        /// Vergleicht die Einträge von `links` und `rechts` (je eine Ebene). Wirft `abgebrochen`, wenn `optionen.abbruch` wahr wird.
        static func vergleiche(links: Pfad, rechts: Pfad, fs: CommanderDateisystem,
                               optionen o: VergleichOptionen = VergleichOptionen()) throws -> VergleichErgebnis {
            let l = try fs.eintraege(in: links)
            let r = try fs.eintraege(in: rechts)

            // Schlüssel je Seite; kollidieren Schlüssel innerhalb einer Seite, gilt für beide Seiten der exakte Name.
            func schluessel(_ n: [UInt8], exakt: Bool) -> String {
                exakt ? Data(n).base64EncodedString()
                      : Commander.namensSchluessel(String(decoding: n, as: UTF8.self), grossKleinUnterscheidend: o.grossKleinUnterscheidend,
                                                   normalisierend: true)
            }
            var exakt = false
            for liste in [l, r] where Set(liste.map { schluessel($0.name, exakt: false) }).count != liste.count { exakt = true }

            var linksMap: [String: OrdnerEintrag] = [:], rechtsMap: [String: OrdnerEintrag] = [:]
            for e in l { linksMap[schluessel(e.name, exakt: exakt)] = e }
            for e in r { rechtsMap[schluessel(e.name, exakt: exakt)] = e }

            var erg = VergleichErgebnis()
            let toleranz = Int64(o.toleranzSekunden * 1_000_000_000)
            let alleSchluessel = Set(linksMap.keys).union(rechtsMap.keys).sorted()
            for k in alleSchluessel {
                if o.abbruch() { throw DateiFehler.abgebrochen }
                let a = linksMap[k], b = rechtsMap[k]
                switch (a, b) {
                case let (a?, nil): erg.zeilen.append(.init(links: a.name, rechts: nil, urteil: .nurLinks))
                case let (nil, b?): erg.zeilen.append(.init(links: nil, rechts: b.name, urteil: .nurRechts))
                case let (a?, b?):
                    let u = try urteil(a, in: links, b, in: rechts, fs: fs, toleranz: toleranz, optionen: o, nichtLesbar: &erg.nichtLesbar)
                    erg.zeilen.append(.init(links: a.name, rechts: b.name, urteil: u))
                case (nil, nil): break
                }
            }
            return erg
        }

        private static func urteil(_ a: OrdnerEintrag, in la: Pfad, _ b: OrdnerEintrag, in lb: Pfad, fs: CommanderDateisystem,
                                   toleranz: Int64, optionen o: VergleichOptionen, nichtLesbar: inout Int) throws -> VergleichUrteil {
            let ka = a.kennung, kb = b.kennung
            guard ka.artWert == kb.artWert else { return .artVerschieden }
            switch ka.artWert {
            case .ordner, .sonstiges:
                return .gleich                                           // nur nach Namen (Pakete sind Ordner)
            case .symlink:
                let x = try? fs.linkInhalt(la.anhaengen(a.name)), y = try? fs.linkInhalt(lb.anhaengen(b.name))
                if x == nil || y == nil { nichtLesbar += 1; return .ungleich }
                return x == y ? .gleich : .ungleich
            case .datei:
                break
            }
            let dt = ka.mtimeNs - kb.mtimeNs
            let zeitGleich = abs(dt) <= toleranz
            func nachZeit() -> VergleichUrteil { zeitGleich ? .ungleich : (dt > 0 ? .linksNeuer : .rechtsNeuer) }

            if ka.groesse == kb.groesse {
                if o.pfuefenErlaubt(ka, kb) {
                    do {
                        let x = try fs.pruefsumme(la.anhaengen(a.name), abbruch: o.abbruch)
                        let y = try fs.pruefsumme(lb.anhaengen(b.name), abbruch: o.abbruch)
                        return x == y ? .gleich : nachZeit()
                    } catch DateiFehler.abgebrochen {
                        throw DateiFehler.abgebrochen
                    } catch {
                        nichtLesbar += 1
                        return nachZeit()
                    }
                }
                return zeitGleich ? .gleich : nachZeit()
            }
            return nachZeit()
        }
    }
}

private extension Commander.VergleichOptionen {
    /// Die Prüfsumme wird nur bei gleich großen **regulären** Dateien gelesen, und nie bei Dateien, die nur in iCloud liegen.
    func pfuefenErlaubt(_ a: Commander.Kennung, _ b: Commander.Kennung) -> Bool {
        pruefsumme && !a.nurInICloud && !b.nurInICloud
    }
}
