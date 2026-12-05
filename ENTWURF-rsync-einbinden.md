# Entwurf: eigenes rsync mitliefern

Stand: 05.12.2026 · Status: **wartet auf Freigabe von Lutz**, gebaut wird noch nichts.

## Worum es geht

Bisher nimmt die App das rsync, das sie auf dem Mac findet. Das ist auf neuen Macs das alte „openrsync“ von Apple. Es kann zwei Dinge nicht, die wir brauchen: Es ignoriert `--delete`, wenn zugleich `--backup` gesetzt ist (deshalb ist die Exakte Kopie gesperrt), und es kennt keinen Gesamtfortschritt (`--info=progress2`). Das Homebrew-rsync ist nicht auf jedem Mac da. Darum liefert die App künftig **ihr eigenes rsync 3.x** mit. Dann verhält sich die App auf jedem Mac gleich.

## 1. Quelle und Version

- **Version: rsync 3.5.2** (veröffentlicht 03./04.11.2026, das ist das aktuelle stabile Release). Dein Homebrew hat 3.5.1; 3.5.2 behebt unter anderem einen Sicherheitsfehler (CVE-2026-119741) und einen Fehler bei unterbrochenen `--append`/`--inplace`-Läufen.
- **Woher:** `https://download.samba.org/pub/rsync/rsync-3.5.2.tar.gz` (offizielle Seite des Projekts).
- **Prüfen:** Die Datei hat eine Signatur (`.asc`). Das Bauskript prüft sie mit `gpg`, und es prüft zusätzlich eine **fest eingetragene SHA-256-Prüfsumme**. Stimmt eins nicht, bricht es ab. Die Prüfsumme trage ich beim ersten Lauf ein, nachdem ich die Signatur gegen den auf rsync.samba.org genannten Schlüssel geprüft habe. Die Signatur der 3.5.2 stammt von einem neuen Schlüssel (Unterschlüssel von `C0E1 0545 0570 4F75 7D92 5AB2 6A64 E8AA 2EFB CF5D`, Name „Zen Dodd“). Das ist neu gegenüber früheren Releases und muss deshalb vor dem Eintragen auf der Projektseite gegengeprüft werden. Erst dann gilt die Prüfsumme als vertrauenswürdig.
- **Ablauf der Prüfung:** Download in einen **eigenen, neuen, leeren Ordner** (nicht im Projektordner), dort Signatur und Prüfsumme prüfen, entpacken und bauen. Nichts davon wird im Projektordner ausgeführt.

(Hinweis: Für diesen Entwurf habe ich nur die Signaturdatei geladen und den öffentlichen Schlüssel in deinen gpg-Schlüsselbund importiert. Das Archiv selbst ist noch nicht geladen.)

## 2. Bau

- **Skript `Tools/build-rsync.sh`**: Version, Prüfsumme und Download-Adresse stehen oben im Skript fest. Damit ist der Bau jederzeit wiederholbar. Ein Versionswechsel ist eine bewusste Änderung dieser Zeilen.
- **Universell:** Das Skript baut zweimal (Apple Silicon `arm64` und Intel `x86_64`, beide mit Mindest-macOS 15.0 wie die App) und fügt beides mit `lipo` zu **einer** Datei zusammen.
- **Ohne Zusatzbibliotheken:** Gebaut wird mit `--disable-openssl --disable-xxhash --disable-zstd --disable-lz4` (popt bringt rsync selbst mit). Die Datei braucht dann nur Systembibliotheken, die es auf jedem Mac gibt. Das Skript prüft am Ende mit `otool -L`, dass nichts aus `/opt/homebrew` o. ä. eingebunden ist.
  - Preis: Ohne xxhash/zstd/lz4 sind rsync-eigene Prüfsummen und Kompression etwas langsamer als mit Homebrew-rsync. Für Kopien auf lokale und angeschlossene Laufwerke spielt das keine Rolle. Wird es bei Netzwerkzielen später wichtig, kann man diese Bibliotheken statisch dazubauen.
- **Wohin:** Ergebnis liegt in `Vendor/rsync/rsync` im Repository und wird beim Bauen der App nach **`Contents/Resources/rsync`** kopiert.
- **Signieren:** Ad-hoc (`codesign --sign -`), wie die App selbst. Kein Entwicklerkonto, keine Notarisierung. Ein Bauschritt in Xcode signiert die Datei im Paket vor der App.
- **Entscheidung für dich:** Die fertige Binärdatei (ca. 1–2 MB) **und** das unveränderte Quellarchiv (ca. 1,2 MB) kommen ins Repository. Vorteil: Jeder kann die App bauen, ohne das Skript laufen zu lassen, und das Quelltext-Angebot (Punkt 3) ist damit erfüllt. Alternative wäre, nur das Skript einzuchecken und die Datei bei jedem Bau neu zu erzeugen (sauberer, aber langsamer und abhängig vom Netz).
- **Risiko, das ich vor dem Fertigmelden prüfe:** Lädt jemand die App aus dem Internet, trägt macOS eine „Quarantäne“-Markierung ein, auch an der Datei im Paket. Ich teste mit einer so markierten Kopie, dass die App das mitgelieferte rsync trotzdem starten kann. Geht es nicht, ist die Ausweichlösung, das rsync beim ersten Start in den Ordner „Application Support“ der App zu kopieren.

## 3. Lizenz

- rsync steht unter **GPL-3.0**, die App auch. Das passt.
- **README:** neuer Abschnitt „Enthaltene Software“: rsync 3.5.2, Lizenz GPL-3.0, Link zur Projektseite, Hinweis, dass die Datei unverändert aus dem unveränderten Quellarchiv gebaut ist.
- **Quelltext-Angebot:** Quellarchiv liegt im Repository (`Vendor/rsync/`), dazu die Datei `Vendor/rsync/QUELLE.md` mit Version, Prüfsumme, Bau-Anleitung und dem Satz, dass der vollständige Quelltext auf Anfrage und hier verfügbar ist. Der Lizenztext von rsync (`COPYING`) kommt ebenfalls mit.
- **Info-Fenster der App:** Zeile „Enthält rsync 3.5.2 (GPL-3.0)“ mit Link auf die Quelle im Repository. Das Paket enthält zusätzlich `Contents/Resources/rsync-COPYING.txt`.

## 4. `RsyncLocator` (RsyncInfo.swift)

Neue Reihenfolge, wenn in den Einstellungen nichts anderes steht:

1. **Mitgeliefertes rsync** im App-Paket (`Contents/Resources/rsync`).
2. Homebrew (`/opt/homebrew/bin/rsync`, `/usr/local/bin/rsync`), aber **nur wenn es rsync 3.x ist**.
3. `/usr/bin/rsync` (Apple, meist openrsync).

- Die **Einstellung „rsyncPfad“ bleibt überschreibbar** (steht ein Pfad drin, gilt er).
- Im Auftrag und später im Zeitplan speichere ich **nicht den festen Pfad** des mitgelieferten rsync, sondern „mitgeliefert“. Sonst stimmt der Pfad nicht mehr, wenn du die App verschiebst oder aktualisierst.
- **Hinweistexte „rsync zu alt“** (`AuftraegeView`, `VergleichsSteuerung`, `RsyncArguments`): bleiben bestehen, weil sie noch greifen, wenn jemand ein altes rsync von Hand einstellt oder die mitgelieferte Datei fehlt. Ich ändere nur die Wortwahl: Hinweis, dass die App normalerweise ihr eigenes rsync benutzt. Anzeige der Version bleibt, mit Zusatz „(mitgeliefert)“.
- Ist die mitgelieferte Datei kaputt oder fehlt sie, fällt die App auf Punkt 2 und 3 zurück und zeigt das deutlich an.

## 5. Was damit frei wird

| rsync-Schalter | Wofür | Stand |
|---|---|---|
| `--delete` mit `--backup` | **Exakte Kopie** ohne Einschränkung (Sperre fällt weg) | läuft sicher mit 3.x |
| `--info=progress2` | Gesamtfortschritt in %, Restzeit | Code ist schon da, wird jetzt immer genutzt |
| `--files-from` | einzelne Einträge in der Vorschau abwählen (Lücke 1, Schritt 2b) | nur prüfen, ob es mit unserem Ablauf geht |
| `--checksum` | Vergleichsmodus Prüfsumme (0.3.0) | nur prüfen |
| `--modify-window` | Zeittoleranz für FAT/exFAT (0.3.0) | nur prüfen |
| `--link-dest` | Stände per Hardlinks (nicht geplant) | nur prüfen, nicht einbauen |

„Nur prüfen“ heißt: Ich schreibe je einen kleinen Test, der zeigt, dass das mitgelieferte rsync den Schalter versteht und sich wie erwartet verhält. **Eingebaut in die Oberfläche wird davon nichts** (Zeitplan, SSH-Ziele und Vergleichsmodi sind nicht Teil dieses Schritts).

## 6. Tests

- **Durchlauftests** (`DurchlaufTests.swift`): laufen künftig mit dem **mitgelieferten** rsync und weiter mit Homebrew und `/usr/bin/rsync`, soweit vorhanden. Die Exakte-Kopie-Tests laufen dann in jedem Fall mit rsync 3.x, auch auf einem Mac ohne Homebrew.
- **Neuer Test „Paket“:** Im gebauten App-Paket liegt `Contents/Resources/rsync`, ist ausführbar, enthält **beide** Architekturen (`arm64` und `x86_64`), meldet „rsync  version 3.5.2“ und seine SHA-256 stimmt mit der in `Vendor/rsync/` eingetragenen überein.
- Test für den neuen `RsyncLocator`: Reihenfolge mit Attrappen (mitgeliefert vor Homebrew vor System; Homebrew-rsync 2.x wird übersprungen).
- Zusätzlicher Test, dass kein Fremdpfad (`/opt/homebrew`, `/usr/local`) in der Datei eingebunden ist.
- Bisher 56 Tests grün; Ziel: alle grün plus die neuen.

## Ablauf nach deiner Freigabe

1. `Tools/build-rsync.sh` schreiben und laufen lassen, `Vendor/rsync/` anlegen.
2. Xcode-Projekt (`project.yml`) um das Kopieren und Signieren erweitern.
3. `RsyncLocator`, Texte, README, Info-Fenster anpassen.
4. Tests schreiben und alles laufen lassen.
5. Nur meine eigenen Dateien committen, **nichts pushen**.
6. Dann Opus-Prüfung vorschlagen (`/code-review high`). Das Risiko ist hoch (mitgelieferte Binärdatei, Lizenz), bei Bedarf Fable.
7. Danach schlage ich **Version 0.3.0** vor. Ich setze sie nicht selbst und tagge nichts. (Hinweis: Der Plan nennt 0.3.0 auch für die Vergleichsmodi. Das lässt sich zusammenlegen oder eine 0.2.x/0.3.0 daraus machen, das entscheidest du.)

## Fragen an dich

1. **Version 3.5.2** nehmen? (Empfehlung: ja.)
2. **Binärdatei und Quellarchiv ins Repository** legen? (Empfehlung: ja.)
3. **Ohne xxhash/zstd/lz4 bauen** (einfacher, keine Fremdbibliotheken)? (Empfehlung: ja.)
