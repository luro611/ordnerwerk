import Foundation

/// Sicherheitsprüfungen vor der Exakten Kopie (`--delete`).
enum Notbremse {
    enum Verstoss: Equatable {
        case pfadUngueltig
        case zielGesperrt
        case gleicherOrdner
        case ineinander
        case quelleNichtLesbar
        case quelleLeer
        case markierungFehlt
        case rsyncZuAlt
    }

    /// Aufgelöster, vergleichbarer Pfad: Symlinks aufgelöst, Firmlink entfernt, ohne Groß/Klein-Unterschied.
    static func normalisiere(_ pfad: String) -> String {
        var p = URL(fileURLWithPath: pfad).resolvingSymlinksInPath().standardizedFileURL.path
        let firmlink = "/System/Volumes/Data"
        if p.hasPrefix(firmlink + "/") { p = String(p.dropFirst(firmlink.count)) }
        while p.count > 1, p.hasSuffix("/") { p.removeLast() }
        return p.lowercased()
    }

    private static let systemOrdner = ["/system", "/usr", "/bin", "/sbin", "/etc", "/library", "/applications", "/cores", "/users", "/volumes"]

    static func istZielGesperrt(_ ziel: String, home: String = NSHomeDirectory()) -> Bool {
        let z = normalisiere(ziel)
        let h = normalisiere(home)
        if z == "/" || z == h { return true }
        if (z as NSString).deletingLastPathComponent == h { return true }       // ~/Documents usw.
        if systemOrdner.contains(where: { z == $0 || z.hasPrefix($0 + "/") && $0 != "/users" && $0 != "/volumes" }) { return true }
        if z == "/users" || z == "/volumes" { return true }
        // Wurzel eines Laufwerks: /Volumes/Name
        let teile = z.split(separator: "/")
        if teile.count == 2, teile[0] == "volumes" { return true }
        return false
    }

    static func pruefeExakteKopie(
        quelle: String, ziel: String, ausnahmen: [String], auftragsID: UUID,
        home: String = NSHomeDirectory(), fm: FileManager = .default
    ) -> [Verstoss] {
        var v: [Verstoss] = []
        do {
            try RsyncArguments.pruefePfad(quelle)
            try RsyncArguments.pruefePfad(ziel)
        } catch { return [.pfadUngueltig] }

        if istZielGesperrt(ziel, home: home) { v.append(.zielGesperrt) }

        let q = normalisiere(quelle), z = normalisiere(ziel)
        if q == z { v.append(.gleicherOrdner) }
        else if q.hasPrefix(z + "/") || z.hasPrefix(q + "/") || z == "/" || q == "/" { v.append(.ineinander) }

        // Quelle lesbar und nach Anwendung der Ausnahmen nicht leer.
        if let namen = try? fm.contentsOfDirectory(atPath: quelle) {
            if !namen.contains(where: { !Ausnahmen.istAusgenommen(name: $0, muster: ausnahmen) }) {
                v.append(.quelleLeer)
            }
        } else {
            v.append(.quelleNichtLesbar)
        }

        let marke = (try? String(contentsOfFile: ziel + "/" + Ausnahmen.markierung, encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if marke != auftragsID.uuidString { v.append(.markierungFehlt) }
        return v
    }

    /// Legt die Markierung im Ziel an (beim „Kopieren“). Das Ziel wird bei Bedarf erstellt.
    static func markiere(ziel: String, auftragsID: UUID, fm: FileManager = .default) throws {
        try fm.createDirectory(atPath: ziel, withIntermediateDirectories: true)
        try auftragsID.uuidString.write(toFile: ziel + "/" + Ausnahmen.markierung, atomically: true, encoding: .utf8)
    }

    /// Einträge im Ziel ohne Ausnahmen und interne Namen: Grundzahl für „mehr als die Hälfte“.
    static func zaehleZielEintraege(ziel: String, ausnahmen: [String], fm: FileManager = .default) -> Int {
        guard let namen = try? fm.contentsOfDirectory(atPath: ziel) else { return 0 }
        var summe = 0
        for name in namen where !Ausnahmen.istAusgenommen(name: name, muster: ausnahmen) {
            summe += 1
            var istOrdner: ObjCBool = false
            let voll = ziel + "/" + name
            if fm.fileExists(atPath: voll, isDirectory: &istOrdner), istOrdner.boolValue,
               let e = fm.enumerator(atPath: voll) {
                for _ in e { summe += 1 }
            }
        }
        return summe
    }

    /// Muss Lutz das Wort LÖSCHEN eintippen? (alles oder mehr als die Hälfte des Ziels)
    static func erfordertTippen(loeschungen: Int, zielEintraege: Int) -> Bool {
        guard loeschungen > 0 else { return false }
        return loeschungen >= zielEintraege || loeschungen * 2 > zielEintraege
    }
}

/// Fingerabdruck eines Vergleichs: Die Exakte Kopie ist nur gültig, wenn er noch passt.
struct VergleichsSchluessel: Equatable, Sendable {
    var quelle: String
    var ziel: String
    var ausnahmen: [String]
    var rsyncPfad: String
    var rsyncArt: RsyncInfo.Art
    var quelleVolume: String?
    var zielVolume: String?

    static func erstellen(quelle: String, ziel: String, ausnahmen: [String], rsync: RsyncInfo) -> VergleichsSchluessel {
        VergleichsSchluessel(
            quelle: Notbremse.normalisiere(quelle), ziel: Notbremse.normalisiere(ziel),
            ausnahmen: ausnahmen, rsyncPfad: rsync.pfad, rsyncArt: rsync.art,
            quelleVolume: volume(quelle), zielVolume: volume(ziel)
        )
    }

    static func volume(_ pfad: String) -> String? {
        (try? URL(fileURLWithPath: pfad).resourceValues(forKeys: [.volumeUUIDStringKey]))?.volumeUUIDString
    }
}

struct VergleichsStand: Equatable, Sendable {
    static let hoechstalter: TimeInterval = 15 * 60

    let schluessel: VergleichsSchluessel
    let zeitpunkt: Date
    let exitCode: Int32
    let loeschungen: Int

    func istGueltig(fuer aktuell: VergleichsSchluessel, jetzt: Date = Date()) -> Bool {
        exitCode == 0 && schluessel == aktuell && jetzt.timeIntervalSince(zeitpunkt) <= Self.hoechstalter
    }
}
