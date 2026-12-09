import SwiftUI
import AppKit
import Observation

/// Reine Logik für „Prüfsummen“ (SHA-256 anzeigen und vergleichen). Liest nur, verändert nichts.
enum PruefsummenLogik {
    /// Mehr Dateien auf einmal zeigt das Blatt nicht (Übersicht, Laufzeit).
    static let maxDateien = 20

    /// Zieht aus einer Eingabe eine SHA-256-Summe (64 Hexzeichen) heraus und schreibt sie klein.
    /// Erkennt auch die Formen „sha256:abc…“, „abc…  datei.txt“ (sha256sum) und „SHA256 (datei) = abc…“ (shasum, openssl).
    /// `nil`, wenn keine gültige Summe darin steht.
    static func normalisiere(_ eingabe: String) -> String? {
        let trenner = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "=:()*"))
        for t in eingabe.components(separatedBy: trenner) where t.count == 64 {
            if t.allSatisfy({ $0.isASCII && $0.isHexDigit }) { return t.lowercased() }
        }
        return nil
    }

    enum Vergleich: Equatable { case gleich, verschieden, ungueltig }

    /// Vergleicht berechnete Summen mit einer eingefügten. `ungueltig`: die Eingabe enthält keine SHA-256-Summe.
    static func vergleiche(summe: String, mit eingabe: String) -> Vergleich {
        guard let e = normalisiere(eingabe) else { return .ungueltig }
        return e == summe.lowercased() ? .gleich : .verschieden
    }

    /// Alle berechneten Summen gleich? `nil`, wenn weniger als zwei vorliegen.
    static func alleGleich(_ summen: [String]) -> Bool? {
        guard summen.count >= 2 else { return nil }
        return Set(summen).count == 1
    }

    static func hex(_ d: Data) -> String { d.map { String(format: "%02x", $0) }.joined() }
}

/// Steuerung des Blatts „Prüfsummen“ im Commander.
@MainActor @Observable
final class CommanderPruefsummenSteuerung: Identifiable {
    struct Datei: Identifiable, Equatable {
        var id: String { pfad }
        let pfad: String
        let name: String
        let groesse: Int64
        var summe: String?
        var fehler = false
    }

    private(set) var dateien: [Datei]
    /// Hinweis: so viele Einträge waren keine Dateien (Ordner, Links) oder zu viele und wurden weggelassen.
    let uebersprungen: Int
    var erwartet = ""
    private(set) var laeuft = false
    private(set) var gelesen: Int64 = 0
    private var task: Task<Void, Never>?
    private var zeichen: Abbruchzeichen?

    init(dateien: [Datei], uebersprungen: Int) { self.dateien = dateien; self.uebersprungen = uebersprungen }

    var gesamt: Int64 { dateien.reduce(0) { $0 + $1.groesse } }
    var fertig: Bool { !dateien.isEmpty && dateien.allSatisfy { $0.summe != nil || $0.fehler } }
    private var summen: [String] { dateien.compactMap(\.summe) }

    /// Zwei oder mehr Dateien: alle gleich?
    var untereinander: Bool? { fertig ? PruefsummenLogik.alleGleich(summen) : nil }

    func vergleich(_ d: Datei) -> PruefsummenLogik.Vergleich? {
        guard let s = d.summe, !erwartet.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return PruefsummenLogik.vergleiche(summe: s, mit: erwartet)
    }

    func berechnen() {
        abbrechen()
        let z = Abbruchzeichen(); zeichen = z
        for i in dateien.indices { dateien[i].summe = nil; dateien[i].fehler = false }
        gelesen = 0; laeuft = true
        let liste = dateien.map(\.pfad)
        task = Task { [weak self] in
            for (i, pfad) in liste.enumerated() {
                _ = await Zugriff.bereitMachen(pfad)
                let r = await Task.detached(priority: .userInitiated) {
                    Result { try Pruefsumme.sha256(pfad: pfad, abbruch: { z.gesetzt }) { n in
                        Task { @MainActor [weak self] in if self?.zeichen === z { self?.gelesen += Int64(n) } }
                    } }
                }.value
                await Task.yield()
                guard let self, self.zeichen === z else { return }
                switch r {
                case .success(let d?): self.dateien[i].summe = PruefsummenLogik.hex(d)
                case .success(nil): self.dateien[i].fehler = true
                case .failure: self.laeuft = false; return            // abgebrochen
                }
            }
            guard let self, self.zeichen === z else { return }
            self.laeuft = false
        }
    }

    func abbrechen() { zeichen?.setzen(); zeichen = nil; laeuft = false }

    /// Text für die Zwischenablage: „summe  name“ je Zeile (Format von `shasum -a 256`).
    var alsText: String {
        dateien.compactMap { d in d.summe.map { "\($0)  \(d.name)" } }.joined(separator: "\n")
    }
}

extension CommanderSteuerung {
    /// Sammelt die Dateien der Markierung (sonst die unter dem Cursor). Ordner, Links und Pakete zählen nicht.
    func pruefsummenDateien(von seite: CommanderPanel.Seite? = nil) -> (dateien: [CommanderPruefsummenSteuerung.Datei], uebersprungen: Int) {
        let p = panel(seite ?? aktiv)
        guard p.zustand == .fertig, !p.pfad.isEmpty else { return ([], 0) }
        let eintraege: [Commander.Eintrag] = !p.markierte.isEmpty ? p.markierte : (p.eintrag(zeile: p.cursor).map { [$0] } ?? [])
        let basis = Commander.Pfad(p.pfad)
        var dateien: [CommanderPruefsummenSteuerung.Datei] = []
        var weg = 0
        for e in eintraege {
            if e.art == .datei, !e.istPaket, dateien.count < PruefsummenLogik.maxDateien {
                dateien.append(.init(pfad: basis.anhaengen(e.bytes).text, name: e.name, groesse: e.groesse))
            } else { weg += 1 }
        }
        return (dateien, weg)
    }

    func pruefsummenOeffnen(von seite: CommanderPanel.Seite? = nil) {
        guard !blattOffen, !verlaufOffen, !wiederanlaufOffen else { return }
        let (d, weg) = pruefsummenDateien(von: seite)
        guard !d.isEmpty else { return }
        let s = CommanderPruefsummenSteuerung(dateien: d, uebersprungen: weg)
        pruefsummen = s
        s.berechnen()
    }
}

struct CommanderPruefsummenBlatt: View {
    let steuerung: CommanderSteuerung
    let s: CommanderPruefsummenSteuerung

    var body: some View {
        let b = Bindable(s)
        VStack(alignment: .leading, spacing: 12) {
            Eyebrow("nav.commander")
            AkzentTitel(lead: "cmd.pruef.lead", accent: "cmd.pruef.accent", size: 26)
            Text("cmd.pruef.hilfe").font(.system(size: 12)).foregroundStyle(Theme.muted)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(s.dateien) { d in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 8) {
                                Text(verbatim: d.name).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.ink)
                                    .lineLimit(1).truncationMode(.middle)
                                Spacer(minLength: 8)
                                Text(verbatim: Anzeige.bytes(d.groesse)).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.muted)
                                if let v = s.vergleich(d) { urteil(v) }
                            }
                            if let h = d.summe {
                                Text(verbatim: h).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.ink)
                                    .textSelection(.enabled).lineLimit(2)
                            } else if d.fehler {
                                Text("cmd.pruef.fehler").font(.system(size: 11)).foregroundStyle(Theme.accent)
                            } else {
                                Text(s.laeuft ? "cmd.pruef.wartet" : "cmd.pruef.offen").font(.system(size: 11)).foregroundStyle(Theme.muted)
                            }
                        }
                        .padding(.vertical, 6).padding(.horizontal, 6)
                        Divider()
                    }
                }
            }
            .frame(maxHeight: 260)
            .overlay(RoundedRectangle(cornerRadius: Theme.radius).stroke(Theme.line, lineWidth: 1))
            if s.uebersprungen > 0 {
                Text("cmd.pruef.uebersprungen \(s.uebersprungen)").font(.system(size: 11)).foregroundStyle(Theme.muted)
            }
            if s.laeuft {
                ProgressView(value: Double(s.gelesen), total: Double(max(s.gesamt, 1)))
            }
            if let g = s.untereinander {
                Label(g ? "cmd.pruef.gleich" : "cmd.pruef.verschieden", systemImage: g ? "checkmark.circle" : "xmark.circle")
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(g ? Theme.ink : Theme.accent)
            }
            TextField("cmd.pruef.erwartet", text: b.erwartet).luroFeld()
            HStack {
                if s.laeuft { Button("run.cancel") { s.abbrechen() }.knopf() }
                Button("cmd.pruef.kopieren") { steuerung.oeffner.kopiere(text: s.alsText) }.knopf().disabled(!s.fertig || s.alsText.isEmpty)
                Spacer()
                Button("cmd.rep.schliessen") { s.abbrechen(); steuerung.pruefsummen = nil }.keyboardShortcut(.cancelAction).knopf(true)
            }
        }
        .padding(24).frame(width: 600)
        .background(Theme.bg)
    }

    @ViewBuilder private func urteil(_ v: PruefsummenLogik.Vergleich) -> some View {
        switch v {
        case .gleich: Label("cmd.pruef.passt", systemImage: "checkmark.circle").font(.system(size: 11)).foregroundStyle(Theme.ink)
        case .verschieden: Label("cmd.pruef.passtnicht", systemImage: "xmark.circle").font(.system(size: 11)).foregroundStyle(Theme.accent)
        case .ungueltig: Label("cmd.pruef.ungueltig", systemImage: "questionmark.circle").font(.system(size: 11)).foregroundStyle(Theme.muted)
        }
    }
}
