import Foundation

/// Baustein „Platzbelegung“: misst, welche Ordner und Dateien den meisten Platz belegen. Verändert nichts.
enum Platzbelegung {
    /// Ein Eintrag der Rangliste (Ordner, Datei oder Paket).
    struct Knoten: Identifiable, Sendable {
        let id = UUID()
        let name: String
        let pfad: String
        let istOrdner: Bool
        /// Ordner mit Endung wie `.app`: wird als eine Zeile gezeigt, ohne Inhalt.
        let istPaket: Bool
        /// Belegter Platz auf der Platte (`st_blocks`), Hardlinks nur einmal.
        var bytes: Int64
        /// Anzahl Dateien darin (bei einer Datei 1).
        var dateien: Int
        /// Größte zuerst. Bei sehr vielen Einträgen die größten `maxKinder`, der Rest steht in `rest`.
        var kinder: [Knoten]
        var rest: Rest?
    }
    struct Rest: Sendable { var anzahl: Int; var bytes: Int64 }

    struct Fortschritt: Sendable { var dateien: Int; var bytes: Int64; var pfad: String }

    static let maxKinder = 300
    static let paketEndungen: Set<String> = ["app", "bundle", "framework", "plugin", "kext", "xpc", "appex", "photoslibrary", "musiclibrary", "tvlibrary", "pkg", "rtfd", "xcodeproj", "xcworkspace"]

    /// Messen. Bleibt auf dem Volume der Wurzel, folgt keinen Symlinks, zählt Hardlinks einmal.
    static func messen(wurzel: URL, abbruch: () -> Bool = { Task.isCancelled },
                       fortschritt: (Fortschritt) -> Void = { _ in }) throws -> Knoten {
        var sicht = Sicht()
        var st = stat()
        // Eine als Symlink gewählte Wurzel würde sonst als leere Datei gemessen.
        let wurzel = URL(fileURLWithPath: echterPfad(wurzel))
        guard lstat(wurzel.path, &st) == 0 else { throw CocoaError(.fileReadNoSuchFile) }
        let wurzelGeraet = st.st_dev
        var gemeldet = Date.distantPast
        func melde(_ p: String) {
            let jetzt = Date()
            if jetzt.timeIntervalSince(gemeldet) > 0.2 {
                gemeldet = jetzt
                fortschritt(Fortschritt(dateien: sicht.dateien, bytes: sicht.bytes, pfad: p))
            }
        }
        func messe(_ pfad: String, _ name: String, _ st: stat) throws -> Knoten {
            if abbruch() { throw CancellationError() }
            let typ = st.st_mode & S_IFMT
            if typ != S_IFDIR {
                let b = sicht.zaehle(st)
                if b > 0 || typ == S_IFREG { sicht.dateien += 1; sicht.bytes += b }
                melde(pfad)
                return Knoten(name: name, pfad: pfad, istOrdner: false, istPaket: false, bytes: b, dateien: 1, kinder: [], rest: nil)
            }
            let paket = paketEndungen.contains((name as NSString).pathExtension.lowercased())
            var summe = sicht.zaehle(st)   // der Ordner selbst belegt auch Blöcke
            var dateien = 0
            var kinder: [Knoten] = []
            let namen = (try? FileManager.default.contentsOfDirectory(atPath: pfad)) ?? []
            for n in namen {
                let p = pfad + "/" + n
                var cs = stat()
                guard lstat(p, &cs) == 0 else { continue }
                if (cs.st_mode & S_IFMT) == S_IFDIR && cs.st_dev != wurzelGeraet { continue }   // anderes Volume
                let k = try messe(p, n, cs)
                summe += k.bytes
                dateien += k.dateien
                kinder.append(k)
            }
            kinder.sort { $0.bytes != $1.bytes ? $0.bytes > $1.bytes : $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            var rest: Rest?
            if paket { kinder = [] }
            else if kinder.count > maxKinder {
                let abgeschnitten = kinder[maxKinder...]
                rest = Rest(anzahl: abgeschnitten.count, bytes: abgeschnitten.reduce(0) { $0 + $1.bytes })
                kinder = Array(kinder[..<maxKinder])
            }
            return Knoten(name: name, pfad: pfad, istOrdner: true, istPaket: paket, bytes: summe, dateien: dateien, kinder: kinder, rest: rest)
        }
        return try messe(wurzel.path, wurzel.lastPathComponent.isEmpty ? wurzel.path : wurzel.lastPathComponent, st)
    }

    /// Merkt sich schon gezählte Hardlinks.
    private struct Sicht {
        var gesehen = Set<Inode>()
        var dateien = 0
        var bytes: Int64 = 0
        struct Inode: Hashable { let dev: Int32; let ino: UInt64 }
        /// Belegte Bytes dieses Eintrags; ein weiterer Hardlink auf denselben Inode zählt 0.
        mutating func zaehle(_ st: stat) -> Int64 {
            if (st.st_mode & S_IFMT) != S_IFDIR, st.st_nlink > 1 {
                if !gesehen.insert(Inode(dev: st.st_dev, ino: UInt64(st.st_ino))).inserted { return 0 }
            }
            return Int64(st.st_blocks) * 512
        }
    }
}
