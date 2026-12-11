import SwiftUI

/// Jede Funktion des „Taschenmessers“ ist ein Baustein.
enum Baustein: String, CaseIterable, Identifiable {
    case auftraege, zeitplan, verlauf, wiederherstellen, commander, betrachter, pruefen, duplikate, zusammenfuehren, umbenennen, platzbelegung, aufraeumen, links, rechte, archive, komprimieren, teilen

    var id: String { rawValue }

    var titel: LocalizedStringKey {
        switch self {
        case .auftraege: "nav.auftraege"
        case .zeitplan: "nav.zeitplan"
        case .verlauf: "nav.verlauf"
        case .wiederherstellen: "nav.wiederherstellen"
        case .commander: "nav.commander"
        case .betrachter: "nav.betrachter"
        case .pruefen: "nav.pruefen"
        case .duplikate: "nav.duplikate"
        case .zusammenfuehren: "nav.zusammenfuehren"
        case .umbenennen: "nav.umbenennen"
        case .platzbelegung: "nav.platzbelegung"
        case .aufraeumen: "nav.aufraeumen"
        case .links: "nav.links"
        case .rechte: "nav.rechte"
        case .archive: "nav.archive"
        case .komprimieren: "nav.komprimieren"
        case .teilen: "nav.teilen"
        }
    }

    var symbol: String {
        switch self {
        case .auftraege: "tray.full"
        case .zeitplan: "clock"
        case .verlauf: "list.bullet.rectangle"
        case .wiederherstellen: "arrow.uturn.backward"
        case .commander: "rectangle.split.2x1"
        case .betrachter: "eye"
        case .pruefen: "checkmark.shield"
        case .duplikate: "square.on.square"
        case .zusammenfuehren: "square.stack.3d.down.right"
        case .umbenennen: "character.cursor.ibeam"
        case .platzbelegung: "chart.bar.doc.horizontal"
        case .aufraeumen: "sparkles"
        case .links: "link"
        case .rechte: "lock.shield"
        case .archive: "archivebox"
        case .komprimieren: "doc.zipper"
        case .teilen: "scissors"
        }
    }

    /// Bausteine, die schon gebaut sind; die übrigen zeigen einen Platzhalter.
    /// Steht in der Seitenleiste. Links und Rechte sind seit 0.8.1 ausgeblendet (Entscheidung von Lutz, 09.12.2026), Aufräumen ist seit 1.0.0 wieder da (11.12.2026);
    /// der Code bleibt im Projekt, falls sie später wieder eingeschaltet werden.
    var inSeitenleiste: Bool { self != .commander && self != .betrachter && self != .links && self != .rechte }

    /// Die drei Bereiche der Seitenleiste (Wunsch von Lutz, 10.12.2026).
    enum Bereich: CaseIterable {
        case backup, ordner, komprimieren
        var titel: LocalizedStringKey {
            switch self {
            case .backup: "section.backup"
            case .ordner: "section.ordner"
            case .komprimieren: "section.komprimieren"
            }
        }
        var bausteine: [Baustein] {
            switch self {
            case .backup: [.auftraege, .zeitplan, .verlauf, .wiederherstellen, .pruefen]
            case .ordner: [.duplikate, .zusammenfuehren, .umbenennen, .aufraeumen, .platzbelegung]
            case .komprimieren: [.komprimieren, .teilen, .archive]
            }
        }
    }

    var verfuegbar: Bool { self == .auftraege || self == .pruefen || self == .verlauf || self == .zeitplan || self == .wiederherstellen || self == .duplikate || self == .zusammenfuehren || self == .umbenennen || self == .platzbelegung || self == .aufraeumen || self == .links || self == .rechte || self == .archive || self == .komprimieren || self == .teilen || self == .commander || self == .betrachter }
}

/// Platzhalter für Bausteine, die später kommen.
struct BausteinPlatzhalter: View {
    let baustein: Baustein
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Eyebrow("eyebrow.baustein")
            Text(baustein.titel).font(Font.largeTitle.weight(.semibold)).foregroundStyle(Theme.ink)
            Text("soon.title").font(.system(size: 14)).foregroundStyle(Theme.muted)
            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(32)
    }
}
