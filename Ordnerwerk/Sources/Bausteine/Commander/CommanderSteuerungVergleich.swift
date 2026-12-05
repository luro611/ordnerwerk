import Foundation

/// Vergleichen (F9) in der Oberfläche: liest beide Ordner frisch, markiert in beiden Panels. **Ändert nichts am Dateisystem**
/// (keine Sperre nötig, kein Journal); erst F5/F6 danach laufen über den normalen Plan (ENTWURF 7.7).
extension CommanderSteuerung {
    /// F9 und die Menübefehle „Nur in diesem Panel“, „Neuere“, „Unterschiede“. Das aktive Panel ist „hier“.
    func vergleichen(_ modus: Commander.VergleichModus) {
        guard anfrage == nil, !lauf.aktiv, !vergleichLaeuft else { return }
        let l = links, r = rechts
        guard l.zustand == .fertig, r.zustand == .fertig, !l.pfad.isEmpty, !r.pfad.isEmpty else { return }
        bericht = nil
        hinweisText = nil
        vergleichLaeuft = true
        let lp = l.pfad, rp = r.pfad
        let fs = self.fs, vol = volumen
        var o = Commander.VergleichOptionen()
        o.pruefsumme = vergleichPruefsumme
        o.grossKleinUnterscheidend = vol.faehigkeiten(fuer: lp).grossKleinUnterscheidend && vol.faehigkeiten(fuer: rp).grossKleinUnterscheidend
        let zeichen = Abbruchzeichen()
        vergleichAbbruch = zeichen
        o.abbruch = { zeichen.gesetzt }
        let optionen = o
        Task { [weak self] in
            let erg = await Task.detached(priority: .userInitiated) { () -> Result<Commander.VergleichErgebnis, Error> in
                Result { try Commander.Vergleich.vergleiche(links: Commander.Pfad(lp), rechts: Commander.Pfad(rp), fs: fs, optionen: optionen) }
            }.value
            guard let self else { return }
            self.vergleichLaeuft = false
            self.vergleichAbbruch = nil
            switch erg {
            case .failure(Commander.DateiFehler.abgebrochen): break
            case .failure(let e): self.hinweisText = CommanderTexte.fehler(e)
            case .success(let e):
                // Wurde inzwischen ein anderer Ordner geöffnet, passen die Namen nicht mehr: nichts markieren.
                guard self.links.pfad == lp, self.rechts.pfad == rp else { return }
                let m = e.markierungen(modus)
                self.links.setzeMarkierung(namen: m.links)
                self.rechts.setzeMarkierung(namen: m.rechts)
                self.hinweisText = tr("cmd.cmp.ergebnis \(m.links.count) \(m.rechts.count) \(e.gleich)")
                    + (e.nichtLesbar > 0 ? " · " + tr("cmd.cmp.nichtlesbar \(e.nichtLesbar)") : "")
            }
            self.fokusZurueck()
        }
    }

    func vergleichAbbrechen() { vergleichAbbruch?.setzen() }
}
