import Foundation
import Observation

struct Auftrag: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var name: String
    var quelle: String = ""
    var ziel: String = ""
    /// Ein Muster pro Zeile.
    var ausnahmen: String = Ausnahmen.standardText
    var zeitplan = Zeitplan()
    /// Spiegel (wie bisher) oder Mit Ständen (`Staende/<Stempel>`, mehrere Stände per `--link-dest`).
    var modus: Staende.Modus = .spiegel
    /// Vergleich nach Inhalt (`--checksum`) statt nach Größe und Zeit. Langsamer, aber findet auch Änderungen ohne neue Zeit.
    var pruefsumme = false
    /// Zeiten 2 Sekunden großzügig vergleichen (`--modify-window=2`), für FAT/exFAT-Platten.
    var zeittoleranz = false
    /// Ziel auf einem Server (dann bleibt `ziel` leer und der Modus ist immer „Spiegel“).
    var ssh: SSHZiel?
    /// Netzlaufwerk (`smb://Server/Freigabe`), das vor einem Lauf verbunden wird, wenn Quelle oder Ziel fehlt. Leer = nie. Kein Passwort hier (Schlüsselbund).
    var netzlaufwerk: String = ""

    init(id: UUID = UUID(), name: String, quelle: String = "", ziel: String = "", ausnahmen: String = Ausnahmen.standardText, zeitplan: Zeitplan = Zeitplan(), modus: Staende.Modus = .spiegel, pruefsumme: Bool = false, zeittoleranz: Bool = false, ssh: SSHZiel? = nil, netzlaufwerk: String = "") {
        self.id = id
        self.name = name
        self.quelle = quelle
        self.ziel = ziel
        self.ausnahmen = ausnahmen
        self.zeitplan = zeitplan
        self.modus = modus
        self.pruefsumme = pruefsumme
        self.zeittoleranz = zeittoleranz
        self.ssh = ssh
        self.netzlaufwerk = netzlaufwerk
        if ssh != nil { self.modus = .spiegel; self.ziel = "" }
    }

    /// Aufträge aus 0.1.0 haben keine Ausnahmen; sie bekommen die Voreinstellung.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        quelle = try c.decodeIfPresent(String.self, forKey: .quelle) ?? ""
        ziel = try c.decodeIfPresent(String.self, forKey: .ziel) ?? ""
        ausnahmen = try c.decodeIfPresent(String.self, forKey: .ausnahmen) ?? Ausnahmen.standardText
        zeitplan = try c.decodeIfPresent(Zeitplan.self, forKey: .zeitplan) ?? Zeitplan()
        modus = try c.decodeIfPresent(Staende.Modus.self, forKey: .modus) ?? .spiegel
        pruefsumme = try c.decodeIfPresent(Bool.self, forKey: .pruefsumme) ?? false
        zeittoleranz = try c.decodeIfPresent(Bool.self, forKey: .zeittoleranz) ?? false
        ssh = try c.decodeIfPresent(SSHZiel.self, forKey: .ssh)
        netzlaufwerk = try c.decodeIfPresent(String.self, forKey: .netzlaufwerk) ?? ""
        // Ein Server-Ziel kennt nur „Spiegel“ und keinen lokalen Zielpfad (auch wenn die Datei etwas anderes sagt).
        if ssh != nil { modus = .spiegel; ziel = "" }
    }

    /// Kurzform der Vergleichsoptionen; steckt im Schlüssel des Vergleichs, damit eine Änderung ihn ungültig macht.
    var vergleichsKennung: String { (pruefsumme ? "c" : "") + (zeittoleranz ? "w" : "") + (ssh.map { "|" + $0.kennung } ?? "") }
}

/// Speichert die Aufträge lokal als JSON (Application Support).
@MainActor
@Observable
final class AuftragsSpeicher {
    var auftraege: [Auftrag] = [] {
        didSet { if auftraege != oldValue, !ladefehler { speichern() } }
    }

    /// Konnte die Datei nicht gelesen werden, wird sie nie überschrieben.
    private(set) var ladefehler = false
    private let datei: URL

    init(datei: URL = AuftragsSpeicher.standardDatei) {
        self.datei = datei
        laden()
    }

    static var standardDatei: URL {
        AppOrdner.basis.appendingPathComponent("auftraege.json")
    }

    func neuerAuftrag(name: String) -> Auftrag {
        let a = Auftrag(name: name)
        auftraege.append(a)
        return a
    }

    func loeschen(_ id: Auftrag.ID) {
        auftraege.removeAll { $0.id == id }
    }

    private func laden() {
        guard let daten = try? Data(contentsOf: datei) else { return }
        do {
            auftraege = try JSONDecoder().decode([Auftrag].self, from: daten)
        } catch {
            // Datei vorhanden, aber nicht lesbar: Kopie sichern und nicht überschreiben.
            ladefehler = true
            let sicherung = datei.appendingPathExtension("bak")
            try? FileManager.default.removeItem(at: sicherung)
            try? FileManager.default.copyItem(at: datei, to: sicherung)
            NSLog("Aufträge nicht lesbar, Sicherung unter \(sicherung.path): \(error)")
        }
    }

    private func speichern() {
        do {
            try FileManager.default.createDirectory(at: datei.deletingLastPathComponent(), withIntermediateDirectories: true)
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            try enc.encode(auftraege).write(to: datei, options: .atomic)
        } catch {
            NSLog("Aufträge konnten nicht gespeichert werden: \(error)")
        }
    }
}
