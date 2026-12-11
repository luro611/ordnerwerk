import Foundation
import Observation

/// Verbindet Auftrag, Dateiliste, Stichprobe und Prüfung für den Baustein „Backup prüfen“. Liest nur.
@MainActor
@Observable
final class PruefenSteuerung {
    enum Umfang: Hashable { case stichprobe(Int), alle
        var anzahl: Int? { if case .stichprobe(let n) = self { n } else { nil } }
    }
    enum Phase: Equatable { case bereit, liste, pruefen(Int, Int), fertig }

    private(set) var auftrag: Auftrag?
    var umfang: Umfang = .stichprobe(500)
    private(set) var phase: Phase = .bereit
    private(set) var ergebnis: Pruefen.Ergebnis?
    private(set) var meldung: String?
    private(set) var bytes: Int64 = 0
    private(set) var backupPfad: String?

    private var zeichen: Abbruchzeichen?
    var laeuft: Bool { phase == .liste || { if case .pruefen = phase { true } else { false } }() }

    func waehle(_ a: Auftrag?) {
        guard !laeuft else { return }
        auftrag = a; ergebnis = nil; meldung = nil; phase = .bereit; bytes = 0; backupPfad = nil
    }

    func starte(rsync: RsyncInfo) {
        guard !laeuft, let a = auftrag else { return }
        meldung = nil; ergebnis = nil; bytes = 0
        guard rsync.art == .rsync else { meldung = tr("pruef.err.rsync3"); return }
        guard let backup = Pruefen.backupOrdner(a) else { meldung = tr(a.modus == .staende ? "pruef.err.keinstand" : "pruef.err.keinziel"); return }
        var istOrdner: ObjCBool = false
        guard FileManager.default.fileExists(atPath: a.quelle, isDirectory: &istOrdner), istOrdner.boolValue else { meldung = tr("err.sourcenotdir"); return }
        guard FileManager.default.fileExists(atPath: backup, isDirectory: &istOrdner), istOrdner.boolValue else { meldung = tr("pruef.err.zielweg"); return }
        guard let ausnahmen = try? Ausnahmen.lesen(a.ausnahmen) else { meldung = tr("err.exclude"); return }
        let z = Abbruchzeichen(); zeichen = z
        let quelle = a.quelle, n = umfang.anzahl
        backupPfad = backup
        phase = .liste
        Task { [weak self] in
            _ = await Zugriff.bereitMachen(quelle)
            _ = await Zugriff.bereitMachen(backup)
            let r: Result<Pruefen.Ergebnis, Error> = await Task.detached(priority: .userInitiated) {
                do {
                    let alle = try Pruefen.liste(quelle: quelle, ausnahmen: ausnahmen, rsync: rsync, abbruch: { z.gesetzt })
                    var g = SystemRandomNumberGenerator()
                    let auswahl = Pruefen.stichprobe(alle, anzahl: n, mit: &g)
                    await MainActor.run { self?.setzePhase(.pruefen(0, auswahl.count)) }
                    let e = Pruefen.pruefe(dateien: auswahl, quelle: quelle, backup: backup, abbruch: { z.gesetzt }) { i, b in
                        Task { @MainActor in self?.setzePhase(.pruefen(i, auswahl.count), bytes: b) }
                    }
                    return .success(e)
                } catch { return .failure(error) }
            }.value
            guard let self else { return }
            switch r {
            case .success(let e): self.ergebnis = e; self.phase = .fertig
            case .failure(is CancellationError): self.phase = .bereit; self.meldung = tr("pruef.cancelled")
            case .failure: self.phase = .bereit; self.meldung = tr("pruef.err.liste")
            }
        }
    }

    private func setzePhase(_ p: Phase, bytes b: Int64? = nil) {
        guard laeuft else { return }
        phase = p
        if let b { bytes = b }
    }

    func abbrechen() { zeichen?.setzen() }
}
