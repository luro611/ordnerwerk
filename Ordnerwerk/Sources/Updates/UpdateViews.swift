import SwiftUI

/// Menü Hilfe → „Nach Updates suchen …“.
struct UpdateMenueKnopf: View {
    private let updates = UpdateSteuerung.shared

    var body: some View {
        Button("update.menu") { updates.suchen() }
            .disabled(!updates.eingerichtet || !updates.kannSuchen)
        if !updates.eingerichtet {
            // Ein Text im Menü erscheint als grauer, nicht wählbarer Eintrag.
            Text("update.nichteingerichtet")
        }
    }
}

/// Abschnitt „Updates“ im Einstellungsfenster.
struct UpdateEinstellungen: View {
    private let updates = UpdateSteuerung.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Eyebrow("update.titel")

            Toggle("update.automatisch", isOn: Binding(get: { updates.sucheAutomatisch },
                                                       set: { updates.setzeAutomatisch($0) }))
                .font(.system(size: 13)).foregroundStyle(Theme.ink)
                
                .disabled(!updates.eingerichtet)

            HStack(spacing: 12) {
                Button("update.jetzt") { updates.suchen() }
                    .knopf()
                    .disabled(!updates.eingerichtet || !updates.kannSuchen)
                if let datum = updates.letzteSuche {
                    Text("update.letzte \(datum.formatted(date: .abbreviated, time: .shortened))")
                        .font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.muted)
                } else {
                    Text("update.letzte.nie").font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.muted)
                }
            }

            hinweis(updates.eingerichtet ? "update.nurangebot" : "update.nichteingerichtet")
            if updates.eingerichtet && !UpdateKonfig.liegtInProgramme(Bundle.main.bundleURL) {
                hinweis("update.ort")
            }
            if let fehler = updates.fehler {
                hinweis("update.fehler")
                Text(verbatim: fehler)
                    .font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.muted)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if updates.wache.wartet { UpdateWartet() }
        }
    }

    private func hinweis(_ key: LocalizedStringKey) -> some View {
        Text(key)
            .font(.system(size: 12)).foregroundStyle(Theme.muted)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// „Update wird nach dem laufenden Auftrag installiert.“
struct UpdateWartet: View {
    var body: some View {
        Text("update.wartet")
            .font(.system(size: 12)).foregroundStyle(Theme.ink)
            .fixedSize(horizontal: false, vertical: true)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.warnung.opacity(0.15)))
    }
}
