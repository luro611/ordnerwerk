import Foundation

/// Block 5d (F6): Liegt neben einem RAW (oder bei „nur Begleitdatei“ neben einem beliebigen Bild) schon eine `.xmp`, liest der Plan **sie**
/// für „alt → neu“ und für Listen, nicht die Bilddatei. Diese Funktion liest die vorhandenen Begleitdateien (genau eine je Bild) und hängt sie an
/// die Quellen des Plans. Sie verändert nichts.
enum MetadatenBegleitQuellen {
    /// - Parameter lesen: Das Lesen der Begleitdateien (ExifTool-Stapel); in Tests ersetzbar.
    static func ergaenzen(_ quellen: [MetadatenPlaner.Quelle], nurBegleitdatei: Bool, umgebung: CommanderSchutz.Umgebung,
                          lesen: ([URL]) -> Result<[MetadatenAnsicht], ExifToolFehler> = { MetadatenLeser.lesenSynchron($0) }) -> [MetadatenPlaner.Quelle] {
        // Welche Bilder haben eine Begleitdatei als Ziel und genau eine vorhandene?
        var urls: [URL] = []
        var zuordnung: [Int] = []
        for (i, q) in quellen.enumerated() where q.merkmale.begleitdateiAnzahl == 1 && q.merkmale.vorhanden {
            let typ = q.ansicht.felder.first { $0.gruppe0 == "File" && $0.name == "FileType" }?.wert ?? ""
            guard nurBegleitdatei || MetadatenAbbildung.art(fileType: typ) == .raw else { continue }
            guard let u = MetadatenDateiMerkmale.begleitdateiTreffer(URL(fileURLWithPath: q.merkmale.pfad)).first else { continue }
            urls.append(u); zuordnung.append(i)
        }
        guard !urls.isEmpty, case .success(let ansichten) = lesen(urls), ansichten.count == urls.count else { return quellen }
        var aus = quellen
        for (k, i) in zuordnung.enumerated() {
            let m = MetadatenDateiMerkmale.lesen(urls[k], umgebung: umgebung)
            aus[i].begleit = [.init(ansicht: ansichten[k], merkmale: m)]
        }
        return aus
    }
}
