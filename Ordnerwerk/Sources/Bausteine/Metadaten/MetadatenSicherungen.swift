import Foundation
import Darwin

/// Die Sicherungen (`.ordnerwerk-sicherung` neben den Dateien) aus den Journalen beendeter Läufe (Entwurf 11 Nr. 5, 8.2).
/// Sicherungen werden **nie automatisch** gelöscht; „Sicherungen löschen …“ legt sie nach Bestätigung **in den Papierkorb**
/// (`CommanderPapierkorb`, nie `unlink`). Die Summe zählt nur, was jetzt noch da ist (je Sicherung geprüft, Identität wie im Journal).
enum MetadatenSicherungen {
    struct Eintrag: Sendable, Equatable {
        var journal: URL
        var nr: Int
        var pfad: Commander.Pfad
        var erwartet: Commander.Kennung
        var groesse: Int64
        /// Das Volume der Sicherung hat einen (beschreibbaren) Papierkorb.
        var papierkorbMoeglich: Bool
    }

    struct Stand: Sendable, Equatable {
        var eintraege: [Eintrag] = []
        var summe: Int64 { eintraege.reduce(0) { $0 + $1.groesse } }
        var loeschbar: [Eintrag] { eintraege.filter(\.papierkorbMoeglich) }
        var ohnePapierkorb: Int { eintraege.count - loeschbar.count }
        /// Ab 20 GB weist die Oberfläche darauf hin (Entwurf 11 Nr. 5).
        var grosseSumme: Bool { summe >= MetadatenSicherungen.hinweisAb }
    }

    static let hinweisAb: Int64 = 20 * 1_000_000_000

    struct Ergebnis: Sendable, Equatable {
        var inPapierkorb = 0
        var uebersprungen = 0
        var fehlgeschlagen = 0
        var freigegeben: Int64 = 0
    }

    enum Fehler: Error, Equatable, Sendable { case laeuftSchon }

    /// Liest alle beendeten Journale und prüft jede Sicherung mit `lstat`/`CommanderDateisystem.kennung`: nur eine reguläre Datei, die
    /// **noch dieselbe** ist wie im Journal (Inode, Größe, Zeit), zählt. Journale ohne `ende` (unterbrochene Läufe) und
    /// zurückgenommene Swap-Einträge zählen nicht; dieselbe Datei (Gerät, Inode) zählt einmal.
    static func suchen(journalOrdner: URL = MetadatenLauf.standardJournalOrdner, fs: CommanderDateisystem = SystemDateisystem(),
                       volumes: VolumeAuskunft = SystemVolumeAuskunft()) -> Stand {
        let urls = ((try? FileManager.default.contentsOfDirectory(at: journalOrdner, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "jsonl" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        var stand = Stand()
        var gesehen = Set<String>()
        for url in urls {
            guard let j = try? Commander.Journal.lesen(url: url), j.hatEnde, !j.beschaedigt,
                  j.kopf?.aktion == "metadaten" else { continue }
            for (nr, ref) in MetadatenRueckgaengig.referenzen(j).sorted(by: { $0.key < $1.key }) {
                // Swap-Weg zurückgenommen: unter dem Sicherungsnamen liegt jetzt unsere Fassung (oder sie ist im Papierkorb), keine Sicherung mehr.
                // Kopie-Weg: die Sicherungskopie bleibt auch nach dem Rückgängig liegen und zählt weiter.
                guard ref.tauschFertig, !ref.neu, !(ref.schonZurueck && ref.modus == "swap"), let pfad = ref.sicherung,
                      let erwartet = ref.sicherungKennung ?? ref.o else { continue }
                var st = stat()
                guard pfad.mitC({ lstat($0, &st) }) == 0, (st.st_mode & S_IFMT) == S_IFREG else { continue }
                guard let jetzt = try? fs.kennung(pfad), jetzt.gleich(wie: erwartet, inodeZaehlt: true) else { continue }
                guard gesehen.insert("\(st.st_dev):\(st.st_ino)").inserted else { continue }
                stand.eintraege.append(Eintrag(journal: url, nr: nr, pfad: pfad, erwartet: erwartet, groesse: Int64(st.st_size),
                                               papierkorbMoeglich: CommanderPapierkorb.moeglich(fuer: pfad, volumes: volumes)))
            }
        }
        return stand
    }

    /// Legt die gewählten Sicherungen **in den Papierkorb** (nach Bestätigung durch Lutz). Ein Volume ohne Papierkorb bleibt unberührt
    /// (zählt als übersprungen, nie auf Löschen ausweichen). Unter der app-weiten Aktionssperre.
    static func inPapierkorb(_ eintraege: [Eintrag], fs: CommanderDateisystem = SystemDateisystem(),
                             volumes: VolumeAuskunft = SystemVolumeAuskunft(),
                             sperreOrdner: URL = Commander.Journal.standardOrdner) throws -> Ergebnis {
        let sperre: CommanderSperre
        do { sperre = try CommanderSperre.nehmen(in: sperreOrdner) } catch { throw Fehler.laeuftSchon }
        defer { sperre.freigeben() }
        var e = Ergebnis()
        for x in eintraege {
            guard CommanderPapierkorb.moeglich(fuer: x.pfad, volumes: volumes) else { e.uebersprungen += 1; continue }
            do {
                _ = try CommanderPapierkorb.weglegen(x.pfad, erwartet: x.erwartet, fs: fs, volumes: volumes)
                e.inPapierkorb += 1; e.freigegeben += x.groesse
            } catch CommanderPapierkorb.Fehler.keinPapierkorb { e.uebersprungen += 1 }
            catch { e.fehlgeschlagen += 1 }
        }
        return e
    }
}
