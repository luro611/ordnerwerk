import Foundation
import Darwin

/// Erkennt Dateien aus dem Journal wieder (ENTWURF 10.15 O2, O3): erst das Volume über die **UUID** finden, dann dessen
/// heutigen Einhängepunkt und `st_dev` nehmen. `st_dev` allein gilt nur innerhalb eines Laufs.
enum CommanderIdentitaet {
    enum Befund: Equatable, Sendable {
        case gleich(Commander.Kennung)
        case anders(Commander.Kennung)
        case fehlt
        /// Das Volume mit dieser UUID ist nicht eingebunden: nichts tun.
        case nichtAngeschlossen
        /// Kein UUID und anderes `st_dev` als im Journal: kein Raten.
        case unklar
    }

    struct Ort: Equatable, Sendable {
        var pfad: Commander.Pfad
        var dauerhafteIDs: Bool
    }

    enum Aufloesung: Equatable, Sendable {
        case ort(Ort)
        case nichtAngeschlossen
        case unklar
    }

    /// Setzt UUID und Einhängepunkt in eine frisch gelesene Kennung (für das Journal). `cache` je Gerät.
    final class VolumeCache: @unchecked Sendable {
        private var m: [Int32: (uuid: String?, mount: String)] = [:]
        private let lock = NSLock()
        func info(geraet: Int32, pfad: Commander.Pfad, volumes: VolumeAuskunft) -> (uuid: String?, mount: String) {
            lock.lock(); defer { lock.unlock() }
            if let i = m[geraet] { return i }
            let f = volumes.faehigkeiten(fuer: pfad.text)
            let i = (f.volumeUUID, f.mountpunkt)
            m[geraet] = i
            return i
        }
    }

    static func mitVolume(_ k: Commander.Kennung, bei pfad: Commander.Pfad, volumes: VolumeAuskunft, cache: VolumeCache) -> Commander.Kennung {
        var r = k
        let i = cache.info(geraet: k.geraet, pfad: pfad, volumes: volumes)
        r.volumeUUID = i.uuid
        r.mountpunkt = i.mount
        return r
    }

    /// Der heutige Ort eines Journalpfads.
    static func aufloesen(_ pfad: Commander.Pfad, kennung k: Commander.Kennung, volumes: VolumeAuskunft) -> Aufloesung {
        if let uuid = k.volumeUUID {
            guard let v = volumes.volume(mitUUID: uuid) else { return .nichtAngeschlossen }
            var neu = pfad
            if let alt = k.mountpunkt, alt != v.mountpunkt {
                let a = Commander.Pfad(alt)
                if pfad == a { neu = Commander.Pfad(v.mountpunkt) }
                else if pfad.liegtUnter(a) {
                    let rest = Array(pfad.bytes[(a.bytes == [0x2f] ? 1 : a.bytes.count + 1)...])
                    neu = Commander.Pfad(v.mountpunkt).anhaengen(rest)
                }
            }
            return .ort(Ort(pfad: neu, dauerhafteIDs: v.dauerhafteIDs))
        }
        var v = volumes.faehigkeiten(fuer: pfad.text)
        // `statfs` scheitert, wenn die Datei fehlt: mit Freigabe den nächsten vorhandenen Ordner darüber fragen.
        if k.freigabe != nil {
            var p = pfad
            while v.geraet == nil && p.bytes.count > 1 { p = p.eltern; v = volumes.faehigkeiten(fuer: p.text) }
        }
        if let soll = k.freigabe {
            // Dieselbe Freigabe am selben Pfad zählt; `st_dev` ändert sich bei jedem neuen Einbinden.
            if v.freigabe != soll { return .unklar }
        } else if let g = v.geraet, g != k.geraet { return .unklar }
        return .ort(Ort(pfad: pfad, dauerhafteIDs: v.dauerhafteIDs))
    }

    /// Ist am Journalpfad heute noch dasselbe Objekt im selben Zustand?
    static func pruefe(_ pfad: Commander.Pfad, journal k: Commander.Kennung, fs: CommanderDateisystem,
                       volumes: VolumeAuskunft) throws -> (Befund, Commander.Pfad) {
        switch aufloesen(pfad, kennung: k, volumes: volumes) {
        case .nichtAngeschlossen: return (.nichtAngeschlossen, pfad)
        case .unklar: return (.unklar, pfad)
        case .ort(let o):
            guard let jetzt = try fs.kennung(o.pfad) else { return (.fehlt, o.pfad) }
            return (jetzt.gleich(wie: k, inodeZaehlt: o.dauerhafteIDs) ? .gleich(jetzt) : .anders(jetzt), o.pfad)
        }
    }
}
