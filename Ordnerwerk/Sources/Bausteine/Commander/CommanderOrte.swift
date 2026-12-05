import Foundation
import SwiftUI

/// Orte für die Ortsauswahl (Volumes, Benutzerordner, Standardordner). Nur Pfade; liest nur, ob es sie gibt.
enum CommanderOrte {
    struct Ort: Identifiable, Equatable {
        var id: String { pfad }
        /// Schlüssel für einen übersetzten Titel; sonst `name` (Volume-Name).
        var titelSchluessel: String?
        var name: String?
        var pfad: String
        var symbol: String
    }

    static func standard(home: String = NSHomeDirectory()) -> [Ort] {
        var l: [Ort] = [
            Ort(titelSchluessel: "cmd.ort.home", pfad: home, symbol: "house"),
            Ort(titelSchluessel: "cmd.ort.desktop", pfad: home + "/Desktop", symbol: "menubar.dock.rectangle"),
            Ort(titelSchluessel: "cmd.ort.documents", pfad: home + "/Documents", symbol: "doc"),
            Ort(titelSchluessel: "cmd.ort.downloads", pfad: home + "/Downloads", symbol: "arrow.down.circle"),
            Ort(titelSchluessel: "cmd.ort.applications", pfad: "/Applications", symbol: "square.grid.2x2"),
        ]
        let icloud = home + "/Library/Mobile Documents/com~apple~CloudDocs"
        l.append(Ort(titelSchluessel: "cmd.ort.icloud", pfad: icloud, symbol: "icloud"))
        l.append(Ort(titelSchluessel: "cmd.ort.trash", pfad: home + "/.Trash", symbol: "trash"))
        return l.filter { FileManager.default.fileExists(atPath: $0.pfad) }
    }

    /// Eingebundene Laufwerke (ohne versteckte). Das Systemvolume heißt „/“.
    static func volumes() -> [Ort] {
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: [.volumeNameKey],
                                                          options: [.skipHiddenVolumes]) ?? []
        var l: [Ort] = [Ort(titelSchluessel: "cmd.ort.system", pfad: "/", symbol: "internaldrive")]
        for u in urls where u.path != "/" {
            let name = (try? u.resourceValues(forKeys: [.volumeNameKey]))?.volumeName ?? u.lastPathComponent
            l.append(Ort(name: name, pfad: u.path, symbol: "externaldrive"))
        }
        return l
    }
}
