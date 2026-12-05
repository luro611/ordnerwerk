import SwiftUI

@main
struct OrdnerwerkApp: App {
    @State private var speicher = AuftragsSpeicher()

    init() {
        AppOrdner.einstellungenUebernehmen()
        FontLoader.registerAll()
        _ = Sprachwahl.beimStart
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(speicher)
                .frame(minWidth: 1020, minHeight: 620)
                .background(Theme.bg)
        }
        .commands {
            CommandGroup(replacing: .appInfo) {
                InfoMenueKnopf()
            }
        }

        Window("about.title", id: "info") {
            InfoView()
        }
        .windowResizability(.contentSize)

        Settings {
            EinstellungenView()
        }
    }
}

private struct InfoMenueKnopf: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button("about.menu") { openWindow(id: "info") }
    }
}
