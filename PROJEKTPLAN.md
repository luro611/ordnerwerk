# Projektplan: Ordnerwerk

## Worum geht es?

Ein Mac-Programm, mit dem man Backups über **rsync** bequem einrichten, planen,
überwachen und wiederherstellen kann – ohne Befehle im Terminal tippen zu müssen.

## Was das Programm können soll

1. **Backup-Aufträge verwalten**
   - Auftrag anlegen: Name, Quelle (Ordner auf dem Mac) und Ziel.
   - Ausnahmen festlegen (z. B. `.DS_Store`, Caches, Papierkorb).
   - Auftrag per Klick starten, Fortschritt sehen, abbrechen.
   - Vorab-Test („Probelauf“, rsync `--dry-run`): zeigt, was kopiert würde.
2. **Zeitplan**
   - Aufträge laufen automatisch, z. B. täglich um 3 Uhr oder wöchentlich.
   - Umsetzung über macOS selbst (launchd), damit es auch läuft, wenn das
     Programmfenster geschlossen ist.
3. **Verlauf und Meldungen**
   - Liste: wann lief welches Backup, wie lange, wie viele Dateien, Erfolg/Fehler.
   - Protokoll (Log) zu jedem Lauf zum Nachlesen.
   - Mitteilung auf dem Mac bei Fehlern (später evtl. auch per E-Mail).
4. **Wiederherstellen**
   - Inhalt eines Backups durchsuchen und einzelne Dateien/Ordner zurückholen.
   - Wahlweise an den alten Ort oder in einen neuen Ordner.

## Backup-Ziele

- **NAS im Heimnetz** (per SSH/rsync)
- **Anderer Server per SSH** (z. B. Proxmox-Container)
- **Externe Festplatte** (USB-Platte am Mac)

Für SSH-Ziele werden SSH-Schlüssel genutzt; Passwörter landen höchstens im
macOS-Schlüsselbund, nie in Dateien.

## Technik (Entscheidung von Lutz: native Mac-App)

- **Swift und SwiftUI**, gebaut mit **Xcode**. Kein Python, keine Web-App.
- **Modular, wie ein „Schweizer Taschenmesser“:** Jede Funktion (Aufträge,
  Zeitplan, Verlauf, Wiederherstellen, später weitere Werkzeuge) ist ein eigener
  Baustein, der für sich funktioniert und sich später erweitern lässt.
- **Altes Programm als Vorlage:** `rsync_gui_app.py` (Python/Tkinter, gebaut mit
  PyInstaller über `rsync Backup Manager.spec`) bleibt nur zum Nachschauen im
  Repo. Daraus übernehmen wir die Ideen: drei Modi (Probelauf, Kopie, exakte
  Kopie mit `--delete` und Sicherheitsabfrage), rsync-Pfad testen, Fortschritt.
- Nutzt das auf dem Mac vorhandene `rsync` (bzw. ein neueres per Homebrew).
- Zeitplan über **launchd**, Mitteilungen über die macOS-Mitteilungszentrale.
- Einstellungen und Verlauf lokal auf dem Mac.
- **Kein Apple-Entwicklerkonto:** Die App wird unnotarisiert weitergegeben.

## Aussehen

- Designsprache von lurohome.de und MediaDB, maßgeblich
  `Webseiten/lurohome/src/style.css`: Farben hell und dunkel, ruhig, viel
  Weißraum, Haarlinien, kleine Radien, Terrakotta nur als Akzent.
- Schriften: Instrument Serif (Überschriften), Inter (Text), Archivo
  (Beschriftungen, Knöpfe), Geist Mono (Pfade, Protokolle). In der App als
  OTF aus `lurohome/src/fonts/otf/` eingebettet.
- Marke luro: Siegel kompakt (z. B. im Info-Fenster oder auf der Startseite)
  und Wortmarke lu*ro* mit Link zu lurohome.de.

## Sprache

Oberfläche von Anfang an auf **Deutsch und Englisch**.

## Veröffentlichung

- **GitHub:** `luro611/ordnerwerk` (öffentlich, umbenannt am 05.12.2026, alte Adresse leitet GitHub um).
  Nicht Codeberg.
- Lizenz: **GPL-3.0** (wie MediaDB).
- Kontakt: info@lurohome.de

## Versionsschema

- Start mit **0.1.0**. Solange das Programm noch nicht fertig ist:
  0.2.0, 0.3.0 … (kleine Korrekturen: 0.1.1 usw.).
- Zum ersten öffentlichen Release wird es **1.0.0**.

## Schritte (grob)

1. Grundgerüst: Xcode-Projekt, Fenster mit Seitenleiste für die Bausteine,
   Design (Farben, Schriften, luro), ein Auftrag mit Probelauf. → 0.1.0
2. **Vergleichen und Kopieren** (Kern): Ergebnis des Probelaufs übersichtlich
   in Listen (neu / geändert / nur im Ziel), dann Kopie und exakte Kopie mit
   `--delete` und Sicherheitsabfrage, Fortschritt. Lokal und externe Platte.
3. SSH-Ziele (NAS, Server).
4. Verlauf und Protokolle.
5. Zeitplan über launchd, Mitteilungen bei Fehlern.
6. Wiederherstellen.
7. Englische Übersetzung prüfen, Anleitung schreiben → 1.0.0

## Entscheidungen (Lutz, 03.12.2026)

- **Mehrere Stände:** Ja. Backups behalten mehrere Stände (z. B. „gestern“,
  „letzte Woche“) mit rsync `--link-dest`; unveränderte Dateien kosten keinen
  Extra-Platz. Das Ziel braucht Hardlinks (NAS und Server ja, exFAT-Platte nein).
  Die App warnt, wenn ein Ziel das nicht kann. Ab Schritt 2 eingeplant, im
  Grundgerüst (0.1.0) noch nicht.
- **Mindest-macOS:** macOS 15 oder neuer.
- **Weitere Bausteine** (neben Aufträge, Zeitplan, Verlauf, Wiederherstellen):
  **Backup prüfen** (Stichprobe mit Prüfsummen).
  Später denkbar, noch nicht beschlossen: Speicherplatz-Übersicht, Ordner
  abgleichen (beide Richtungen).

- **Kern der App ist das Vergleichen** (Lutz, 03.12.2026): Quelle und Ziel
  wählen, per Probelauf sehen, was sich unterscheidet (neu, geändert, nur im
  Ziel = würde bei `--delete` gelöscht), dann erst kopieren. So arbeitet auch
  die alte Python-Version. „Ordner vergleichen“ ist kein Zusatzbaustein, sondern
  der Hauptablauf; Aufträge speichern, Zeitplan usw. bauen darauf auf.

## Entscheidungen (Lutz, 05.12.2026)

- **Nur Einrichtung Quelle → Ziel.** Wechselseitiger Abgleich, Echtzeit-Sync und startbarer Klon entfallen (nicht „später“, sondern gestrichen).
- **rsync 3.x wird in die App eingebunden** (GPL-3.0 passt): eigener Bau für Apple Silicon und Intel im App-Paket, unabhängig vom rsync des Macs und von Homebrew. Eigener Schritt; löst die Grenzen von openrsync (Exakte Kopie, Gesamtfortschritt).
- **Was ist im Ziel, aber nicht in der Quelle?** Dafür gibt es schon den Reiter „Nur im Ziel“. Wunsch: Pro Auftrag wählbar, ob Gelöschtes im Ziel mitgelöscht wird (Normalfall: ja, weil in der Quelle gelöscht). Zusätzlich einzelne Einträge von „Nur im Ziel“ behalten können (rsync-Schutzregeln, nur intern erzeugt). Alle Löschschutz-Prüfungen bleiben.
- Alternativen (restic, borg, Kopia, rclone) geprüft: Sie speichern in eigenem Format; Ziel ist dann kein normaler Ordner mehr. rsync bleibt, rclone nur später für Cloud-Ziele denkbar.

## Vergleich mit Sync Folders Pro (05.12.2026)

Grundlage: Werbetext auf greenworldsoft.com, nicht die Hilfe. Eingetragene Lücken:

1. **Einzelne Einträge in der Vorschau abwählen** (Schritt 2b): vor dem Kopieren einzelne Neu/Geändert-Dateien ausnehmen.
2. **Vergleichsmodi** (0.3.0): Prüfsumme (`--checksum`) und Zeittoleranz für FAT/exFAT (`--modify-window`).
3. **Mehrere Aufträge nacheinander** in einer Folge (zusammen mit dem Zeitplan, Schritt 5).
4. **Schutz, wenn das Ziellaufwerk mitten im Lauf verschwindet:** Lauf sauber abbrechen, klare Meldung.
5. Später, noch nicht beschlossen: Mail bei Fehlern, Netzlaufwerke vor dem Lauf verbinden.
6. Nicht geplant: startbarer Klon, iOS-Version, wechselseitiger Abgleich, Echtzeit-Sync.

Vorne liegen wir beim Löschschutz (Prüflauf, Höchstzahl, Papierkorb, Notbremsen).

## Idee: Duplikate auf einer Platte finden (05.12.2026, noch nicht beschlossen)

Idee von Lutz, über die Webseiten-Sitzung eingetragen.

- **Technik:** Dateien nach Größe vorsortieren, dann per Prüfsumme vergleichen, Treffer anzeigen. Löschen nur über den Papierkorb (passt zum Löschschutz). Teilt die Prüfsummen-Logik mit dem geplanten Baustein „Backup prüfen“.
- **Namensfrage (Lutz entscheidet):** „Spiegelwerk“ meint das Spiegeln von Quelle nach Ziel, ein Duplikate-Finder passt dazu nicht. Drei Wege:
  1. Name behalten, Baustein anders nennen (z. B. „Doppelgänger“).
  2. Eigenes kleines Werkzeug mit eigenem Namen und eigener Seite (Empfehlung der Webseiten-Sitzung; passt zur Familien-Entscheidung „eigenständige Werkzeuge statt ein Programm“).
  3. Alles umbenennen (kostet App, Repo, Seite, Download; nur sinnvoll bei mehreren weiteren Bausteinen).
- Bis zur Entscheidung bleibt die Projektseite unverändert.
- **Entscheidung Richtung (Lutz, 05.12.2026):** Ein ganz neuer Name für ein Programm, das mehrere Funktionen auf Finder-Ebene abdeckt. Spiegelwerk bliebe dann der Baustein/das Werkzeug zum Spiegeln, oder geht darin auf. **Name: Ordnerwerk** (Lutz, 05.12.2026; GitHub-Suche zeigt keinen Treffer). Gleiche Namensfamilie wie Lenkwerk und Spiegelwerk. Spiegelwerk wird zum Baustein „Spiegeln“ in Ordnerwerk.
- **Umbenennung umgesetzt (05.12.2026, Version 0.4.0):** Ordner/Target/Bundle-ID `de.lurohome.Ordnerwerk`, Datenordner `~/Library/Application Support/Ordnerwerk` (übernimmt einmalig `Spiegelwerk` und `RsyncBackupManager`), Einstellungen der alten Bundle-ID werden einmalig übernommen. Offen: Bilder in `docs/bilder` zeigen noch „Spiegelwerk“ in der Seitenleiste (neu aufnehmen), Repo-Umbenennung, Release, Homepage.
- **Weitere Funktion (Lutz, 05.12.2026): Ordner zusammenführen.** Liegen in einem Ordner mehrere Unterordner mit einzelnen Dateien, werden alle Dateien in einen einzigen Ordner verschoben (flach machen). Zu klären: Namensgleichheiten (umbenennen oder überspringen), leere Unterordner danach entfernen (nur in den Papierkorb), immer erst Vorschau, nie ohne Bestätigung.

## Weitere Ordnerfunktionen aus der Linux-Welt (Ideen, 06.12.2026, noch nicht beschlossen)

Funktionen, die Linux-Dateimanager (Nautilus, Dolphin, Midnight Commander) und Werkzeuge wie `ncdu` haben, der Finder aber nicht. Reihenfolge nach Nutzen:

1. **Mehrfach-Umbenennen mit Mustern:** Nummerieren, Datum aus der Datei, Suchen/Ersetzen, Groß-/Kleinschreibung, immer mit Vorschau.
2. **Platzbelegung:** Baum und Rangliste, welche Ordner den Platz fressen (wie `ncdu`/Baobab).
3. **Sortieren nach Regeln:** Dateien in Jahr/Monat- oder Typ-Ordner einsortieren; dazu „Leere Ordner entfernen“ und „Unterordner auflösen“ (Ordner zusammenführen, siehe oben).
4. **Suche im Panel:** Name, Muster, Größe, Datum, Dateiinhalt; Ergebnis als Liste im Commander.
5. Später: Archive wie Ordner betreten (ZIP/TAR), Rechte und Besitzer ändern (auch rekursiv), Symlinks/Hardlinks anlegen und anzeigen, Prüfsummen anzeigen/vergleichen, Dateien teilen/zusammenfügen, Pfad kopieren, „Terminal hier öffnen“.
6. Nicht sinnvoll: sicheres Löschen (`shred`), auf SSDs wirkungslos.

**Duplikate finden ist schon gebaut** (Baustein „Duplikate“, `DuplikateView`). Der Abschnitt „Idee: Duplikate auf einer Platte finden“ oben ist überholt (Name Ordnerwerk, Baustein umgesetzt).
**Offen (Lutz, 06.12.2026): Darstellung der Duplikate ist unübersichtlich.** Überarbeiten: Gruppenkopf mit Dateiname statt nur Größe, gemeinsamen Pfadanfang abkürzen und nur den unterscheidenden Teil zeigen, Gruppen nach Ersparnis sortieren, einklappbar, „Im Finder zeigen“ und Vorschau je Kopie, Filter (Mindestgröße, Dateityp), evtl. Ordneransicht („Ordner A und B teilen 45 Dateien“).

## Offene Fragen

- Xcode einrichten: Auf dem Mac zeigt `xcode-select` noch auf die
  Command Line Tools (geprüft 03.12.2026). Einmalig nötig (Lutz, mit Passwort):
  `sudo xcode-select -s /Applications/Xcode.app/Contents/Developer`
  Nötig erst zum Bauen, nicht für den Entwurf.
- **Duplikate-Finder:** Name und Ort klären (siehe Abschnitt „Idee: Duplikate auf einer Platte finden“).

## Entscheidungen Commander (Lutz, 05.12.2026)

Alle Vorgaben aus `ENTWURF-Commander.md` (Abschnitt 10.15, Fragen E1 bis E6) übernommen: E1 Verschieben mit schon vorhandener, gleicher Datei am Ziel: Quelle bleibt stehen. E2 Ersetzen bleibt in Version 1 (Schalter, mit Schritt 5b freigeschaltet; auf demselben Volume beim Verschieben gesperrt). E4 iCloud-Dateien ohne Inhalt: Herunterladen nach Bestätigung. E6 Ersetzen auf FAT/exFAT und Netzlaufwerken gesperrt. E3 und E5 nach Empfehlung (kein Extra-Review für Schritt S, Rückgängig nur seit App-Start plus Verlauf-Blatt).
