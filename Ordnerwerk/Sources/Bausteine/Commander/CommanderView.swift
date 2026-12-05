import SwiftUI

/// Baustein „Commander“: zwei Panels nebeneinander (Schritt 0: nur das Gerüst).
struct CommanderView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Eyebrow("eyebrow.baustein")
            AkzentTitel(lead: "cmd.lead", accent: "cmd.accent", size: 34)
            Text("cmd.intro").font(AppFont.text(13)).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 28).padding(.vertical, 22)
    }
}
