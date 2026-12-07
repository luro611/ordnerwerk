# Mitgeliefertes Sparkle

Die App nutzt **Sparkle 2.10.1** für Updates (`Contents/Frameworks/Sparkle.framework`, universell arm64 + x86_64).

- **Quelle:** <https://github.com/sparkle-project/Sparkle/releases/tag/2.10.1> (`Sparkle-2.10.1.tar.xz`)
- **SHA-256 des Archivs:** `1a856d2a9edb8e628de88121d7be04cf0e2167f8641650b78fca00b14244cf27` (beim Handtest U0 geprüft)
- **Lizenz:** MIT und weitere, Text in `LICENSE` (wird als `Sparkle-LICENSE.txt` ins App-Paket gelegt).
- **Hier liegt:** das unveränderte `Sparkle.framework`, `bin/sign_update` (Updates unterschreiben), `bin/generate_keys` (Schlüssel anlegen, nur über `Tools/updates-schluessel.sh`) und `LICENSE`.
- `sparkle.sha256` sind die Prüfsummen der Programme in diesem Ordner; `Tests/UpdateKonfigTests.swift` vergleicht sie.

**Warum nicht als Swift Package?** Der Bau lädt so nichts aus dem Internet, und was ins Paket kommt, liegt sichtbar im Repository (wie bei rsync).

**Neue Version einspielen:** Release-Notizen lesen, Archiv laden, SHA-256 gegen die Release-Seite prüfen, in einen eigenen neuen Ordner entpacken, die Teile oben ersetzen, `sparkle.sha256` und diese Datei anpassen, Tests, Opus-Prüfung.
