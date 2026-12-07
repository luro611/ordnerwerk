# Signatur von Ordnerwerk

Ordnerwerk wird nicht von Apple notarisiert (kein Entwicklerkonto). Damit macOS Freigaben wie den Festplattenvollzugriff über Updates behält, wird die App mit einem selbst erstellten Zertifikat **„Ordnerwerk Signatur“** signiert.

## Warum

macOS merkt sich eine Freigabe an der Identität der App („designated requirement“, `codesign -dr - Ordnerwerk.app`).

- **ad-hoc signiert:** Die Identität ist der Fingerabdruck genau dieses Builds (`cdhash`). Jedes Update ist eine neue App, die Freigabe geht verloren.
- **mit Zertifikat:** Die Identität lautet `identifier "de.lurohome.Ordnerwerk" and certificate leaf = H"…"`. Sie hängt am Zertifikat und bleibt bei jedem Update gleich.

Das Zertifikat ist nur auf dem Mac des Entwicklers vertrauenswürdig. Auf anderen Macs zeigt Gatekeeper weiter „unbekannter Entwickler“ (Rechtsklick → Öffnen). Die Freigabe über Updates sollte trotzdem halten, weil die Identität gleich bleibt.

## Zertifikat anlegen (einmalig)

```bash
Tools/signatur-anlegen.sh
```

Das Skript legt Schlüssel und Zertifikat (20 Jahre, nur Codesignatur) im Anmeldungs-Schlüsselbund an, trägt das Vertrauen ein (Mac-Passwort nötig) und schreibt `~/Ordnerwerk-Signatur-Sicherung/Ordnerwerk-Signatur.p12` mit einem zufälligen Passwort, das es einmal anzeigt.

**Sicherung:** Datei und Passwort in den Passwortmanager, eine Kopie auf einen Datenträger außerhalb des Macs, dann den Ordner löschen. Ein verlorenes Zertifikat heißt neue Identität und damit wieder verlorene Freigaben bei allen Nutzern. Wiederherstellen: Doppelklick auf die `.p12`, Passwort eingeben, im Schlüsselbund das Zertifikat auf „Codesignatur: Immer vertrauen“ stellen.

Alternative ohne Skript: Schlüsselbundverwaltung → Menü „Schlüsselbundverwaltung“ → Zertifikatsassistent → Zertifikat erstellen. Name „Ordnerwerk Signatur“, Identitätstyp „Selbstsigniertes Root-Zertifikat“, Zertifikatstyp „Codesignatur“, „Standardwerte überschreiben“, Gültigkeit 7300 Tage. Das trägt das Vertrauen gleich ein.

**Nie ins Repository oder in ein Release:** Schlüssel, `.p12`, Passwort (`.gitignore` schließt `*.p12`, `*.pem`, `*.key`, `*.cer` aus).

## Release bauen

```bash
Tools/release.sh
```

Baut im Release-Modus, signiert zuerst die Teile von Sparkle (von innen nach außen) und `Contents/Resources/rsync` (Kennung `de.lurohome.Ordnerwerk.rsync`), dann die App (ohne `--deep`), prüft mit `Tools/pruefe-signatur.sh` und packt `dist/Ordnerwerk-<Version>.zip` samt `.sha256`. Fehlt das Zertifikat oder der öffentliche Update-Schlüssel ([UPDATES.md](UPDATES.md)), bricht es ab. Mit `--adhoc` entsteht bewusst ein ad-hoc-Bau (`…-adhoc.zip`, nicht veröffentlichen).

Der normale Bau (`xcodebuild`, Tests, Fremde, CI) bleibt ad-hoc und braucht kein Zertifikat.

## Prüfen

```bash
Tools/pruefe-signatur.sh Pfad/zu/Ordnerwerk.app          # Release: Zertifikat, kein cdhash
Tools/pruefe-signatur.sh Pfad/zu/Ordnerwerk.app --adhoc  # Entwicklungsbau
```

Der XCTest `SignaturTests` deckt den ad-hoc-Fall und das Ablehnen eines ad-hoc-Baus als Release ab.
