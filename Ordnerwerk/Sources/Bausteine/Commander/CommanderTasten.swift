import AppKit

/// Tastenregeln des Commanders (Entwurf 10.9) als reine Funktionen, damit sie ohne Oberfläche getestet werden können.
/// Die Tabelle ruft sie nur auf und tut, was sie sagen.
enum CommanderTasten {
    /// Tastencodes der Funktionstasten (F1 … F10).
    enum Code {
        static let tab: UInt16 = 48, rueck: UInt16 = 51, entfernen: UInt16 = 117, esc: UInt16 = 53
        static let rueckgabe: UInt16 = 36, enter: UInt16 = 76, leer: UInt16 = 49
        static let f2: UInt16 = 120, f3: UInt16 = 99, f4: UInt16 = 118, f5: UInt16 = 96, f6: UInt16 = 97
        static let f7: UInt16 = 98, f8: UInt16 = 100, f9: UInt16 = 101, f10: UInt16 = 109
        static let funktionstasten: Set<UInt16> = [122, f2, f3, f4, f5, f6, f7, f8, f9, f10, 103, 111]
    }

    enum Ergebnis: Equatable {
        /// Ein Befehl; `beendetSuche`: die Schnellsuche ist damit zu Ende.
        case befehl(CommanderBefehl, beendetSuche: Bool)
        /// Die Taste tut nichts (z. B. gehaltene Enter- oder F-Taste).
        case ignorieren
        /// Esc: Schnellsuche beenden, den Rest macht das System.
        case beendeSuche
        /// Das System (Schnellsuche, Tottasten, Eingabemethoden) soll die Taste bekommen. `sucheZeichen`: sie zählt als Zeichen der Suche.
        case system(sucheZeichen: Bool)
    }

    /// Bestätigungsblätter verschlucken gehaltene Enter-/Leertasten (10.9): `NSEvent.isARepeat` bestätigt nie.
    static func blattVerschluckt(keyCode: UInt16, wiederholung: Bool) -> Bool {
        wiederholung && [Code.rueckgabe, Code.enter, Code.leer].contains(keyCode)
    }

    /// Entscheidet über eine Taste. `mods` enthält nur ⌘, ⌥, ⌃, ⇧. `wiederholung` ist `NSEvent.isARepeat`.
    ///
    /// - Gehaltene Enter- und Funktionstasten tun nie etwas (10.9: Type-ahead und festgehaltene Tasten bestätigen nie sofort).
    /// - Leertaste, `+`, `-`, `*` und Rück sind **Zeichen der Suche**, solange eine Schnellsuche läuft („Mein Foto“).
    static func deute(keyCode: UInt16, mods: NSEvent.ModifierFlags, zeichen: String, zeile: Int,
                      wiederholung: Bool, sucheLaeuft: Bool) -> Ergebnis {
        let mods = mods.intersection([.command, .option, .control, .shift])
        let reine = mods.subtracting(.shift).isEmpty      // ohne ⌘, ⌥, ⌃
        let nichts = mods.isEmpty

        if wiederholung, nichts, Code.funktionstasten.contains(keyCode) || keyCode == Code.rueckgabe || keyCode == Code.enter {
            return .ignorieren
        }
        func b(_ x: CommanderBefehl) -> Ergebnis { .befehl(x, beendetSuche: true) }

        switch keyCode {
        case Code.tab: return b(.panelWechseln)
        case Code.f5 where nichts: return b(.kopieren)
        case Code.f6 where nichts: return b(.verschieben)
        case Code.f6 where mods == .shift: return b(.umbenennen)
        case Code.f2 where nichts: return b(.umbenennen)
        case Code.f3 where nichts: return b(.ansehen)
        case Code.f4 where nichts: return b(.oeffnen)
        case Code.f7 where nichts: return b(.ordnerAnlegen)
        case Code.f9 where nichts: return b(.vergleichen)
        case Code.f8 where nichts: return b(.papierkorb)
        case Code.f10 where nichts: return b(.rueckgaengig)
        case Code.rueckgabe, Code.enter:
            if nichts { return b(.betreten(zeile: zeile)) }
        case Code.rueck, Code.entfernen:
            if keyCode == Code.rueck, reine, !sucheLaeuft { return .befehl(.hoch, beendetSuche: false) }
        case Code.esc: return .beendeSuche
        default: break
        }

        // Befehlszeichen nur, wenn keine Schnellsuche läuft; sonst sind sie Zeichen der Suche.
        if reine && !sucheLaeuft {
            switch zeichen {
            case " ": return .befehl(.markierenUndWeiter, beendetSuche: false)
            case "*": return .befehl(.umkehren, beendetSuche: false)
            case "+": return .befehl(.musterMarkieren, beendetSuche: false)
            case "-": return .befehl(.musterAufheben, beendetSuche: false)
            default: break
            }
        }
        var zaehltAlsSuche = false
        if reine, let z = zeichen.unicodeScalars.first, z.value >= 0x20, z.value != 0x7f, !(0xf700...0xf8ff).contains(z.value) {
            zaehltAlsSuche = true
        }
        return .system(sucheZeichen: zaehltAlsSuche)
    }
}

// MARK: Befehlskürzel (⌘ …)

/// Alle Tastenkürzel des Commanders an einer Stelle. Die Tabelle schlägt hier nach (`performKeyEquivalent`); der Test
/// prüft diese Liste gegen die Systemkürzel und auf doppelte Belegung (10.9: „Kürzel gegen Systemkürzel geprüft“).
struct CommanderKuerzel: Equatable, Sendable {
    var name: String
    var keyCode: UInt16
    var mods: NSEvent.ModifierFlags
    /// Nur bei Zeichentasten, deren Lage vom Layout abhängt (z. B. der Punkt bei ⌘⇧.): das Zeichen ohne Umschalttaste.
    var zeichen: String?
    var befehl: @Sendable (Int) -> CommanderBefehl

    static func == (a: Self, b: Self) -> Bool { a.name == b.name && a.keyCode == b.keyCode && a.mods == b.mods }

    static let tabelle: [CommanderKuerzel] = [
        .init(name: "⌘↓ Betreten (auch Pakete)", keyCode: 125, mods: .command, zeichen: nil) { .betretenAuchPaket(zeile: $0) },
        .init(name: "⌘↑ Ordner nach oben", keyCode: 126, mods: .command, zeichen: nil) { _ in .hoch },
        .init(name: "⌘[ Zurück", keyCode: 33, mods: .command, zeichen: nil) { _ in .zurueck },
        .init(name: "⌘] Vor", keyCode: 30, mods: .command, zeichen: nil) { _ in .vor },
        .init(name: "⌘L Pfad eingeben", keyCode: 37, mods: .command, zeichen: nil) { _ in .pfadEingeben },
        .init(name: "⌘R Neu lesen", keyCode: 15, mods: .command, zeichen: nil) { _ in .aktualisieren },
        .init(name: "⌘Z Rückgängig (nur Sitzung)", keyCode: 6, mods: .command, zeichen: nil) { _ in .rueckgaengig },
        .init(name: "⌘Y Ansehen", keyCode: 16, mods: .command, zeichen: nil) { _ in .ansehen },
        .init(name: "⌘⇧. Versteckte", keyCode: 47, mods: [.command, .shift], zeichen: ".") { _ in .versteckteUmschalten },
        .init(name: "⌥⌘1 Sortieren nach Name", keyCode: 18, mods: [.command, .option], zeichen: nil) { _ in .sortieren(.name) },
        .init(name: "⌥⌘2 Sortieren nach Endung", keyCode: 19, mods: [.command, .option], zeichen: nil) { _ in .sortieren(.endung) },
        .init(name: "⌥⌘3 Sortieren nach Größe", keyCode: 20, mods: [.command, .option], zeichen: nil) { _ in .sortieren(.groesse) },
        .init(name: "⌥⌘4 Sortieren nach Datum", keyCode: 21, mods: [.command, .option], zeichen: nil) { _ in .sortieren(.datum) },
    ]

    /// Kürzel, die nur über die Menüleiste laufen (Menü „Commander“), nicht über die Tabelle.
    static let menue: [(name: String, keyCode: UInt16, mods: NSEvent.ModifierFlags)] = [
        ("F2 Umbenennen", CommanderTasten.Code.f2, []), ("F3 Ansehen", CommanderTasten.Code.f3, []),
        ("F4 Öffnen", CommanderTasten.Code.f4, []), ("F5 Kopieren", CommanderTasten.Code.f5, []),
        ("F6 Verschieben", CommanderTasten.Code.f6, []), ("F7 Ordner anlegen", CommanderTasten.Code.f7, []),
        ("F8 Papierkorb", CommanderTasten.Code.f8, []), ("F9 Vergleichen", CommanderTasten.Code.f9, []),
        ("F10 Rückgängig", CommanderTasten.Code.f10, []), ("⌘I Informationen", 34, .command),
        ("⌥⌘Y Betrachter", 16, [.command, .option]),
    ]

    /// Sucht das Kürzel zu einer Taste mit Umschalt-/Befehlstasten. `zeichenOhneMods`: `charactersIgnoringModifiers`.
    static func finde(keyCode: UInt16, mods: NSEvent.ModifierFlags, zeichenOhneMods: String?) -> CommanderKuerzel? {
        let m = mods.intersection([.command, .option, .control, .shift])
        return tabelle.first { k in
            k.mods == m && (k.zeichen.map { $0 == zeichenOhneMods } ?? (k.keyCode == keyCode))
        }
    }

    /// Bekannte Systemkürzel von macOS (Spaces, Mission Control, Spotlight, Bildschirmfoto, App-Wechsel, Fenster …), die der
    /// Commander nicht belegen darf. Entwurf 10.9: `⌃1…⌃4` sind Spaces, deshalb sortieren wir mit `⌥⌘1…4`.
    static let systemKuerzel: [(name: String, keyCode: UInt16, mods: NSEvent.ModifierFlags)] = [
        ("⌃1 Space 1", 18, .control), ("⌃2 Space 2", 19, .control), ("⌃3 Space 3", 20, .control), ("⌃4 Space 4", 21, .control),
        ("⌃← Space links", 123, .control), ("⌃→ Space rechts", 124, .control), ("⌃↑ Mission Control", 126, .control),
        ("⌃↓ Anwendungsfenster", 125, .control), ("⌘Leertaste Spotlight", 49, .command), ("⌃Leertaste Eingabequelle", 49, .control),
        ("⌘Tab App-Wechsel", 48, .command), ("⌘⇧Tab App-Wechsel zurück", 48, [.command, .shift]),
        ("⌘` Fenster wechseln", 50, .command), ("⌘⇧3 Bildschirmfoto", 20, [.command, .shift]),
        ("⌘⇧4 Bildschirmausschnitt", 21, [.command, .shift]), ("⌘⇧5 Bildschirmfoto-Menü", 23, [.command, .shift]),
        ("⌥⌘Esc Sofort beenden", 53, [.command, .option]), ("⌘Q Beenden", 12, .command), ("⌘H Ausblenden", 4, .command),
        ("⌥⌘H Andere ausblenden", 4, [.command, .option]), ("⌘M Minimieren", 46, .command), ("⌘W Fenster schließen", 13, .command),
        ("⌘, Einstellungen", 43, .command), ("⌃⌘Q Bildschirm sperren", 12, [.control, .command]),
        ("⌃⌘Leertaste Emoji", 49, [.control, .command]), ("⌘F3 Schreibtisch zeigen", 99, .command),
        ("⌃F2 Menüleiste", 120, .control), ("⌃F3 Dock", 99, .control),
        ("⌘C Kopieren", 8, .command), ("⌘V Einsetzen", 9, .command), ("⌘X Ausschneiden", 7, .command),
        ("⌘A Alles auswählen", 0, .command), ("⌘N Neu", 45, .command), ("⌘O Öffnen", 31, .command),
        ("⌘P Drucken", 35, .command), ("⌘S Sichern", 1, .command), ("⌘F Suchen", 3, .command),
    ]
}

// MARK: Kontextmenü

/// Die Punkte des Kontextmenüs (Rechtsklick auf eine Zeile) als Daten. Die Tabelle baut daraus das `NSMenu`.
enum CommanderKontextmenue {
    struct Punkt: Equatable {
        var titel: String                  // Schlüssel in Localizable.xcstrings
        var befehl: CommanderBefehl?
        var symbol: String?
        var aktiv = true
        var istTrenner: Bool { befehl == nil }
        static let trenner = Punkt(titel: "", befehl: nil, symbol: nil)
    }

    /// `zeile`: die angeklickte Zeile. „..“ hat kein Menü. Im Papierkorb gibt es kein „In den Papierkorb“ (10.5).
    static func punkte(zeile: Commander.Zeile?, imPapierkorb: Bool, hatAnderesPanel: Bool, nurLesen: Bool) -> [Punkt] {
        guard let e = zeile?.eintrag else { return [] }
        let schreiben = !nurLesen
        var p: [Punkt] = []
        p.append(Punkt(titel: "cmd.ctx.oeffnen", befehl: .oeffnen, symbol: "arrow.up.forward.app"))
        if e.art == .datei || e.art == .symlink || e.istPaket {
            p.append(Punkt(titel: "cmd.ctx.ansehen", befehl: .ansehen, symbol: "eye"))
        }
        if e.art == .datei || e.art == .symlink || e.istPaket {
            p.append(Punkt(titel: "cmd.ctx.betrachter", befehl: .betrachter, symbol: "rectangle.and.hand.point.up.left"))
        }
        p.append(.trenner)
        p.append(Punkt(titel: "cmd.ctx.kopieren", befehl: .kopieren, symbol: "doc.on.doc", aktiv: hatAnderesPanel))
        p.append(Punkt(titel: "cmd.ctx.verschieben", befehl: .verschieben, symbol: "arrow.right.doc.on.clipboard",
                       aktiv: hatAnderesPanel && schreiben && !imPapierkorb))
        p.append(Punkt(titel: "cmd.ctx.umbenennen", befehl: .umbenennen, symbol: "pencil", aktiv: schreiben && !imPapierkorb))
        if !imPapierkorb {
            p.append(Punkt(titel: "cmd.ctx.papierkorb", befehl: .papierkorb, symbol: "trash", aktiv: schreiben))
        }
        p.append(.trenner)
        p.append(Punkt(titel: "cmd.ctx.komprimieren", befehl: .komprimieren, symbol: "doc.zipper"))
        if e.art == .datei && !e.istPaket { p.append(Punkt(titel: "cmd.ctx.metadaten", befehl: .metadaten, symbol: "square.and.pencil")) }
        p.append(Punkt(titel: "cmd.ctx.finder", befehl: .imFinder, symbol: "folder"))
        p.append(Punkt(titel: "cmd.ctx.pfad", befehl: .pfadKopieren, symbol: "link"))
        if e.art == .datei && !e.istPaket { p.append(Punkt(titel: "cmd.ctx.pruefsummen", befehl: .pruefsummen, symbol: "number")) }
        p.append(Punkt(titel: "cmd.ctx.terminal", befehl: .terminalHier, symbol: "terminal"))
        p.append(Punkt(titel: "cmd.ctx.info", befehl: .info, symbol: "info.circle"))
        return p
    }
}

// MARK: F-Tasten-Leiste

/// Die Zellen der F-Leiste unten. F1 (Hilfe) gibt es in der App nicht; die Anleitung liegt als Datei bei.
enum CommanderFTaste: CaseIterable, Identifiable {
    case f2, f3, f4, f5, f6, f7, f8, f9, f10
    var id: Self { self }

    var taste: String {
        switch self {
        case .f2: "F2"; case .f3: "F3"; case .f4: "F4"; case .f5: "F5"; case .f6: "F6"
        case .f7: "F7"; case .f8: "F8"; case .f9: "F9"; case .f10: "F10"
        }
    }
    /// Schlüssel der kurzen Beschriftung (`cmd.f.*`) und des langen Namens für den Hinweis (`cmd.menu.*`).
    var kurz: String {
        switch self {
        case .f2: "cmd.f.f2"; case .f3: "cmd.f.f3"; case .f4: "cmd.f.f4"; case .f5: "cmd.f.f5"; case .f6: "cmd.f.f6"
        case .f7: "cmd.f.f7"; case .f8: "cmd.f.f8"; case .f9: "cmd.f.f9"; case .f10: "cmd.f.f10"
        }
    }
    var lang: String {
        switch self {
        case .f2: "cmd.menu.umbenennen"; case .f3: "cmd.menu.ansehen"; case .f4: "cmd.menu.oeffnen"; case .f5: "cmd.menu.kopieren"
        case .f6: "cmd.menu.verschieben"; case .f7: "cmd.menu.ordneranlegen"; case .f8: "cmd.menu.papierkorb"
        case .f9: "cmd.menu.vergleichen"; case .f10: "cmd.menu.rueckgaengig"
        }
    }
    var befehl: CommanderBefehl {
        switch self {
        case .f2: .umbenennen; case .f3: .ansehen; case .f4: .oeffnen; case .f5: .kopieren; case .f6: .verschieben
        case .f7: .ordnerAnlegen; case .f8: .papierkorb; case .f9: .vergleichen; case .f10: .rueckgaengig
        }
    }
}
