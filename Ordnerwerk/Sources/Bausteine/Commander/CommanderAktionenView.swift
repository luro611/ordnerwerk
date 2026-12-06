import SwiftUI
import AppKit

/// Blätter und Karten der Aktionen (Schritt 3: Kopieren): Bestätigung mit Plan-Zusammenfassung, Fortschritt, Bericht.

// MARK: Bestätigung

struct CommanderAnfrageBlatt: View {
    let steuerung: CommanderSteuerung
    @Bindable var anfrage: CommanderAnfrage
    @State private var wiederholungsFalle: Any?
    @FocusState private var namensFokus: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Eyebrow("nav.commander")
            if anfrage.aktion == .papierkorb { AkzentTitel(lead: "cmd.trash.lead", accent: "cmd.trash.accent", size: 26) }
            else if anfrage.aktion == .umbenennen { AkzentTitel(lead: "cmd.ren.lead", accent: "cmd.ren.accent", size: 26) }
            else if anfrage.aktion == .ordnerAnlegen { AkzentTitel(lead: "cmd.mkd.lead", accent: "cmd.mkd.accent", size: 26) }
            else if anfrage.aktion == .verschieben { AkzentTitel(lead: "cmd.mov.lead", accent: "cmd.mov.accent", size: 26) }
            else { AkzentTitel(lead: "cmd.act.lead", accent: "cmd.act.accent", size: 26) }
            if anfrage.nimmtName { namensfeld } else { quellen }
            if anfrage.aktion != .papierkorb && !anfrage.nimmtName { zielfeld }
            zusammenfassung
            if let plan = anfrage.plan {
                hinweise(plan)
                if !plan.konflikte.isEmpty { konflikte(plan) }
                if plan.hinweise.contains(where: { if case .iCloud = $0 { true } else { false } }) {
                    Toggle("cmd.act.icloudladen", isOn: $anfrage.iCloudLaden)
                        .toggleStyle(.checkbox).font(AppFont.text(12))
                        .onChange(of: anfrage.iCloudLaden) { _, _ in steuerung.planNeu() }
                }
            }
            if let f = anfrage.fehlertext { Text(f).font(AppFont.text(12)).foregroundStyle(Theme.accentStrong) }
            knoepfe
        }
        .padding(24).frame(width: 600)
        .background(Theme.bg)
        .onExitCommand { steuerung.anfrageVerwerfen() }
        .confirmationDialog(Text("cmd.act.ersetzen.titel"), isPresented: Binding(get: { anfrage.alleErsetzenFrage },
                                                                                  set: { if !$0 { steuerung.alleErsetzenAbbrechen() } }),
                            titleVisibility: .visible) {
            Button("cmd.act.ersetzen.ja", role: .destructive) { steuerung.alleErsetzenBestaetigen() }
            Button("run.cancel", role: .cancel) { steuerung.alleErsetzenAbbrechen() }
        } message: {
            Text("cmd.act.ersetzen.frage \(anfrage.plan?.ersetzbareKonflikte ?? 0)")
        }
        .onAppear { sperreWiederholung() }
        .onDisappear { if let f = wiederholungsFalle { NSEvent.removeMonitor(f); wiederholungsFalle = nil } }
    }

    /// Gehaltene Tasten (Wiederholung) bestätigen nie (10.9): Enter und Leertaste mit `isRepeat` werden verschluckt.
    private func sperreWiederholung() {
        wiederholungsFalle = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            CommanderTasten.blattVerschluckt(keyCode: e.keyCode, wiederholung: e.isARepeat) ? nil : e
        }
    }

    private var quellen: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("cmd.act.von").font(AppFont.label(11, weight: .semibold)).textCase(.uppercase).tracking(0.8).foregroundStyle(Theme.muted)
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(anfrage.namen.enumerated()), id: \.offset) { _, n in
                        Text(verbatim: n).font(AppFont.mono(12)).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.middle)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 84)
            .padding(8).background(RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: Theme.radius).stroke(Theme.line, lineWidth: 1))
        }
    }

    /// Umbenennen (F2) und Ordner anlegen (F7): ein Namensfeld. Die Vorschau prüft bei jeder Eingabe (ungültig, belegt, geschützt).
    private var namensfeld: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(anfrage.aktion == .umbenennen ? "cmd.ren.name" : "cmd.mkd.name")
                .font(AppFont.label(11, weight: .semibold)).textCase(.uppercase).tracking(0.8).foregroundStyle(Theme.muted)
            TextField(anfrage.aktion == .umbenennen ? "cmd.ren.prompt" : "cmd.mkd.prompt", text: $anfrage.neuerName)
                .luroFeld().font(AppFont.mono(13)).focused($namensFokus)
                .onSubmit { if anfrage.kannStarten { steuerung.bestaetigen() } }
                .onChange(of: anfrage.neuerName) { _, _ in steuerung.planNeu() }
                .onAppear { namensFokus = true }
        }
    }

    private var zielfeld: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("cmd.act.nach").font(AppFont.label(11, weight: .semibold)).textCase(.uppercase).tracking(0.8).foregroundStyle(Theme.muted)
            HStack(spacing: 8) {
                TextField("cmd.act.ziel.prompt", text: $anfrage.zielText)
                    .luroFeld().font(AppFont.mono(12))
                    .onSubmit { steuerung.planNeu() }
                Button("cmd.act.ziel.pruefen") { steuerung.planNeu() }.buttonStyle(LuroKnopfStil())
            }
        }
    }

    @ViewBuilder private var zusammenfassung: some View {
        if anfrage.nimmtName {
            if let plan = anfrage.plan, !anfrage.plant {
                if !plan.fehler.isEmpty {
                    ForEach(Array(plan.fehler.enumerated()), id: \.offset) { _, f in
                        Text(CommanderTexte.planFehler(f)).font(AppFont.text(12)).foregroundStyle(Theme.accentStrong)
                    }
                } else if plan.zuege.isEmpty {
                    Text("cmd.ren.nichts").font(AppFont.text(12)).foregroundStyle(Theme.muted)
                }
            }
            if anfrage.veraltet > 0 { Text("cmd.act.veraltet \(anfrage.veraltet)").font(AppFont.text(12)).foregroundStyle(Theme.muted) }
        } else if anfrage.plant {
            HStack(spacing: 8) { ProgressView().controlSize(.small); Text("cmd.act.plant").font(AppFont.mono(11)).foregroundStyle(Theme.muted) }
        } else if let plan = anfrage.plan {
            if !plan.fehler.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(plan.fehler.enumerated()), id: \.offset) { _, f in
                        Text(CommanderTexte.planFehler(f)).font(AppFont.text(12)).foregroundStyle(Theme.accentStrong)
                    }
                }
            } else if plan.zuege.isEmpty {
                Text(verbatim: anfrage.aktion == .papierkorb ? tr("cmd.trash.nichts") : (anfrage.aktion == .verschieben ? tr("cmd.mov.nichts") : tr("cmd.act.nichts"))).font(AppFont.text(13)).foregroundStyle(Theme.muted)
            } else if anfrage.aktion == .papierkorb {
                Text("cmd.trash.summe \(plan.anzahl) \(Anzeige.bytes(plan.summen.bytes))")
                    .font(AppFont.text(14, weight: .medium)).foregroundStyle(Theme.ink)
                if !plan.hinweise.contains(.quelleEndgueltig) { Text("cmd.trash.hinweis").font(AppFont.text(12)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true) }
            } else {
                Text("cmd.act.summe \(plan.anzahl) \(Anzeige.bytes(plan.summen.bytes))")
                    .font(AppFont.text(14, weight: .medium)).foregroundStyle(Theme.ink)
            }
            if anfrage.veraltet > 0 {
                Text("cmd.act.veraltet \(anfrage.veraltet)").font(AppFont.text(12)).foregroundStyle(Theme.muted)
            }
            ForEach(Array(plan.uebersprungen.prefix(3).enumerated()), id: \.offset) { _, u in
                Text(verbatim: "\(String(decoding: u.pfad.name, as: UTF8.self)): \(CommanderTexte.grund(u.grund))")
                    .font(AppFont.text(12)).foregroundStyle(Theme.accentStrong).fixedSize(horizontal: false, vertical: true)
            }
            if !plan.uebersprungen.isEmpty {
                Text(verbatim: anfrage.aktion == .papierkorb ? tr("cmd.trash.uebersprungen \(plan.uebersprungen.count)") : (anfrage.aktion == .verschieben ? tr("cmd.mov.uebersprungen \(plan.uebersprungen.count)") : tr("cmd.act.uebersprungen \(plan.uebersprungen.count)"))).font(AppFont.text(12)).foregroundStyle(Theme.muted)
            }
        }
    }

    @ViewBuilder private func hinweise(_ plan: Commander.Plan) -> some View {
        let texte = CommanderTexte.hinweise(plan)
        if !texte.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(texte.enumerated()), id: \.offset) { _, t in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: "exclamationmark.triangle").font(.system(size: 10)).foregroundStyle(Theme.accent)
                        Text(t).font(AppFont.text(12)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    // Konflikte: pro Eintrag „Überspringen“, „Beide behalten“ und (wo erlaubt) „Ersetzen“. „Alle ersetzen“ fragt ein zweites Mal.
    private func konflikte(_ plan: Commander.Plan) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("cmd.act.konflikte \(plan.konflikte.count)").font(AppFont.text(13, weight: .medium)).foregroundStyle(Theme.ink)
                Spacer()
                Button("cmd.act.alleueberspringen") { setzeAlle(.ueberspringen) }.buttonStyle(LuroKnopfStil())
                Button("cmd.act.allebehalten") { setzeAlle(.beideBehalten) }.buttonStyle(LuroKnopfStil())
                if plan.ersetzenMoeglich {
                    Button("cmd.act.alleersetzen") { steuerung.alleErsetzenFragen() }.buttonStyle(LuroKnopfStil())
                }
            }
            if !plan.ersetzenMoeglich && anfrage.aktion != .papierkorb {
                Text("cmd.act.ersetzen.gesperrt").font(AppFont.text(11)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            }
            if plan.ersetzenAnzahl > 0 {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 10)).foregroundStyle(Theme.accent)
                    Text("cmd.act.ersetzen.hinweis \(plan.ersetzenAnzahl)").font(AppFont.text(12, weight: .medium)).foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(plan.konflikte.prefix(200).enumerated()), id: \.offset) { _, k in konfliktZeile(k) }
                }
            }
            .frame(maxHeight: 150)
            .overlay(RoundedRectangle(cornerRadius: Theme.radius).stroke(Theme.line, lineWidth: 1))
        }
    }

    private func setzeAlle(_ e: Commander.Entscheidung) {
        anfrage.standard = e
        anfrage.einzeln = [:]
        steuerung.planNeu()
    }

    private func konfliktZeile(_ k: Commander.Konflikt) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: String(decoding: k.quelle.name, as: UTF8.self)).font(AppFont.mono(12)).foregroundStyle(Theme.ink)
                    .lineLimit(1).truncationMode(.middle)
                Text(konfliktText(k)).font(AppFont.text(11)).foregroundStyle(Theme.muted).lineLimit(1)
            }
            Spacer(minLength: 8)
            Picker("", selection: Binding(
                get: { anfrage.einzeln[k.quelle] ?? k.entscheidung },
                set: { anfrage.einzeln[k.quelle] = $0; steuerung.planNeu() })) {
                Text("cmd.act.entsch.ueberspringen").tag(Commander.Entscheidung.ueberspringen)
                Text("cmd.act.entsch.behalten").tag(Commander.Entscheidung.beideBehalten)
                if k.ersetzenErlaubt { Text("cmd.act.entsch.ersetzen").tag(Commander.Entscheidung.ersetzen) }
            }
            .labelsHidden().pickerStyle(.menu).fixedSize()
        }
        .padding(.horizontal, 10).padding(.vertical, 5)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
    }

    private func konfliktText(_ k: Commander.Konflikt) -> String {
        func teil(_ kk: Commander.Kennung?) -> String {
            guard let kk else { return "–" }
            if kk.istOrdner { return tr("cmd.art.ordner") }
            let d = Date(timeIntervalSince1970: TimeInterval(kk.mtimeNs) / 1_000_000_000)
            return Anzeige.bytes(kk.groesse) + " · " + d.formatted(date: .abbreviated, time: .shortened)
        }
        var s = tr("cmd.act.quelle") + " " + teil(k.quellKennung) + "  →  " + tr("cmd.act.ziel") + " " + teil(k.zielKennung)
        switch k.art {
        case .artPasstNicht: s += " · " + tr("cmd.skip.art")
        case .dieselbeDatei: s += " · " + tr("cmd.skip.dieselbe")
        case .doppeltImPlan: s += " · " + tr("cmd.act.doppelt")
        case .namensgleich: if k.wahrscheinlichGleich { s += " · " + tr("cmd.act.gleich") }
        }
        return s
    }

    private var startTitel: LocalizedStringKey {
        switch anfrage.aktion {
        case .papierkorb: "cmd.trash.start"
        case .verschieben: "cmd.mov.start"
        case .umbenennen: "cmd.ren.start"
        case .ordnerAnlegen: "cmd.mkd.start"
        default: "cmd.act.start"
        }
    }

    private var knoepfe: some View {
        HStack {
            if anfrage.systemWarnung {
                // Stufe C (10.5): Enter wählt „Abbrechen“, nicht das Kopieren.
                Spacer()
                Button("run.cancel") { steuerung.anfrageVerwerfen() }.keyboardShortcut(.defaultAction).buttonStyle(LuroKnopfStil(primaer: true))
                Button(startTitel) { steuerung.bestaetigen() }.buttonStyle(LuroKnopfStil()).disabled(!anfrage.kannStarten)
            } else {
                Spacer()
                Button("run.cancel") { steuerung.anfrageVerwerfen() }.buttonStyle(LuroKnopfStil())
                Button(startTitel) { steuerung.bestaetigen() }.keyboardShortcut(.defaultAction)
                    .buttonStyle(LuroKnopfStil(primaer: true)).disabled(!anfrage.kannStarten)
            }
        }
    }
}

// MARK: Fortschritt

struct CommanderLaufBlatt: View {
    let steuerung: CommanderSteuerung
    let lauf: CommanderLaufAnzeige

    var body: some View {
        let f = lauf.fortschritt
        VStack(alignment: .leading, spacing: 14) {
            Eyebrow("nav.commander")
            Text(lauf.titel).font(AppFont.serif(24)).foregroundStyle(Theme.ink)
            ProgressView(value: lauf.anteil).tint(Theme.accent)
            HStack {
                Text("cmd.run.eintraege \(f.eintraegeErledigt) \(f.eintraegeGesamt)").foregroundStyle(Theme.ink)
                Spacer()
                if f.bytesGesamt > 0 { Text("cmd.run.bytes \(Anzeige.bytes(f.bytesErledigt)) \(Anzeige.bytes(f.bytesGesamt))").foregroundStyle(Theme.muted) }
            }
            .font(AppFont.mono(12))
            if let t = lauf.bytesProSekunde, f.bytesGesamt > 0 {
                Text("cmd.act.tempo \(Anzeige.bytes(Int64(t)))").font(AppFont.mono(12)).foregroundStyle(Theme.muted)
            }
            Text(verbatim: f.aktuell).font(AppFont.mono(12)).foregroundStyle(Theme.muted).lineLimit(1).truncationMode(.middle)
            if lauf.abbrechend { Text("cmd.run.abbricht").font(AppFont.text(12)).foregroundStyle(Theme.accentStrong) }
            HStack {
                Spacer()
                Button("run.cancel") { steuerung.abbrechenLauf() }.keyboardShortcut(.cancelAction)
                    .buttonStyle(LuroKnopfStil()).disabled(lauf.abbrechend)
            }
        }
        .padding(24).frame(width: 480)
        .background(Theme.bg)
        .interactiveDismissDisabled()
    }
}

// MARK: Bericht

struct CommanderBerichtKarte: View {
    let steuerung: CommanderSteuerung
    let bericht: CommanderBericht

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: bericht.fehler > 0 ? "exclamationmark.triangle" : "checkmark.circle")
                .font(.system(size: 13)).foregroundStyle(bericht.fehler > 0 ? Theme.accentStrong : Theme.accent)
            Text(zusammenfassung).font(AppFont.text(12)).foregroundStyle(Theme.ink).lineLimit(2)
            Spacer(minLength: 8)
            if !bericht.zeilen.isEmpty || !bericht.zurueckZeilen.isEmpty {
                Button("cmd.rep.details") { steuerung.detailsOffen = true }.buttonStyle(LuroKnopfStil())
            }
            if bericht.rueckgaengigMoeglich && bericht.zurueck == nil {
                Button("cmd.rep.rueckgaengig") { steuerung.rueckgaengig() }
                    .buttonStyle(LuroKnopfStil()).disabled(steuerung.rueckgaengigLaeuft)
            }
            Button { steuerung.bericht = nil } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .medium)) }
                .buttonStyle(.plain).foregroundStyle(Theme.muted).help(Text("cmd.rep.schliessen"))
        }
        .padding(.horizontal, 16).padding(.vertical, 7)
        .background(Theme.surface)
    }

    private var zusammenfassung: String {
        if let z = bericht.zurueck { return tr("cmd.rep.zurueck \(z.ok) \(z.nein)") }
        if bericht.aktion == .umbenennen || bericht.aktion == .ordnerAnlegen {
            var t = bericht.aktion == .umbenennen ? tr("cmd.rep.umbenannt \(bericht.umbenannt)") : tr("cmd.rep.angelegt \(bericht.angelegt)")
            if bericht.uebersprungen > 0 { t += " · " + tr("cmd.rep.uebersprungen \(bericht.uebersprungen)") }
            if bericht.fehler > 0 { t += " · " + tr("cmd.rep.fehler \(bericht.fehler)") }
            return t
        }
        var t = bericht.aktion == .papierkorb ? tr("cmd.rep.weggelegt \(bericht.weggelegt)")
            : (bericht.aktion == .verschieben ? tr("cmd.rep.verschoben \(bericht.verschoben)") : tr("cmd.rep.kopiert \(bericht.kopiert)"))
        if bericht.aktion == .verschieben, bericht.kopiert > 0 { t += " · " + tr("cmd.rep.kopiertbleibt \(bericht.kopiert)") }
        if bericht.ersetzt > 0 { t += " · " + tr("cmd.rep.ersetzt \(bericht.ersetzt)") }
        if bericht.quelleBleibt > 0 { t += " · " + tr("cmd.rep.quellebleibt \(bericht.quelleBleibt)") }
        if bericht.uebersprungen > 0 { t += " · " + tr("cmd.rep.uebersprungen \(bericht.uebersprungen)") }
        if bericht.fehler > 0 { t += " · " + tr("cmd.rep.fehler \(bericht.fehler)") }
        if bericht.abgebrochen { t += " · " + tr("cmd.rep.abgebrochen \(bericht.erledigtVonGesamt.0) \(bericht.erledigtVonGesamt.1)") }
        if bericht.attributeNichtGesetzt > 0 { t += " · " + tr("cmd.rep.attribute \(bericht.attributeNichtGesetzt)") }
        return t
    }
}

struct CommanderDetailsBlatt: View {
    let steuerung: CommanderSteuerung
    let bericht: CommanderBericht

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Eyebrow("cmd.rep.details")
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(bericht.zeilen + bericht.zurueckZeilen) { z in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(verbatim: z.name).font(AppFont.mono(12)).foregroundStyle(z.fehler ? Theme.accentStrong : Theme.ink)
                                .lineLimit(1).truncationMode(.middle).frame(maxWidth: 240, alignment: .leading)
                            Text(verbatim: z.grund).font(AppFont.text(12)).foregroundStyle(Theme.muted)
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 4)
                        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
                    }
                }
            }
            .frame(height: 280)
            HStack { Spacer(); Button("cmd.rep.schliessen") { steuerung.detailsOffen = false }.keyboardShortcut(.defaultAction).buttonStyle(LuroKnopfStil(primaer: true)) }
        }
        .padding(24).frame(width: 640)
        .background(Theme.bg)
    }
}
