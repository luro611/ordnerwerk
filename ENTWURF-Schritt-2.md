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

## Änderungen nach der Opus-Prüfung (03.12.2026)

Opus hat den Entwurf geprüft und beide rsync-Programme ausprobiert. Eingearbeitet:

1. **`--max-delete=<Zahl aus dem Vergleich>`** beim echten Lauf. Ändert sich das
   Ziel nach dem Vergleich, bricht rsync ab (Exit 25) und die App meldet
   „Ziel hat sich geändert, bitte neu vergleichen“. Gibt es nichts zu löschen,
   wird `--delete` gar nicht übergeben (`--max-delete=0` ist bei rsync mehrdeutig).
2. **Papierkorb statt endgültig löschen:** `--backup --backup-dir=<Ziel>/.rbm-papierkorb/<Datum>`
   bei Kopie und Exakter Kopie (auch überschriebene Dateien landen dort).
   `.rbm-papierkorb/` ist vom Löschen ausgenommen. `--delete-delay`, damit ein
   Abbruch nichts gelöscht hinterlässt. Aufräumen des Papierkorbs kommt später.
3. **Vergleich mit Fehler (Exit ≠ 0) sperrt die Exakte Kopie** und zeigt oben
   einen deutlichen Hinweis (z. B. fehlender Festplattenvollzugriff).
4. **Nur absolute Pfade**, leerer Pfad wird abgelehnt (in `RsyncArguments` selbst);
   Pfade mit `:` am Anfang werden nie als SSH-Ziel gedeutet.
5. **Notbremsen** prüfen aufgelöste Pfade (Symlinks, Groß/Klein, Firmlink
   `/System/Volumes/Data`). Gesperrt als Ziel der Exakten Kopie: `/`, Systemordner,
   Home, direkte Unterordner von Home, Wurzel eines Laufwerks `/Volumes/X`.
   **Markierungsdatei `.rbm-ziel`** (enthält die Auftrags-ID): wird beim ersten
   „Kopieren“ ins Ziel gelegt; ohne passende Markierung keine Exakte Kopie.
6. **Ausnahmen werden geprüft:** Zeilen trimmen, Zeilen mit Regel-Vorsilben
   (`+ `, `- `, `!`, `P `, `R `, `H `, `S `, `:`) ablehnen, nie `--delete-excluded`.
   Ausnahmen gehören in den Fingerabdruck des Vergleichs.
7. **Fingerabdruck des Vergleichs:** aufgelöste Pfade, Ausnahmen, rsync-Pfad und
   -Art, Laufwerks-UUID von Quelle und Ziel, Exit-Code 0, Höchstalter 15 Minuten.
   Vergleich und Lauf bauen ihre Argumente aus derselben Funktion.
8. **„Quelle leer“** zählt nach Anwendung der Ausnahmen. Würde alles oder mehr als
   die Hälfte der Einträge im Ziel gelöscht (Grundzahl: Einträge im Ziel ohne
   Ausnahmen), muss Lutz das Wort **LÖSCHEN** eintippen.
9. **Aufträge aus 0.1.0 bleiben erhalten:** eigenes Decoding mit Standardwerten,
   Sicherung (`.bak`) vor dem Überschreiben, Test mit JSON aus 0.1.0.
10. **Parser am Zeilenstrom**, nicht am (gekürzten) Protokoll. stdout und stderr
    getrennt. Ausgabe über `--out-format=%i|%l|%n` (liefert auch die Größe).
    Löschzeilen: rsync 3.x `*deleting  |0|name`, openrsync `*deleting ` + Name
    (10 Zeichen fest, nie trimmen). `\#ooo`-Folgen im Namen werden dekodiert.
    Die Art (rsync/openrsync) kommt aus `RsyncInfo`, nicht aus Raten.
    Zeilen nur mit Eigenschaften (`.f...p`) bekommen einen eigenen Hinweis,
    nicht „Geändert“. Zählung „Dateien und Einträge“ statt „Ordner“ bei Löschzeilen.
11. **Tests ergänzt:** Notbremsen mit Symlink, Groß/Klein, Firmlink, leer, relativ,
    `~`, Doppelpunkt; Ausnahmen `+ x`, `!`, `" x"`; Exit 23 sperrt; Exit 25;
    Papierkorb übersteht den zweiten Lauf; Typwechsel Datei↔Ordner; Dateinamen mit
    Leerzeichen, `\#012`, ` -> `; Durchlauf mit **beiden** rsync-Programmen;
    Abbruch mitten in der Exakten Kopie löscht nichts.

## Beim Bauen gefunden (04.12.2026)

- **openrsync ignoriert `--delete`, wenn `--backup` gesetzt ist:** kein Löschen, und
  auch keine „nur im Ziel“-Zeilen im Vergleich. Darum: **Exakte Kopie nur mit dem
  echten rsync 3.x** (Homebrew). Mit dem alten macOS-rsync sind Vergleichen und
  Kopieren möglich, die Exakte Kopie ist gesperrt mit Hinweis `brew install rsync`.
  Im Vergleich mit openrsync steht kein `--backup`, damit „nur im Ziel“ stimmt.
- Gebaut: Parser, Argumente, Notbremsen, Fingerabdruck, Steuerung, Oberfläche
  (Reiter, Listen, Bestätigungsfenster). 34 Tests, davon echte Läufe mit beiden rsync.
- Papierkorb aufräumen (04.12.2026): Knopf „Papierkorb …“ im Auftrag, Liste der Stände
  mit Größe, Aufräumen „älter als 7/30/90 Tage“ oder „alle“, mit Bestätigung. Gelöscht
  wird nur mit passender Markierung `.rbm-ziel`, nur echte Ordner mit Stempelnamen direkt
  im Papierkorb, nie über Links, nie in gesperrten Zielen. 9 Tests.
- Noch offen: Abbruch mitten in der Exakten Kopie als automatischer Test,
  Ansehen der Oberfläche durch Lutz.
