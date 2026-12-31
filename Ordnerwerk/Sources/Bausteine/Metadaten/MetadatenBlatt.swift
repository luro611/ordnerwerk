import SwiftUI

/// Das Blatt „Metadaten bearbeiten“ (Entwurf Abschnitt 7): Formular mit drei Zuständen je Feld, danach die Vorschau.
/// Das Schreiben beginnt erst nach der Bestätigung (`MetadatenSchreibPhasen`) und nur, wenn `MetadatenSchalter` es erlaubt.
struct MetadatenBlatt: View {
    @State var steuerung: MetadatenBlattSteuerung
    @State private var vorrat = MetadatenVoreinstellungenSteuerung.gemeinsam
    @State private var satz: String?
    @State private var ansicht = Ansicht.felder
    @State private var satzName = ""
    @State private var satzNameFragen = false
    /// Nach „Schreiben …“: Bestätigung, Fortschritt, Bericht (Block 5f). Ersetzt die Vorschau im Blatt.
    @State private var schreib: MetadatenSchreibSteuerung?
    let schliessen: () -> Void

    private enum Ansicht: Hashable { case felder, tabelle }

    var body: some View {
        Group {
            if let schreib {
                MetadatenSchreibPhasen(steuerung: schreib, zurueck: { self.schreib = nil }, fertig: { schliessen() })
                    .interactiveDismissDisabled(schreib.phase == .laeuft || schreib.rueck == .laeuft)
            } else { blattInhalt }
        }
        .frame(minWidth: 620, idealWidth: 780, minHeight: 520, idealHeight: 640)
    }

    private var blattInhalt: some View {
        VStack(spacing: 0) {
            kopf
            Divider()
            switch steuerung.schritt {
            case .eingabe:
                if ansicht == .felder { formular } else { MetadatenTabellenAnsicht(steuerung: steuerung) }
            case .liest: ProgressView("mbl.liest").frame(maxWidth: .infinity, maxHeight: .infinity)
            case .vorschau: if let p = steuerung.plan { MetadatenVorschauListe(plan: p) }
            }
            Divider()
            fuss
        }
    }

    // MARK: Kopf und Fuß

    private var kopf: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("mbl.titel").font(.headline)
            if let p = steuerung.plan, steuerung.schritt == .vorschau {
                Text("mbl.kopf.vorschau \(p.gesamt) \(p.zuAendern) \(p.uebersprungen) \(p.unveraendert)")
            } else {
                Text("mbl.kopf.eingabe \(steuerung.urls.count) \(steuerung.eingabe.feldAnzahl)")
            }
            if steuerung.zuViele { Text("mbl.zuViele \(MetadatenPlan.obergrenze)").foregroundStyle(.red) }
            if steuerung.schritt == .eingabe {
                Picker("mbl.ansicht", selection: $ansicht) {
                    Text("mbl.ansicht.felder").tag(Ansicht.felder)
                    Text("mbl.ansicht.tabelle").tag(Ansicht.tabelle)
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize().frame(maxWidth: .infinity)
            }
        }
        .font(.callout).foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading).padding(12)
    }

    private var fuss: some View {
        HStack {
            if let f = steuerung.lesefehler { Text(verbatim: f).font(.caption).foregroundStyle(.red) }
            // Fehler in der gerade nicht sichtbaren Ansicht: sonst bliebe „Vorschau“ ohne sichtbaren Grund gesperrt.
            if steuerung.schritt == .eingabe && steuerung.fehler.contains(where: { istTabellenFehler($0) != (ansicht == .tabelle) }) {
                Text(ansicht == .tabelle ? "mbl.fehler.inFeldern" : "mbl.fehler.inTabelle").font(.caption).foregroundStyle(.red)
            }
            Spacer()
            Button("mbl.abbrechen") { steuerung.abbrechen(); schliessen() }.knopf().keyboardShortcut(.cancelAction)
            switch steuerung.schritt {
            case .eingabe, .liest:
                Button("mbl.vorschau") { steuerung.vorschauBerechnen() }
                    .knopf(true).keyboardShortcut(.defaultAction).disabled(!steuerung.vorschauMoeglich || steuerung.zuViele)
            case .vorschau:
                Button("mbl.zurueck") { steuerung.zurueck() }.knopf()
                // Erst nach der Vorschau, nie vorher: das Bestätigungsblatt (Entwurf 11 Nr. 2) kommt mit dem Plan dieser Vorschau.
                Button("mbl.schreiben") { if let p = steuerung.plan { schreib = MetadatenSchreibSteuerung(plan: p) } }
                    .knopf().disabled((steuerung.plan?.zuAendern ?? 0) == 0)
            }
        }
        .padding(12)
    }

    // MARK: Formular

    private var formular: some View {
        Form {
            Section("mbl.abschnitt.satz") {
                Picker("mbl.satz", selection: $satz) {
                    Text("mbl.satz.keiner").tag(String?.none)
                    ForEach(vorrat.daten.saetze) { s in Text(verbatim: s.name).tag(Optional(s.id)) }
                }
                .onChange(of: satz) { _, id in
                    if let id, let s = vorrat.daten.saetze.first(where: { $0.id == id }) {
                        steuerung.satzUebernehmen(s, vorrat: vorrat.daten)
                    }
                }
                if !steuerung.satzHinweis.isEmpty { Hinweistext("mbl.satz.fehlend") }
                Hinweistext("mbl.satz.hinweis")
                Button("mbl.satz.sichern") { satzName = ""; satzNameFragen = true }
                    .disabled(!steuerung.eingabe.hatSatzInhalt || !steuerung.fehler.isEmpty)
                satzErgebnis
            }
            Section("mbl.abschnitt.aufnahme") {
                EintragZeile("mbl.feld.kamera", aktion: $steuerung.eingabe.kamera, liste: vorrat.daten.kameras)
                EintragZeile("mbl.feld.objektiv", aktion: $steuerung.eingabe.objektiv, liste: vorrat.daten.objektive)
                ZahlZeile("mbl.feld.brennweite", aktion: $steuerung.eingabe.brennweite, standard: 50, fehler: fehler("brennweite"))
                ZahlZeile("mbl.feld.blende", aktion: $steuerung.eingabe.blende, standard: 8, fehler: fehler("blende"))
                EintragZeile("mbl.feld.film", aktion: $steuerung.eingabe.film, liste: vorrat.daten.filme)
                EintragZeile("mbl.feld.entwicklung", aktion: $steuerung.eingabe.entwicklung, liste: vorrat.daten.entwicklungen)
                DatumZeile(aktion: $steuerung.eingabe.datum, fehler: fehler("datum"))
            }
            Section("mbl.abschnitt.inhalt") {
                TextZeile("mbl.feld.titel", aktion: $steuerung.eingabe.titel)
                TextZeile("mbl.feld.beschreibung", aktion: $steuerung.eingabe.beschreibung)
                StichwortZeile(aktion: $steuerung.eingabe.stichworte, modus: $steuerung.eingabe.stichwortModus)
                TextZeile("mbl.feld.urheber", aktion: $steuerung.eingabe.urheber)
                TextZeile("mbl.feld.copyright", aktion: $steuerung.eingabe.copyright)
            }
            Section("mbl.abschnitt.ort") {
                TextZeile("mbl.feld.ort", aktion: $steuerung.eingabe.ort)
                TextZeile("mbl.feld.stadt", aktion: $steuerung.eingabe.stadt)
                TextZeile("mbl.feld.bundesland", aktion: $steuerung.eingabe.bundesland)
                TextZeile("mbl.feld.land", aktion: $steuerung.eingabe.land)
                TextZeile("mbl.feld.laenderCode", aktion: $steuerung.eingabe.laenderCode, fehler: fehler("laenderCode"), kurz: true)
            }
            Section("mbl.abschnitt.optionen") {
                Toggle("mbl.opt.filmStichwort", isOn: $steuerung.eingabe.filmAlsStichwort)
                Toggle("mbl.opt.jahrStichwort", isOn: $steuerung.eingabe.jahrAlsStichwort)
                Toggle("mbl.opt.entwicklungBeschreibung", isOn: $steuerung.eingabe.entwicklungInBeschreibung)
                Toggle("mbl.opt.nurBegleitdatei", isOn: $steuerung.eingabe.optionen.nurBegleitdatei)
                Toggle("mbl.opt.nurXMP", isOn: $steuerung.eingabe.optionen.nurXMP)
                Toggle("mbl.opt.iimAuslassen", isOn: $steuerung.eingabe.optionen.iimZuLangAuslassen)
                Toggle("mbl.opt.iimUmkodieren", isOn: $steuerung.eingabe.optionen.iimAltUmkodieren)
                Hinweistext("mbl.opt.hinweis")
            }
        }
        .formStyle(.grouped)
        .alert("mbl.satz.name", isPresented: $satzNameFragen) {
            TextField("mbl.satz.name", text: $satzName)
            Button("mbl.satz.sichernOK") { steuerung.satzSichern(name: satzName, in: vorrat) }
            Button("mbl.abbrechen", role: .cancel) {}
        }
    }

    @ViewBuilder private var satzErgebnis: some View {
        switch steuerung.satzGesichert {
        case .ja(let name, let luecken):
            Text("mbl.satz.gesichert \(name)").font(.callout).foregroundStyle(.secondary)
            let fehlend = luecken.filter { $0 != .objektivBrennweite }
            if !fehlend.isEmpty {
                Text("mbl.satz.luecken \(fehlend.map(Self.text).joined(separator: ", "))").font(.caption).foregroundStyle(.orange)
            }
            if luecken.contains(.objektivBrennweite) {
                Text("mbl.satz.objektivBrennweite").font(.caption).foregroundStyle(.orange)
            }
        case .nein: Text("mbl.satz.nichtGesichert").font(.callout).foregroundStyle(.red)
        case nil: EmptyView()
        }
    }

    private static func text(_ l: MetadatenSatzLuecke) -> String {
        switch l {
        case .leeren: String(localized: "mbl.luecke.leeren")
        case .brennweite: String(localized: "mbl.feld.brennweite")
        case .blende: String(localized: "mbl.feld.blende")
        case .monatTag: String(localized: "mbl.luecke.monatTag")
        case .entfernen: String(localized: "mbl.luecke.entfernen")
        case .tabelle: String(localized: "mbl.luecke.tabelle")
        case .titelmuster: String(localized: "mbl.titelmuster")
        case .objektivBrennweite: String(localized: "mbl.satz.objektivBrennweite")
        }
    }

    private func istTabellenFehler(_ f: MetadatenEingabeFehler) -> Bool { f.datei != nil || f.feld == "titelmuster" }

    private func fehler(_ feld: String) -> LocalizedStringKey? {
        steuerung.fehler.first(where: { $0.feld == feld && $0.datei == nil }).map { metadatenFehlerText($0.grund) }
    }
}

func metadatenFehlerText(_ g: MetadatenEingabeFehler.Grund) -> LocalizedStringKey {
    switch g {
    case .ausserhalb(let von, let bis): "mbl.fehler.bereich \(von.formatted(.number.grouping(.never))) \(bis.formatted(.number.grouping(.never)))"
    case .ungueltigesDatum: "mbl.fehler.datum"
    case .laenderCode: "mbl.fehler.laenderCode"
    case .leer: "mbl.fehler.leer"
    case .keineZahl: "mbl.fehler.keineZahl"
    case .muster: "mbl.fehler.muster \(MetadatenTitelmuster.startBereich.upperBound) \(MetadatenTitelmuster.stellenBereich.upperBound)"
    }
}

// MARK: Zeilen

/// Die drei Zustände eines Felds als Menü: nicht ändern, setzen, leeren.
private enum Modus: Hashable { case nicht, setzen, leeren }

private func modus<T>(_ a: MetadatenAktion<T>) -> Modus {
    switch a { case .nichtAendern: .nicht; case .setzen: .setzen; case .leeren: .leeren }
}

private struct ModusMenue<T: Sendable & Equatable>: View {
    @Binding var aktion: MetadatenAktion<T>
    let standard: T
    var body: some View {
        Picker("", selection: Binding(get: { modus(aktion) }, set: { m in
            switch m {
            case .nicht: aktion = .nichtAendern
            case .setzen: if case .setzen = aktion {} else { aktion = .setzen(standard) }
            case .leeren: aktion = .leeren
            }
        })) {
            Text("mbl.modus.nicht").tag(Modus.nicht)
            Text("mbl.modus.setzen").tag(Modus.setzen)
            Text("mbl.modus.leeren").tag(Modus.leeren)
        }
        .labelsHidden().fixedSize()
    }
}

private struct TextZeile: View {
    let titel: LocalizedStringKey
    @Binding var aktion: MetadatenAktion<String>
    var fehler: LocalizedStringKey?
    var kurz = false
    init(_ titel: LocalizedStringKey, aktion: Binding<MetadatenAktion<String>>, fehler: LocalizedStringKey? = nil, kurz: Bool = false) {
        self.titel = titel; _aktion = aktion; self.fehler = fehler; self.kurz = kurz
    }
    var body: some View {
        LabeledContent(titel) {
            VStack(alignment: .trailing, spacing: 2) {
                HStack {
                    ModusMenue(aktion: $aktion, standard: "")
                    if case .setzen(let t) = aktion {
                        TextField("", text: Binding(get: { t }, set: { aktion = .setzen($0) }))
                            .textFieldStyle(.roundedBorder).frame(maxWidth: kurz ? 70 : .infinity)
                    } else if case .leeren = aktion {
                        Text("mbl.wirdGeleert").foregroundStyle(.secondary)
                    }
                }
                if let fehler { Text(fehler).font(.caption).foregroundStyle(.red) }
            }
        }
    }
}

private struct ZahlZeile: View {
    let titel: LocalizedStringKey
    @Binding var aktion: MetadatenAktion<Double>
    let standard: Double
    var fehler: LocalizedStringKey?
    init(_ titel: LocalizedStringKey, aktion: Binding<MetadatenAktion<Double>>, standard: Double, fehler: LocalizedStringKey?) {
        self.titel = titel; _aktion = aktion; self.standard = standard; self.fehler = fehler
    }
    var body: some View {
        LabeledContent(titel) {
            VStack(alignment: .trailing, spacing: 2) {
                HStack {
                    ModusMenue(aktion: $aktion, standard: standard)
                    if case .setzen(let z) = aktion {
                        TextField("", value: Binding(get: { z }, set: { aktion = .setzen($0) }), format: .number)
                            .textFieldStyle(.roundedBorder).frame(width: 90).multilineTextAlignment(.trailing)
                    } else if case .leeren = aktion {
                        Text("mbl.wirdGeleert").foregroundStyle(.secondary)
                    }
                }
                if let fehler { Text(fehler).font(.caption).foregroundStyle(.red) }
            }
        }
    }
}

private struct DatumZeile: View {
    @Binding var aktion: MetadatenAktion<MetadatenDatumAngabe>
    var fehler: LocalizedStringKey?
    var body: some View {
        LabeledContent("mbl.feld.datum") {
            VStack(alignment: .trailing, spacing: 2) {
                HStack {
                    ModusMenue(aktion: $aktion, standard: MetadatenDatumAngabe(jahr: Calendar.current.component(.year, from: Date())))
                    if case .setzen(let d) = aktion {
                        TextField("mbl.jahr", value: Binding(get: { d.jahr }, set: { var n = d; n.jahr = $0; aktion = .setzen(n) }),
                                  format: .number.grouping(.never)).frame(width: 70).textFieldStyle(.roundedBorder)
                        TextField("mbl.monat", value: Binding(get: { d.monat }, set: { var n = d; n.monat = $0; if $0 == nil { n.tag = nil }; aktion = .setzen(n) }),
                                  format: .number).frame(width: 50).textFieldStyle(.roundedBorder)
                        TextField("mbl.tag", value: Binding(get: { d.tag }, set: { var n = d; n.tag = $0; aktion = .setzen(n) }),
                                  format: .number).frame(width: 50).textFieldStyle(.roundedBorder)
                    } else if case .leeren = aktion {
                        Text("mbl.wirdGeleert").foregroundStyle(.secondary)
                    }
                }
                if case .setzen(let d) = aktion, d.monat == nil { Hinweistext("mbl.datum.nurJahr") }
                if let fehler { Text(fehler).font(.caption).foregroundStyle(.red) }
            }
        }
    }
}

private struct StichwortZeile: View {
    @Binding var aktion: MetadatenAktion<[String]>
    @Binding var modus: MetadatenListenModus
    @State private var text = ""
    @FocusState private var fokus: Bool
    var body: some View {
        LabeledContent("mbl.feld.stichworte") {
            VStack(alignment: .trailing, spacing: 4) {
                HStack {
                    ModusMenue(aktion: $aktion, standard: [])
                    if case .setzen = aktion {
                        TextField("mbl.stichworte.platzhalter", text: $text)
                            .textFieldStyle(.roundedBorder).focused($fokus)
                            .onChange(of: text) { _, t in übernehmen(t) }
                    } else if case .leeren = aktion {
                        Text("mbl.wirdGeleert").foregroundStyle(.secondary)
                    }
                }
                if case .setzen = aktion {
                    Picker("", selection: $modus) {
                        Text("mbl.modus.hinzufuegen").tag(MetadatenListenModus.hinzufuegen)
                        Text("mbl.modus.entfernen").tag(MetadatenListenModus.entfernen)
                        Text("mbl.modus.ersetzen").tag(MetadatenListenModus.ersetzen)
                    }.pickerStyle(.segmented).labelsHidden()
                }
            }
        }
        .onAppear { if case .setzen(let l) = aktion { text = l.joined(separator: ", ") } }
        // Kommt die Liste von außen (Satz übernommen, Menü wieder auf „Setzen“), zeigt das Feld sie auch; Tippen bleibt unberührt.
        .onChange(of: aktion) { _, neu in
            if case .setzen(let l) = neu, l != Self.liste(text) { text = l.joined(separator: ", ") }
        }
    }
    private func übernehmen(_ t: String) {
        guard case .setzen = aktion else { return }
        aktion = .setzen(Self.liste(t))
    }
    static func liste(_ t: String) -> [String] {
        t.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}

private struct EintragZeile<E: MetadatenEintrag>: View {
    let titel: LocalizedStringKey
    @Binding var aktion: MetadatenAktion<E>
    let liste: [E]
    init(_ titel: LocalizedStringKey, aktion: Binding<MetadatenAktion<E>>, liste: [E]) {
        self.titel = titel; _aktion = aktion; self.liste = liste
    }
    private enum Wahl: Hashable { case nicht, leeren, eintrag(String) }
    var body: some View {
        Picker(titel, selection: Binding<Wahl>(get: {
            switch aktion { case .nichtAendern: .nicht; case .leeren: .leeren; case .setzen(let e): .eintrag(e.id) }
        }, set: { w in
            switch w {
            case .nicht: aktion = .nichtAendern
            case .leeren: aktion = .leeren
            case .eintrag(let id): if let e = liste.first(where: { $0.id == id }) { aktion = .setzen(e) }
            }
        })) {
            Text("mbl.modus.nicht").tag(Wahl.nicht)
            if !liste.isEmpty { Divider() }
            ForEach(liste) { e in Text(verbatim: e.name).tag(Wahl.eintrag(e.id)) }
            Divider()
            Text("mbl.modus.leeren").tag(Wahl.leeren)
        }
    }
}

// MARK: Vorschau

struct MetadatenVorschauListe: View {
    let plan: MetadatenPlan
    @State private var nurGeaenderte = true

    private var dateien: [MetadatenPlanDatei] {
        nurGeaenderte ? plan.dateien.filter { $0.wirdGeaendert || $0.uebersprungen != nil } : plan.dateien
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("mbl.vorschau.summe \(plan.aenderungenAnzahl) \(plan.zuAendern)")
                Spacer()
                if plan.zusatzPlatz > 0 {
                    Text("mbl.vorschau.platz \(ByteCountFormatter.string(fromByteCount: plan.zusatzPlatz, countStyle: .file))")
                }
                if plan.hatNetz { Label("mbl.vorschau.netz", systemImage: "network") }
                Toggle("mbl.vorschau.nurGeaenderte", isOn: $nurGeaenderte).toggleStyle(.checkbox)
            }
            .font(.callout).foregroundStyle(.secondary).padding(.horizontal, 12).padding(.vertical, 8)
            if plan.hatBegleitdateien {
                Label("mbl.vorschau.fotosBegleit", systemImage: "info.circle")
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.bottom, 8)
            }
            Divider()
            List(dateien) { d in
                DisclosureGroup {
                    if let g = d.uebersprungen {
                        Text(verbatim: MetadatenUebersprungenTexte.text(g)).foregroundStyle(.orange)
                    }
                    ForEach(d.warnungen, id: \.self) { w in Label(warnText(w), systemImage: "exclamationmark.triangle").foregroundStyle(.orange).font(.caption) }
                    ForEach(d.aenderungen) { a in AenderungZeile(a: a) }
                    if d.unveraendert { Text("mbl.vorschau.nichtsZuTun").foregroundStyle(.secondary) }
                } label: {
                    HStack {
                        Text(verbatim: (d.pfad as NSString).lastPathComponent).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        if d.uebersprungen != nil { Text("mbl.vorschau.uebersprungen").foregroundStyle(.orange) }
                        else if case .begleitdatei? = d.ziel { Text("mbl.vorschau.begleitdatei").foregroundStyle(.secondary) }
                        else if d.unveraendert { Text("mbl.vorschau.unveraendert").foregroundStyle(.secondary) }
                    }
                }
            }
        }
    }
}

func warnText(_ w: MetadatenWarnung) -> LocalizedStringKey {
    switch w {
    case .iimGekuerzt(let von, let auf): "mbl.warn.gekuerzt \(von) \(auf)"
    case .iimAusgelassen: "mbl.warn.ausgelassen"
    case .nurJahr: "mbl.warn.nurJahr"
    case .exifNichtASCII: "mbl.warn.exifASCII"
    case .zeilenumbruchErsetzt: "mbl.warn.umbruch"
    case .angeglichen: "mbl.warn.angeglichen"
    case .begleitdateiVorhanden: "mbl.warn.begleitVorhanden"
    case .iimUmkodieren: "mbl.warn.umkodieren"
    }
}

private struct AenderungZeile: View {
    let a: MetadatenAenderung
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(verbatim: a.tag).font(.caption.monospaced()).foregroundStyle(.secondary).frame(width: 220, alignment: .leading)
                Text(verbatim: a.alt.map { gekuerzt($0) } ?? "–").foregroundStyle(.secondary).lineLimit(2)
                Image(systemName: "arrow.right").foregroundStyle(.secondary)
                Text(verbatim: a.neu.map { gekuerzt($0) } ?? String(localized: "mbl.geleert")).lineLimit(2)
                    .strikethrough(a.ausgelassen)
            }
            ForEach(a.warnungen, id: \.self) { w in
                Label(warnText(w), systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
            }
        }
    }
    private func gekuerzt(_ s: String) -> String { s.count > 200 ? String(s.prefix(200)) + "…" : s }
}
