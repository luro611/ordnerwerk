import SwiftUI
import AppKit

/// Baustein „Zeitplan“: Aufträge automatisch starten lassen (macOS startet sie über einen LaunchAgent).
struct ZeitplanView: View {
    @Environment(AuftragsSpeicher.self) private var speicher
    @State private var auswahl: Auftrag.ID?
    @State private var letzte: [UUID: LaufEintrag] = [:]
    @State private var laeuftJetzt: Set<UUID> = []
    @State private var erfolge: [LaufEintrag] = []

    var body: some View {
        HStack(spacing: 0) {
            liste.frame(width: 260)
            Divider()
            detail
        }
        .task { neuLaden() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in neuLaden() }
        .onChange(of: speicher.auftraege.map { $0.zeitplan.terminKennung }) { alt, neu in
            // Termine geändert: ab jetzt rechnen, damit die Änderung selbst keinen Nachhol-Lauf auslöst.
            for i in speicher.auftraege.indices where speicher.auftraege[i].zeitplan.aktiv && alt.indices.contains(i) && neu.indices.contains(i) && alt[i] != neu[i] {
                speicher.auftraege[i].zeitplan.aktivSeit = Date()
            }
        }
        .onChange(of: speicher.auftraege) { _, _ in if !speicher.ladefehler { ZeitplanAbgleich.starten(speicher.auftraege) } }
    }

    private func neuLaden() {
        var m: [UUID: LaufEintrag] = [:]
        for e in VerlaufSpeicher().lade() where m[e.auftragID] == nil { m[e.auftragID] = e }
        letzte = m
        erfolge = VerlaufSpeicher().lade().filter { $0.ergebnis == .ok }
        UeberfaelligStatus.shared.aktualisieren(auftraege: speicher.auftraege)
    }

    /// Text „überfällig“ mit dem Datum des letzten Erfolgs, oder `nil`.
    private func ueberfaellig(_ a: Auftrag) -> String? {
        let erfolg = Ueberfaellig.letzterErfolg(auftragID: a.id, eintraege: erfolge)
        guard Ueberfaellig.istUeberfaellig(plan: a.zeitplan, letzterErfolg: erfolg, jetzt: Date()) else { return nil }
        guard let erfolg else { return tr("ueb.zeile.keiner") }
        return tr("ueb.zeile \(erfolg.formatted(date: .abbreviated, time: .shortened))")
    }

    // MARK: Liste

    private var liste: some View {
        AuftragsListe(titel: "nav.zeitplan", auftraege: speicher.auftraege, auswahl: $auswahl,
                      symbol: { a in (a.zeitplan.aktiv ? "clock.fill" : "clock", a.zeitplan.aktiv) })
    }

    // MARK: Detail

    @ViewBuilder private var detail: some View {
        if let id = auswahl, let i = speicher.auftraege.firstIndex(where: { $0.id == id }) {
            @Bindable var s = speicher
            formular($s.auftraege[i])
        } else {
            Leerzustand(symbol: Baustein.zeitplan.symbol, lead: "zp.lead", accent: "zp.accent",
                        intro: speicher.auftraege.isEmpty ? "zp.keine" : "zp.intro") { EmptyView() }
        }
    }

    private func formular(_ a: Binding<Auftrag>) -> some View {
        let auftrag = a.wrappedValue
        let plan = a.zeitplan
        let vollstaendig = !auftrag.quelle.isEmpty && auftrag.hatZiel
        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                AuftragsKopf(symbol: auftrag.zeitplan.aktiv ? "clock.fill" : "clock", auftrag: auftrag)

                Abschnitt {
                    Toggle("zp.aktiv", isOn: Binding(
                        get: { plan.wrappedValue.aktiv },
                        set: { an in
                            plan.wrappedValue.aktiv = an
                            plan.wrappedValue.aktivSeit = an ? Date() : nil
                            if an { Mitteilungen.erlaubnisErfragen() }
                        }))
                        .toggleStyle(.switch)
                        .disabled(!vollstaendig || !plan.wrappedValue.gueltig)
                    Hinweistext("zp.nurkopie")
                    if !vollstaendig { Text("zp.unvollstaendig").font(.callout).foregroundStyle(Theme.warnung) }
                }

                Abschnitt(titel: "zp.art") {
                    Picker("zp.art", selection: plan.art) {
                        Text("zp.art.stuendlich").tag(Zeitplan.Art.stuendlich)
                        Text("zp.art.taeglich").tag(Zeitplan.Art.taeglich)
                        Text("zp.art.woechentlich").tag(Zeitplan.Art.woechentlich)
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 420)

                    if plan.wrappedValue.art == .woechentlich { wochentage(plan) }

                    HStack(spacing: 12) {
                        if plan.wrappedValue.art == .stuendlich {
                            Stepper(value: plan.minute, in: 0...59) { Text("zp.minute \(plan.wrappedValue.minute)") }
                        } else {
                            DatePicker("zp.uhrzeit", selection: uhrzeit(plan), displayedComponents: .hourAndMinute)
                                .frame(maxWidth: 240)
                        }
                    }

                    Picker("zp.mitteilung", selection: plan.mitteilung) {
                        Text("zp.mit.nie").tag(Zeitplan.Mitteilung.nie)
                        Text("zp.mit.fehler").tag(Zeitplan.Mitteilung.fehler)
                        Text("zp.mit.immer").tag(Zeitplan.Mitteilung.immer)
                    }
                    .frame(maxWidth: 420)

                    Toggle("zp.nachholen", isOn: plan.nachholen).toggleStyle(.switch)
                    Hinweistext("zp.nachholen.hint")
                    Toggle("zp.ueberfaellig", isOn: plan.warnenUeberfaellig).toggleStyle(.switch)
                    Hinweistext("zp.ueberfaellig.hint")
                }
                .disabled(!vollstaendig)

                Abschnitt {
                    if let n = plan.wrappedValue.naechsterStart(nach: Date()) {
                        Label { Text("zp.naechster \(n.formatted(date: .abbreviated, time: .shortened))") } icon: { Image(systemName: "calendar.badge.clock").foregroundStyle(Theme.accent) }
                    }
                    if let u = ueberfaellig(auftrag) {
                        Label { Text(u) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.warnung) }
                            .foregroundStyle(Theme.warnung)
                    }
                    if let e = letzte[auftrag.id] {
                        Label { Text("zp.letzter \(e.start.formatted(date: .abbreviated, time: .shortened)) \(ergebnis(e.ergebnis))") }
                            icon: { Image(systemName: "list.bullet.rectangle").foregroundStyle(.secondary) }
                            .foregroundStyle(.secondary)
                    }
                    if plan.wrappedValue.naechsterStart(nach: Date()) == nil && letzte[auftrag.id] == nil {
                        Text("zp.nichts").foregroundStyle(.secondary)
                    }
                }

                HStack {
                    Button("zp.jetzt") { jetzt(auftrag.id) }.knopf(true)
                        .disabled(!vollstaendig || laeuftJetzt.contains(auftrag.id))
                    if laeuftJetzt.contains(auftrag.id) { ProgressView().controlSize(.small) }
                }
                Hinweistext("zp.hinweis").frame(maxWidth: 620, alignment: .leading)
            }
            .padding(24).frame(maxWidth: 760, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func wochentage(_ plan: Binding<Zeitplan>) -> some View {
        HStack(spacing: 6) {
            ForEach(1...7, id: \.self) { tag in
                Toggle(isOn: Binding(
                    get: { plan.wrappedValue.wochentage.contains(tag) },
                    set: { if $0 { plan.wrappedValue.wochentage.insert(tag) } else { plan.wrappedValue.wochentage.remove(tag) } })) {
                    Text(verbatim: Calendar.current.shortStandaloneWeekdaySymbols[tag % 7])
                }
                .toggleStyle(.button)
            }
        }
    }

    private func uhrzeit(_ plan: Binding<Zeitplan>) -> Binding<Date> {
        Binding(
            get: { Calendar.current.date(bySettingHour: plan.wrappedValue.stunde, minute: plan.wrappedValue.minute, second: 0, of: Date()) ?? Date() },
            set: {
                let c = Calendar.current.dateComponents([.hour, .minute], from: $0)
                plan.wrappedValue.stunde = c.hour ?? 3
                plan.wrappedValue.minute = c.minute ?? 0
            })
    }

    private func ergebnis(_ e: LaufEintrag.Ergebnis) -> String {
        switch e {
        case .ok: tr("vl.erg.ok")
        case .fehler: tr("vl.erg.fehler")
        case .abgebrochen: tr("vl.erg.abgebrochen")
        case .zielFehlt: tr("vl.erg.zielfehlt")
        case .uebersprungen: tr("vl.erg.uebersprungen")
        }
    }

    /// „Jetzt ausführen“: derselbe fensterlose Lauf wie beim Zeitplan, als eigener Prozess.
    private func jetzt(_ id: UUID) {
        guard let exe = Bundle.main.executablePath else { return }
        laeuftJetzt.insert(id)
        Task.detached {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: exe)
            p.arguments = ["--auftrag", id.uuidString, "--hand"]
            try? p.run()
            p.waitUntilExit()
            await MainActor.run { laeuftJetzt.remove(id); neuLaden() }
        }
    }
}

/// Hält die LaunchAgents im Takt mit den Aufträgen (beim Start der App und bei jeder Änderung).
enum ZeitplanAbgleich {
    static func starten(_ auftraege: [Auftrag]) {
        // Aus der „App Translocation“ (unnotarisierte App direkt aus Downloads gestartet) verschwindet der Pfad wieder:
        // dann keinen Agent auf diesen Pfad schreiben.
        guard let exe = Bundle.main.executablePath, !exe.contains("/AppTranslocation/") else { return }
        let log = AppOrdner.basis.appendingPathComponent("zeitplan-launchd.log").path
        Task.detached(priority: .utility) {
            LaunchAgents.abgleichen(auftraege: auftraege, programm: exe, fehlerLog: log)
        }
    }
}
