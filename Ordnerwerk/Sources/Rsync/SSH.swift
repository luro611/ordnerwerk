import Foundation
import CryptoKit

/// SSH-Ziele (Entwurf: ENTWURF-SSH.md, geprüft von Opus am 11.12.2026). Nur Mac → Server, nur Kopieren im Modus „Spiegel“.
/// Der Server-Pfad steht hier und **nicht** in `Auftrag.ziel` (das bleibt leer): So behandelt keine Stelle der App den
/// Server-Pfad als lokalen Ordner (Markierung, Papierkorb, Stände, Wiederherstellen, Prüfen).
struct SSHZiel: Codable, Equatable, Sendable {
    var host = ""
    var benutzer = ""
    var port = 22
    /// Absoluter Ordner auf dem Server.
    var pfad = ""

    enum Fehler: Error, Equatable { case host, benutzer, port, pfad, ordner, schluesselFehlt, nichtVertraut }

    /// Systemordner, in denen nie gesichert wird (auch nicht darunter).
    private static let gesperrteBaeume = ["/etc/ssh", "/usr/bin", "/usr/sbin", "/usr/lib", "/bin", "/sbin", "/boot", "/proc", "/sys", "/dev"]

    private static let gesperrteWurzeln: Set<String> = ["bin", "boot", "dev", "etc", "lib", "lib64", "proc", "root", "run", "sbin", "sys", "usr", "var"]

    static func gueltigerHost(_ h: String) -> Bool {
        guard !h.isEmpty, h.count <= 253, !h.hasPrefix("-") else { return false }
        if h.contains(":") { return h.allSatisfy { $0.isASCII && ($0.isHexDigit || $0 == ":") } && h.contains { $0 != ":" } }
        guard let erst = h.first, let letzt = h.last, erst.isASCII, letzt.isASCII, erst.isLetter || erst.isNumber, letzt.isLetter || letzt.isNumber else { return false }
        return h.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") }
    }

    static func gueltigerBenutzer(_ b: String) -> Bool {
        guard !b.isEmpty, b.count <= 64, !b.hasPrefix("-") else { return false }
        return b.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "_" || $0 == "-") }
    }

    static func gueltigerPfad(_ p: String) -> Bool {
        guard p.hasPrefix("/"), p != "/", p.utf8.count <= 1024 else { return false }
        if p.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7f }) { return false }
        let teile = p.split(separator: "/", omittingEmptySubsequences: true)
        if teile.isEmpty || teile.contains("..") || teile.contains(".") { return false }
        if let erst = teile.first, teile.count == 1, gesperrteWurzeln.contains(String(erst)) { return false }
        let sauber = "/" + teile.joined(separator: "/")
        if gesperrteBaeume.contains(where: { sauber == $0 || sauber.hasPrefix($0 + "/") }) { return false }
        return true
    }

    /// Anmeldung als `root` ist erlaubt, soll aber auffallen (die Oberfläche warnt).
    var istRoot: Bool { benutzer == "root" }

    func pruefen() throws {
        guard Self.gueltigerHost(host) else { throw Fehler.host }
        guard Self.gueltigerBenutzer(benutzer) else { throw Fehler.benutzer }
        guard (1...65535).contains(port) else { throw Fehler.port }
        guard Self.gueltigerPfad(pfad) else { throw Fehler.pfad }
    }

    /// Kurztext für Anzeige, Protokoll und den Schlüssel des Vergleichs (Server, Benutzer, Port, Pfad).
    var kennung: String { "ssh:\(benutzer)@\(host):\(port)\(pfad)" }
    var anzeige: String { "\(benutzer)@\(host):\(pfad)" + (port == 22 ? "" : " (Port \(port))") }
}

extension Auftrag {
    /// Ziel gesetzt (lokaler Ordner oder Server)?
    var hatZiel: Bool { ssh != nil || !ziel.isEmpty }
    var zielAnzeige: String { ssh?.anzeige ?? ziel }

    /// Name des Eintrags in der SSH-Konfiguration dieses Auftrags (Host und Benutzer stehen nie in der Befehlszeile).
    var sshAlias: String { "ow-" + id.uuidString.lowercased() }
}

extension RsyncArguments {
    /// Alles, was rsync für ein SSH-Ziel braucht. Host und Benutzer stehen in der Konfigurationsdatei, nicht hier.
    struct SSHVerbindung: Equatable {
        var alias: String
        var konfig: String
        var pfad: String
    }
}

enum SSHDateien {
    static let ssh = "/usr/bin/ssh"
    static let keygen = "/usr/bin/ssh-keygen"
    static let keyscan = "/usr/bin/ssh-keyscan"
    /// Exit-Codes von rsync, die bei einem Server „Verbindung verloren“ oder „Anmeldung fehlgeschlagen“ bedeuten.
    static let verbindungsCodes: Set<Int32> = [12, 30, 255]

    /// Ordner ohne Leerzeichen im Pfad (rsync zerlegt den Wert von `-e` an Leerzeichen).
    static var ordner: String { NSHomeDirectory() + "/.ordnerwerk-ssh" }
    static var knownHosts: String { ordner + "/known_hosts" }
    static var schluessel: String { ordner + "/id_ordnerwerk" }
    static func konfig(_ a: Auftrag) -> String { ordner + "/auftrag-\(a.id.uuidString.lowercased()).conf" }

    /// Legt den Ordner (0700) und `known_hosts` (0600) an und prüft Besitzer und Rechte. Kein Symlink erlaubt.
    static func bereit(ordner: String = SSHDateien.ordner) throws {
        guard !ordner.contains(" ") else { throw SSHZiel.Fehler.ordner }
        let fm = FileManager.default
        var st = stat()
        if lstat(ordner, &st) != 0 {
            do { try fm.createDirectory(atPath: ordner, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]) }
            catch { throw SSHZiel.Fehler.ordner }
            guard lstat(ordner, &st) == 0 else { throw SSHZiel.Fehler.ordner }
        }
        guard (st.st_mode & S_IFMT) == S_IFDIR, st.st_uid == getuid() else { throw SSHZiel.Fehler.ordner }
        if st.st_mode & 0o077 != 0 { guard chmod(ordner, 0o700) == 0 else { throw SSHZiel.Fehler.ordner } }
        let kh = ordner + "/known_hosts"
        if lstat(kh, &st) != 0 {
            guard fm.createFile(atPath: kh, contents: Data(), attributes: [.posixPermissions: 0o600]) else { throw SSHZiel.Fehler.ordner }
        } else {
            guard (st.st_mode & S_IFMT) == S_IFREG, st.st_uid == getuid() else { throw SSHZiel.Fehler.ordner }
            if st.st_mode & 0o077 != 0 { guard chmod(kh, 0o600) == 0 else { throw SSHZiel.Fehler.ordner } }
        }
    }

    static func schluesselDa(_ pfad: String = SSHDateien.schluessel) -> Bool {
        var st = stat()
        return lstat(pfad, &st) == 0 && (st.st_mode & S_IFMT) == S_IFREG
    }

    // MARK: Konfiguration

    /// Text der ssh-Konfiguration eines Auftrags. Schaltet `~/.ssh/config`, die Systemkonfiguration, Agent, Weiterleitungen
    /// und Befehle aus, benutzt nur den eigenen Schlüssel und die eigene `known_hosts`.
    static func konfigText(_ a: Auftrag, ssh z: SSHZiel, ordner: String = SSHDateien.ordner) -> String {
        """
        Host \(a.sshAlias)
          HostName \(z.host)
          User \(z.benutzer)
          Port \(z.port)
          IdentityFile \(ordner)/id_ordnerwerk
          IdentitiesOnly yes
          IdentityAgent none
          BatchMode yes
          StrictHostKeyChecking yes
          UserKnownHostsFile \(ordner)/known_hosts
          GlobalKnownHostsFile /dev/null
          UpdateHostKeys no
          VerifyHostKeyDNS no
          ConnectTimeout 15
          ServerAliveInterval 10
          ServerAliveCountMax 3
          ForwardAgent no
          ForwardX11 no
          ClearAllForwardings yes
          ControlMaster no
          ControlPath none
          PermitLocalCommand no
          ProxyCommand none
          ProxyJump none
          Compression no

        """
    }

    /// Schreibt die Konfiguration des Auftrags (0600) und gibt alles zurück, was rsync braucht.
    /// Wirft, wenn Eingaben ungültig sind, der Schlüssel fehlt oder der Server noch nicht vertraut ist.
    static func vorbereiten(_ a: Auftrag, ordner: String = SSHDateien.ordner) throws -> RsyncArguments.SSHVerbindung {
        guard let z = a.ssh else { throw SSHZiel.Fehler.host }
        try z.pruefen()
        try bereit(ordner: ordner)
        guard schluesselDa(ordner + "/id_ordnerwerk") else { throw SSHZiel.Fehler.schluesselFehlt }
        guard istBekannt(host: z.host, port: z.port, datei: ordner + "/known_hosts") else { throw SSHZiel.Fehler.nichtVertraut }
        let pfad = ordner + "/auftrag-\(a.id.uuidString.lowercased()).conf"
        let text = konfigText(a, ssh: z, ordner: ordner)
        // Erst in eine Hilfsdatei, dann umbenennen: Ein laufendes ssh sieht nie eine leere Datei.
        let hilfe = pfad + ".neu"
        try? FileManager.default.removeItem(atPath: hilfe)
        guard FileManager.default.createFile(atPath: hilfe, contents: Data(text.utf8), attributes: [.posixPermissions: 0o600]),
              rename(hilfe, pfad) == 0 else { throw SSHZiel.Fehler.ordner }
        return RsyncArguments.SSHVerbindung(alias: a.sshAlias, konfig: pfad, pfad: z.pfad)
    }

    // MARK: Schlüssel

    /// Legt den Schlüssel an (ed25519, ohne Passphrase, 0600). Überschreibt nie einen vorhandenen.
    static func schluesselErzeugen(ordner: String = SSHDateien.ordner) async throws {
        try bereit(ordner: ordner)
        let pfad = ordner + "/id_ordnerwerk"
        guard !schluesselDa(pfad) else { return }
        let r = await Prozess.laufe(keygen, ["-q", "-t", "ed25519", "-N", "", "-C", "ordnerwerk", "-f", pfad], timeout: 30)
        guard r.code == 0, schluesselDa(pfad) else { throw SSHZiel.Fehler.schluesselFehlt }
        chmod(pfad, 0o600)
    }

    static func oeffentlicherSchluessel(ordner: String = SSHDateien.ordner) -> String? {
        (try? String(contentsOfFile: ordner + "/id_ordnerwerk.pub", encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Host-Schlüssel (known_hosts)

    struct HostSchluessel: Equatable, Sendable {
        var art: String
        var base64: String
        var fingerabdruck: String
    }

    static func fingerabdruck(base64: String) -> String? {
        guard let d = Data(base64Encoded: base64) else { return nil }
        let h = Data(SHA256.hash(data: d)).base64EncodedString().replacingOccurrences(of: "=", with: "")
        return "SHA256:" + h
    }

    /// Liest die Ausgabe von `ssh-keyscan` („host art base64“, Zeilen mit `#` sind Kommentare).
    static func parseKeyscan(_ text: String) -> [HostSchluessel] {
        var r: [HostSchluessel] = []
        for z in text.split(separator: "\n") where !z.hasPrefix("#") {
            let t = z.split(separator: " ", omittingEmptySubsequences: true)
            guard t.count >= 3, ["ssh-ed25519", "ecdsa-sha2-nistp256", "ecdsa-sha2-nistp384", "ecdsa-sha2-nistp521", "ssh-rsa"].contains(String(t[1])),
                  let f = fingerabdruck(base64: String(t[2])) else { continue }
            r.append(HostSchluessel(art: String(t[1]), base64: String(t[2]), fingerabdruck: f))
        }
        return r
    }

    static func holeHostSchluessel(host: String, port: Int) async -> [HostSchluessel] {
        guard SSHZiel.gueltigerHost(host), (1...65535).contains(port) else { return [] }
        let r = await Prozess.laufe(keyscan, ["-T", "10", "-p", String(port), "-t", "ed25519,ecdsa,rsa", "--", host], timeout: 30)
        // Bevorzugt ed25519, dann ecdsa, dann rsa.
        let rang = ["ssh-ed25519": 0, "ecdsa-sha2-nistp256": 1, "ecdsa-sha2-nistp384": 1, "ecdsa-sha2-nistp521": 1, "ssh-rsa": 2]
        return parseKeyscan(r.aus).sorted { (rang[$0.art] ?? 9) < (rang[$1.art] ?? 9) }
    }

    static func hostSpec(host: String, port: Int) -> String { port == 22 ? host : "[\(host)]:\(port)" }

    static func istBekannt(host: String, port: Int, datei: String = SSHDateien.knownHosts) -> Bool {
        let spec = hostSpec(host: host, port: port) + " "
        guard let t = try? String(contentsOfFile: datei, encoding: .utf8) else { return false }
        return t.split(separator: "\n").contains { $0.hasPrefix(spec) }
    }

    /// **Einzige** Stelle, die einen Server als vertrauenswürdig einträgt; wird nur nach ausdrücklicher Bestätigung gerufen.
    static func vertraue(host: String, port: Int, schluessel k: HostSchluessel, ordner: String = SSHDateien.ordner) throws {
        try bereit(ordner: ordner)
        guard SSHZiel.gueltigerHost(host), (1...65535).contains(port), fingerabdruck(base64: k.base64) == k.fingerabdruck else { throw SSHZiel.Fehler.host }
        let datei = ordner + "/known_hosts"
        let alt = (try? String(contentsOfFile: datei, encoding: .utf8)) ?? ""
        let zeile = "\(hostSpec(host: host, port: port)) \(k.art) \(k.base64)"
        guard !alt.split(separator: "\n").contains(Substring(zeile)) else { return }
        let neu = (alt.isEmpty || alt.hasSuffix("\n") ? alt : alt + "\n") + zeile + "\n"
        try neu.write(toFile: datei, atomically: true, encoding: .utf8)
        chmod(datei, 0o600)
    }

    /// „Vertrauen zurücksetzen“: entfernt alle Zeilen dieses Servers.
    static func vergiss(host: String, port: Int, ordner: String = SSHDateien.ordner) throws {
        try bereit(ordner: ordner)
        let datei = ordner + "/known_hosts"
        let spec = hostSpec(host: host, port: port) + " "
        let alt = (try? String(contentsOfFile: datei, encoding: .utf8)) ?? ""
        let neu = alt.split(separator: "\n").filter { !$0.hasPrefix(spec) }.joined(separator: "\n")
        try (neu.isEmpty ? "" : neu + "\n").write(toFile: datei, atomically: true, encoding: .utf8)
        chmod(datei, 0o600)
    }

    // MARK: Verbindung testen

    enum Testergebnis: Equatable { case ok, anmeldungAbgelehnt, serverGeaendert, keineVerbindung, ordnerFehlt, rsyncFehlt, andere(Int32) }

    /// Listet den Zielordner über rsync (kein Befehl in der Shell des Servers, nur rsync mit `-s`).
    static func teste(_ a: Auftrag, rsync: RsyncInfo) async -> Testergebnis {
        guard rsync.art == .rsync else { return .rsyncFehlt }
        guard let v = try? vorbereiten(a) else { return .andere(-1) }
        let args = RsyncArguments.sshOptionen(v) + ["--list-only", "--", v.alias + ":" + RsyncArguments.mitSchraegstrich(v.pfad)]
        let r = await Prozess.laufe(rsync.pfad, args, timeout: 30)
        if r.code == 0 { return .ok }
        return klassifiziere(code: r.code, fehlertext: r.fehler)
    }

    /// Ordnet Exit-Code und Fehlertext von rsync/ssh einer Ursache zu (für Test und echte Läufe).
    static func klassifiziere(code: Int32, fehlertext: String) -> Testergebnis {
        if code == 0 { return .ok }
        let f = fehlertext.lowercased()
        if f.contains("host key verification failed") || f.contains("remote host identification has changed") { return .serverGeaendert }
        if f.contains("permission denied") { return .anmeldungAbgelehnt }
        if f.contains("no such file") || code == 23 { return .ordnerFehlt }
        if code == 255 || code == 12 || code == 30 || f.contains("connection") || f.contains("timed out") || f.contains("could not resolve") { return .keineVerbindung }
        return .andere(code)
    }

    /// Text-Schlüssel der Meldung für einen fehlgeschlagenen Lauf zu einem Server.
    static func meldungsSchluessel(code: Int32, protokoll: String) -> String {
        switch klassifiziere(code: code, fehlertext: protokoll) {
        case .serverGeaendert: return "ssh.test.changed"
        case .anmeldungAbgelehnt: return "ssh.test.denied"
        case .ordnerFehlt: return "ssh.test.ordner"
        default: return "err.ssh.verbindung"
        }
    }
}

/// Startet ein Programm ohne Shell, mit Zeitgrenze.
enum Prozess {
    struct Ergebnis: Sendable { var code: Int32; var aus: String; var fehler: String }

    private static func warte(_ s: DispatchSemaphore) { s.wait() }

    static func laufe(_ programm: String, _ argumente: [String], timeout: TimeInterval) async -> Ergebnis {
        await Task.detached {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: programm)
            p.arguments = argumente
            var env = ProcessInfo.processInfo.environment
            env["LC_ALL"] = "en_US.UTF-8"
            env.removeValue(forKey: "SSH_AUTH_SOCK")
            p.environment = env
            let o = Pipe(), e = Pipe()
            p.standardOutput = o; p.standardError = e
            p.standardInput = FileHandle.nullDevice
            // Ende über terminationHandler + Semaphor statt waitUntilExit: waitUntilExit hing in Testläufen
            // (Laufschleife auf einem Task-Thread), obwohl der Prozess längst beendet war.
            let fertig = DispatchSemaphore(value: 0)
            p.terminationHandler = { _ in fertig.signal() }
            do { try p.run() } catch { return Ergebnis(code: -1, aus: "", fehler: "\(error)") }
            let kill = DispatchWorkItem { if p.isRunning { p.terminate() } }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: kill)
            async let ao = Task.detached { o.fileHandleForReading.readDataToEndOfFile() }.value
            async let ae = Task.detached { e.fileHandleForReading.readDataToEndOfFile() }.value
            let (d1, d2) = await (ao, ae)
            warte(fertig)
            kill.cancel()
            return Ergebnis(code: p.terminationStatus, aus: String(decoding: d1, as: UTF8.self), fehler: String(decoding: d2, as: UTF8.self))
        }.value
    }
}
