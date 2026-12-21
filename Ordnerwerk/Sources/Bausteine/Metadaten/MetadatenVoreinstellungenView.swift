import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// Reiter „Metadaten“ in den Einstellungen: Kameras, Objektive, Filme, Entwicklungen und Sätze verwalten,
/// Beispiele laden, Export und Import.
struct MetadatenVoreinstellungenView: View {
    @State private var st = MetadatenVoreinstellungenSteuerung.gemeinsam
    @State private var bereich = Bereich.kameras
    @State private var auswahl: String?
    @State private var importVorschau: ImportZustand?
    @State private var info: LocalizedStringKey?

    enum Bereich: String, CaseIterable, Identifiable {
        case kameras, objektive, filme, entwicklungen, saetze
        var id: String { rawValue }
        var titel: LocalizedStringKey {
            switch self {
            case .kameras: "mvs.bereich.kameras"
            case .objektive: "mvs.bereich.objektive"
            case .filme: "mvs.bereich.filme"
            case .entwicklungen: "mvs.bereich.entwicklungen"
            case .saetze: "mvs.bereich.saetze"
            }
        }
    }

    struct ImportZustand: Identifiable {
        let id = UUID()
        var daten: MetadatenVoreinstellungen
        var vorschau: MetadatenAustausch.Vorschau
        var entscheidungen: [String: MetadatenAustausch.Entscheidung] = [:]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("", selection: $bereich) {
                ForEach(Bereich.allCases) { b in Text(b.titel).tag(b) }
            }
            .pickerStyle(.segmented).labelsHidden()
            .onChange(of: bereich) { _, _ in auswahl = nil }

            if let m = st.meldung { meldungsZeile(m) }

            HSplitView {
                liste.frame(minWidth: 170, idealWidth: 200, maxWidth: 260)
                editor.frame(minWidth: 280)
            }
            .frame(minHeight: 300)

            fussZeile
        }
        .padding(16)
        .frame(width: 640)
        .sheet(item: $importVorschau) { z in
            ImportBlatt(zustand: z) { entscheidungen in
                st.importieren(z.daten, entscheidungen: entscheidungen)
                importVorschau = nil
            } abbrechen: { importVorschau = nil }
        }
    }

    // MARK: Liste

    private var namen: [(id: String, name: String)] {
        switch bereich {
        case .kameras: st.daten.kameras.map { ($0.id, $0.name) }
        case .objektive: st.daten.objektive.map { ($0.id, $0.name) }
        case .filme: st.daten.filme.map { ($0.id, $0.name) }
        case .entwicklungen: st.daten.entwicklungen.map { ($0.id, $0.name) }
        case .saetze: st.daten.saetze.map { ($0.id, $0.name) }
        }
    }

    private var liste: some View {
        VStack(spacing: 0) {
            List(selection: $auswahl) {
                ForEach(namen, id: \.id) { e in
                    Text(verbatim: e.name.isEmpty ? "–" : e.name).lineLimit(1).tag(e.id)
                }
            }
            .overlay { if namen.isEmpty { Text("mvs.leer").foregroundStyle(.secondary) } }
            HStack(spacing: 4) {
                Button { neu() } label: { Image(systemName: "plus") }
                    .help(Text("mvs.neu")).accessibilityLabel(Text("mvs.neu"))
                Button { loeschen() } label: { Image(systemName: "minus") }
                    .disabled(auswahl == nil).help(Text("mvs.loeschen")).accessibilityLabel(Text("mvs.loeschen"))
                Spacer()
            }
            .buttonStyle(.borderless).padding(6)
        }
        .border(Color(nsColor: .separatorColor))
    }

    private func neu() {
        let id = UUID().uuidString
        let basis = String(localized: "mvs.neuName")
        st.aendern { d in
            switch bereich {
            case .kameras: d.kameras.append(MetadatenKamera(id: id, name: basis))
            case .objektive: d.objektive.append(MetadatenObjektiv(id: id, name: basis))
            case .filme: d.filme.append(MetadatenFilm(id: id, name: basis))
            case .entwicklungen: d.entwicklungen.append(MetadatenEntwicklung(id: id, name: basis))
            case .saetze: d.saetze.append(MetadatenSatz(id: id, name: basis))
            }
        }
        auswahl = id
    }

    private func loeschen() {
        guard let id = auswahl else { return }
        st.aendern { d in
            switch bereich {
            case .kameras: d.kameras.removeAll { $0.id == id }
            case .objektive: d.objektive.removeAll { $0.id == id }
            case .filme: d.filme.removeAll { $0.id == id }
            case .entwicklungen: d.entwicklungen.removeAll { $0.id == id }
            case .saetze: d.saetze.removeAll { $0.id == id }
            }
        }
        auswahl = nil
    }

    // MARK: Editor

    /// Bindung auf einen Eintrag der Liste; jede Änderung wird sofort gespeichert.
    private func eintrag<T: MetadatenEintrag>(_ kp: WritableKeyPath<MetadatenVoreinstellungen, [T]>, _ id: String, leer: T) -> Binding<T> {
        Binding(
            get: { st.daten[keyPath: kp].first { $0.id == id } ?? leer },
            set: { neu in
                st.aendern { d in
                    if let i = d[keyPath: kp].firstIndex(where: { $0.id == id }) { d[keyPath: kp][i] = neu }
                }
            })
    }

    @ViewBuilder private var editor: some View {
        if let id = auswahl, namen.contains(where: { $0.id == id }) {
            ScrollView {
                Form {
                    switch bereich {
                    case .kameras: kameraFelder(eintrag(\.kameras, id, leer: MetadatenKamera(id: id)))
                    case .objektive: objektivFelder(eintrag(\.objektive, id, leer: MetadatenObjektiv(id: id)))
                    case .filme: filmFelder(eintrag(\.filme, id, leer: MetadatenFilm(id: id)))
                    case .entwicklungen: TextField("mvs.feld.name", text: eintrag(\.entwicklungen, id, leer: MetadatenEntwicklung(id: id)).name)
                    case .saetze: SatzFelder(satz: eintrag(\.saetze, id, leer: MetadatenSatz(id: id)), daten: st.daten)
                    }
                }
                .formStyle(.grouped)
            }
        } else {
            Text("mvs.waehlen").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder private func kameraFelder(_ k: Binding<MetadatenKamera>) -> some View {
        TextField("mvs.feld.name", text: k.name)
        TextField("mvs.feld.hersteller", text: k.hersteller)
        TextField("mvs.feld.modell", text: k.modell)
        TextField("mvs.feld.bemerkung", text: k.bemerkung)
    }

    @ViewBuilder private func objektivFelder(_ o: Binding<MetadatenObjektiv>) -> some View {
        TextField("mvs.feld.name", text: o.name)
        TextField("mvs.feld.hersteller", text: o.hersteller)
        TextField("mvs.feld.modell", text: o.modell)
        TextField("mvs.feld.brennweiteVon", value: o.brennweiteVon, format: .number)
        TextField("mvs.feld.brennweiteBis", value: o.brennweiteBis, format: .number)
        TextField("mvs.feld.blendeKleinste", value: o.blendeKleinste, format: .number)
        TextField("mvs.feld.blendeGroesste", value: o.blendeGroesste, format: .number)
        TextField("mvs.feld.baujahr", value: o.baujahr, format: .number.grouping(.never))
        TextField("mvs.feld.bemerkung", text: o.bemerkung)
    }

    @ViewBuilder private func filmFelder(_ f: Binding<MetadatenFilm>) -> some View {
        TextField("mvs.feld.name", text: f.name)
        TextField("mvs.feld.hersteller", text: f.hersteller)
        TextField("mvs.feld.iso", value: f.iso, format: .number.grouping(.never))
        TextField("mvs.feld.art", text: f.art)
        TextField("mvs.feld.format", text: f.format)
    }

    // MARK: Fußzeile

    private var fussZeile: some View {
        HStack {
            Button("mvs.beispiele") {
                let n = st.beispieleLaden()
                info = n > 0 ? "mvs.beispiele.geladen" : "mvs.beispiele.nichtsNeu"
            }.knopf()
            Button("mvs.exportieren") { exportieren() }.knopf().disabled(st.daten.istLeer)
            Button("mvs.importieren") { importieren() }.knopf()
            if let info { Text(info).font(.caption).foregroundStyle(.secondary) }
            Spacer()
        }
    }

    @ViewBuilder private func meldungsZeile(_ m: MetadatenVoreinstellungenSteuerung.Meldung) -> some View {
        let schluessel: LocalizedStringKey = switch m {
        case .defekt: "mvs.meldung.defekt"
        case .zuNeu: "mvs.meldung.zuNeu"
        case .speichernFehlt: "mvs.meldung.speichernFehlt"
        }
        Label { Text(schluessel).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: "exclamationmark.triangle") }
            .font(.callout).foregroundStyle(.orange)
    }

    // MARK: Export und Import

    private func exportieren() {
        let a = NSAlert()
        a.messageText = String(localized: "mvs.export.titel")
        a.informativeText = String(localized: "mvs.export.text")
        let haken = NSButton(checkboxWithTitle: String(localized: "mvs.export.persoenlich"), target: nil, action: nil)
        haken.state = .off
        a.accessoryView = haken
        a.addButton(withTitle: String(localized: "mvs.export.knopf"))
        a.addButton(withTitle: String(localized: "mvs.abbrechen"))
        guard a.runModal() == .alertFirstButtonReturn else { return }
        let p = NSSavePanel()
        p.allowedContentTypes = [.json]
        p.nameFieldStringValue = "Metadaten-Voreinstellungen.json"
        guard p.runModal() == .OK, let url = p.url else { return }
        do {
            try st.exportieren(persoenlicheAngaben: haken.state == .on).write(to: url, options: .atomic)
            info = "mvs.export.fertig"
        } catch {
            info = "mvs.export.fehler"
        }
    }

    private func importieren() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.json]; p.canChooseFiles = true; p.canChooseDirectories = false; p.allowsMultipleSelection = false
        guard p.runModal() == .OK, let url = p.url else { return }
        do {
            let attr = try FileManager.default.attributesOfItem(atPath: url.path)
            if let g = attr[.size] as? Int, g > MetadatenAustausch.maxDateiBytes { throw MetadatenAustausch.Fehler.zuGross }
            let d = try MetadatenAustausch.lesen(Data(contentsOf: url))
            importVorschau = ImportZustand(daten: d, vorschau: MetadatenAustausch.vorschau(importiert: d, in: st.daten))
        } catch let f as MetadatenAustausch.Fehler {
            info = switch f {
            case .keinJSON: "mvs.import.keinJSON"
            case .fremdeDatei: "mvs.import.fremd"
            case .zuNeu: "mvs.import.zuNeu"
            case .zuGross, .zuViele: "mvs.import.zuGross"
            }
        } catch {
            info = "mvs.import.lesefehler"
        }
    }
}

/// Felder eines Satzes.
private struct SatzFelder: View {
    @Binding var satz: MetadatenSatz
    let daten: MetadatenVoreinstellungen
    @State private var stichworte = ""
    @State private var geladenFuer = ""
    @FocusState private var stichwortFokus: Bool

    var body: some View {
        TextField("mvs.feld.name", text: $satz.name)
        verweis("mvs.feld.kamera", $satz.kamera, daten.kameras.map { ($0.id, $0.name) })
        verweis("mvs.feld.objektiv", $satz.objektiv, daten.objektive.map { ($0.id, $0.name) })
        verweis("mvs.feld.film", $satz.film, daten.filme.map { ($0.id, $0.name) })
        verweis("mvs.feld.entwicklung", $satz.entwicklung, daten.entwicklungen.map { ($0.id, $0.name) })
        Hinweistext("mvs.hinweis.leer")
        TextField("mvs.feld.titel", text: text($satz.felder.titel))
        TextField("mvs.feld.beschreibung", text: text($satz.felder.beschreibung), axis: .vertical).lineLimit(1...4)
        TextField("mvs.feld.stichworte", text: $stichworte)
            .focused($stichwortFokus)
            .onSubmit(uebernehmen)
            .onChange(of: stichwortFokus) { _, an in if !an { uebernehmen() } }
            // Auch beim Tippen übernehmen: Beim Schließen des Fensters oder Wechsel der Auswahl geht nichts verloren.
            .onChange(of: stichworte) { _, _ in uebernehmen() }
            .onAppear(perform: ladeStichworte)
            .onChange(of: satz.id) { _, _ in ladeStichworte() }
        Picker("mvs.feld.stichwortModus", selection: Binding(get: { satz.felder.stichwortModus ?? .hinzufuegen },
                                                            set: { satz.felder.stichwortModus = $0 })) {
            Text("mvs.modus.hinzufuegen").tag(MetadatenStichwortModus.hinzufuegen)
            Text("mvs.modus.ersetzen").tag(MetadatenStichwortModus.ersetzen)
        }
        TextField("mvs.feld.jahr", value: $satz.felder.jahr, format: .number.grouping(.never))
        TextField("mvs.feld.ort", text: ort(\.ort))
        TextField("mvs.feld.stadt", text: ort(\.stadt))
        TextField("mvs.feld.bundesland", text: ort(\.bundesland))
        TextField("mvs.feld.land", text: ort(\.land))
        TextField("mvs.feld.laenderCode", text: ort(\.laenderCode))
        TextField("mvs.feld.urheber", text: text($satz.felder.urheber))
        TextField("mvs.feld.copyright", text: text($satz.felder.copyright))
        Hinweistext("mvs.hinweis.persoenlich")
        Toggle("mvs.feld.filmAlsStichwort", isOn: $satz.felder.filmAlsStichwort)
        Toggle("mvs.feld.entwicklungInBeschreibung", isOn: $satz.felder.entwicklungInBeschreibung)
    }

    /// Leerer Text heißt „nicht ändern“ (`nil`).
    private func text(_ b: Binding<String?>) -> Binding<String> {
        Binding(get: { b.wrappedValue ?? "" }, set: { b.wrappedValue = $0.isEmpty ? nil : $0 })
    }

    private func ort(_ kp: WritableKeyPath<MetadatenOrtAngabe, String>) -> Binding<String> {
        Binding(get: { satz.felder.ort?[keyPath: kp] ?? "" },
                set: {
                    var o = satz.felder.ort ?? MetadatenOrtAngabe()
                    o[keyPath: kp] = $0
                    satz.felder.ort = o.istLeer ? nil : o
                })
    }

    private func ladeStichworte() {
        stichworte = (satz.felder.stichworte ?? []).joined(separator: ", ")
        geladenFuer = satz.id
    }

    private func uebernehmen() {
        guard geladenFuer == satz.id else { return }
        let liste = stichworte.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let neu: [String]? = liste.isEmpty ? nil : liste
        if satz.felder.stichworte != neu { satz.felder.stichworte = neu }
    }

    /// Auswahl eines Eintrags. Ein Verweis auf einen gelöschten Eintrag bleibt als „(gelöscht)“ sichtbar.
    @ViewBuilder private func verweis(_ titel: LocalizedStringKey, _ b: Binding<String?>, _ eintraege: [(String, String)]) -> some View {
        Picker(titel, selection: b) {
            Text("mvs.keine").tag(String?.none)
            ForEach(eintraege, id: \.0) { e in Text(verbatim: e.1).tag(Optional(e.0)) }
            if let id = b.wrappedValue, !eintraege.contains(where: { $0.0 == id }) {
                Text("mvs.geloescht").tag(Optional(id))
            }
        }
    }
}

/// Vorschau eines Imports mit Entscheidung je abweichendem Eintrag.
private struct ImportBlatt: View {
    @State var zustand: MetadatenVoreinstellungenView.ImportZustand
    let uebernehmen: ([String: MetadatenAustausch.Entscheidung]) -> Void
    let abbrechen: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("mvs.import.titel").font(.headline)
            Text("mvs.import.zusammenfassung \(zustand.vorschau.neu) \(zustand.vorschau.gleich) \(zustand.vorschau.abweichend)")
                .font(.callout).foregroundStyle(.secondary)
            List {
                ForEach(zustand.vorschau.zeilen.filter { $0.lage != .gleich }) { z in
                    HStack {
                        Text(verbatim: z.name).lineLimit(1)
                        Spacer()
                        if z.lage == .neu {
                            Text("mvs.import.neu").foregroundStyle(.secondary)
                        } else {
                            Picker("", selection: Binding(
                                get: { zustand.entscheidungen[z.id] ?? .behalten },
                                set: { zustand.entscheidungen[z.id] = $0 })) {
                                Text("mvs.import.behalten").tag(MetadatenAustausch.Entscheidung.behalten)
                                Text("mvs.import.alsKopie").tag(MetadatenAustausch.Entscheidung.alsKopie)
                            }
                            .labelsHidden().fixedSize()
                        }
                    }
                }
            }
            .frame(minHeight: 180)
            Hinweistext("mvs.import.hinweis")
            HStack {
                Spacer()
                Button("mvs.abbrechen", action: abbrechen).knopf().keyboardShortcut(.cancelAction)
                Button("mvs.import.knopf") { uebernehmen(zustand.entscheidungen) }
                    .knopf(true).keyboardShortcut(.defaultAction)
                    .disabled(zustand.vorschau.neu + zustand.vorschau.abweichend == 0)
            }
        }
        .padding(16).frame(width: 460)
    }
}
