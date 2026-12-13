import Foundation

extension Komprimieren {
    /// Wie weit der Lauf ist. `gesamt` sind beim Packen die Bytes der Quellen, beim Zerlegen die des ZIP.
    struct Stand: Sendable, Equatable {
        enum Phase: Sendable, Equatable { case packen, abschliessen, zerlegen }
        var phase: Phase
        var fertig: Int64
        var gesamt: Int64
    }

    /// Liest die Liste, die `bsdtar -v` schreibt: „a Name“ beim Anfang eines Eintrags, den Zeilenumbruch erst, wenn er
    /// ganz gepackt ist. So weiß man, was fertig ist und welche Datei gerade läuft.
    final class BsdtarListe: @unchecked Sendable {
        private let schloss = NSLock()
        private let groessen: [String: Int64]
        private var rest = Data()
        private var erledigt: Int64 = 0
        private var fehler: [String] = []

        init(groessen: [String: Int64]) { self.groessen = groessen }

        /// Der Name aus einer Zeile „a Name“. Gearbeitet wird mit Bytes: `bsdtar` druckt bei manchen Zeichen (z. B. in
        /// Emoji-Namen) nur einen Teil als Text und den Rest als „\ooo“; erst zusammen ergeben sie wieder das Zeichen.
        static func name<Z: Collection<UInt8>>(_ zeile: Z) -> String {
            var n = Array(zeile.dropFirst(2))
            if n.starts(with: [46, 47]) { n.removeFirst(2) }   // „./“
            return String(decoding: entschluesselt(n), as: UTF8.self)
        }

        /// `bsdtar` schreibt „\\“ für „\“, „\t“ für Tabulator und „\ooo“ (oktal) für Bytes, die es nicht druckt.
        static func entschluesselt(_ b: [UInt8]) -> [UInt8] {
            guard b.contains(92) else { return b }
            var r: [UInt8] = []
            var i = 0
            let steuer: [UInt8: UInt8] = [97: 7, 98: 8, 102: 12, 110: 10, 114: 13, 116: 9, 118: 11, 92: 92]
            while i < b.count {
                if b[i] == 92, i + 3 < b.count, b[(i + 1)...(i + 3)].allSatisfy({ (48...55).contains($0) }) {
                    r.append(UInt8(truncatingIfNeeded: (Int(b[i + 1]) - 48) * 64 + (Int(b[i + 2]) - 48) * 8 + Int(b[i + 3]) - 48))
                    i += 4
                } else if b[i] == 92, i + 1 < b.count, let z = steuer[b[i + 1]] {
                    r.append(z); i += 2
                } else {
                    r.append(b[i]); i += 1
                }
            }
            return r
        }

        private static let anfang = Data("a ".utf8)
        private static let meldung = Data("bsdtar: ".utf8)

        func lies(_ d: Data) {
            schloss.withLock {
                rest.append(d)
                guard let ende = rest.lastIndex(of: 10) else { return }
                let ganz = Data(rest[rest.startIndex..<ende])
                rest = Data(rest[rest.index(after: ende)...])
                for var zeile in ganz.split(separator: 10) {
                    // Fehlt beim Lesen etwas, hängt die Meldung ohne Umbruch hinter „a Name“.
                    if zeile.starts(with: Self.anfang), let m = zeile.range(of: Self.meldung) {
                        merke(String(decoding: zeile[m.lowerBound...], as: UTF8.self)); zeile = zeile[..<m.lowerBound]
                    }
                    if zeile.starts(with: Self.anfang) {
                        let n = Self.name(zeile)
                        if let g = groessen[n] { erledigt += g }
                        else if n.contains(": ") { merke(n) }   // „a Name: Meldung“
                    } else if !zeile.isEmpty { merke(String(decoding: zeile, as: UTF8.self)) }
                }
            }
        }
        private func merke(_ s: String) { if fehler.count < 5 { fehler.append(s) } }

        /// Die ersten Meldungen (ohne die Dateiliste), auch eine letzte Zeile ohne Umbruch.
        var meldungen: [String] {
            schloss.withLock {
                let offen = String(decoding: rest, as: UTF8.self)
                return offen.isEmpty || offen.hasPrefix("a ") || fehler.count >= 5 ? fehler : fehler + [offen]
            }
        }
        var fertigeBytes: Int64 { schloss.withLock { erledigt } }
        /// Die Datei, die gerade gepackt wird, mit ihrer Größe.
        var laufend: (name: String, groesse: Int64)? {
            schloss.withLock {
                guard rest.starts(with: Self.anfang) else { return nil }
                let n = Self.name(rest)
                return groessen[n].map { (n, $0) }
            }
        }

        /// Fertige Dateien plus die Stelle in der laufenden.
        func gepackt(pid: pid_t) -> Int64 {
            guard let l = laufend, l.groesse > 0 else { return fertigeBytes }
            let ende = "/" + l.name
            let position = Leseposition.dateien(pid: pid).first { $0.pfad.hasSuffix(ende) }?.position ?? 0
            return fertigeBytes + min(max(0, position), l.groesse)
        }
    }
}
