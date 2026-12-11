import Testing
import Foundation
@testable import Ordnerwerk

@Suite struct SSHZielTests {
    private func ziel(_ host: String = "nas.local", _ user: String = "lutz", _ port: Int = 22, _ pfad: String = "/volume1/backup/mac") -> SSHZiel {
        SSHZiel(host: host, benutzer: user, port: port, pfad: pfad)
    }

    @Test func gueltigeAngabenGehen() throws {
        try ziel().pruefen()
        try ziel("192.168.1.5").pruefen()
        try ziel("fe80::1").pruefen()
        try ziel("nas-1.example.com", "backup_user.x", 2222, "/home/lutz/Mein Backup").pruefen()
    }

    @Test func hostAlsOptionOderBefehlWirdAbgelehnt() {
        for h in ["-oProxyCommand=touch /tmp/x", "-x", "a b", "a;b", "a$(x)", "a`b`", "", "nas.local\n", "nas/local", "-", ".nas", "nas.", "ns@evil", "[::1]"] {
            #expect(throws: SSHZiel.Fehler.host, "Host: \(h)") { try ziel(h).pruefen() }
        }
    }

    @Test func benutzerMitSonderzeichenWirdAbgelehnt() {
        for u in ["-l", "a b", "a;b", "", "a@b", "a\nb", "$(x)", "ä"] {
            #expect(throws: SSHZiel.Fehler.benutzer, "Benutzer: \(u)") { try ziel("h", u).pruefen() }
        }
    }

    @Test func portMussImBereichLiegen() {
        #expect(throws: SSHZiel.Fehler.port) { try ziel("h", "u", 0).pruefen() }
        #expect(throws: SSHZiel.Fehler.port) { try ziel("h", "u", 70000).pruefen() }
        #expect(throws: SSHZiel.Fehler.port) { try ziel("h", "u", -1).pruefen() }
    }

    @Test func pfadRegeln() {
        for p in ["", "relativ", "/", "//", "/a/../b", "/a/./b", "/a\nb", "/a\u{0}b", "/etc", "/usr", "/var", "/root", "~/x"] {
            #expect(!SSHZiel.gueltigerPfad(p), "Pfad: \(p.debugDescription)")
        }
        #expect(SSHZiel.gueltigerPfad("/backup"))
        #expect(SSHZiel.gueltigerPfad("/etc/backup"))
        #expect(SSHZiel.gueltigerPfad("/mit Leerzeichen/und;Semikolon"))
    }

    @Test func alterAuftragOhneSSHLaedtUnveraendert() throws {
        let json = #"{"id":"6F0C5F0E-1B55-4E6B-9C55-0C3C2F1A9A11","name":"alt","quelle":"/q","ziel":"/z","modus":"staende"}"#
        let a = try JSONDecoder().decode(Auftrag.self, from: Data(json.utf8))
        #expect(a.ssh == nil && a.ziel == "/z" && a.modus == .staende)
    }

    @Test func serverAuftragErzwingtSpiegelUndLeerenZielpfad() throws {
        let json = #"{"id":"6F0C5F0E-1B55-4E6B-9C55-0C3C2F1A9A11","name":"s","quelle":"/q","ziel":"/Volumes/X","modus":"staende","ssh":{"host":"h","benutzer":"u","port":22,"pfad":"/p/q"}}"#
        let a = try JSONDecoder().decode(Auftrag.self, from: Data(json.utf8))
        #expect(a.ssh != nil && a.modus == .spiegel && a.ziel == "" && a.hatZiel)
        let b = Auftrag(name: "x", ziel: "/lokal", modus: .staende, ssh: ziel())
        #expect(b.modus == .spiegel && b.ziel == "")
    }

    @Test func vergleichsKennungEnthaeltServerUndPfad() {
        let a = Auftrag(name: "x", ssh: ziel()), b = Auftrag(name: "x", ssh: ziel("anderer.local")), c = Auftrag(name: "x", ssh: ziel("nas.local", "lutz", 22, "/anderer/pfad"))
        #expect(a.vergleichsKennung != b.vergleichsKennung && a.vergleichsKennung != c.vergleichsKennung)
        #expect(Auftrag(name: "x").vergleichsKennung == "")
    }
}

@Suite struct SSHArgumenteTests {
    private func verbindung() -> RsyncArguments.SSHVerbindung {
        .init(alias: "ow-6f0c5f0e-1b55-4e6b-9c55-0c3c2f1a9a11", konfig: "/Users/x/.ordnerwerk-ssh/auftrag-1.conf", pfad: "/volume1/mein backup")
    }
    private func eingabe(art: RsyncInfo.Art = .rsync, staende: Bool = false) -> RsyncArguments.Eingabe {
        .init(quelle: "/q", ziel: "", ausnahmen: [], art: art, papierkorbStempel: "T", staende: staende, ssh: verbindung())
    }

    @Test func zielIstAliasMitPfadUndStehtNachDemTrenner() throws {
        let a = try RsyncArguments.bauen(.kopie, eingabe())
        #expect(a.suffix(2) == ["/q/", "ow-6f0c5f0e-1b55-4e6b-9c55-0c3c2f1a9a11:/volume1/mein backup/"])
        #expect(a[a.count - 3] == "--")
        #expect(a.starts(with: ["-e", "/usr/bin/ssh -F /Users/x/.ordnerwerk-ssh/auftrag-1.conf", "-s"]))
        #expect(!a.contains { $0.contains("@") })
    }

    @Test func backupOrdnerLiegtAufDemServer() throws {
        let a = try RsyncArguments.bauen(.kopie, eingabe())
        #expect(a.contains("--backup-dir=/volume1/mein backup/.rbm-papierkorb/T"))
    }

    @Test func exakteKopieUndStaendeSindGesperrt() {
        #expect(throws: RsyncArguments.Fehler.sshNurKopieren) { try RsyncArguments.bauen(.exakteKopie(maxLoeschungen: 3), eingabe()) }
        #expect(throws: RsyncArguments.Fehler.sshNurKopieren) { try RsyncArguments.bauen(.kopie, eingabe(staende: true)) }
    }

    @Test func openrsyncIstGesperrt() {
        #expect(throws: RsyncArguments.Fehler.sshBrauchtRsync3) { try RsyncArguments.bauen(.kopie, eingabe(art: .openrsync)) }
    }

    @Test func vergleichHatNieEinNichtTrockenesDelete() throws {
        let a = try RsyncArguments.bauen(.vergleich, eingabe())
        #expect(a.contains("--dry-run"))
        let k = try RsyncArguments.bauen(.kopie, eingabe())
        #expect(!k.contains("--delete") && !k.contains("--delete-delay"))
    }

    @Test func ungueltigeVerbindungWirdAbgelehnt() {
        var e = eingabe(); e.ssh = .init(alias: "ow-x", konfig: "/Users/x y/k.conf", pfad: "/p/q")
        #expect(throws: RsyncArguments.Fehler.sshUngueltig) { try RsyncArguments.bauen(.kopie, e) }
        e.ssh = .init(alias: "ow-x", konfig: "/k.conf", pfad: "/p/../q")
        #expect(throws: RsyncArguments.Fehler.sshUngueltig) { try RsyncArguments.bauen(.kopie, e) }
        e.ssh = .init(alias: "-oProxyCommand=x", konfig: "/k.conf", pfad: "/p/q")
        #expect(throws: RsyncArguments.Fehler.sshUngueltig) { try RsyncArguments.bauen(.kopie, e) }
    }
}

@Suite struct SSHDateienTests {
    private func tmp() throws -> String {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("ssh" + UUID().uuidString.prefix(8))
        return u.path
    }
    private let beispiel = "AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl"

    @Test func fingerabdruckIstSHA256OhnePadding() {
        // Bekannter Beispielschlüssel (OpenSSH-Dokumentation): SHA256-Fingerabdruck wird ohne „=“ geschrieben.
        let f = SSHDateien.fingerabdruck(base64: beispiel)
        #expect(f?.hasPrefix("SHA256:") == true)
        #expect(f?.contains("=") == false)
        #expect(SSHDateien.fingerabdruck(base64: "kein base64!!") == nil)
    }

    @Test func keyscanAusgabeWirdGelesen() {
        let text = "# nas:22 SSH-2.0-OpenSSH\nnas ssh-ed25519 \(beispiel)\nnas ssh-unbekannt AAAA\nnas ssh-ed25519 !!!\n"
        let r = SSHDateien.parseKeyscan(text)
        #expect(r.count == 1 && r[0].art == "ssh-ed25519" && r[0].base64 == beispiel)
    }

    @Test func ordnerRechteUndKnownHosts() throws {
        let o = try tmp(); defer { try? FileManager.default.removeItem(atPath: o) }
        try SSHDateien.bereit(ordner: o)
        var st = stat()
        #expect(lstat(o, &st) == 0 && st.st_mode & 0o777 == 0o700)
        #expect(lstat(o + "/known_hosts", &st) == 0 && st.st_mode & 0o777 == 0o600)
        chmod(o, 0o755); chmod(o + "/known_hosts", 0o666)
        try SSHDateien.bereit(ordner: o)
        #expect(lstat(o, &st) == 0 && st.st_mode & 0o777 == 0o700)
        #expect(lstat(o + "/known_hosts", &st) == 0 && st.st_mode & 0o777 == 0o600)
    }

    @Test func ordnerMitLeerzeichenOderSymlinkWirdAbgelehnt() throws {
        #expect(throws: SSHZiel.Fehler.ordner) { try SSHDateien.bereit(ordner: "/tmp/mit leerzeichen/x") }
        let basis = try tmp(); try FileManager.default.createDirectory(atPath: basis, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: basis) }
        try FileManager.default.createSymbolicLink(atPath: basis + "/link", withDestinationPath: "/tmp")
        #expect(throws: SSHZiel.Fehler.ordner) { try SSHDateien.bereit(ordner: basis + "/link") }
    }

    @Test func vertrauenNurMitStimmendemFingerabdruck() throws {
        let o = try tmp(); defer { try? FileManager.default.removeItem(atPath: o) }
        let echt = SSHDateien.HostSchluessel(art: "ssh-ed25519", base64: beispiel, fingerabdruck: SSHDateien.fingerabdruck(base64: beispiel)!)
        var falsch = echt; falsch.fingerabdruck = "SHA256:falsch"
        #expect(throws: SSHZiel.Fehler.host) { try SSHDateien.vertraue(host: "nas", port: 22, schluessel: falsch, ordner: o) }
        #expect(!SSHDateien.istBekannt(host: "nas", port: 22, datei: o + "/known_hosts"))
        try SSHDateien.vertraue(host: "nas", port: 22, schluessel: echt, ordner: o)
        try SSHDateien.vertraue(host: "nas", port: 22, schluessel: echt, ordner: o)   // doppelt: keine zweite Zeile
        try SSHDateien.vertraue(host: "nas", port: 2222, schluessel: echt, ordner: o)
        let t = try String(contentsOfFile: o + "/known_hosts", encoding: .utf8)
        #expect(t.split(separator: "\n").count == 2)
        #expect(t.contains("[nas]:2222 ssh-ed25519"))
        #expect(SSHDateien.istBekannt(host: "nas", port: 22, datei: o + "/known_hosts") && SSHDateien.istBekannt(host: "nas", port: 2222, datei: o + "/known_hosts"))
        try SSHDateien.vergiss(host: "nas", port: 22, ordner: o)
        #expect(!SSHDateien.istBekannt(host: "nas", port: 22, datei: o + "/known_hosts") && SSHDateien.istBekannt(host: "nas", port: 2222, datei: o + "/known_hosts"))
    }

    @Test func konfigSchaltetFremdesAus() {
        let a = Auftrag(name: "x", ssh: SSHZiel(host: "nas.local", benutzer: "lutz", port: 2222, pfad: "/p/q"))
        let t = SSHDateien.konfigText(a, ssh: a.ssh!, ordner: "/Users/x/.ordnerwerk-ssh")
        for z in ["BatchMode yes", "StrictHostKeyChecking yes", "IdentitiesOnly yes", "IdentityAgent none", "ProxyCommand none", "ForwardAgent no",
                  "UserKnownHostsFile /Users/x/.ordnerwerk-ssh/known_hosts", "GlobalKnownHostsFile /dev/null", "IdentityFile /Users/x/.ordnerwerk-ssh/id_ordnerwerk",
                  "HostName nas.local", "User lutz", "Port 2222", "Host \(a.sshAlias)"] {
            #expect(t.contains(z), "fehlt: \(z)")
        }
    }

    @Test func vorbereitenBrauchtSchluesselUndVertrauen() async throws {
        let o = try tmp(); defer { try? FileManager.default.removeItem(atPath: o) }
        let a = Auftrag(name: "x", ssh: SSHZiel(host: "nas", benutzer: "u", port: 22, pfad: "/p/q"))
        #expect(throws: SSHZiel.Fehler.schluesselFehlt) { try SSHDateien.vorbereiten(a, ordner: o) }
        try await SSHDateien.schluesselErzeugen(ordner: o)
        var st = stat()
        #expect(lstat(o + "/id_ordnerwerk", &st) == 0 && st.st_mode & 0o777 == 0o600)
        #expect(SSHDateien.oeffentlicherSchluessel(ordner: o)?.hasPrefix("ssh-ed25519 ") == true)
        #expect(throws: SSHZiel.Fehler.nichtVertraut) { try SSHDateien.vorbereiten(a, ordner: o) }
        let k = SSHDateien.HostSchluessel(art: "ssh-ed25519", base64: beispiel, fingerabdruck: SSHDateien.fingerabdruck(base64: beispiel)!)
        try SSHDateien.vertraue(host: "nas", port: 22, schluessel: k, ordner: o)
        let v = try SSHDateien.vorbereiten(a, ordner: o)
        #expect(v.alias == a.sshAlias && v.pfad == "/p/q" && FileManager.default.fileExists(atPath: v.konfig))
        #expect(lstat(v.konfig, &st) == 0 && st.st_mode & 0o777 == 0o600)
        // Ein vorhandener Schlüssel wird nie überschrieben.
        let vorher = try Data(contentsOf: URL(fileURLWithPath: o + "/id_ordnerwerk"))
        try await SSHDateien.schluesselErzeugen(ordner: o)
        #expect(try Data(contentsOf: URL(fileURLWithPath: o + "/id_ordnerwerk")) == vorher)
    }

    @Test func serverAuftragOhneSSHZielWirftBeimVorbereiten() {
        #expect(throws: (any Error).self) { try SSHDateien.vorbereiten(Auftrag(name: "lokal", ziel: "/z")) }
    }
}

@Suite struct SSHFehlerTests {
    @Test func ursachenWerdenUnterschieden() {
        #expect(SSHDateien.klassifiziere(code: 255, fehlertext: "Host key verification failed.") == .serverGeaendert)
        #expect(SSHDateien.klassifiziere(code: 255, fehlertext: "user@h: Permission denied (publickey).") == .anmeldungAbgelehnt)
        #expect(SSHDateien.klassifiziere(code: 255, fehlertext: "ssh: connect to host h port 22: Connection refused") == .keineVerbindung)
        #expect(SSHDateien.meldungsSchluessel(code: 255, protokoll: "Permission denied (publickey)") == "ssh.test.denied")
        #expect(SSHDateien.meldungsSchluessel(code: 12, protokoll: "") == "err.ssh.verbindung")
    }
    @Test func systemordnerUndRoot() {
        for p in ["/etc/ssh", "/etc/ssh/x", "/usr/bin", "/usr/bin/y", "/bin/z", "/sys/a"] { #expect(!SSHZiel.gueltigerPfad(p), "\(p)") }
        #expect(SSHZiel.gueltigerPfad("/usr/local/backup") && SSHZiel.gueltigerPfad("/etc/backup"))
        #expect(SSHZiel(host: "h", benutzer: "root", port: 22, pfad: "/p").istRoot)
        #expect(!SSHZiel(host: "h", benutzer: "lutz", port: 22, pfad: "/p").istRoot)
    }
}
