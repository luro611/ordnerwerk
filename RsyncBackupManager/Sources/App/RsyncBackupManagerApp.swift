import SwiftUI

@main
struct RsyncBackupManagerApp: App {
    @State private var speicher = AuftragsSpeicher()

    init() { FontLoader.registerAll() }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(speicher)
                .frame(minWidth: 940, minHeight: 620)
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
    }
}

private struct InfoMenueKnopf: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button("about.menu") { openWindow(id: "info") }
    }
}
