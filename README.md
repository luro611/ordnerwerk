# rsync Backup Manager

Mac-App für Backups mit rsync: Aufträge anlegen, nach Zeitplan laufen lassen, Verlauf ansehen und Dateien wiederherstellen. Ziele sind NAS, Server per SSH und externe Festplatten.

<img src="RsyncBackupManager/Resources/Assets.xcassets/Siegel.imageset/siegel-hell.svg" width="96" alt="luro · HOMELAB">

**Status:** Version 0.2.1: Vergleichen, Kopieren, Exakte Kopie und Papierkorb aufräumen (siehe [PROJEKTPLAN.md](PROJEKTPLAN.md)).

## Bauen

Voraussetzung: macOS 15, Xcode, [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```bash
cd RsyncBackupManager
xcodegen generate
xcodebuild -project RsyncBackupManager.xcodeproj -scheme RsyncBackupManager -derivedDataPath build build
```

Die App ist unnotarisiert; beim ersten Start per Rechtsklick „Öffnen“. Empfohlen: echtes rsync 3.x (`brew install rsync`), das mitgelieferte macOS-rsync ist das alte openrsync.

**Lizenz:** GPL-3.0, siehe [LICENSE](LICENSE).

Kontakt: info@lurohome.de
