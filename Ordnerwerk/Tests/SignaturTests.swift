import Testing
import Foundation
@testable import Ordnerwerk

/// Der normale (Entwicklungs-)Bau ist ad-hoc signiert. Das Prüfskript für die Release-Signatur
/// (Zertifikat) läuft in Tools/release.sh; hier wird nur das ad-hoc-Muster abgedeckt.
@Suite struct SignaturTests {
    private static let projektWurzel = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    @Test func pruefskriptAkzeptiertAdhocBau() throws {
        let rsync = try #require(RsyncLocator.mitgeliefertPfad)
        let app = ((rsync as NSString).deletingLastPathComponent as NSString)
            .deletingLastPathComponent as NSString
        let appPfad = app.deletingLastPathComponent
        let skript = Self.projektWurzel.appendingPathComponent("Tools/pruefe-signatur.sh").path
        try #require(FileManager.default.isExecutableFile(atPath: skript), "Tools/pruefe-signatur.sh fehlt")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = [skript, appPfad, "--adhoc"]
        let pipe = Pipe(); p.standardOutput = pipe; p.standardError = pipe
        try p.run()
        let ausgabe = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        #expect(p.terminationStatus == 0, "\(ausgabe)")
    }

    @Test func pruefskriptLehntAdhocBauImZertifikatsmodusAb() throws {
        let rsync = try #require(RsyncLocator.mitgeliefertPfad)
        let appPfad = (((rsync as NSString).deletingLastPathComponent as NSString)
            .deletingLastPathComponent as NSString).deletingLastPathComponent
        let skript = Self.projektWurzel.appendingPathComponent("Tools/pruefe-signatur.sh").path
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = [skript, appPfad]
        let pipe = Pipe(); p.standardOutput = pipe; p.standardError = pipe
        try p.run()
        _ = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        #expect(p.terminationStatus != 0, "Ein ad-hoc-Bau darf als Release nicht durchgehen")
    }
}
