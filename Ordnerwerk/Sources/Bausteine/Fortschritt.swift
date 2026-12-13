import SwiftUI
import Darwin

/// Gemeinsames für die Fortschrittsanzeige beim Packen, Teilen und Entpacken: wie weit ein Werkzeug gerade liest
/// (nur zuschauen, ohne es zu stören), die geschätzte Restzeit und der Balken selbst.

/// Liest, an welcher Stelle ein laufendes Programm in seinen geöffneten Dateien steht. Das ist eine reine Abfrage beim
/// System: Das Programm merkt davon nichts, und es wird keine Datei (auch nicht auf dem NAS) neu eingelesen.
enum Leseposition {
    struct Offen { let pfad: String; let position: Int64; let geraet: UInt32; let inode: UInt64 }

    static func dateien(pid: pid_t) -> [Offen] {
        var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: 128)
        let groesse = Int32(MemoryLayout<proc_fdinfo>.stride * fds.count)
        let n = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &fds, groesse)
        guard n > 0 else { return [] }
        var r: [Offen] = []
        for f in fds.prefix(Int(n) / MemoryLayout<proc_fdinfo>.stride) where f.proc_fdtype == UInt32(PROX_FDTYPE_VNODE) {
            var v = vnode_fdinfowithpath()
            let s = Int32(MemoryLayout<vnode_fdinfowithpath>.size)
            guard proc_pidfdinfo(pid, f.proc_fd, PROC_PIDFDVNODEPATHINFO, &v, s) == s else { continue }
            let pfad = withUnsafeBytes(of: v.pvip.vip_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
            let st = v.pvip.vip_vi.vi_stat
            r.append(Offen(pfad: pfad, position: Int64(v.pfi.fi_offset), geraet: st.vst_dev, inode: st.vst_ino))
        }
        return r
    }

    /// Stelle in einer bestimmten Datei (am Gerät und an der Dateinummer erkannt); `nil`, wenn sie nicht offen ist.
    static func in_(_ datei: String, pid: pid_t) -> Int64? {
        var st = stat()
        guard stat(datei, &st) == 0 else { return nil }
        return dateien(pid: pid).first { $0.inode == UInt64(st.st_ino) && $0.geraet == UInt32(bitPattern: st.st_dev) }?.position
    }
}

/// Liest die Ausgabe eines Programms auf einem eigenen Faden, damit es nie beim Schreiben warten muss.
final class AusgabeLeser: @unchecked Sendable {
    private let fertig = DispatchSemaphore(value: 0)

    init(_ h: FileHandle, lies: @escaping @Sendable (Data) -> Void) {
        let ende = fertig
        let faden = Thread {
            while true {
                let d = h.availableData
                if d.isEmpty { break }
                lies(d)
            }
            ende.signal()
        }
        faden.qualityOfService = .userInitiated
        faden.start()
    }

    /// Nach dem Ende des Programms: auf den Rest der Ausgabe warten.
    func warte() { _ = fertig.wait(timeout: .now() + 5) }
}

/// Schätzt die Restzeit aus dem Tempo der letzten Sekunden. Liefert erst etwas, wenn die Zahl halbwegs taugt.
struct Restzeit {
    static let fenster = 30.0
    static let mindestDauer = 5.0
    static let mindestAnteil = 0.02

    private var start: Double?
    private var proben: [(zeit: Double, bytes: Int64)] = []

    mutating func neu(zeit: Double, bytes: Int64, gesamt: Int64) -> Double? {
        if let l = proben.last, bytes < l.bytes { start = nil; proben = [] }   // neuer Abschnitt
        let beginn = start ?? zeit
        start = beginn
        proben.append((zeit, bytes))
        while proben.count > 2, zeit - proben[1].zeit >= Self.fenster { proben.removeFirst() }
        guard gesamt > 0, bytes < gesamt, zeit - beginn >= Self.mindestDauer,
              Double(bytes) / Double(gesamt) >= Self.mindestAnteil,
              let erste = proben.first, zeit > erste.zeit, bytes > erste.bytes else { return nil }
        let tempo = Double(bytes - erste.bytes) / (zeit - erste.zeit)
        return Double(gesamt - bytes) / tempo
    }

    /// „2 Min., 30 Sek.“ – grob gerundet, damit die Zahl nicht zappelt.
    static func text(_ sekunden: Double) -> String {
        let s: Double
        switch sekunden {
        case ..<60: s = (sekunden / 5).rounded(.up) * 5
        case ..<600: s = (sekunden / 10).rounded() * 10
        default: s = (sekunden / 60).rounded() * 60
        }
        return Duration.seconds(s).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated, maximumUnitCount: 2))
    }
}

/// Balken mit Überschrift, Prozent, verarbeiteter und gesamter Größe und Restzeit. `gesamt` 0 = noch unbekannt.
struct FortschrittsAnzeige: View {
    let titel: LocalizedStringKey
    let fertig: Int64
    let gesamt: Int64
    var rest: Double? = nil
    /// Ohne messbaren Stand (Vorbereiten, Abschließen): laufender Balken ohne Zahlen.
    var unbestimmt = false

    private var anteil: Double { gesamt > 0 ? min(1, max(0, Double(fertig) / Double(gesamt))) : 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(titel).font(.system(size: 13, weight: .medium))
            if unbestimmt || gesamt <= 0 {
                ProgressView().progressViewStyle(.linear)
            } else {
                ProgressView(value: anteil)
                HStack(spacing: 6) {
                    Text("prog.status \(Int(anteil * 100)) \(Anzeige.bytes(min(fertig, gesamt))) \(Anzeige.bytes(gesamt))")
                    if let r = rest {
                        Text(verbatim: "·")
                        if r < 5 { Text("prog.soon") } else { Text("prog.eta \(Restzeit.text(r))") }
                    }
                }
                .font(.system(size: 12)).foregroundStyle(Theme.muted).monospacedDigit()
            }
        }
        .accessibilityElement(children: .combine)
    }
}
