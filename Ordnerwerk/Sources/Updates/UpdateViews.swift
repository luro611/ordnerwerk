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
                .font(AppFont.text(13)).foregroundStyle(Theme.ink)
                .tint(Theme.accent)
                .disabled(!updates.eingerichtet)

            HStack(spacing: 12) {
                Button("update.jetzt") { updates.suchen() }
                    .buttonStyle(LuroKnopfStil())
                    .disabled(!updates.eingerichtet || !updates.kannSuchen)
                if let datum = updates.letzteSuche {
                    Text("update.letzte \(datum.formatted(date: .abbreviated, time: .shortened))")
                        .font(AppFont.mono(11)).foregroundStyle(Theme.muted)
                } else {
                    Text("update.letzte.nie").font(AppFont.mono(11)).foregroundStyle(Theme.muted)
                }
            }

            hinweis(updates.eingerichtet ? "update.nurangebot" : "update.nichteingerichtet")
            if updates.eingerichtet && !UpdateKonfig.liegtInProgramme(Bundle.main.bundleURL) {
                hinweis("update.ort")
            }
            if let fehler = updates.fehler {
                hinweis("update.fehler")
                Text(verbatim: fehler)
                    .font(AppFont.mono(11)).foregroundStyle(Theme.muted)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if updates.wache.wartet { UpdateWartet() }
        }
    }

    private func hinweis(_ key: LocalizedStringKey) -> some View {
        Text(key)
            .font(AppFont.text(12)).foregroundStyle(Theme.muted)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// „Update wird nach dem laufenden Auftrag installiert.“
struct UpdateWartet: View {
    var body: some View {
        Text("update.wartet")
            .font(AppFont.text(12)).foregroundStyle(Theme.ink)
            .fixedSize(horizontal: false, vertical: true)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.soft))
            .overlay(RoundedRectangle(cornerRadius: Theme.radius).stroke(Theme.accent, lineWidth: 1))
    }
}
