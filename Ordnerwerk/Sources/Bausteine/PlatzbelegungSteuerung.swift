import Foundation
import Observation

/// Verbindet Messen, Fortschritt und Hineinklicken für den Baustein „Platzbelegung“.
@MainActor
@Observable
final class PlatzbelegungSteuerung {
    private(set) var wurzel: URL?
    private(set) var misst = false
    private(set) var fortschritt: Platzbelegung.Fortschritt?
    private(set) var ergebnis: Platzbelegung.Knoten?
    private(set) var meldung: String?
    /// Namen der Ordner, in die geklickt wurde (leer = oberste Ebene).
    private(set) var weg: [String] = []

    private var task: Task<Void, Never>?
    private var zeichen: Abbruchzeichen?

    /// Der Ordner, dessen Inhalt gerade angezeigt wird.
    var aktuell: Platzbelegung.Knoten? {
        guard var k = ergebnis else { return nil }
        for n in weg {
            guard let next = k.kinder.first(where: { $0.name == n && $0.istOrdner }) else { break }
            k = next
        }
        return k
    }

    /// Breadcrumb: Wurzel und alle Ebenen darunter.
    var pfadNamen: [String] {
        guard let e = ergebnis else { return [] }
        return [e.name] + weg
    }

    func messen(_ ordner: URL) {
        guard !misst else { return }
        wurzel = ordner; misst = true; ergebnis = nil; fortschritt = nil; meldung = nil; weg = []
        let z = Abbruchzeichen(); zeichen = z
        task = Task { [weak self] in
            _ = await Zugriff.bereitMachen(ordner.path)
            let r = await Task.detached(priority: .userInitiated) {
                Result { try Platzbelegung.messen(wurzel: ordner, abbruch: { z.gesetzt }, fortschritt: { f in
                    Task { @MainActor [weak self] in self?.fortschritt = f }
                }) }
            }.value
            guard let self else { return }
            self.misst = false
            switch r {
            case .success(let k): self.ergebnis = k
            case .failure(is CancellationError): self.meldung = tr("plz.cancelled")
            case .failure: self.meldung = tr("plz.err.folder")
            }
        }
    }

    func abbrechen() { zeichen?.setzen() }

    func hinein(_ k: Platzbelegung.Knoten) {
        guard k.istOrdner, !k.istPaket, !k.kinder.isEmpty else { return }
        weg.append(k.name)
    }
    func hinauf() { if !weg.isEmpty { weg.removeLast() } }
    /// Auf eine Ebene des Breadcrumbs springen (0 = Wurzel).
    func springe(zu ebene: Int) { if ebene >= 0, ebene < weg.count + 1 { weg = Array(weg.prefix(ebene)) } }
}
