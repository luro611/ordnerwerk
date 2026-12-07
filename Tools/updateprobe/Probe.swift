// Wegwerf-App für den Update-Handtest U0 (ENTWURF-Updates.md). Gehört nicht zu Ordnerwerk.
import SwiftUI
import Sparkle

@main
struct Updateprobe: App {
    private let updater = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)

    var body: some Scene {
        WindowGroup {
            Fenster(suchen: { updater.checkForUpdates(nil) })
        }
        .windowResizability(.contentSize)
    }
}

struct Fenster: View {
    let suchen: () -> Void
    @State private var zugriff = Fenster.hatVollzugriff()
    private var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?" }

    /// `~/Library/Safari` ist nur mit Festplattenvollzugriff lesbar und löst keine Rückfrage aus.
    static func hatVollzugriff() -> Bool {
        let pfad = NSHomeDirectory() + "/Library/Safari"
        return (try? FileManager.default.contentsOfDirectory(atPath: pfad)) != nil
    }

    var body: some View {
        VStack(spacing: 16) {
            Text("Updateprobe · Version \(version)").font(.title)
            Text(zugriff ? "Festplattenvollzugriff: JA" : "Festplattenvollzugriff: NEIN")
                .font(.title2).foregroundStyle(zugriff ? .green : .red)
            HStack {
                Button("Neu prüfen") { zugriff = Self.hatVollzugriff() }
                Button("Nach Updates suchen …", action: suchen).keyboardShortcut(.defaultAction)
            }
        }
        .padding(40)
        .frame(width: 460)
    }
}
