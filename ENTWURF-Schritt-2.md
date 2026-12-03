# Entwurf Schritt 2: Vergleichen und Kopieren → 0.2.0

Status: **wartet auf Freigabe durch Lutz.** Risiko: **hoch** (`--delete` löscht
Dateien). Nach den Regeln der globalen CLAUDE.md prüft Opus diesen Entwurf,
**bevor** gebaut wird.

## Ziel

Der Hauptablauf der alten Python-Version, nur übersichtlich: Quelle und Ziel
wählen → **vergleichen** → Ergebnis in Listen ansehen → erst dann kopieren.

## Ablauf in der App

1. **Quelle und Ziel wählen** (wie in 0.1.0, im Auftrag).
2. **Vergleichen** (Knopf, ersetzt „Probelauf“): rsync läuft mit
   `--dry-run --delete --itemize-changes`. Das ändert nichts, zeigt aber auch,
   was nur im Ziel liegt (rsync meldet es als „würde gelöscht“).
3. **Ergebnis in vier Reitern** statt Textwüste, mit Zahlen im Reiter:
   - **Neu**: gibt es nur in der Quelle, würde kopiert.
   - **Geändert**: gibt es in beiden, aber Größe oder Datum unterscheiden sich.
   - **Nur im Ziel**: gibt es nur im Ziel; bei „Exakte Kopie“ würde es gelöscht.
   - **Protokoll**: die Rohausgabe von rsync (Geist Mono), wie bisher.
   Jede Liste: Pfad, Größe, Suche, Sortierung. Ordner-Zeitstempel allein
   (`.d..t......`) werden ausgeblendet, damit die Listen nicht zumüllen.
   Unter der Liste eine Summe: „12 neu · 3 geändert · 5 nur im Ziel · 1,4 GB“.
4. **Danach zwei Knöpfe**, nur aktiv, wenn gerade verglichen wurde:
   - **Kopieren** (rsync ohne `--delete`): kopiert Neu und Geändert, lässt
     „Nur im Ziel“ stehen.
   - **Exakte Kopie** (mit `--delete`): macht das Ziel zum genauen Abbild der Quelle.
5. **Fortschritt** beim Kopieren: Gesamtfortschritt und Geschwindigkeit
   (`--info=progress2`, nur mit Homebrew-rsync; beim alten openrsync nur der
   Eintragszähler wie in 0.1.0). Abbrechen jederzeit.

## Sicherheit bei „Exakte Kopie“ (das Wichtigste)

- Sie ist nur möglich, wenn **direkt vorher** für genau diese Quelle und dieses
  Ziel verglichen wurde. Ändert Lutz Quelle oder Ziel, muss neu verglichen werden.
- **Bestätigungsfenster** nennt Quelle, Ziel und die Zahlen: „5 Dateien und
  2 Ordner im Ziel werden gelöscht.“ Der Knopf heißt „Jetzt löschen und kopieren“,
  Abbrechen ist der Standardknopf.
- **Notbremsen**, die die Exakte Kopie ablehnen: Ziel ist `/`, der Home-Ordner
  oder ein Systemordner; Quelle ist leer oder nicht lesbar (sonst würde das
  Ziel komplett geleert); Quelle und Ziel sind derselbe Ordner oder liegen
  ineinander.
- Wenn mehr als die Hälfte des Ziels gelöscht würde, zusätzlicher Warnhinweis
  im Bestätigungsfenster.
- Kein `--inplace` (siehe Analyse der alten Version), kein `--force`.
- Das Protokoll jedes echten Laufs wird gespeichert (Vorarbeit für „Verlauf“).

## Ausnahmen

Voreinstellung blendet beim Vergleich aus und kopiert nicht: `.DS_Store`,
`.Trash`, `.Spotlight-V100`, `.fseventsd`, `.TemporaryItems`,
`.DocumentRevisions-V100`. Pro Auftrag änderbar (Textfeld, ein Muster pro Zeile,
wird als `--exclude` übergeben, nie als zusammengesetzter Befehl).

## Technik

- `ItemizeParser` liest die `--itemize-changes`-Zeilen in Einträge
  (Art: Datei/Ordner/Link, Zustand: neu/geändert/gelöscht, Pfad). Unterstützt
  beide Formate: rsync 3.x (11 Zeichen) und openrsync (9 Zeichen, „deleting“-Zeilen
  gesondert prüfen). Pfade mit Leerzeichen und Umlauten sind Testfälle.
- Größen kommen aus einem zweiten Blick: rsync meldet sie im Probelauf nicht
  je Datei. Darum liest die App die Größe der Quelldateien selbst
  (`FileManager`), nur für die angezeigte Liste, nicht für alle zugleich.
- `RsyncArguments` bekommt `vergleich(...)`, `kopie(...)`, `exakteKopie(...)`.
  Alle als Liste, mit `--` vor den Pfaden.
- Auftrag bekommt das Feld `ausnahmen`; bestehende gespeicherte Aufträge aus
  0.1.0 laden weiter (Standardwert).
- Tests: Parser (beide Formate, Sonderzeichen), Argumente (kein `--delete` bei
  Kopie, `--delete` nur bei Exakter Kopie), Notbremsen (jede einzeln),
  „Vergleich veraltet“-Logik, und ein echter Durchlauf mit zwei Temp-Ordnern
  gegen das installierte rsync (Neu/Geändert/Nur im Ziel, danach Kopie und
  Exakte Kopie, Ergebnis im Ziel prüfen).

## Reihenfolge beim Bauen

1. Parser und Argumente mit Tests (ohne Oberfläche).
2. Notbremsen und „Vergleich veraltet“ mit Tests.
3. Oberfläche: Reiter, Listen, Summe, Knöpfe, Bestätigungsfenster.
4. Fortschritt, Protokoll speichern, Deutsch/Englisch, README.
5. Eine Opus-Prüfung des Diffs (`/code-review high`; wegen `--delete` bei Bedarf
   zweite Runde). Pushen nur mit Lutz' Zustimmung, Tag 0.2.0 danach.

## Nicht in Schritt 2

Mehrere Stände (`--link-dest`), SSH-Ziele, Zeitplan, Verlauf-Ansicht,
Wiederherstellen, Prüfsummen-Vergleich (`--checksum`) – letzterer eventuell als
Schalter in 0.3.0.
