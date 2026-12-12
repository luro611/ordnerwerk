import SwiftUI
import AppKit
import Observation

/// Der Ordnerbaum links: Favoriten und eingehängte Laufwerke. Unterordner werden erst beim Aufklappen im Hintergrund gelesen.
@MainActor @Observable
final class BetrachterBaumModell {
    struct Ort: Identifiable, Equatable, Sendable {
        var id: String { pfad }
        let pfad: String
        let name: String
        let symbol: String
    }

    private(set) var favoriten: [Ort] = []
    private(set) var laufwerke: [Ort] = []
    /// Gelesene Unterordner je Ordner; `nil` (Eintrag fehlt): noch nicht gelesen.
    private(set) var kinder: [String: [Ort]] = [:]
    /// Aufgeklappte Zeilen (Kennung aus Ausgangspunkt und Ordner, damit derselbe Ordner an zwei Stellen getrennt bleibt).
    var offen: Set<String> = []
    /// Die angeklickte Zeile.
    var gewaehlt: String?

    nonisolated static func zeile(_ wurzel: String, _ pfad: String) -> String { wurzel + "\n" + pfad }
    nonisolated static func pfad(zeile: String) -> String { String(zeile.split(separator: "\n").last ?? "") }
    @ObservationIgnored private var liest: Set<String> = []
    private static let schlange = DispatchQueue(label: "de.lurohome.ordnerwerk.betrachter.baum", qos: .userInitiated, attributes: .concurrent)

    func ladeOrte() {
        let fm = FileManager.default
        var f: [Ort] = []
        let feste: [(FileManager.SearchPathDirectory, String)] = [(.picturesDirectory, "photo"), (.desktopDirectory, "menubar.dock.rectangle"),
                                                                 (.documentDirectory, "doc"), (.downloadsDirectory, "arrow.down.circle"),
                                                                 (.moviesDirectory, "film")]
        for (art, symbol) in feste {
            // Nur der Name: die Ordner selbst werden erst beim Aufklappen gelesen (dann fragt macOS um Erlaubnis).
            if let u = fm.urls(for: art, in: .userDomainMask).first { f.append(Ort(pfad: u.path, name: fm.displayName(atPath: u.path), symbol: symbol)) }
        }
        let home = fm.homeDirectoryForCurrentUser.path
        f.append(Ort(pfad: home, name: fm.displayName(atPath: home), symbol: "house"))
        favoriten = f
        Self.schlange.async { [weak self] in
            let v = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: [.volumeLocalizedNameKey, .volumeIsLocalKey], options: [.skipHiddenVolumes]) ?? []
            let orte = v.map { u -> Ort in
                let w = try? u.resourceValues(forKeys: [.volumeLocalizedNameKey, .volumeIsLocalKey])
                return Ort(pfad: u.path, name: w?.volumeLocalizedName ?? u.lastPathComponent, symbol: w?.volumeIsLocal == false ? "network" : "internaldrive")
            }
            #if DEBUG
            // Für Anleitungsbilder: keine eigenen Laufwerksnamen im Bild.
            let gezeigt = ProcessInfo.processInfo.environment["ORDNERWERK_OHNE_LAUFWERKE"] == "1" ? orte.filter { $0.pfad == "/" } : orte
            #else
            let gezeigt = orte
            #endif
            Task { @MainActor in self?.laufwerke = gezeigt }
        }
    }

    func lade(_ pfad: String) {
        guard kinder[pfad] == nil, !liest.contains(pfad) else { return }
        liest.insert(pfad)
        Self.schlange.async { [weak self] in
            let u = Betrachter.unterordner(URL(fileURLWithPath: pfad, isDirectory: true)) ?? []
            let orte = u.map { Ort(pfad: $0.path, name: FileManager.default.displayName(atPath: $0.path), symbol: "folder") }
            Task { @MainActor in self?.liest.remove(pfad); self?.kinder[pfad] = orte }
        }
    }

    func neuLesen() {
        kinder = [:]; liest = []
        ladeOrte()
        for z in offen { lade(Self.pfad(zeile: z)) }
    }

    /// Der nächstgelegene Ausgangspunkt, unter dem der Ordner liegt.
    private func wurzel(fuer ziel: String) -> String? {
        (favoriten + laufwerke).map(\.pfad).filter { ziel == $0 || ziel.hasPrefix($0 == "/" ? "/" : $0 + "/") }
            .max { $0.count < $1.count }
    }

    /// Welche Zeile zum Ordner gehört: die angeklickte, sonst die unter dem nächstgelegenen Ausgangspunkt.
    func zeile(fuer ziel: String) -> String? {
        if let g = gewaehlt, Self.pfad(zeile: g) == ziel { return g }
        return wurzel(fuer: ziel).map { Self.zeile($0, ziel) }
    }

    /// Klappt den Weg zum Ordner auf.
    func zeige(_ ziel: String) {
        guard let w = wurzel(fuer: ziel), gewaehlt.map(Self.pfad(zeile:)) != ziel else { return }
        for p in Betrachter.vorfahren(von: ziel, ab: w) { offen.insert(Self.zeile(w, p)); lade(p) }
    }
}

struct BetrachterBaum: View {
    let modell: BetrachterModell
    let baum: BetrachterBaumModell

    var body: some View {
        ScrollViewReader { rolle in
            List(selection: Binding<String?>(get: { modell.ordner.flatMap { baum.zeile(fuer: $0.path) } }, set: { z in
                guard let z else { return }
                baum.gewaehlt = z
                let p = BetrachterBaumModell.pfad(zeile: z)
                guard p != modell.ordner?.path || modell.gross else { return }
                modell.zeige(ordner: URL(fileURLWithPath: p, isDirectory: true))
            })) {
                Section("btr.favoriten") { ForEach(baum.favoriten) { Zweig(ort: $0, wurzel: $0.pfad, baum: baum) } }
                Section("btr.laufwerke") { ForEach(baum.laufwerke) { Zweig(ort: $0, wurzel: $0.pfad, baum: baum) } }
            }
            .listStyle(.sidebar)
            .onChange(of: modell.ordner, initial: true) {
                guard let p = modell.ordner?.path else { return }
                baum.zeige(p)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { if let z = baum.zeile(fuer: p) { rolle.scrollTo(z) } }
            }
        }
        .task { baum.ladeOrte(); if let p = modell.ordner?.path { baum.zeige(p) } }
        // Die Laufwerke kommen erst kurz danach; dann den Weg noch einmal aufklappen.
        .onChange(of: baum.laufwerke) { if let p = modell.ordner?.path { baum.zeige(p) } }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didMountNotification)) { _ in baum.neuLesen() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didUnmountNotification)) { _ in baum.neuLesen() }
    }

    private struct Zweig: View {
        let ort: BetrachterBaumModell.Ort
        let wurzel: String
        let baum: BetrachterBaumModell

        private var zeile: String { BetrachterBaumModell.zeile(wurzel, ort.pfad) }

        var body: some View {
            DisclosureGroup(isExpanded: Binding(get: { baum.offen.contains(zeile) }, set: { an in
                if an { baum.offen.insert(zeile); baum.lade(ort.pfad) } else { baum.offen.remove(zeile) }
            })) {
                if let k = baum.kinder[ort.pfad] {
                    ForEach(k) { Zweig(ort: $0, wurzel: wurzel, baum: baum) }
                } else {
                    ProgressView().controlSize(.small).onAppear { baum.lade(ort.pfad) }
                }
            } label: {
                Label(ort.name, systemImage: ort.symbol).lineLimit(1).help(ort.pfad)
            }
            .tag(zeile)
            .id(zeile)
        }
    }
}
