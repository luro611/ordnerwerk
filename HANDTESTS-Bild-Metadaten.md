# Handtests Bild-Metadaten (vor dem Freischalten)

**Immer nur mit Kopien testen, nie mit Originalen.**

## Was du bereitlegst

1. 3 bis 5 echte Scans (mindestens ein JPEG und ein TIFF, gern ein sehr großer).
2. Eine echte Lightroom-`.xmp` zusammen mit ihrem RAW-Foto.
3. Einen USB-Stick (HFS+ oder exFAT).
4. Den NAS-Ordner (SMB) und den Nextcloud-Ordner, dort jeweils einen neuen Testordner.

Mach dir auf dem Mac einen Ordner `Metadaten-Test`. Lege die Kopien hinein und behalte daneben einen zweiten Ordner `Vergleich` mit denselben Dateien, die du nicht anfasst.

## Testversion

Die veröffentlichte App schreibt nicht. Zum Testen gibt es `dist/Ordnerwerk Test.app` (Schreiben eingeschaltet, nicht im Repository, nicht veröffentlichen). Beende vorher die normale App.

Die Testversion hat eigene Einstellungen und Protokolle (`Ordnerwerk-Test`), legt keine Zeitpläne an und sucht keine Updates. Fragt macOS nach Zugriff auf Ordner: erlauben.

## So läuft jeder Test

Ordnerwerk Test → Betrachter → Testordner öffnen → Bilder markieren → **Metadaten bearbeiten** (⌥⌘E) → etwas eintragen → Vorschau → **Schreiben** → im Fenster „Metadaten schreiben?“ nochmals **Schreiben** → Bericht.

**Wichtig:** „Rückgängig …“ gibt es nur im Bericht. Erst prüfen, dann den Bericht schließen.

## Die Tests

| Nr. | Test | So gehst du vor | Bestanden, wenn |
|---|---|---|---|
| 1 | Schreiben | Scans lokal: Titel, Datum, Kamera, Stichwort eintragen | Bericht „geändert“; Werte in Vorschau (⌘I) sichtbar; Bild sieht gleich aus wie in `Vergleich` |
| 2 | Rückgängig | Nach Test 1 im Bericht „Rückgängig …“ → „Rückgängig“ | Die alten Werte sind wieder da |
| 3 | Lightroom | RAW samt `.xmp` ändern, dann in Lightroom „Metadaten aus Datei lesen“ | Neue Werte sind da, deine Bearbeitungen (Regler, Bewertung, Stichwörter) auch; RAW unverändert |
| 4 | Beenden mitten im Lauf | Viele Kopien (z. B. 100) schreiben, währenddessen ⌘Q | Die App fragt oder wartet; keine Datei fehlt oder ist kaputt. Nach Neustart ggf. ein Befund |
| 5 | Hart beenden | Wie Test 4, aber Ordnerwerk über ⌥⌘Esc „Sofort beenden“ | Nach Neustart zeigt die App den Befund; jedes Foto ist da (neu oder alt) |
| 6 | NAS (SMB) | Tests 1 und 2 im NAS-Testordner | wie oben |
| 7 | Nextcloud | Test 1 im Nextcloud-Testordner, Abgleich abwarten, dann Test 2 | Keine Konfliktdateien; auf dem Server liegt der richtige Stand |
| 8 | USB-Stick | Tests 1 und 2 auf dem Stick | wie oben |

Zu Test 7: Neben den Fotos entsteht `.ordnerwerk-sicherung` mit den Originalen. Sie belegt auch auf dem Server Platz.

Zusätzlich bei Test 6 (NAS):

- Eine Datei, die für Gruppe und alle gleich lesbar ist (der Normalfall), muss geschrieben werden. Meldet der Bericht bei allen Dateien „fehlgeschlagen“ und hält nach drei Fehlern an: Bescheid geben.
- Nach dem Schreiben darf neben jedem Foto höchstens **eine** Begleitdatei liegen (nicht `bild.xmp` und `bild.jpg.xmp` zugleich).

Wenn etwas nicht stimmt: nichts löschen, Bericht abfotografieren, mir sagen. Das Original liegt in `.ordnerwerk-sicherung` neben dem Foto (im Finder ⇧⌘. drücken, um den Ordner zu sehen).

Die Release-Version wird durch die Testversion mitgeprüft (sie wird als Release gebaut). Freigeschaltet wird erst, wenn alle Tests bestanden sind, als eigener Commit.

## Schon vorab geprüft (22.12.2026, mit erfundenen Bildern)

Claude hat das mit der Testversion durchgespielt. Deine Tests mit echten Dateien bleiben nötig.

| Geprüft | Ergebnis |
|---|---|
| Titel in ein JPEG schreiben, dann Rückgängig (Mac) | bestanden, Original danach bytegleich |
| Dasselbe mit JPEG auf exFAT | bestanden (Hinweis „schwächere Prüfung“ beim Rückgängig) |
| Dasselbe mit TIFF auf HFS+ | bestanden, Original danach bytegleich |
| Hart beendet, während die Arbeitskopie eines großen TIFF entstand | Original bytegleich; nach Neustart Befund, Reste in den Papierkorb, keine Meldung mehr beim nächsten Start |

Noch offen: Lightroom (3), ⌘Q im Lauf (4), NAS (6), Nextcloud (7), echter USB-Stick (8), echte Scans.

Gefunden und behoben: Bei Dateien mit IPTC-Prüfsumme brach das Schreiben mit „Abweichung“ ab (Original blieb unverändert).

Kleine Schönheitsfehler: „1 Dateien“; nach dem Aufräumen der Reste steht im Befund noch „es liegen nur Arbeitsreste da“.

### Zweiter Durchgang (22.12.2026, abends, erfundene Bilder)

| Test | Ergebnis |
|---|---|
| 4: ⌘Q während eines Laufs (TIFF mit rund 1 GB, Befehl „beenden“ aus dem Menü) | bestanden: Die App blieb offen und schrieb zu Ende, Ergebnis und Sicherung vollständig |
| 6: NAS (SMB), Schreiben | bestanden (JPEG) |
| 6: NAS (SMB), Rückgängig | **nicht möglich:** Die Freigabe hat keinen Papierkorb, die App überschreibt dann nichts. Das Original liegt in `.ordnerwerk-sicherung` und lässt sich von Hand zurückkopieren. So ist es gebaut; offen ist, ob es so bleiben soll |
| 7: Nextcloud, Schreiben und Rückgängig | bestanden: keine Konfliktdateien, danach bytegleich (Stand auf dem Server nicht geprüft) |
| 3: Lightroom | nur automatisch geprüft (Bewertung, Entwicklung und Stichwörter bleiben in der `.xmp`); das Einlesen in Lightroom steht aus |

Noch offen: Lightroom (3) mit echtem RAW, echter USB-Stick (8), echte Scans, mehrere Bilder in einem Lauf auf dem NAS.

### Nachtest NAS (23.12.2026, Stand 4593de8)

| Test | Ergebnis |
|---|---|
| 6: NAS (SMB), Schreiben und Rückgängig | bestanden: Original bytegleich zurück, die geschriebene Fassung liegt in `.ordnerwerk-sicherung/<Lauf>-zurueck/` |

Nur automatisch geprüft: Wiederanlauf nach einem Absturz und nach neuem Einbinden der Freigabe auf Laufwerken ohne Papierkorb.

### Abschluss (23.12.2026)

Lutz hat die offenen Punkte (echte Scans, Lightroom, USB-Stick) als bestanden gemeldet. Schreiben damit freigegeben.
