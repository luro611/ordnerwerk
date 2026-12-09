import SwiftUI

/// Seitenüberschrift in Systemschrift. Die beiden Teile werden hintereinander gesetzt ("Deine " + "Aufträge").
struct AkzentTitel: View {
    let lead: LocalizedStringKey
    let accent: LocalizedStringKey
    var size: CGFloat = 40

    var body: some View {
        (Text(lead) + Text(accent))
            .font(size >= 34 ? .largeTitle.weight(.semibold) : .title2.weight(.semibold))
            .foregroundStyle(Theme.ink)
    }
}

/// Kleine Überzeile über einem Titel oder in der Seitenleiste.
struct Eyebrow: View {
    let key: LocalizedStringKey
    init(_ key: LocalizedStringKey) { self.key = key }
    var body: some View {
        Text(key)
            .font(.caption.weight(.semibold))
            .foregroundStyle(Theme.muted)
    }
}

/// Wortmarke lu*ro* als Link zu lurohome.de (Teil des Logos, darum mit eigener Schrift Instrument Serif und Terrakotta; einzige eingebettete Schrift).
struct Wortmarke: View {
    var size: CGFloat = 20
    var body: some View {
        Link(destination: URL(string: "https://lurohome.de")!) {
            (Text("lu").font(.custom("InstrumentSerif-Regular", size: size)).foregroundColor(Theme.ink)
             + Text("ro").font(.custom("InstrumentSerif-Italic", size: size)).foregroundColor(Theme.logoAkzent))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("luro · lurohome.de")
    }
}

/// Ordnerwerk-Siegel (Doppelring, zwei Ordner, powered by luro HOMELAB); hell/dunkel kommt aus dem Asset-Katalog.
struct Siegel: View {
    var size: CGFloat = 120
    var body: some View {
        Image("Siegel")
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .accessibilityLabel("luro · HOMELAB")
    }
}

extension View {
    /// Systemknopf: `primaer` = hervorgehobener Standardknopf, sonst normaler Knopf.
    @ViewBuilder func knopf(_ primaer: Bool = false) -> some View {
        // fixedSize: Knopftitel werden in langen Sprachen (es, it, fr) nie abgeschnitten, wie beim früheren Knopfstil.
        if primaer { self.buttonStyle(.borderedProminent).fixedSize(horizontal: true, vertical: false) }
        else { self.buttonStyle(.bordered).fixedSize(horizontal: true, vertical: false) }
    }

    /// Systemeingabefeld.
    func luroFeld() -> some View { textFieldStyle(.roundedBorder) }
}
