# Ordnerwerk

*Folder toolkit for Mac* · Werkzeugkasten für deine Ordner

Mac-App für Backups mit rsync (Oberfläche auf Deutsch, Englisch, Französisch, Spanisch, Italienisch; folgt der Systemsprache, wählbar unter Einstellungen): Aufträge anlegen, nach Zeitplan laufen lassen, Verlauf ansehen und Dateien wiederherstellen. Ziele sind NAS, Server per SSH und externe Festplatten.

<img src="Ordnerwerk/Resources/Assets.xcassets/Siegel.imageset/siegel-hell.svg" width="96" alt="luro · HOMELAB">

**Status:** Version 0.5.1: Vergleichen, Kopieren, Exakte Kopie, Papierkorb aufräumen, Duplikate finden, Ordner zusammenführen, eigenes rsync 3.5.2 im Paket (siehe [PROJEKTPLAN.md](PROJEKTPLAN.md)).

## Anleitung

Schritt für Schritt für Einsteiger (Installieren, erster Auftrag, Vergleichen, Kopieren, Exakte Kopie, Papierkorb, Duplikate, Ordner zusammenführen): [docs/ANLEITUNG.md](docs/ANLEITUNG.md).

## Download

Fertige App: [Releases](https://github.com/luro611/ordnerwerk/releases/latest).

## Bauen

Voraussetzung: macOS 15, Xcode, [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```bash
cd Ordnerwerk
xcodegen generate
xcodebuild -project Ordnerwerk.xcodeproj -scheme Ordnerwerk -derivedDataPath build build
```

Die App ist unnotarisiert; beim ersten Start per Rechtsklick „Öffnen“. Sie ist mit einem eigenen Zertifikat signiert, damit macOS Freigaben (Festplattenvollzugriff) über Updates behält; Näheres in [docs/SIGNATUR.md](docs/SIGNATUR.md).

## Enthaltene Software

Die App bringt **rsync 3.5.2** mit (`Contents/Resources/rsync`, universell für Apple Silicon und Intel), damit sie nicht vom rsync des Macs abhängt (das ist seit macOS 15 das eingeschränkte openrsync). rsync steht unter **GPL-3.0**, wie diese App. Der unveränderte Quelltext, die Signatur, der Lizenztext und die Bauanleitung liegen in [`Vendor/rsync/`](Vendor/rsync/QUELLE.md); nachbauen mit `Tools/build-rsync.sh`. Quelle: <https://rsync.samba.org>. Wer die App ohne den Quelltext erhalten hat, bekommt ihn auf Anfrage an info(at)lurohome.de.

In den Einstellungen lässt sich ein anderer rsync-Pfad eintragen; ohne Eintrag nimmt die App das mitgelieferte, dann Homebrew-rsync (nur 3.x), zuletzt `/usr/bin/rsync`.

**Lizenz:** GPL-3.0, siehe [LICENSE](LICENSE).

Kontakt: info@lurohome.de
