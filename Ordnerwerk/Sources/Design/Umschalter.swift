import SwiftUI

/// Umschalter mit zwei oder mehr Möglichkeiten: der Systemumschalter (`Picker` mit `.segmented`).
struct LuroUmschalter<Wert: Hashable>: View {
    @Binding var auswahl: Wert
    let optionen: [(wert: Wert, titel: LocalizedStringKey)]

    var body: some View {
        Picker("", selection: $auswahl) {
            ForEach(Array(optionen.enumerated()), id: \.offset) { _, o in
                Text(o.titel).tag(o.wert)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
    }
}
