import Foundation

/// Was ein Kopier- oder Exakte-Kopie-Lauf bewirkt hat. Gezählt werden Dateien und Verknüpfungen, keine Ordner.
struct LaufBericht: Equatable, Sendable {
    let exakt: Bool
    let ergebnis: LaufEintrag.Ergebnis
    let dauer: TimeInterval
    private(set) var neu = 0
    private(set) var geaendert = 0
    private(set) var geloescht = 0
    private(set) var bytes: Int64 = 0

    init(eintraege: [VergleichsEintrag], exakt: Bool, ergebnis: LaufEintrag.Ergebnis, dauer: TimeInterval) {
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
    var tempo: Int64? { dauer >= 1 && bytes > 0 ? Int64(Double(bytes) / dauer) : nil }
}
