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

    /// Das Bash 3.2 von macOS zählt bei deutscher Spracheinstellung die Bytes von „“ und … zum Variablennamen:
    /// `„$NAME“` bricht dann mit „unbound variable“ ab. Darum vor solchen Zeichen immer `${NAME}`.
    @Test func skripteKlammernVariablenVorSonderzeichen() throws {
        let tools = Self.projektWurzel.appendingPathComponent("Tools")
        let dateien = try #require(FileManager.default.enumerator(at: tools, includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "sh" }
        #expect(!dateien.isEmpty)
        let muster = /\$[A-Za-z_][A-Za-z_0-9]*[^\x{00}-\x{7F}]/.matchingSemantics(.unicodeScalar)
        for datei in dateien {
            for (nr, zeile) in try String(contentsOf: datei, encoding: .utf8).split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
                #expect(zeile.firstMatch(of: muster) == nil, "\(datei.lastPathComponent):\(nr + 1): \(zeile)")
            }
        }
    }
}
