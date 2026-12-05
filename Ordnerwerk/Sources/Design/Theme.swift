import SwiftUI
import AppKit

/// Farben und Schriften nach lurohome.de (style.css), hell und dunkel.
enum Theme {
    static let bg = Color(nsColor: NS.bg)
    static let surface = Color(nsColor: NS.surface)
    static let ink = Color(nsColor: NS.ink)
    static let muted = Color(nsColor: NS.muted)
    static let line = Color(nsColor: NS.line)
    static let accent = Color(nsColor: NS.accent)
    static let accentStrong = Color(nsColor: NS.accentStrong)
    static let soft = Color(nsColor: NS.soft)

    /// Dieselben Farben als `NSColor` (für AppKit-Ansichten wie die Panelliste im Commander). Hier stehen die Werte, die `Color`-Fassungen oben leiten sich daraus ab.
    enum NS {
        static let bg = NSColor.dynamic(light: 0xf5f2ed, dark: 0x1d1b1a)
        static let surface = NSColor.dynamic(light: 0xfffdf9, dark: 0x282523)
        static let ink = NSColor.dynamic(light: 0x242321, dark: 0xf6f0e8)
        static let muted = NSColor.dynamic(light: 0x77736c, dark: 0xb8aea4)
        static let line = NSColor.dynamic(light: 0xd9d3ca, dark: 0x49413b)
        static let accent = NSColor.dynamic(light: 0xc75d3b, dark: 0xe47a55)
        static let accentStrong = NSColor.dynamic(light: 0xa7472c, dark: 0xf09a76)
        static let soft = NSColor.dynamic(light: 0xeee8df, dark: 0x352e2a)
    }

    /// Kleiner Radius (2 px) wie auf der Webseite.
    static let radius: CGFloat = 2
}

extension Color {
    static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(nsColor: NSColor.dynamic(light: light, dark: dark))
    }
}

extension NSColor {
    static func dynamic(light: UInt32, dark: UInt32) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor(hex: isDark ? dark : light)
        }
    }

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
