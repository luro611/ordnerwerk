import SwiftUI

/// Überschrift mit kursivem Akzentwort in Terrakotta: "Deine *Aufträge*".
struct AkzentTitel: View {
    let lead: LocalizedStringKey
    let accent: LocalizedStringKey
    var size: CGFloat = 40

    var body: some View {
        (Text(lead).font(AppFont.serif(size)).foregroundColor(Theme.ink)
         + Text(accent).font(AppFont.serif(size, italic: true)).foregroundColor(Theme.accent))
    }
}

/// Kleine Großbuchstaben-Zeile (Eyebrow) in Geist Mono.
struct Eyebrow: View {
    let key: LocalizedStringKey
    init(_ key: LocalizedStringKey) { self.key = key }
    var body: some View {
        Text(key)
            .font(AppFont.mono(11, medium: true))
            .textCase(.uppercase)
            .tracking(1.2)
            .foregroundStyle(Theme.muted)
    }
}

/// Wortmarke lu*ro* als Link zu lurohome.de.
struct Wortmarke: View {
    var size: CGFloat = 20
    var body: some View {
        Link(destination: URL(string: "https://lurohome.de")!) {
            (Text("lu").font(AppFont.serif(size)).foregroundColor(Theme.ink)
             + Text("ro").font(AppFont.serif(size, italic: true)).foregroundColor(Theme.accent))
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

/// Knopf im Stil der Seite: Haarlinie, 2 px Radius, Archivo.
struct LuroKnopfStil: ButtonStyle {
    var primaer = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(AppFont.label(13, weight: .semibold))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .foregroundStyle(primaer ? Color.white : Theme.ink)
            .background(
                RoundedRectangle(cornerRadius: Theme.radius)
                    .fill(primaer ? (configuration.isPressed ? Theme.accentStrong : Theme.accent) : Theme.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.radius)
                    .stroke(primaer ? Color.clear : Theme.line, lineWidth: 1)
            )
            .opacity(isEnabled ? 1 : 0.45)
    }
}

/// Eingabefeld mit Haarlinie.
struct LuroFeld: ViewModifier {
    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .font(AppFont.text(13))
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: Theme.radius).stroke(Theme.line, lineWidth: 1))
    }
}

extension View {
    func luroFeld() -> some View { modifier(LuroFeld()) }
}
