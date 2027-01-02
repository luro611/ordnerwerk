import Foundation

/// Was ein Kopier- oder Exakte-Kopie-Lauf bewirkt hat. Gezählt werden Dateien und Verknüpfungen, keine Ordner.
struct LaufBericht: Equatable, Sendable {
    let exakt: Bool
    let ergebnis: LaufEintrag.Ergebnis
    let dauer: TimeInterval
    /// Server-Ziel: rsync überträgt bei geänderten Dateien nur die Unterschiede, `bytes` ist dann die Dateigröße.
    let ssh: Bool
    private(set) var neu = 0
    private(set) var geaendert = 0
    private(set) var geloescht = 0
    private(set) var bytes: Int64 = 0

    init(eintraege: [VergleichsEintrag], exakt: Bool, ergebnis: LaufEintrag.Ergebnis, dauer: TimeInterval, ssh: Bool = false) {
        self.ssh = ssh
        self.exakt = exakt
        self.ergebnis = ergebnis
        self.dauer = dauer
        for e in eintraege where e.art != .ordner {
            switch e.zustand {
            case .neu: neu += 1; bytes += e.groesse ?? 0
            case .geaendert: geaendert += 1; bytes += e.groesse ?? 0
            case .nurImZiel: geloescht += 1
            case .nurEigenschaften: break
            }
        }
    }

    /// Bytes pro Sekunde über den ganzen Lauf (samt Durchsehen der Ordner); erst ab einer Sekunde aussagekräftig.
    /// Nur nach fehlerfreien Läufen und nicht zu Servern: Sonst ist nicht alles angekommen bzw. übertragen worden.
    var tempo: Int64? { ergebnis == .ok && !ssh && dauer >= 1 && bytes > 0 ? Int64(Double(bytes) / dauer) : nil }
}
