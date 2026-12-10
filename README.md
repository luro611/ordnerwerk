# Ordnerwerk

*Folder toolkit for Mac* · Werkzeugkasten für deine Ordner

Mac-App für Backups mit rsync (Oberfläche auf Deutsch, Englisch, Französisch, Spanisch, Italienisch; folgt der Systemsprache, wählbar unter Einstellungen): Aufträge anlegen, nach Zeitplan laufen lassen, Verlauf ansehen und Dateien wiederherstellen. Ziele sind NAS, Server per SSH und externe Festplatten.

<img src="Ordnerwerk/Resources/Assets.xcassets/Siegel.imageset/siegel-hell.svg" width="96" alt="Ordnerwerk · powered by luro HOMELAB">

**Status:** Version 0.9.0: neue Bausteine Verlauf (jeder Lauf mit Ergebnis und Protokoll) und Zeitplan (Aufträge automatisch kopieren lassen, nur Kopie, nie Löschen, mit Mitteilung bei Fehlern). Davor 0.8.2: Seitenleiste in vier Bereiche gegliedert (Backup und Restore, Ordneraktionen, Komprimieren, Dateimanager), neue Anleitungsbilder. Davor 0.8.1: neuer Baustein Komprimieren (ZIP, auf Wunsch mit Passwort, für Windows aufgeräumt oder in Teile zerlegt); Aufräumen, Links und Rechte nicht mehr in der Seitenleiste. Davor 0.8.0: Umbenennen, Platzbelegung, Suche, Prüfsummen, Archive und Teilen; neues Aussehen im Stil des macOS-Finders, Updates mit Sparkle (Update-Fenster, automatische Suche nur nach Zustimmung), Vergleichen, Kopieren, Exakte Kopie, Papierkorb aufräumen, Duplikate finden, Ordner zusammenführen, eigenes rsync 3.5.2 im Paket (siehe [PROJEKTPLAN.md](PROJEKTPLAN.md)).

## Commander (zwei Ordner nebeneinander)

Der Baustein **Commander** zeigt zwei Ordner nebeneinander und arbeitet vor allem mit der Tastatur: **F3** ansehen (Schnellansicht, bei Ordnern Info mit Größe), **F4** öffnen (Programme und Skripte nur nach Rückfrage), **F5** kopieren, **F6** verschieben, **F2** umbenennen, **F7** Ordner anlegen, **F8** in den Papierkorb, **F9** vergleichen, **F10** und **⌘Z** rückgängig. Kontextmenü per Rechtsklick, Drag-and-drop zwischen den Panels. Vor jeder Änderung steht ein Bestätigungsblatt mit Anzahl und Größe. **Nichts wird endgültig gelöscht** (nur Papierkorb), nichts still überschrieben (Konflikte: Überspringen, Beide behalten, Ersetzen), Systemordner und Laufwerkswurzeln sind geschützt, und jede Aktion lässt sich über das Journal zurücknehmen. Alles in fünf Sprachen. Einzelheiten: Abschnitt 10 der [Anleitung](docs/ANLEITUNG.md).

## Anleitung

Schritt für Schritt für Einsteiger (Installieren, erster Auftrag, Vergleichen, Kopieren, Exakte Kopie, Papierkorb, Duplikate, Ordner zusammenführen, Commander): [docs/ANLEITUNG.md](docs/ANLEITUNG.md).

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

Für Updates ist **Sparkle 2.10.1** enthalten (MIT-Lizenz), siehe [`Vendor/Sparkle/`](Vendor/Sparkle/QUELLE.md). Wie Updates funktionieren und veröffentlicht werden: [docs/UPDATES.md](docs/UPDATES.md).

In den Einstellungen lässt sich ein anderer rsync-Pfad eintragen; ohne Eintrag nimmt die App das mitgelieferte, dann Homebrew-rsync (nur 3.x), zuletzt `/usr/bin/rsync`.

**Lizenz:** GPL-3.0, siehe [LICENSE](LICENSE).

Kontakt: info@lurohome.de
