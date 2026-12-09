import SwiftUI
import AppKit
import Observation

/// Steuerung der Suche (⌘F) im Commander: sucht unterhalb des Ordners des aktiven Panels, nur lesend.
@MainActor @Observable
final class CommanderSucheSteuerung {
    let wurzel: String
    var name = ""
    var inhalt = ""
    var art: Suche.Art = .alle
    var groesseVonMB = ""
    var groesseBisMB = ""
    var vonAn = false
    var von = Calendar.current.date(byAdding: .month, value: -1, to: Date()) ?? Date()
    var bisAn = false
    var bis = Date()
    var versteckte = false

    private(set) var treffer: [Suche.Treffer] = []
    private(set) var laeuft = false
    private(set) var ergebnis: Suche.Ergebnis?
    private(set) var meldung: String?
    private var task: Task<Void, Never>?
    private var zeichen: Abbruchzeichen?

    init(wurzel: String) { self.wurzel = wurzel }

    /// MB-Eingabe → Bytes. „inf“, „nan“ und riesige Zahlen dürfen nicht abstürzen (Int64(Double) bricht sonst ab).
    nonisolated static func bytes(_ mb: String) -> Int64? {
        guard let d = Double(mb.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)),
              d.isFinite, d >= 0 else { return nil }
        return Int64(min(d, 1e9) * 1_048_576)
    }

    var kriterien: Suche.Kriterien {
        var k = Suche.Kriterien()
        k.name = name; k.inhalt = inhalt; k.art = art; k.versteckte = versteckte
        k.groesseVon = Self.bytes(groesseVonMB); k.groesseBis = Self.bytes(groesseBisMB)
        let kal = Calendar.current
        if vonAn { k.geaendertVon = kal.startOfDay(for: von) }
        if bisAn { k.geaendertBis = kal.date(byAdding: .day, value: 1, to: kal.startOfDay(for: bis)).map { $0.addingTimeInterval(-1) } }
        return k
    }

    func suchen() {
        abbrechen()
        let k = kriterien
        treffer = []; ergebnis = nil; meldung = nil
        guard !k.istLeer else { meldung = tr("cmd.suche.leer"); return }
        let z = Abbruchzeichen(); zeichen = z
        laeuft = true
        let w = wurzel
        task = Task { [weak self] in
            _ = await Zugriff.bereitMachen(w)
            let r = await Task.detached(priority: .userInitiated) {
                Result { try Suche.suchen(wurzel: w, k, abbruch: { z.gesetzt }) { schub in
                    Task { @MainActor [weak self] in if self?.zeichen === z { self?.treffer += schub } }
                } }
            }.value
            await Task.yield()
            guard let self, self.zeichen === z else { return }
            self.laeuft = false
            if case .success(let e) = r { self.ergebnis = e }
            else if case .failure(is CancellationError) = r { self.meldung = tr("cmd.suche.abgebrochen") }
            else { self.meldung = tr("cmd.suche.fehler") }
        }
    }

    func abbrechen() { zeichen?.setzen(); zeichen = nil; laeuft = false }
}

extension CommanderSteuerung {
    /// ⌘F: Suche unterhalb des Ordners im aktiven Panel.
    func sucheOeffnen() {
        guard !blattOffen, !verlaufOffen, !wiederanlaufOffen, !aktivesPanel.pfad.isEmpty else { return }   // nie zwei Blätter zugleich
        suche = CommanderSucheSteuerung(wurzel: aktivesPanel.pfad)
    }

    /// Geht im aktiven Panel in den Ordner des Treffers und setzt den Cursor darauf.
    func springe(zu t: Suche.Treffer) {
        suche?.abbrechen()
        suche = nil
        aktivesPanel.gehe(zu: t.ordner, cursorAuf: Commander.rohbytes(t.name))
        fokusZurueck()
    }
}

struct CommanderSucheBlatt: View {
    let steuerung: CommanderSteuerung
    let s: CommanderSucheSteuerung
    @FocusState private var fokus: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Eyebrow("nav.commander")
            AkzentTitel(lead: "cmd.suche.lead", accent: "cmd.suche.accent", size: 26)
            HStack(spacing: 6) {
                Text("cmd.suche.in").font(.system(size: 12)).foregroundStyle(Theme.muted)
                Text(verbatim: s.wurzel).font(.system(size: 12, design: .monospaced)).foregroundStyle(Theme.ink)
                    .lineLimit(1).truncationMode(.middle)
            }
            felder
            Divider()
            ergebnisse
            HStack {
                if s.laeuft { ProgressView().controlSize(.small); Button("run.cancel") { s.abbrechen() }.knopf() }
                Spacer()
                Button("cmd.rep.schliessen") { s.abbrechen(); steuerung.suche = nil }.keyboardShortcut(.cancelAction).knopf()
                Button("cmd.suche.los") { s.suchen() }.keyboardShortcut(.defaultAction).knopf(true).disabled(s.laeuft)
            }
        }
        .padding(24).frame(width: 640, height: 600)
        .background(Theme.bg)
        .onAppear { fokus = true }
    }

    private var felder: some View {
        let b = Bindable(s)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                TextField("cmd.suche.name", text: b.name).luroFeld().focused($fokus).onSubmit { s.suchen() }
                TextField("cmd.suche.inhalt", text: b.inhalt).luroFeld().onSubmit { s.suchen() }
            }
            Text("cmd.suche.hilfe").font(.system(size: 11)).foregroundStyle(Theme.muted)
            HStack(spacing: 10) {
                Picker("", selection: b.art) {
                    ForEach(Suche.Art.allCases, id: \.self) { Text(LocalizedStringKey("cmd.suche.art." + $0.rawValue)).tag($0) }
                }.labelsHidden().frame(width: 130)
                Text("cmd.suche.groesse").font(.system(size: 12)).foregroundStyle(Theme.muted)
                TextField("cmd.suche.von", text: b.groesseVonMB).luroFeld().frame(width: 64)
                Text(verbatim: "–").foregroundStyle(Theme.muted)
                TextField("cmd.suche.bis", text: b.groesseBisMB).luroFeld().frame(width: 64)
                Text(verbatim: "MB").font(.system(size: 12)).foregroundStyle(Theme.muted)
                Spacer(minLength: 0)
            }
            HStack(spacing: 10) {
                Toggle("cmd.suche.datumvon", isOn: b.vonAn).toggleStyle(.checkbox)
                DatePicker("", selection: b.von, displayedComponents: .date).labelsHidden().disabled(!s.vonAn)
                Toggle("cmd.suche.datumbis", isOn: b.bisAn).toggleStyle(.checkbox)
                DatePicker("", selection: b.bis, displayedComponents: .date).labelsHidden().disabled(!s.bisAn)
                Spacer(minLength: 0)
                Toggle("cmd.suche.versteckte", isOn: b.versteckte).toggleStyle(.checkbox)
            }
            .font(.system(size: 12))
        }
        .disabled(s.laeuft)
    }

    @ViewBuilder private var ergebnisse: some View {
        if let m = s.meldung { Text(verbatim: m).font(.system(size: 12)).foregroundStyle(Theme.muted) }
        if let e = s.ergebnis {
            Text(e.abgeschnitten ? "cmd.suche.zuviele \(Suche.maxTreffer)" : "cmd.suche.anzahl \(e.treffer) \(e.gesehen)")
                .font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.ink)
        } else if s.laeuft {
            Text("cmd.suche.laeuft \(s.treffer.count)").font(.system(size: 12)).foregroundStyle(Theme.muted)
        }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(s.treffer) { t in
                    HStack(spacing: 8) {
                        Image(systemName: t.istOrdner ? "folder" : "doc").foregroundStyle(t.istOrdner ? Theme.accent : Theme.muted).frame(width: 16)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(verbatim: t.name).font(.system(size: 12)).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.middle)
                            Text(verbatim: t.ordner).font(.system(size: 10, design: .monospaced)).foregroundStyle(Theme.muted)
                                .lineLimit(1).truncationMode(.head)
                        }
                        Spacer(minLength: 8)
                        if !t.istOrdner { Text(verbatim: Anzeige.bytes(t.groesse)).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.muted) }
                        Button("cmd.suche.springen") { steuerung.springe(zu: t) }.buttonStyle(.borderless).font(.system(size: 11))
                        Button { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: t.pfad)]) } label: { Image(systemName: "magnifyingglass") }
                            .buttonStyle(.borderless).help(Text("plz.finder"))
                    }
                    .padding(.vertical, 4).padding(.horizontal, 6)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { steuerung.springe(zu: t) }
                    Divider()
                }
            }
        }
        .overlay(RoundedRectangle(cornerRadius: Theme.radius).stroke(Theme.line, lineWidth: 1))
    }
}

extension CommanderSucheSteuerung: Identifiable {}
