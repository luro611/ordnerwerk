import Foundation
import Darwin

/// Ablage statt Papierkorb beim Rückgängig auf Volumes ohne Papierkorb, z. B. SMB (Entwurf 10.6): Die Datei geht nach
/// `<Ordner>/.ordnerwerk-sicherung/<Lauf>-zurueck/`. Nichts wird gelöscht oder überschrieben.
enum MetadatenAblage {
    static let wurzelName = ".ordnerwerk-sicherung"

    static func noetig(_ v: VolumeFaehigkeiten) -> Bool { v.papierkorb != .ja && !v.nurLesen }

    /// `…-zurueck` oder `…-zurueck-<Zahl>`: kein Sicherungsordner eines Laufs.
    static func istAblageordner(_ name: [UInt8]) -> Bool {
        let n = String(decoding: name, as: UTF8.self)
        return n.range(of: "-zurueck(-[0-9]+)?$", options: .regularExpression) != nil
    }

    /// Name des Laufordners der Sicherung; ohne Sicherung eine neue UUID.
    static func lauf(sicherung s: Commander.Pfad?) -> String {
        guard let s, s.eltern.eltern.name == Commander.rohbytes(wurzelName) else { return UUID().uuidString }
        return String(decoding: s.eltern.name, as: UTF8.self)
    }

    /// Freier Platz für diese Datei (legt nichts an). Belegt heißt: der Dateiname ist dort schon vergeben.
    static func ziel(fuer datei: Commander.Pfad, lauf: String, fs: CommanderDateisystem) throws -> Commander.Pfad {
        let wurzel = datei.eltern.anhaengen(wurzelName)
        for i in 1...20 {
            let dir = wurzel.anhaengen(lauf + "-zurueck" + (i == 1 ? "" : "-\(i)"))
            if let k = try fs.kennung(dir) {
                guard k.istOrdner else { continue }      // ein Link oder eine Datei dieses Namens wird nie benutzt
            }
            let z = dir.anhaengen(datei.name)
            if try fs.kennung(z) == nil { return z }
        }
        throw Commander.DateiFehler.sys(EEXIST)
    }

    /// Verschiebt `von` an `nach` (aus `ziel`), nie überschreibend (ohne `RENAME_EXCL` mit vorheriger Prüfung).
    static func verschieben(_ von: Commander.Pfad, nach: Commander.Pfad, erwartet: Commander.Kennung,
                            fs: CommanderDateisystem, volumes: VolumeAuskunft) throws {
        let v = volumes.faehigkeiten(fuer: von.eltern.text)
        let dir = nach.eltern, wurzel = dir.eltern
        if try fs.kennung(wurzel) == nil {
            do { try fs.ordnerAnlegen(wurzel, modus: 0o700, eltern: try fs.kennung(wurzel.eltern)) }
            catch Commander.DateiFehler.sys(let c) where c == EEXIST {}
        }
        guard let wk = try fs.kennung(wurzel), wk.istOrdner else { throw Commander.DateiFehler.sys(ENOTDIR) }
        if try fs.kennung(dir) == nil {
            do { try fs.ordnerAnlegen(dir, modus: 0o700, eltern: wk) }
            catch Commander.DateiFehler.sys(let c) where c == EEXIST {}
        }
        guard let dk = try fs.kennung(dir), dk.istOrdner else { throw Commander.DateiFehler.sys(ENOTDIR) }
        guard let jetzt = try fs.kennung(von), jetzt.gleich(wie: erwartet, inodeZaehlt: v.dauerhafteIDs) else {
            throw CommanderPapierkorb.Fehler.quelleGeaendert
        }
        try fs.umbenennen(von: von, nach: nach, modus: CommanderPapierkorb.modus(v), elternVon: nil, elternNach: dk)
        guard try fs.kennung(von) == nil, let dort = try fs.kennung(nach), dort.gleich(wie: erwartet, inodeZaehlt: v.dauerhafteIDs) else {
            throw CommanderPapierkorb.Fehler.ergebnisUnklar
        }
    }

    /// Entfernt den Ablageordner und danach die Wurzel, aber nur, wenn sie leer sind.
    static func aufraeumen(_ dir: Commander.Pfad, fs: CommanderDateisystem) throws {
        guard istAblageordner(dir.name), dir.eltern.name == Commander.rohbytes(wurzelName) else { return }
        for d in [dir, dir.eltern] {
            guard let k = try? fs.kennung(d), k.istOrdner, let e = try? fs.eintraege(in: d), e.isEmpty else { return }
            try MetadatenRueckgaengig.weich { try fs.leerenOrdnerEntfernen(d, erwartet: k) }
        }
    }
}
