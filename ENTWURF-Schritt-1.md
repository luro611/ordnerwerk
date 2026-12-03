# Entwurf Schritt 1: Grundgerüst → 0.1.0

Status: **wartet auf Freigabe durch Lutz.** Es wird noch kein Code geschrieben.

## Ziel

Eine Mac-App, die startet, das richtige Aussehen hat und einen ersten Auftrag
als **Probelauf** (rsync `--dry-run`) ausführen kann. Mehr nicht.

## Was nach Schritt 1 funktioniert

1. **Fenster mit Seitenleiste.** Links die Bausteine: Aufträge, Zeitplan,
   Verlauf, Wiederherstellen, Ordner vergleichen, Backup prüfen. Nur
   „Aufträge“ ist belegt, die anderen zeigen „kommt in einer späteren Version“.
2. **Ein Auftrag mit Probelauf.** Felder: Name, Quelle, Ziel (Ordner per
   Auswahlfenster). Knopf „Probelauf“: rsync läuft mit `--dry-run`, die Ausgabe
   erscheint live in einem Protokollfeld (Geist Mono). Knopf „Abbrechen“.
   Der Auftrag wird lokal gespeichert (JSON im Programmordner der App).
3. **rsync-Pfad testen.** Zeigt, welches rsync benutzt wird und dessen Version
   (aus der alten Version übernommen; Standard `/usr/bin/rsync`, Homebrew-rsync
   wählbar).
4. **Nur lesende Läufe.** Kopie und `--delete` kommen erst in Schritt 2, mit
   Sicherheitsabfrage.
5. **Design nach lurohome.** Farben hell und dunkel (Werte aus der globalen
   CLAUDE.md), Haarlinien, Radius 2 px, Terrakotta nur als Akzent.
   Schriften als OTF in die App eingebettet: Instrument Serif (Überschriften,
   mit kursivem Akzentwort), Inter (Text), Archivo (Beschriftungen, Knöpfe),
   Geist Mono (Pfade, Protokoll). Kopiert aus `lurohome/src/fonts/otf/`,
   Lizenzen (OFL) liegen bei.
6. **Marke luro.** Siegel kompakt auf der Startansicht und im Info-Fenster,
   Wortmarke lu*ro* (Link zu https://lurohome.de) in der Fußzeile der Seitenleiste.
7. **Deutsch und Englisch** von Anfang an (String Catalog), Version 0.1.0.

## Technik

- Xcode-Projekt `RsyncBackupManager`, SwiftUI, Ziel macOS 15, Swift 6.
- Aufbau in Bausteinen: ein Protokoll `Baustein` (Name, Symbol, Ansicht), jeder
  Baustein in einem eigenen Ordner. Neue Bausteine = neuer Ordner.
- rsync läuft über `Process` mit Ausgabe-Strom; Argumente als Liste (nie als
  zusammengesetzter Text), damit Pfade mit Leerzeichen oder Sonderzeichen sicher sind.
- Die App-Sandbox ist aus (nötig für rsync und beliebige Ordner), Zugriff auf
  geschützte Ordner läuft über die macOS-Abfrage „Vollzugriff auf Festplatte“.
- Tests: Argumente-Bau für rsync, Speichern/Laden der Aufträge.
- Keine Zugangsdaten und keine privaten Pfade im Repository.

## Reihenfolge beim Bauen

1. Xcode-Projekt, Ordnerstruktur, Schriften und Farben.
2. Fenster und Seitenleiste, Marke.
3. Auftrag speichern/laden, Probelauf mit Protokoll.
4. Deutsch/Englisch, Tests, README aktualisieren, Tag 0.1.0 (lokal).
5. Eine Opus-Prüfung (`/code-review high`), danach Pushen nur mit deiner Zustimmung.

## Voraussetzung

`sudo xcode-select -s /Applications/Xcode.app/Contents/Developer` muss
ausgeführt sein (Stand 03.12.2026: noch nicht).

## Nicht in Schritt 1

Kopie und exakte Kopie, SSH-Ziele, mehrere Stände (`--link-dest`), Zeitplan,
Verlauf, Wiederherstellen, Vergleichen und Prüfen.
