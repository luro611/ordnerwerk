import SwiftUI
import AppKit

/// Maske „Ziel auf einem Server (SSH)“ im Auftrag: Server, Benutzer, Port, Ordner, Schlüssel, Verbindung testen.
/// Kein Passwort: Die Anmeldung geht nur mit dem eigenen Schlüssel der App (siehe ENTWURF-SSH.md).
struct SSHFormView: View {
    @Binding var auftrag: Auftrag
    let rsync: RsyncInfo?
    let sperre: Bool

    @State private var schluessel: String?
    @State private var arbeitet = false
    @State private var testText: String?
    @State private var testGut = false
    @State private var kandidat: SSHDateien.HostSchluessel?
    /// Server und Port, zu denen der Fingerabdruck gehört (die Felder sind währenddessen gesperrt, doch wir prüfen trotzdem).
    @State private var kandidatZiel: SSHZiel?
    @State private var frageVertrauen = false
    @State private var kopiert = false

    private var ssh: Binding<SSHZiel> {
        Binding(get: { auftrag.ssh ?? SSHZiel() }, set: { auftrag.ssh = $0; testText = nil })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("ssh.host").font(.system(size: 11)).foregroundStyle(Theme.muted)
                    TextField("", text: ssh.host).luroFeld().disabled(arbeitet || frageVertrauen)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("ssh.user").font(.system(size: 11)).foregroundStyle(Theme.muted)
                    TextField("", text: ssh.benutzer).luroFeld()
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("ssh.port").font(.system(size: 11)).foregroundStyle(Theme.muted)
                    TextField("", value: ssh.port, format: .number.grouping(.never)).luroFeld().frame(width: 70).disabled(arbeitet || frageVertrauen)
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("ssh.path").font(.system(size: 11)).foregroundStyle(Theme.muted)
                TextField("/volume1/backup/mac", text: ssh.pfad).font(.system(size: 12, design: .monospaced)).luroFeld()
            }
            if let f = eingabeFehler { Text(f).font(.system(size: 11)).foregroundStyle(Theme.warnung) }
            if auftrag.ssh?.istRoot == true { Text("ssh.root").font(.system(size: 11)).foregroundStyle(Theme.warnung) }
            Text("ssh.hint").font(.system(size: 11)).foregroundStyle(Theme.muted)

            // Schlüssel
            VStack(alignment: .leading, spacing: 6) {
                Text("ssh.key").font(.system(size: 12, weight: .medium))
                if let k = schluessel {
                    Text("ssh.key.install").font(.system(size: 11)).foregroundStyle(Theme.muted)
                    HStack(alignment: .top, spacing: 8) {
                        Text(verbatim: k).font(.system(size: 10, design: .monospaced)).textSelection(.enabled).lineLimit(4)
                            .padding(8).frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.surface))
                            .overlay(RoundedRectangle(cornerRadius: Theme.radius).stroke(Theme.line, lineWidth: 1))
                        Button(kopiert ? "ssh.key.copied" : "ssh.key.copy") {
                            NSPasteboard.general.clearContents(); NSPasteboard.general.setString(k, forType: .string); kopiert = true
                        }.knopf()
                    }
                } else {
                    Text("ssh.key.none").font(.system(size: 11)).foregroundStyle(Theme.muted)
                    Button("ssh.key.create") { Task { await schluesselAnlegen() } }.knopf().disabled(arbeitet)
                }
            }

            HStack(spacing: 10) {
                Button("ssh.test") { Task { await testen() } }
                    .knopf(true).disabled(arbeitet || sperre || rsync == nil || eingabeFehler != nil || schluessel == nil)
                if arbeitet { ProgressView().controlSize(.small) }
                if let t = testText {
                    Text(verbatim: t).font(.system(size: 12, weight: .medium)).foregroundStyle(testGut ? .green : Theme.warnung)
                }
                Spacer(minLength: 0)
                if let z = auftrag.ssh, SSHDateien.istBekannt(host: z.host, port: z.port) {
                    Button("ssh.forget") { try? SSHDateien.vergiss(host: z.host, port: z.port); testText = nil }.knopf().disabled(sperre)
                }
            }
        }
        .task { schluessel = SSHDateien.oeffentlicherSchluessel() }
        .alert(Text("ssh.trust.title"), isPresented: $frageVertrauen) {
            Button("ssh.trust.yes") { vertrauen() }
            Button("run.cancel", role: .cancel) { kandidat = nil; kandidatZiel = nil }.keyboardShortcut(.defaultAction)
        } message: {
            if let k = kandidat { Text("ssh.trust.text \(auftrag.ssh?.host ?? "") \(k.art) \(k.fingerabdruck)") }
        }
    }

    private var eingabeFehler: String? {
        guard let z = auftrag.ssh else { return nil }
        if z.host.isEmpty && z.benutzer.isEmpty && z.pfad.isEmpty { return nil }
        do { try z.pruefen(); return nil }
        catch SSHZiel.Fehler.host { return tr("ssh.err.host") }
        catch SSHZiel.Fehler.benutzer { return tr("ssh.err.user") }
        catch SSHZiel.Fehler.port { return tr("ssh.err.port") }
        catch { return tr("ssh.err.path") }
    }

    private func schluesselAnlegen() async {
        arbeitet = true; defer { arbeitet = false }
        do { try await SSHDateien.schluesselErzeugen(); schluessel = SSHDateien.oeffentlicherSchluessel() }
        catch { testGut = false; testText = tr("ssh.err.keycreate") }
    }

    private func testen() async {
        guard let z = auftrag.ssh, let rsync else { return }
        arbeitet = true; testText = nil; defer { arbeitet = false }
        if !SSHDateien.istBekannt(host: z.host, port: z.port) {
            let ks = await SSHDateien.holeHostSchluessel(host: z.host, port: z.port)
            guard let k = ks.first else { testGut = false; testText = tr("ssh.test.keineverbindung"); return }
            kandidat = k; kandidatZiel = z; frageVertrauen = true   // Weiter geht es erst nach der Bestätigung.
            return
        }
        await pruefeVerbindung(rsync)
    }

    private func vertrauen() {
        guard let z = auftrag.ssh, let k = kandidat, let rsync else { return }
        let gleich = kandidatZiel?.host == z.host && kandidatZiel?.port == z.port
        kandidat = nil; kandidatZiel = nil
        guard gleich else { testGut = false; testText = tr("ssh.test.keineverbindung"); return }
        do { try SSHDateien.vertraue(host: z.host, port: z.port, schluessel: k) } catch { testGut = false; testText = tr("ssh.err.keycreate"); return }
        Task { arbeitet = true; defer { arbeitet = false }; await pruefeVerbindung(rsync) }
    }

    private func pruefeVerbindung(_ rsync: RsyncInfo) async {
        let r = await SSHDateien.teste(auftrag, rsync: rsync)
        testGut = r == .ok
        switch r {
        case .ok: testText = tr("ssh.test.ok")
        case .anmeldungAbgelehnt: testText = tr("ssh.test.denied")
        case .serverGeaendert: testText = tr("ssh.test.changed")
        case .keineVerbindung: testText = tr("ssh.test.keineverbindung")
        case .ordnerFehlt: testText = tr("ssh.test.ordner")
        case .rsyncFehlt: testText = tr("err.ssh.rsync3")
        case .andere(let c): testText = tr("ssh.test.andere \(Int(c))")
        }
    }
}
