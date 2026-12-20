# Mitgeliefertes ExifTool

Die App liefert **ExifTool 13.69** von Phil Harvey mit (`Contents/Resources/exiftool/`, das Skript `exiftool` und der Ordner `lib/`). Es ist reines Perl, ohne ausführbare Mach-O-Dateien; die App ruft es mit dem Perl des Macs (`/usr/bin/perl`) als eigenen Prozess auf (siehe `ENTWURF-Bild-Metadaten.md`, Abschnitt 2).

- **Quelle:** <https://exiftool.org> (Download-Link dort führt zu SourceForge: `https://sourceforge.net/projects/exiftool/files/Image-ExifTool-13.69.tar.gz/download`)
- **Quellarchiv in diesem Ordner:** `Image-ExifTool-13.69.tar.gz` (unverändert)
- **SHA-256 des Archivs:** `6426f72d4c1e4f5893f0d00da7b4131512c31722bed07fc15f189f50b2c9af36` (gleich der Angabe auf <https://exiftool.org/checksums-13.69.txt>)
- **Gegenprüfung:** Das Skript `exiftool` und der Ordner `lib/` sind Byte für Byte gleich mit dem GitHub-Tag 13.69 (<https://github.com/exiftool/exiftool>), verglichen am 20.12.2026.
- **Lizenz:** „wie Perl selbst“, Artistic License **oder** GPL; Ordnerwerk wählt die GPL (Text und Hinweis in `LIZENZ.txt`, im Paket als `exiftool-LICENSE.txt`). Es gibt keine eigenen Änderungen.
- **Auspacken beim Bau:** `Tools/build-exiftool.sh <Zielordner>` prüft die Prüfsumme und kopiert `exiftool` und `lib/` (der App-Bau ruft es auf). Es wird nichts übersetzt.

**Quelltext-Angebot:** ExifTool ist Quelltext (Perl). Das Archiv liegt in diesem Ordner. Wer die App ohne den Ordner erhalten hat, kann ihn bei info(at)lurohome.de anfordern oder von der oben genannten Adresse laden.

**Aktualisieren:** `VERSION` und `SHA256` in `Tools/build-exiftool.sh` ändern, neues Archiv hierher legen, Prüfsumme gegen `checksums-<Version>.txt` und GitHub-Tag prüfen, `Tests/MitgeliefertesExifToolTests.swift` (`erwarteteVersion`), `LIZENZ.txt` (Jahr), diese Datei, README, Info-Fenster-Text anpassen; Tests, Opus-Prüfung. Die Messreihen aus dem Entwurf (Block 0) bei einem Sprung der Hauptversion wiederholen.

**Gemessen (20.12.2026, Block 1):** im Paket 21 MB (`exiftool/`, davon `lib/` 20 MB); `exiftool -ver` mit `/usr/bin/perl` (5.34.1) in rund 60 ms; mit Quarantäne-Markierung am Ordner startet es unverändert; `codesign --verify --deep --strict` auf der App ist in Ordnung (die Perl-Dateien sind Daten und werden von der App-Signatur mitversiegelt).
