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

        static func name(_ zeile: Substring) -> String {
            var n = zeile.dropFirst(2)
            if n.hasPrefix("./") { n = n.dropFirst(2) }
            return String(n)
        }

        func lies(_ d: Data) {
            schloss.withLock {
                rest.append(d)
                guard let ende = rest.lastIndex(of: 10) else { return }
                let ganz = String(decoding: rest[rest.startIndex..<ende], as: UTF8.self)
                rest = Data(rest[rest.index(after: ende)...])
                for zeile in ganz.split(separator: "\n") {
                    if zeile.hasPrefix("a ") {
                        if let g = groessen[Self.name(zeile)] { erledigt += g }
                        else if zeile.contains(": ") { merke(String(zeile.dropFirst(2))) }   // „a Name: Meldung“
                    } else { merke(String(zeile)) }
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
                let z = String(decoding: rest, as: UTF8.self)
                guard z.hasPrefix("a ") else { return nil }
                let n = Self.name(z[...])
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
