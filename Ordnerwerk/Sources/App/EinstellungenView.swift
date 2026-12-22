import SwiftUI
import AppKit

/// Einstellungsfenster (⌘,): Sprache und Updates.
struct EinstellungenView: View {
    @State private var auswahl = Sprachwahl.gespeichert()
    @State private var menue = MenueLeisteEinstellung.shared

    private var neustartNoetig: Bool { auswahl != Sprachwahl.beimStart }

    var body: some View {
        TabView {
            allgemein.tabItem { Text("mvs.tab.allgemein") }
            MetadatenVoreinstellungenView().tabItem { Text("mvs.tab.metadaten") }
            MetadatenSchreibEinstellungenView().tabItem { Text("mse.tab") }
        }
    }

    private var allgemein: some View {
        Form {
            Section("einstellungen.sprache") {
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
                .onChange(of: auswahl) { _, neu in neu.speichern() }

                Hinweistext("einstellungen.sprache.hinweis")

                if neustartNoetig {
                    Text("einstellungen.neustart.text").fixedSize(horizontal: false, vertical: true)
                    Button("einstellungen.neustart.knopf") { Self.neuStarten() }
                        .knopf(true)
                }
            }

            Section("einstellungen.menueleiste") {
                Toggle("einstellungen.menueleiste.zeigen", isOn: Binding(get: { menue.an }, set: { menue.an = $0 }))
                Hinweistext("einstellungen.menueleiste.hinweis")
            }

            Section("update.titel") {
                UpdateEinstellungen()
            }

            Section {
                HStack { Siegel(size: 36); Spacer(); Wortmarke(size: 18) }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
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
