import SwiftUI

/// Jede Funktion des „Taschenmessers“ ist ein Baustein.
enum Baustein: String, CaseIterable, Identifiable {
    case auftraege, zeitplan, verlauf, wiederherstellen, vergleichen, pruefen, duplikate, zusammenfuehren

    var id: String { rawValue }

    var titel: LocalizedStringKey {
        switch self {
        case .auftraege: "nav.auftraege"
        case .zeitplan: "nav.zeitplan"
        case .verlauf: "nav.verlauf"
        case .wiederherstellen: "nav.wiederherstellen"
        case .vergleichen: "nav.vergleichen"
        case .pruefen: "nav.pruefen"
        case .duplikate: "nav.duplikate"
        case .zusammenfuehren: "nav.zusammenfuehren"
        }
    }

    var symbol: String {
        switch self {
        case .auftraege: "tray.full"
        case .zeitplan: "clock"
        case .verlauf: "list.bullet.rectangle"
        case .wiederherstellen: "arrow.uturn.backward"
        case .vergleichen: "rectangle.split.2x1"
        case .pruefen: "checkmark.shield"
        case .duplikate: "square.on.square"
        case .zusammenfuehren: "square.stack.3d.down.right"
        }
    }

    /// Bausteine, die schon gebaut sind; die übrigen zeigen einen Platzhalter.
    var verfuegbar: Bool { self == .auftraege || self == .duplikate || self == .zusammenfuehren }
}

/// Platzhalter für Bausteine, die später kommen.
struct BausteinPlatzhalter: View {
    let baustein: Baustein
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Eyebrow("eyebrow.baustein")
            Text(baustein.titel).font(AppFont.serif(40)).foregroundStyle(Theme.ink)
            Text("soon.title").font(AppFont.text(14)).foregroundStyle(Theme.muted)
            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(32)
    }
}
