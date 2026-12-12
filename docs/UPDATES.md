# Updates

Ordnerwerk aktualisiert sich mit Sparkle 2 (Entwurf: [ENTWURF-Updates.md](../ENTWURF-Updates.md)). Eingebaut sind die Teile U1 bis U4; die erste Version mit Updater ist 0.6.0.

## Einmalig: den Update-Schlüssel anlegen (nur Lutz)

In der Terminal-App, nicht in einer Claude-Sitzung:

```bash
cd ~/Documents/Projekte/rsync_Backup_manager
```

```bash
Tools/updates-schluessel.sh
```

Das Skript legt den Schlüssel im Schlüsselbund an, schreibt eine Sicherungsdatei, die du außerhalb des Macs ablegst (KeePass oder USB-Stick), und trägt den **öffentlichen** Schlüssel in `Ordnerwerk/project.yml` ein. Bis dahin sucht die App keine Updates (Menüpunkt grau), und `Tools/release.sh` bricht ab. Freiwillig prüfen, ob eine Sicherung passt: `Tools/updates-schluessel.sh --pruefen <Datei>`.

Das Skript legt **nie** einen neuen Schlüssel an, wenn in `project.yml` schon einer steht; es prüft dann nur, ob genau dieser im Schlüsselbund steckt. Die geheime Sicherungsdatei in `~/Ordnerwerk-Signatur-Sicherung` löscht es, sobald du bestätigst, dass sie sicher abgelegt ist, und warnt beim Beenden, solange sie noch da ist. Ein Zurückspeichern aus KeePass ist nicht nötig (Lutz, 07.12.2026: zu kompliziert).

**Neuer Mac (Schlüssel wiederherstellen):** Anhang aus KeePass in `~/Ordnerwerk-Signatur-Sicherung` speichern, dann

```bash
Tools/updates-schluessel.sh --pruefen ~/Ordnerwerk-Signatur-Sicherung/ordnerwerk-update.eddsa
```

```bash
Vendor/Sparkle/bin/generate_keys --account ordnerwerk -f ~/Ordnerwerk-Signatur-Sicherung/ordnerwerk-update.eddsa
```

und die Datei danach löschen. Nie einen neuen Schlüssel anlegen: Alte Installationen würden ihn nicht annehmen.

**Regeln:** Unterschrieben wird nur von Lutz selbst. Im Schlüsselbund-Dialog „Erlauben“, nie „Immer erlauben“. Der geheime Schlüssel gehört nie ins Repository, in ein Release oder in einen Chat. Ist er verloren, müssen alle Nutzer einmal von Hand neu laden.

## Je Version

1. `MARKETING_VERSION` und `CURRENT_PROJECT_VERSION` in `project.yml` erhöhen (0.6.0 = 60000, 0.6.1 = 60100), committen.
2. `Tools/release.sh` (baut, signiert, packt `dist/Ordnerwerk-<Version>.zip`).
3. `Tools/update-vorbereiten.sh <Version> --notizen <Datei.html>` (beim allerersten Mal zusätzlich `--erste-veroeffentlichung`). Ergebnis in `dist/update/`, nichts wird hochgeladen.
4. Hochladen nach Ansage: GitHub-Release; auf lurohome.de **erst die ZIP, dann `appcast.xml`** (nur durch die lurohome-Sitzung). `appcast.xml` danach nicht mehr verändern, auch keine Zeilenenden.
5. `Tools/update-pruefen.sh <Version>` (lädt von den öffentlichen Adressen und prüft).

Die Schritte 2 und 3 löschen nach Erfolg die lokalen ZIPs älterer Versionen (samt `.sha256`) in `dist/` bzw. `dist/update/`; veröffentlichte Stände liegen in den GitHub-Releases. `appcast.xml` bleibt. Für das Zurückziehen (unten) kommt die vorige ZIP aus dem GitHub-Release.

Probelauf ohne echten Schlüssel (läuft auch in den Tests): `Tools/update-vorbereiten.sh --probe`.

Zurückziehen einer fehlerhaften Version: zuerst die vorige `appcast.xml` wieder hochladen, dann die ZIP. Das schützt nur, wer noch nicht aktualisiert hat: Sparkle spielt nie eine ältere Nummer ein. Wer die fehlerhafte Version schon hat, bekommt nur eine höhere (also bei einem Fehler in 0.6.0 eine 0.6.1 vorbereiten).

Festgelegte Adressen (Vorschlag, die lurohome-Sitzung muss sie bestätigen): `https://lurohome.de/ordnerwerk/appcast.xml` und `…/ordnerwerk/Ordnerwerk-<Version>.zip`. Ändert sich das, `SUFeedURL` in `project.yml` anpassen, **bevor** 0.6.0 gebaut wird.

## Offen für U5 (Handtests vor der ersten Veröffentlichung)

`[x]` = belegt (Ergebnisse unten), `[ ]` = offen, mit Grund.

- [x] Update mit einem echten Bau gegen einen Testserver auf diesem Mac
- [x] `Tools/release.sh` mit Zertifikat: Prüfung aller Sparkle-Teile besteht (07.12.2026, nach Behebung eines Fehlers, siehe unten). Vorsicht: Solange die Version 0.5.6 war, überschreibt ein Lauf im Projekt die veröffentlichte `dist/Ordnerwerk-0.5.6.zip` (getestet in einer Kopie)
- [x] Schlüsselskript: Schlüssel angelegt, in KeePass gesichert, öffentlicher Teil eingetragen (07.12.2026)
- [x] Erste Nachfrage beim Start. Eine einmalige Beobachtung ließ sich nicht nachstellen (siehe unten)
- [x] Menü Hilfe: Anleitung noch da; der Eintrag wird während der Suche **nicht** grau (so von Sparkle gewollt)
- [x] Kaputte Signatur, veränderte Liste, ältere Nummer, Server aus
- [x] Echter Lauf von `update-vorbereiten.sh` (Lutz) und `update-pruefen.sh` (Claude) gegen die öffentlichen Adressen: 09.12.2026 bei der Veröffentlichung von 0.6.0, OK
- [x] HTTP-Kopfzeilen mitgeschnitten
- [x] Quarantäne, Gatekeeper, Festplattenvollzugriff nach dem Update
- [ ] App außerhalb von „Programme“. Hinweis und Update ohne Passwort sind belegt; **offen:** Fall mit Administratorpasswort (braucht eine App, die einem anderen Konto gehört, nur mit `sudo`) und App mit Quarantäne außerhalb von „Programme“
- [x] Laufender Auftrag während des Updates, Installieren beim Beenden, Abbruch beim Installieren (nur Spiegel-Lauf von Hand; Duplikate und Zusammenführen nicht)
- [x] Sparkle-Fenster in allen fünf Sprachen
- [x] Datenschutzerklärung auf lurohome.de: Satz zum Update-Abruf seit 09.12.2026 online

## Testergebnisse

### U5: Handtests mit einem Bau von Ordnerwerk (07.12.2026)

Aufbau: `Tools/updatetest/bauen.sh` baut aus einer Kopie unter `~/Ordnerwerk-Updatetest` die App „Ordnerwerk Updatetest“ 0.5.90 und das Update 0.5.99 (eigene Kennung und eigener Datenordner, Probe-Schlüssel als Datei, `http://127.0.0.1:8322`, **ad-hoc signiert**). `Tools/updatetest/server.py` liefert die Fälle aus und schreibt die Kopfzeilen mit. Das Projekt und der Release-Bau bleiben unverändert. macOS 27.2.1, App in „Programme“.

| Test | Ergebnis | Beleg |
|---|---|---|
| Erstinstallation als Safari-Download | Quarantäne-Markierung da, Gatekeeper lehnt ab, Öffnen über die Systemeinstellungen | `xattr`, `spctl`; Lutz |
| Erste Frage | Ein Fenster, „Nein“ vorgewählt, kein Sparkle-Fenster, beim nächsten Start keine Frage | Lutz; nachgestellt: `SUEnableAutomaticChecks = 0`, 60 s kein Abruf |
| Update 0.5.90 → 0.5.99 | Lädt, ersetzt, startet neu; keine Quarantäne, Signatur gültig | Version, `xattr`, `codesign --verify` |
| Ältere Nummer (0.5.80) | Nicht angeboten („Du bist auf dem neuesten Stand“) | Bildschirmfoto von Lutz |
| ZIP mit einem veränderten Byte | Geladen, abgelehnt, Version bleibt | Server-Protokoll, Version |
| Liste nach dem Unterschreiben verändert | Fehlermeldung, keine ZIP geladen | Server-Protokoll |
| Server aus | Fehlermeldung; Einstellungen zeigen den Hinweis | Lutz; Bildschirmfoto |
| Menü während der Suche | Eintrag bleibt wählbar (Sparkle holt dann das Fenster nach vorn); Anleitung da in allen 5 Sprachen | Lutz; `SPUUpdater.h` zu `canCheckForUpdates` |
| Update während eines Spiegel-Laufs (400.000 Dateien) | Wartet, Hinweis in der Seitenleiste, bleibt nach Seitenwechsel, ⌘Q fragt „Ein Auftrag läuft noch“; Installation in derselben Sekunde, in der rsync endet; alle Dateien kopiert | zweimal (Lutz und Claude), Zeitstempel, Dateizahl |
| Installieren beim Beenden (ohne Lauf) | Update wird beim Beenden eingespielt, kein Neustart | Version nach dem Beenden |
| Installationsprogramm vorher abgewürgt | „Fehler beim Ausführen des Aktualisierungsprogramms“, App bleibt heil, nächster Versuch geht | Bildschirmfoto, `codesign --verify` |
| Installationsprogramm im Moment des Beendens abgewürgt | App bleibt 0.5.90, Signatur gültig, startet; keine Reste in „Programme“ | `kill -9` per Skript. Ob genau mitten im Kopieren getroffen wurde, ist nicht belegbar |
| App außerhalb von „Programme“ (ohne Quarantäne) | Hinweisfenster und Hinweis in den Einstellungen; Update klappt trotzdem | Bildschirmfotos, Version |
| Sprachen | Update-Fenster de, en, fr, es, it übersetzt; „Bereit zum Installieren“ de und fr | Bildschirmfotos |

**Kopfzeilen jedes Abrufs der App:** `Host`, `Accept`, `Accept-Language` (z. B. `de-DE,de;q=0.9`), `Accept-Encoding`, `Connection`, `User-Agent: Ordnerwerk Updatetest/0.5.90 Sparkle/2.10.1`. Keine Cookies, keine Abfrageparameter, kein Systemprofil. Die App sendet also Programmname, Version, Sparkle-Version und Sprache (dazu die IP-Adresse). Anleitung Abschnitt 15 passt dazu; „es werden keine Daten gesendet“ darf nirgends stehen.

**Mit Zertifikat** (`release.sh` in einer Kopie, Test-App mit `bauen.sh --zertifikat`, von Lutz gestartet):

| Test | Ergebnis | Beleg |
|---|---|---|
| `Tools/release.sh` | App, rsync und alle Sparkle-Teile tragen dasselbe Zertifikat | Ausgabe „OK: Signatur entspricht dem Modus zertifikat“, nachgeprüft mit `pruefe-signatur.sh` an der ZIP |
| Frischer Safari-Download, „Nein“ | 2 Minuten kein Abruf | Server-Protokoll, `SUEnableAutomaticChecks = 0` |
| Festplattenvollzugriff über das Update 0.5.90 → 0.5.99 | Bleibt: Vergleich von `~/Library/Safari` ohne Freigabe Fehler (rsync 23), mit Freigabe und nach dem Update je 256 Einträge | Bildschirmfotos; gleiche Signaturidentität, keine Quarantäne |

**Gefundener Fehler (behoben):** `release.sh` brach beim Signieren mit „NAME: unbound variable“ ab. Das Bash 3.2 von macOS zählt bei deutscher Spracheinstellung die Bytes von `“` zum Variablennamen; in Läufen ohne Spracheinstellung fiel das nicht auf. Jetzt `${NAME}` in `release.sh` und `signatur-anlegen.sh`, Test `skripteKlammernVariablenVorSonderzeichen`.

**Nicht nachstellbar:** Beim allerersten Durchlauf erschien nach „Nein“ laut Lutz ein Update-Fenster von allein (Abruf 21:56:47, danach Installation). Drei weitere Erststarts, einer davon als frischer Safari-Download: kein Abruf. Vor oder nach der Veröffentlichung im Blick behalten.

**Nebenbefunde:** Die Versionshinweise erscheinen in jeder Sprache so, wie sie geschrieben sind. Der Kommentar in `UpdateSteuerung.swift` („Grau, solange Sparkle gerade prüft“) stimmt nicht.

### U0: Handtest mit der Wegwerf-App „Updateprobe“ (07.12.2026)

Aufbau: `Tools/updateprobe/bauen.sh`, Sparkle 2.10.1 (Release-Archiv, SHA-256 geprüft), App ohne Sandbox und ohne Hardened Runtime, alle Teile von innen nach außen mit „Ordnerwerk Signatur“ signiert, Probe-Schlüssel als Datei, Server nur auf 127.0.0.1. Mac mit macOS 27.2.1, App in `/Applications`.

| Frage aus ENTWURF-Updates.md | Ergebnis | Beleg |
|---|---|---|
| Update 1.0 → 2.0 lädt, ersetzt, startet neu | Ja | Lutz; installierte Version 2.0 nachgeprüft |
| Quarantäne nach dem Update | Keine `com.apple.quarantine`-Markierung | `xattr -lr` |
| Gatekeeper-Warnung, Passwortabfrage beim Update | Keine | Lutz („alles geklappt“) |
| Festplattenvollzugriff bleibt | Ja | Lutz („alles geklappt“) |
| `SURequireSignedFeed` und `SUVerifyUpdateBeforeExtraction` ohne Developer-ID | Funktionieren | Update lief mit beiden Schaltern |
| Mitgeschickte Abfrageparameter | Keine (nur `GET /appcast.xml` und die ZIP) | Server-Protokoll; Kopfzeilen nicht mitgeschnitten |
| Sparkle-Sprachen | de, es, fr, it und Englisch (Base) liegen im Framework | `Sparkle.framework/Resources` |

**Entscheidung nach U0: Sparkle 2 (Variante A).** Plan B („nur Hinweis“) wird nicht gebraucht.

**Nicht abgedeckt, bleibt für U5:** erste Installation als Browser-Download (hier ohne Quarantäne kopiert), App außerhalb von `/Applications`, Abbruch mitten im Ersetzen, kaputte Signatur, ältere Nummer, HTTP-Kopfzeilen, laufender Auftrag während des Updates.

### U7: erstes echtes Update über das Menü (09.12.2026)

Die installierte 0.6.0 hat über Hilfe, Nach Updates suchen die öffentlich veröffentlichte 0.7.0 gefunden und installiert. Danach zeigt `/Applications/Ordnerwerk.app` die Version 0.7.0 (Build 70000). Vorher prüfte `Tools/update-pruefen.sh 0.7.0` die öffentlichen Adressen (Liste und ZIP richtig unterschrieben, SHA-256 fee4bdc3…e90). Damit ist der Weg Veröffentlichen, Finden, Installieren einmal vollständig bestätigt.
