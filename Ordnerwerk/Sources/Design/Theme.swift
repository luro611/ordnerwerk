import SwiftUI
import AppKit

/// Systemfarben für die ganze Oberfläche (Apple-Designsprache wie der Finder, Entscheidung von Lutz 09.12.2026).
/// Hell/Dunkel und die Akzentfarbe kommen vom System. Nur das Logo hat eigene Farben (`Theme.logoAkzent`).
enum Theme {
    /// Fensterhintergrund.
    static let bg = Color(nsColor: NS.bg)
    /// Hintergrund von Listen, Feldern und Seitenband-ähnlichen Flächen.
    static let surface = Color(nsColor: NS.surface)
    /// Haupttext.
    static let ink = Color.primary
    /// Nebentext.
    static let muted = Color.secondary
    /// Trennlinie.
    static let line = Color(nsColor: NS.line)
    /// Akzent des Systems (Auswahl, Knöpfe).
    static let accent = Color.accentColor
    /// Hinweis und Fehler (Rot des Systems, gut lesbar).
    static let warnung = Color(nsColor: .systemRed)
    /// Zurückhaltende Fläche für Hinweiskästen und Auswahl ohne Fokus.
    static let soft = Color(nsColor: NS.soft)
    /// Terrakotta, nur für das Logo (Wortmarke).
    static let logoAkzent = Color(nsColor: NS.logoAkzent)

    /// Dieselben Farben als `NSColor` (für AppKit-Ansichten wie die Panelliste im Commander).
    enum NS {
        static let bg = NSColor.windowBackgroundColor
        static let surface = NSColor.controlBackgroundColor
        static let ink = NSColor.labelColor
        static let muted = NSColor.secondaryLabelColor
        static let line = NSColor.separatorColor
        static let accent = NSColor.controlAccentColor
        static let soft = NSColor.unemphasizedSelectedContentBackgroundColor
        static let logoAkzent = NSColor(name: nil) { appearance in
            let dunkel = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor(hex: dunkel ? 0xe47a55 : 0xc75d3b)
        }
    }

    /// Radius für Hinweiskästen (wie die Systemsteuerelemente).
    static let radius: CGFloat = 6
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
