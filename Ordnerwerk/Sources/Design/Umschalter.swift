import SwiftUI

/// Umschalter mit zwei oder mehr Möglichkeiten im Stil der Seite: Haarlinie, 2 pt Radius, gewählte Möglichkeit in Terrakotta
/// (der System-`Picker` mit `.segmented` nimmt die blaue Systemfarbe und passt nicht zur Designsprache).
struct LuroUmschalter<Wert: Hashable>: View {
    @Binding var auswahl: Wert
    let optionen: [(wert: Wert, titel: LocalizedStringKey)]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(optionen.enumerated()), id: \.offset) { i, o in
                let an = o.wert == auswahl
                if i > 0 { Rectangle().fill(Theme.line).frame(width: 1) }
                Button { auswahl = o.wert } label: {
                    Text(o.titel).font(AppFont.label(12, weight: an ? .semibold : .medium)).lineLimit(1)
                        .foregroundStyle(an ? Color.white : Theme.ink)
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                        .background(an ? Theme.accent : Color.clear)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(an ? .isSelected : [])
            }
        }
        // Die Trennlinien (Rectangle) sind in der Höhe beliebig dehnbar. Ohne das hier zieht der
        // Umschalter sich über die ganze freie Höhe (riesige Kapsel).
        .fixedSize(horizontal: false, vertical: true)
        .background(Theme.surface)
        .clipShape(Capsule())
        .overlay(Capsule().stroke(Theme.line, lineWidth: 1))
    }
}
