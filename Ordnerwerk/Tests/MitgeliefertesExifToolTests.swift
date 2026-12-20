import Testing
import Foundation
@testable import Ordnerwerk

/// ExifTool im gebauten App-Paket: Skript und lib da, unverändert, startet mit dem Perl des Macs, Version stimmt.
@Suite struct MitgeliefertesExifToolTests {
    static let erwarteteVersion = "13.69"
    /// SHA-256 des Skripts `exiftool` aus Image-ExifTool-13.69 (unverändert).
    static let skriptSHA256 = "94beca47e7518da4217c0868f25b0e20d165c566aea545f909d3fc32f4003fd3"

    @Test func liegtImPaket() throws {
        let o = try #require(ExifToolLocator.ordner, "Contents/Resources/exiftool fehlt")
        #expect(o.path.contains(".app/Contents/Resources/"))
        let fm = FileManager.default
        #expect(fm.fileExists(atPath: o.appendingPathComponent("exiftool").path))
        #expect(fm.fileExists(atPath: o.appendingPathComponent("lib/Image/ExifTool.pm").path))
        #expect(fm.fileExists(atPath: o.appendingPathComponent("lib/File/RandomAccess.pm").path))
        let res = o.deletingLastPathComponent()
        #expect(fm.fileExists(atPath: res.appendingPathComponent("exiftool-LICENSE.txt").path))
        #expect(fm.fileExists(atPath: res.appendingPathComponent("exiftool-leer.config").path))
    }

    @Test func keineMachODateien() throws {
        let o = try #require(ExifToolLocator.ordner)
        let e = FileManager.default.enumerator(at: o, includingPropertiesForKeys: nil)!
        for case let u as URL in e where !u.hasDirectoryPath {
            guard let h = try? FileHandle(forReadingFrom: u) else { continue }
            let kopf = (try? h.read(upToCount: 4)) ?? Data()
            try? h.close()
            let magie = [UInt8](kopf)
            let machO: [[UInt8]] = [[0xCF, 0xFA, 0xED, 0xFE], [0xCA, 0xFE, 0xBA, 0xBE], [0xFE, 0xED, 0xFA, 0xCF]]
            #expect(!machO.contains(magie), "Programmdatei im ExifTool-Ordner: \(u.lastPathComponent)")
        }
    }

    @Test func skriptIstUnveraendert() throws {
        let p = try #require(ExifToolLocator.skriptPfad)
        let h = try #require(try Pruefsumme.sha256(pfad: p))
        #expect(h.map { String(format: "%02x", $0) }.joined() == Self.skriptSHA256)
    }

    @Test func meldetErwarteteVersion() throws {
        let info = try ExifToolLocator.pruefenSynchron().get()
        #expect(info.version == Self.erwarteteVersion)
        #expect(info.perlPfad == "/usr/bin/perl")
    }

    @Test func fehlendesPerlWirdGemeldet() {
        let r = ExifToolLocator.pruefenSynchron(perl: "/nicht/da/perl")
        #expect(r == .failure(.perlFehlt))
    }

    @Test func fehlendesSkriptWirdGemeldet() {
        let r = ExifToolLocator.pruefenSynchron(skript: "/nicht/da/exiftool")
        #expect(r == .failure(.exifToolFehlt))
    }

    @Test func zeitgrenzeBeendetHaengendenProzess() throws {
        // Ein „Perl“, das nie fertig wird: /bin/sleep akzeptiert die Argumente nicht, also ein Stellvertreter-Skript.
        let t = FileManager.default.temporaryDirectory.appendingPathComponent("ow-et-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: t, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: t) }
        let falsch = t.appendingPathComponent("perl")
        try "#!/bin/sh\nsleep 30\n".write(to: falsch, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: falsch.path)
        let start = Date()
        let r = ExifToolLocator.pruefenSynchron(perl: falsch.path, zeitgrenze: 1)
        #expect(r == .failure(.zeitgrenze))
        #expect(Date().timeIntervalSince(start) < 10)
    }

    @Test func fehlendesLibWirdGemeldet() {
        let r = ExifToolLocator.pruefenSynchron(lib: "/nicht/da/lib")
        #expect(r == .failure(.exifToolFehlt))
    }

    @Test func prozessDerSigtermIgnoriertWirdHartBeendet() throws {
        let t = FileManager.default.temporaryDirectory.appendingPathComponent("ow-et-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: t, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: t) }
        let falsch = t.appendingPathComponent("perl")
        try "#!/bin/sh\ntrap '' TERM\nwhile :; do :; done\n".write(to: falsch, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: falsch.path)
        let start = Date()
        let r = ExifToolLocator.pruefenSynchron(perl: falsch.path, zeitgrenze: 1)
        #expect(r == .failure(.zeitgrenze))
        #expect(Date().timeIntervalSince(start) < 10)
    }

    @Test func umgebungIstBereinigt() {
        let u = ExifToolLocator.umgebung(aus: ["PERL5LIB": "/x", "PERL5OPT": "-Mfoo", "PERLIO": "x", "PATH": "/opt/boese", "TZ": "Europe/Berlin", "HOME": "/Users/test"])
        #expect(u["PERL5LIB"] == nil && u["PERL5OPT"] == nil && u["PERLIO"] == nil)
        #expect(u["PATH"] == "/usr/bin:/bin")
        #expect(u["LC_ALL"] == "en_US.UTF-8")
        #expect(u["TZ"] == "Europe/Berlin")
    }

    @Test func versionsFormat() {
        #expect(ExifToolLocator.istVersion("13.69"))
        #expect(ExifToolLocator.istVersion("13.69.1"))
        #expect(!ExifToolLocator.istVersion(""))
        #expect(!ExifToolLocator.istVersion("13."))
        #expect(!ExifToolLocator.istVersion("Can't locate Image/ExifTool.pm"))
    }

    @Test func argumenteHabenConfigZuerst() {
        let a = ExifToolLocator.grundArgumente(skript: "/s/exiftool", lib: "/s/lib", konfig: "/k")
        #expect(a == ["-I", "/s/lib", "/s/exiftool", "-config", "/k"])
    }
}
