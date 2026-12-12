import SwiftUI
import AppKit

/// Symbol in der Menüleiste (Standard: aus, einschaltbar in den Einstellungen). Zeigt nur den Stand der geplanten Aufträge
/// und öffnet Fenster; es kopiert und löscht nichts.
enum MenueLeiste {
    static let schluessel = "menueleiste.zeigen"

    /// Eine Zeile je Auftrag mit eingeschaltetem Zeitplan.
    struct Zeile: Equatable, Identifiable {
        enum Stand: Equatable { case ok, fehler, ueberfaellig, offen }
        var id: UUID
        var name: String
        var stand: Stand
        var letzter: Date?
        var naechster: Date?
    }

    /// Reine Zusammenstellung aus Aufträgen und Verlauf (testbar).
    static func zeilen(auftraege: [Auftrag], eintraege: [LaufEintrag], jetzt: Date = Date(), kalender: Calendar = .current) -> [Zeile] {
        auftraege.filter { $0.zeitplan.aktiv }.map { a in
            let meine = eintraege.filter { $0.auftragID == a.id }
            // „Übersprungen“ (es lief schon etwas anderes) sagt nichts über den Stand der Sicherung.
            let letzter = meine.filter { $0.ergebnis != .uebersprungen }.max { $0.start < $1.start }
            let erfolg = Ueberfaellig.letzterErfolg(auftragID: a.id, eintraege: eintraege)
            let stand: Zeile.Stand
            if Ueberfaellig.istUeberfaellig(plan: a.zeitplan, letzterErfolg: erfolg, jetzt: jetzt) { stand = .ueberfaellig }
            else if let l = letzter, l.ergebnis == .fehler || l.ergebnis == .abgebrochen || l.ergebnis == .zielFehlt { stand = .fehler }
            else if letzter?.ergebnis == .ok { stand = .ok }
            else { stand = .offen }
            return Zeile(id: a.id, name: a.name, stand: stand, letzter: letzter?.start, naechster: a.zeitplan.naechsterStart(nach: jetzt, kalender: kalender))
        }
    }
}

/// Schalter „Symbol in der Menüleiste“ (Standard: aus). Eigenes Objekt statt `@AppStorage`, weil `@AppStorage` zusammen mit `MenuBarExtra(isInserted:)` die Szenen endlos neu berechnete.
@MainActor @Observable
final class MenueLeisteEinstellung {
    static let shared = MenueLeisteEinstellung()
    private let vorgaben: UserDefaults
    init(vorgaben: UserDefaults = .standard) { self.vorgaben = vorgaben; an = vorgaben.bool(forKey: MenueLeiste.schluessel) }
    var an: Bool { didSet { if an != oldValue { vorgaben.set(an, forKey: MenueLeiste.schluessel) } } }
}

/// Das Symbol selbst: Ordner, mit Warndreieck, wenn etwas überfällig ist oder der letzte Lauf fehlschlug.
struct MenueLeisteSymbol: View {
    @Environment(AuftragsSpeicher.self) private var speicher

    var body: some View {
        Image(systemName: UeberfaelligStatus.shared.warnt ? "exclamationmark.triangle" : "folder")
            .task {
                while !Task.isCancelled {
                    UeberfaelligStatus.shared.aktualisieren(auftraege: speicher.auftraege)
                    try? await Task.sleep(for: .seconds(300))
                }
            }
    }
}

struct MenueLeisteInhalt: View {
    @Environment(AuftragsSpeicher.self) private var speicher
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let zeilen = UeberfaelligStatus.shared.zeilen
        if zeilen.isEmpty {
            Text("mb.keine")
        } else {
            ForEach(zeilen) { z in
                Text(beschriftung(z))
            }
        }
        Divider()
            .onAppear { UeberfaelligStatus.shared.aktualisieren(auftraege: speicher.auftraege) }
        Button("mb.oeffnen") { hauptfensterZeigen(nil) }
        Button("mb.zeitplan") { hauptfensterZeigen(.zeitplan) }
        Button("mb.betrachter") { NSApp.activate(ignoringOtherApps: true); openWindow(id: "betrachter") }
        Divider()
        Button("mb.beenden") { NSApp.terminate(nil) }
    }

    private func beschriftung(_ z: MenueLeiste.Zeile) -> String {
        let status: String
        switch z.stand {
        case .ok: status = tr("mb.ok")
        case .fehler: status = tr("mb.fehler")
        case .ueberfaellig: status = tr("mb.ueberfaellig")
        case .offen: status = tr("mb.offen")
        }
        var t = "\(z.name): \(status)"
        if let l = z.letzter { t += " · " + tr("mb.letzter \(l.formatted(date: .abbreviated, time: .shortened))") }
        return t
    }

    private func hauptfensterZeigen(_ b: Baustein?) {
        NSApp.activate(ignoringOtherApps: true)
        // Das Hauptfenster an seiner Kennung erkennen (nicht Betrachter, Info oder Anleitung); nur wenn es keins gibt, ein neues öffnen.
        if let w = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix("haupt") == true || ($0.title == "Ordnerwerk" && $0.canBecomeMain) }) {
            if w.isMiniaturized { w.deminiaturize(nil) }
            w.makeKeyAndOrderFront(nil)
        } else {
            openWindow(id: "haupt")
        }
        if let b {
            // Das Hauptfenster ist vielleicht erst im Entstehen: kurz warten, dann den Baustein wählen.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { NotificationCenter.default.post(name: .ordnerwerkZeige, object: b.rawValue) }
        }
    }
}
