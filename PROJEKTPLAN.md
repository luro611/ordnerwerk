# Projektplan: rsync Backup Manager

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

## Technik

- **Ausgangspunkt:** Es gibt schon eine erste Version in Python mit Tkinter
  (`rsync_gui_app.py`, als Mac-App gebaut mit PyInstaller über
  `rsync Backup Manager.spec`). Darauf bauen wir auf.
- **Aussehen:** gleiche Designsprache wie MediaDB, also dieselben Farben und
  dieselben Schriften (Archivo, Inter, Geist Mono, Instrument Serif).
  Maßgeblich ist `mediadb/static/style.css`.
- **Offen:** Bleibt es bei Tkinter, und wir gleichen nur Farben und Schriften an?
  Oder wird es eine kleine lokale Web-App wie MediaDB?
- Nutzt das auf dem Mac vorhandene `rsync` (bzw. ein neueres per Homebrew).
- Zeitplan über **launchd**, Mitteilungen über die macOS-Mitteilungszentrale.
- Einstellungen und Verlauf lokal auf dem Mac.

## Sprache

Oberfläche von Anfang an auf **Deutsch und Englisch**.

## Veröffentlichung

- Öffentlich auf **Codeberg** unter `luro61` (Repo legt Lutz im Web an).
- Lizenz: **GPL-3.0** (wie MediaDB).
- Kontakt: info@lurohome.de

## Versionsschema

- Start mit **0.1.0**. Solange das Programm noch nicht fertig ist:
  0.2.0, 0.3.0 … (kleine Korrekturen: 0.1.1 usw.).
- Zum ersten öffentlichen Release wird es **1.0.0**.

## Schritte (grob)

1. Vorhandenes Programm im MediaDB-Design, Aufträge speichern. → 0.1.0
2. Aufträge anlegen/bearbeiten und per Klick starten (lokal + externe Platte).
3. SSH-Ziele (NAS, Server).
4. Verlauf und Protokolle.
5. Zeitplan über launchd, Mitteilungen bei Fehlern.
6. Wiederherstellen.
7. Englische Übersetzung prüfen, Anleitung schreiben → 1.0.0

## Offene Fragen

- Soll es mehrere Versionen eines Backups geben (z. B. „Stand von gestern,
  letzter Woche“), oder reicht ein Spiegel des aktuellen Stands?
- Mindest-macOS-Version?
