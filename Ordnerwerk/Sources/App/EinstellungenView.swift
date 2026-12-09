import SwiftUI
import AppKit

/// Einstellungsfenster (⌘,): Sprache und Updates.
struct EinstellungenView: View {
    @State private var auswahl = Sprachwahl.gespeichert()

    private var neustartNoetig: Bool { auswahl != Sprachwahl.beimStart }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            AkzentTitel(lead: "einstellungen.lead", accent: "einstellungen.accent", size: 30)

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Eyebrow("einstellungen.sprache")
                Picker("einstellungen.sprache", selection: $auswahl) {
                    ForEach(Sprachwahl.allCases) { s in
                        if let name = s.eigenerName {
                            Text(verbatim: name).tag(s)
                        } else {
                            Text("einstellungen.sprache.system").tag(s)
                        }
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(maxWidth: 260, alignment: .leading)
                .onChange(of: auswahl) { _, neu in neu.speichern() }

                Text("einstellungen.sprache.hinweis")
                    .font(.system(size: 12)).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if neustartNoetig {
                VStack(alignment: .leading, spacing: 10) {
                    Text("einstellungen.neustart.text")
                        .font(.system(size: 12)).foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("einstellungen.neustart.knopf") { Self.neuStarten() }
                        .knopf(true)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.soft))
            }

            Divider()

            UpdateEinstellungen()

            HStack { Spacer(); Wortmarke(size: 18) }
        }
        .padding(24)
        .frame(width: 480)
        .background(Theme.bg)
    }

    /// Startet eine neue Instanz der App und beendet dann diese.
    static func neuStarten() {
        let konfig = NSWorkspace.OpenConfiguration()
        konfig.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: konfig) { _, fehler in
            guard fehler == nil else { return }
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }
}
