import Testing
import Foundation
@testable import rsync_Backup_Manager

/// Das rsync im gebauten App-Paket: da, ausführbar, universell, richtige Version, keine Fremdbibliotheken.
@Suite struct MitgeliefertesRsyncTests {
    static let erwarteteVersion = "3.5.2"

    private func pfad() throws -> String {
        try #require(RsyncLocator.mitgeliefertPfad, "Contents/Resources/rsync fehlt im App-Paket")
    }

    @Test func liegtImPaketUndIstAusfuehrbar() throws {
        let p = try pfad()
        #expect(p.contains(".app/Contents/Resources/"))
        #expect(FileManager.default.isExecutableFile(atPath: p))
        #expect(FileManager.default.fileExists(atPath: (p as NSString).deletingLastPathComponent + "/rsync-COPYING.txt"))
    }

    @Test func meldetErwarteteVersion() async throws {
        let info = try await RsyncLocator.pruefen(pfad: pfad()).get()
        #expect(info.art == .rsync)
        #expect(info.versionsZeile.contains("version \(Self.erwarteteVersion) "))
        #expect(info.istMitgeliefert)
        #expect(RsyncLocator.mitgeliefertVersion == Self.erwarteteVersion)
    }

    @Test func istUniversellOhneFremdbibliotheken() throws {
        let p = try pfad()
        let archs = try Self.lauf("/usr/bin/lipo", ["-archs", p])
        #expect(archs.contains("arm64") && archs.contains("x86_64"), "Architekturen: \(archs)")
        let libs = try Self.lauf("/usr/bin/otool", ["-L", p]).split(separator: "\n")
            .filter { $0.hasPrefix("\t") }.map { $0.trimmingCharacters(in: .whitespaces) }
        #expect(!libs.isEmpty)
        for l in libs { #expect(l.hasPrefix("/usr/lib/") || l.hasPrefix("/System/Library/"), "Fremde Bibliothek: \(l)") }
    }

    @Test func signaturIstGueltig() throws {
        _ = try Self.lauf("/usr/bin/codesign", ["--verify", "--strict", try pfad()])
    }

    @Test func kenntSchalterFuerSpaeter() async throws {
        // --files-from, --checksum, --modify-window, --link-dest, --info=progress2 sollen nicht abgelehnt werden.
        let p = try pfad()
        let hilfe = try Self.lauf(p, ["--help"])
        for s in ["--files-from", "--checksum", "--modify-window", "--link-dest", "--info"] {
            #expect(hilfe.contains(s), "\(s) fehlt")
        }
        let t = FileManager.default.temporaryDirectory.appendingPathComponent("rbm-sw-\(UUID().uuidString)")
        let q = t.appendingPathComponent("q"), z = t.appendingPathComponent("z")
        try FileManager.default.createDirectory(at: q, withIntermediateDirectories: true)
        try "x".write(to: q.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        let liste = t.appendingPathComponent("liste.txt")
        try "a.txt\n".write(to: liste, atomically: true, encoding: .utf8)
        _ = try Self.lauf(p, ["-a", "--checksum", "--modify-window=2", "--info=progress2", "--files-from=\(liste.path)", q.path + "/", z.path + "/"])
        #expect(FileManager.default.fileExists(atPath: z.appendingPathComponent("a.txt").path))
        _ = try Self.lauf(p, ["-a", "--link-dest=\(z.path)", q.path + "/", t.appendingPathComponent("z2").path + "/"])
        #expect(FileManager.default.fileExists(atPath: t.appendingPathComponent("z2/a.txt").path))
    }

    static func lauf(_ exe: String, _ args: [String]) throws -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        try p.run()
        let d = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        let t = String(decoding: d, as: UTF8.self)
        guard p.terminationStatus == 0 else { throw NSError(domain: "lauf", code: Int(p.terminationStatus), userInfo: [NSLocalizedDescriptionKey: t]) }
        return t
    }
}
