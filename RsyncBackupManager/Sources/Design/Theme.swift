import SwiftUI
import AppKit

/// Farben und Schriften nach lurohome.de (style.css), hell und dunkel.
enum Theme {
    static let bg = Color.dynamic(light: 0xf5f2ed, dark: 0x1d1b1a)
    static let surface = Color.dynamic(light: 0xfffdf9, dark: 0x282523)
    static let ink = Color.dynamic(light: 0x242321, dark: 0xf6f0e8)
    static let muted = Color.dynamic(light: 0x77736c, dark: 0xb8aea4)
    static let line = Color.dynamic(light: 0xd9d3ca, dark: 0x49413b)
    static let accent = Color.dynamic(light: 0xc75d3b, dark: 0xe47a55)
    static let accentStrong = Color.dynamic(light: 0xa7472c, dark: 0xf09a76)
    static let soft = Color.dynamic(light: 0xeee8df, dark: 0x352e2a)

    /// Kleiner Radius (2 px) wie auf der Webseite.
    static let radius: CGFloat = 2
}

extension Color {
    static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor(hex: isDark ? dark : light)
        })
    }
}

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xff) / 255,
            green: CGFloat((hex >> 8) & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255,
            alpha: 1
        )
    }
}

/// Die vier Schriftfamilien (statische OTF-Schnitte, im Programm eingebettet).
enum AppFont {
    static func serif(_ size: CGFloat, italic: Bool = false) -> Font {
        .custom(italic ? "InstrumentSerif-Italic" : "InstrumentSerif-Regular", size: size)
    }
    static func text(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        switch weight {
        case .semibold, .bold: .custom("Inter-SemiBold", size: size)
        case .medium: .custom("Inter-Medium", size: size)
        default: .custom("Inter-Regular", size: size)
        }
    }
    static func label(_ size: CGFloat, weight: Font.Weight = .medium) -> Font {
        switch weight {
        case .semibold, .bold: .custom("Archivo-SemiBold", size: size)
        case .regular: .custom("Archivo-Regular", size: size)
        default: .custom("Archivo-Medium", size: size)
        }
    }
    static func mono(_ size: CGFloat, medium: Bool = false) -> Font {
        .custom(medium ? "GeistMono-Medium" : "GeistMono-Regular", size: size)
    }
}

/// Registriert die mitgelieferten OTF-Schriften beim Start.
enum FontLoader {
    static func registerAll() {
        guard let urls = Bundle.main.urls(forResourcesWithExtension: "otf", subdirectory: nil) else { return }
        CTFontManagerRegisterFontURLs(urls as CFArray, .process, true, nil)
    }
}
