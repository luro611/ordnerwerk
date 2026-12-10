import SwiftUI
import AppKit

/// Baustein „Zeitplan“: Aufträge automatisch starten lassen (macOS startet sie über einen LaunchAgent).
struct ZeitplanView: View {
    @Environment(AuftragsSpeicher.self) private var speicher
    @State private var auswahl: Auftrag.ID?
    @State private var letzte: [UUID: LaufEintrag] = [:]
    @State private var laeuftJetzt: Set<UUID> = []

    var body: some View {
        HStack(spacing: 0) {
            liste.frame(width: 260)
            Divider()
            detail
        }
        .task { neuLaden() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in neuLaden() }
        .onChange(of: speicher.auftraege) { _, _ in if !speicher.ladefehler { ZeitplanAbgleich.starten(speicher.auftraege) } }
    }

    private func neuLaden() {
        var m: [UUID: LaufEintrag] = [:]
        for e in VerlaufSpeicher().lade() where m[e.auftragID] == nil { m[e.auftragID] = e }
        letzte = m
    }

    // MARK: Liste

    private var liste: some View {
        VStack(alignment: .leading, spacing: 0) {
            Eyebrow("nav.zeitplan").padding(16)
            Divider()
            List(selection: $auswahl) {
                ForEach(speicher.auftraege) { a in
                    HStack(spacing: 8) {
                        Image(systemName: a.zeitplan.aktiv ? "clock.fill" : "clock")
                            .foregroundStyle(a.zeitplan.aktiv ? Theme.accent : Theme.muted)
                        Text(verbatim: a.name.isEmpty ? tr("job.untitled") : a.name).lineLimit(1)
                    }
                    .tag(a.id)
                }
            }
            .listStyle(.inset)
        }
    }

    // MARK: Detail

    @ViewBuilder private var detail: some View {
        if let id = auswahl, let i = speicher.auftraege.firstIndex(where: { $0.id == id }) {
            @Bindable var s = speicher
            formular($s.auftraege[i])
        } else {
            VStack(alignment: .leading, spacing: 12) {
                Eyebrow("nav.zeitplan")
                AkzentTitel(lead: "zp.lead", accent: "zp.accent", size: 34)
                Text(speicher.auftraege.isEmpty ? "zp.keine" : "zp.intro").font(.system(size: 13)).foregroundStyle(Theme.muted)
                    .frame(maxWidth: 620, alignment: .leading)
                Spacer()
            }
            .padding(28).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func formular(_ a: Binding<Auftrag>) -> some View {
        let auftrag = a.wrappedValue
        let plan = a.zeitplan
        let vollstaendig = !auftrag.quelle.isEmpty && !auftrag.ziel.isEmpty
        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Eyebrow("nav.zeitplan")
                Text(verbatim: auftrag.name.isEmpty ? tr("job.untitled") : auftrag.name).font(.title.weight(.semibold))
                Text("zp.nurkopie").font(.system(size: 12)).foregroundStyle(Theme.muted)

                Toggle("zp.aktiv", isOn: Binding(
                    get: { plan.wrappedValue.aktiv },
                    set: { an in
                        plan.wrappedValue.aktiv = an
                        if an { Mitteilungen.erlaubnisErfragen() }
                    }))
                    .disabled(!vollstaendig || !plan.wrappedValue.gueltig)
                if !vollstaendig { Text("zp.unvollstaendig").font(.system(size: 12)).foregroundStyle(Theme.warnung) }

                Group {
                    Picker("zp.art", selection: plan.art) {
                        Text("zp.art.stuendlich").tag(Zeitplan.Art.stuendlich)
                        Text("zp.art.taeglich").tag(Zeitplan.Art.taeglich)
                        Text("zp.art.woechentlich").tag(Zeitplan.Art.woechentlich)
                    }
                    .pickerStyle(.segmented).frame(maxWidth: 420)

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
                }
                .disabled(!vollstaendig)

                if let n = plan.wrappedValue.naechsterStart(nach: Date()) {
                    Label { Text("zp.naechster \(n.formatted(date: .abbreviated, time: .shortened))") } icon: { Image(systemName: "calendar.badge.clock") }
                        .font(.system(size: 12)).foregroundStyle(Theme.ink)
                }
                if let e = letzte[auftrag.id] {
                    Label { Text("zp.letzter \(e.start.formatted(date: .abbreviated, time: .shortened)) \(ergebnis(e.ergebnis))") }
                        icon: { Image(systemName: "list.bullet.rectangle") }
                        .font(.system(size: 12)).foregroundStyle(Theme.muted)
                }

                HStack {
                    Button("zp.jetzt") { jetzt(auftrag.id) }.knopf(true)
                        .disabled(!vollstaendig || laeuftJetzt.contains(auftrag.id))
                    if laeuftJetzt.contains(auftrag.id) { ProgressView().controlSize(.small) }
                }
                Text("zp.hinweis").font(.system(size: 11)).foregroundStyle(Theme.muted).frame(maxWidth: 620, alignment: .leading)
            }
            .padding(28).frame(maxWidth: .infinity, alignment: .leading)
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
