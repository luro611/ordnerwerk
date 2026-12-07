# Updates

Ordnerwerk aktualisiert sich mit Sparkle 2 (Entwurf: [ENTWURF-Updates.md](../ENTWURF-Updates.md)). Eingebaut sind die Teile U1 bis U4; veröffentlicht ist noch keine Version mit Updater.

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
Tools/updates-schluessel.sh --pruefen ~/Ordnerwerk-Signatur-Sicherung/test.eddsa
```

```bash
Vendor/Sparkle/bin/generate_keys --account ordnerwerk -f ~/Ordnerwerk-Signatur-Sicherung/test.eddsa
```

und die Datei danach löschen. Nie einen neuen Schlüssel anlegen: Alte Installationen würden ihn nicht annehmen.

**Regeln:** Unterschrieben wird nur von Lutz selbst. Im Schlüsselbund-Dialog „Erlauben“, nie „Immer erlauben“. Der geheime Schlüssel gehört nie ins Repository, in ein Release oder in einen Chat. Ist er verloren, müssen alle Nutzer einmal von Hand neu laden.

## Je Version

1. `MARKETING_VERSION` und `CURRENT_PROJECT_VERSION` in `project.yml` erhöhen (0.6.0 = 60000, 0.6.1 = 60100), committen.
2. `Tools/release.sh` (baut, signiert, packt `dist/Ordnerwerk-<Version>.zip`).
3. `Tools/update-vorbereiten.sh <Version> --notizen <Datei.html>` (beim allerersten Mal zusätzlich `--erste-veroeffentlichung`). Ergebnis in `dist/update/`, nichts wird hochgeladen.
4. Hochladen nach Ansage: GitHub-Release; auf lurohome.de **erst die ZIP, dann `appcast.xml`** (nur durch die lurohome-Sitzung). `appcast.xml` danach nicht mehr verändern, auch keine Zeilenenden.
5. `Tools/update-pruefen.sh <Version>` (lädt von den öffentlichen Adressen und prüft).

Probelauf ohne echten Schlüssel (läuft auch in den Tests): `Tools/update-vorbereiten.sh --probe`.

Zurückziehen einer fehlerhaften Version: zuerst die vorige `appcast.xml` wieder hochladen, dann die ZIP.

Festgelegte Adressen (Vorschlag, die lurohome-Sitzung muss sie bestätigen): `https://lurohome.de/ordnerwerk/appcast.xml` und `…/ordnerwerk/Ordnerwerk-<Version>.zip`. Ändert sich das, `SUFeedURL` in `project.yml` anpassen, **bevor** 0.6.0 gebaut wird.

## Offen für U5 (Handtests vor der ersten Veröffentlichung)

- [ ] Update mit einem echten Bau gegen einen Testserver auf diesem Mac (Testbau braucht andere `SUFeedURL`, Probe-Schlüssel und eine Ausnahme für http, nur für den Test)
- [ ] `Tools/release.sh` mit Zertifikat: Prüfung aller Sparkle-Teile besteht (bisher nur ad-hoc geprüft)
- [x] Schlüsselskript: Schlüssel angelegt, in KeePass gesichert, öffentlicher Teil eingetragen (07.12.2026)
- [ ] Erste Nachfrage beim Start: Sparkles eigene Frage hat „automatisch suchen“ als Standard. Die App fragt darum selbst (`UpdateSteuerung.ersteFrageWennNoetig`, „Nein“ mit der Eingabetaste). Prüfen: Fenster erscheint einmal, „Nein“ ist vorgewählt, Sparkles Fenster kommt nicht
- [ ] Menü Hilfe: Eintrag grau während der Suche, Anleitung noch da
- [ ] Kaputte Signatur, ältere Nummer, Server aus
- [ ] Echter Lauf von `update-vorbereiten.sh` und `update-pruefen.sh` gegen die öffentlichen Adressen (bisher nur der Probelauf mit Dateien auf dem Mac geprüft)
- [ ] HTTP-Kopfzeilen mitschneiden (erst danach darf in der App stehen, dass keine Daten gesendet werden; Anleitung Abschnitt 15 prüfen)
- [ ] Quarantäne, Gatekeeper, Festplattenvollzugriff nach dem Update (mit Ordnerwerk selbst)
- [ ] App außerhalb von „Programme“ (Hinweisfenster), mit und ohne Administratorpasswort
- [ ] Laufender Auftrag während des Updates (wartet, Hinweis in der Seitenleiste), Abbruch mitten im Ersetzen. Auch: während des Laufs in der Seitenleiste wechseln (die Sperre bleibt bis zum Ende des Laufs), „Installieren beim Beenden“ und ⌘Q mitten in einem Spiegel-, Duplikat- oder Zusammenführen-Lauf (die App fragt jetzt nach)
- [ ] Sparkle-Fenster in allen fünf Sprachen
- [ ] Datenschutzerklärung auf lurohome.de passt zum Abruf (lurohome-Sitzung)

## Testergebnisse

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
