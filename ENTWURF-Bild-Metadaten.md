# Entwurf: Bild-Metadaten anzeigen und bearbeiten (zur Prüfung und Freigabe)

**Stand:** 20.12.2026. **Status:** Entwurf, nichts gebaut, nichts eingecheckt. Opus-Prüfung am 20.12.2026 erfolgt (**Abschnitt 17 gilt vor den Abschnitten 1–16, wo sie sich widersprechen**); E1–E5 und Abschnitt 14 Nr. 2, 6–13 entschieden (20.12.2026); Abschnitt 14 vollständig beantwortet bis auf die Listen (Nr. 3).
**Risiko:** Lesen **niedrig bis mittel**, Schreiben **HOCH** (verändert die Dateien von Lutz, bei großen Scans auch auf dem NAS).
**Ablauf (Modellregel von Lutz):** Opus prüft diesen Entwurf → Lutz entscheidet Abschnitt 14 → Sonnet baut in Blöcken (Abschnitt 12) → Opus prüft den Diff je Block → Fable prüft das Schreiben (Block 5) und vor dem Release. Für Block 5 kommt vorher ein eigener **Detailentwurf** (Reihenfolge der Schritte, Dateisystem-Einzelheiten), den Opus prüft, bevor Sonnet baut.
**Herkunft:** Das Schwesterprojekt IPTC (Linux-Web-App, nur Lesen, Stand 0.2.0, eingefroren) wird nicht weitergeführt. Seine Planung und Messungen sind die Vorlage fürs **Lesen**. Neu ist das **Bearbeiten**, vor allem für **viele Bilder auf einmal** (ein ganzer Film).
**Gestaltung:** Ordnerwerk folgt dem macOS-Finder-Stil (CLAUDE.md, Ausnahme vom 09.12.2026): native SwiftUI/AppKit-Steuerelemente, Systemschrift, Systemfarben, Hell und Dunkel automatisch. Schlüssel und Pfade in der System-Monospace-Schrift. Nichts aus der lurohome-Designsprache.

---

## 0. Kurzfassung der Entscheidungen

1. **Kein neuer Seitenleisten-Punkt.** Lesen: ein **Informationsfeld (Inspektor)** im Betrachter. Bearbeiten: ein **Blatt „Metadaten bearbeiten“**, erreichbar aus Betrachter und Commander. Voreinstellungen verwaltet man in den Einstellungen (Reiter „Metadaten“) und im Blatt selbst. (Frage 1)
2. **ExifTool wird mitgeliefert und als externer Prozess aufgerufen**, wie rsync und 7zz: Quelltext im Repository (`Vendor/exiftool/`), unverändert, mit Prüfsumme, Lizenztext und `QUELLE.md`. Es ist ein Perl-Programm; es läuft mit dem **Perl des Systems** (`/usr/bin/perl`, auf diesem Mac macOS 27.3 mit Perl 5.34.1 vorhanden). Fällt Perl in einer späteren macOS-Version weg, gehört ein eigenes Perl ins Paket (Abschnitt 2.3, Frage 2).
3. **Lesen mit `-json -G0:1:4 -a -u -struct`** (Messung aus dem IPTC-Projekt): sonst gehen doppelte Tags still verloren.
4. **Schreiben nur nach Vorschau „alt → neu“ und Bestätigung**, nie am Original selbst: ExifTool schreibt mit `-o` in eine **neue Datei neben dem Original**, die App prüft sie, sichert das Original und tauscht erst dann aus. **Kein `-overwrite_original`**, kein `_original`-Müll neben den Bildern. Bis zum Austausch ist das Original unberührt, ein Abbruch kostet nichts.
5. **Bilddaten werden nie angefasst.** Prüfung nach dem Schreiben: Bild-Hash (`ImageDataHash`) vorher gleich nachher, alle nicht gewählten Felder unverändert. Sonst wird die neue Datei verworfen.
6. **Nie in MakerNotes, nie GPS, nie Seriennummern schreiben.** Die Schreibfelder sind eine feste, kleine Liste (Abschnitt 5).
7. **Rückgängig** je Lauf (Journal plus Sicherung des Originals). Nichts wird endgültig gelöscht (Papierkorb-Regel wie im Commander, auch `Papierkorb.swift` wiederverwendet).
8. **RAW wird nie in der Datei geändert**, sondern bekommt eine **XMP-Begleitdatei** (`Name.xmp`). JPEG, TIFF und PNG werden in der Datei geändert (Frage 5).
9. **Mehrfachauswahl:** Felder haben drei Zustände je Feld: *nicht ändern* (Standard), *setzen*, *leeren*. Zeigt die Auswahl verschiedene Werte, steht dort „Verschiedene Werte“, nicht ein zufälliger.
10. **Voreinstellungen** (Kameras, Objektive, Filme, Entwicklungen und „Sätze“, die alles bündeln) liegen als JSON im Datenordner der App, mit Export und Import.

---

## 1. Was übernommen wird und was nicht (aus IPTC)

| Übernommen | Nicht übernommen |
|---|---|
| Feldmodell mit **logischem Schlüssel** (gleiches Feld in EXIF, IPTC, XMP), Konflikt = unterschiedliche Werte | Anmeldung, Upload, Server, Content-Security-Policy, JSON-Schema als Schnittstelle, Export |
| Schlüsselform `Gruppe0:Gruppe1[:CopyN]:Name` (`-G0:1:4`), `CopyN` heißt „Tagname kommt noch einmal vor“ | `prlimit` (gibt es auf dem Mac nicht; Ersatz: Zeitgrenze und Ausgabegrenze, Abschnitt 3.2) |
| Gruppen-zu-Quelle-Tabelle (`groups.json`), Liste der **Datenschutzklassen** (Ort, Gerätekennung, Person) | Rohschicht als eigene Ebene (hier genügt Feldmodell plus Rohwert auf Abruf) |
| Fehlerbilder beim **Lesen** (Exit-Code ist **immer 0**, Fehler stehen im JSON als `ExifTool:Error`/`Warning`; beim **Schreiben** gilt das nicht, siehe 17.1 H2) | `-stay_open` (60 ms je Aufruf genügen) |
| `-config` mit einer Datei, die nur `1;` enthält, als **erstes** Argument (sonst lädt ExifTool `~/.ExifTool_config`); `--` vor dem Pfad | `-api RequestAll` (nur Rauschen) |
| IPTC-Zeichensatz-Falle (Abschnitt 6.3), Grenze von 1000 Stichwörtern beim Lesen (Warnung, `-m` weglassen) | |
| Eingebettete Vorschau nur in einem zweiten, gezielten Lauf (`-b`) | |

Die drei JSON-Tabellen (`logical-keys.json`, `privacy-tags.json`, `groups.json`) werden **als eigene Kopie** unter `Ordnerwerk/Resources/Metadaten/` übernommen und ergänzt, nicht verlinkt (IPTC ist eingefroren). Ihr Stand ist als „unvollständig“ gekennzeichnet; die Oberfläche sagt das, wie dort.

---

## 2. ExifTool mitliefern

### 2.1 Lizenz

- ExifTool steht unter „den Bedingungen von Perl selbst“: **Artistic License oder GPL (ab Version 1)**. Wir wählen die **GPL**; die App ist GPL-3.0, und ExifTool läuft als **eigener Prozess** (nichts wird gelinkt), wie rsync und 7zz. Das passt.
- **README:** „Enthaltene Software“ um ExifTool ergänzen (Version, Lizenz, Link, „unverändert“). **Info-Fenster:** Zeile „Enthält ExifTool von Phil Harvey“. `Contents/Resources/exiftool-LICENSE.txt` im Paket. `Vendor/exiftool/QUELLE.md` wie bei rsync: Version, Prüfsumme, Quelle, Quelltext-Angebot.
- Die genaue Lizenzformulierung und die Prüfsumme der gewählten Version werden **vor dem Bau gegen die Originaldatei** geprüft (in diesem Entwurf nicht geschehen).

### 2.2 Quelle, Größe, Prüfung

- **Version:** das dann aktuelle stabile 13.x (IPTC hat mit 13.25 gemessen; die Messungen werden mit der gewählten Version wiederholt, Block 1).
- **Quelle:** die offizielle Distribution `Image-ExifTool-<Version>.tar.gz` von exiftool.org; die **Prüfsumme wird gegen eine zweite Quelle** (der GitHub-Tag des Projekts) gegengeprüft und im Skript fest eingetragen, wie bei rsync. Download in einen eigenen, leeren Ordner außerhalb des Projekts.
- **Inhalt im Paket:** das Skript `exiftool` und der **ganze** Ordner `lib/` (`lib/Image/` **und** `lib/File/RandomAccess.pm`, ohne sie startet ExifTool nicht; reines Perl, **keine Mach-O-Dateien**), unverändert aus dem Archiv. (Nach Prüfung geändert, 17.4) Platz: **zu messen** (grob einige Dutzend MB entpackt, davon viel Sprachdateien; sie lassen sich weglassen, dann ist es nicht mehr „unverändert“, also nur nach Entscheidung von Lutz).
- **Ablage:** `Vendor/exiftool/` (Archiv, Prüfsumme, `QUELLE.md`, Lizenz), im Bau nach `Contents/Resources/exiftool/` kopiert (wie rsync in `project.yml`). `Tools/build-exiftool.sh` entpackt und prüft nur, es gibt nichts zu übersetzen.
- **Neue Version prüfen:** `Tools/pruefe-exiftool-update.sh` nach Muster `pruefe-rsync-update.sh`. ExifTool erscheint oft; es gibt **keinen** Zwang, jede Version zu übernehmen.

### 2.3 Perl: die eigentliche Frage

ExifTool braucht einen Perl-Interpreter. Drei Wege:

| | Weg | Vorteil | Nachteil |
|---|---|---|---|
| **A** | Systemperl `/usr/bin/perl` | klein, einfach, nichts zu bauen, Apple liefert es signiert | Apple hat Skriptsprachen seit Jahren als „kommt irgendwann weg“ angekündigt; fällt Perl weg, geht nur dieser Baustein nicht mehr |
| **B** | eigenes Perl mitliefern (universell arm64 + x86_64, aus dem Quelltext, wie `build-rsync.sh`) | unabhängig von macOS | Bauskript, +15 bis 25 MB (zu messen), eigene Pflege für Sicherheitsupdates, noch eine GPL/Artistic-Quelle |
| **C** | ExifTool nachbilden oder Apples ImageIO zum Schreiben nehmen | kein Perl | **verworfen:** ImageIO schreibt nicht verlustfrei und nicht alle Felder; Nachbau ist unrealistisch |

**Empfehlung: A für die ersten Versionen**, ein klarer Hinweis in der App, wenn `/usr/bin/perl` fehlt oder ExifTool nicht startet („Metadaten brauchen Perl, das auf diesem Mac fehlt“), und **B als eigener späterer Block**, sobald Apple Perl tatsächlich entfernt oder Lutz die App an Fremde ohne Perl-Garantie weitergibt (Frage 2). Block 1 misst die Startzeit (erwartet um 60 ms) und die Größe.

### 2.4 Signatur und Notarisierung

- Eine **Notarisierung gibt es nicht** (CLAUDE.md, wird nicht wieder angesprochen). Die Perl-Dateien sind Daten, keine Programme; sie werden von der App-Signatur **mitversiegelt**, eine Einzelsignatur wie bei rsync ist nicht nötig. Bei Weg B käme ein Perl-Programm dazu, signiert wie rsync (feste Kennung, `release.sh`).
- Test „Paket“ wie bei rsync: im gebauten Paket liegen `exiftool` und `lib`, `exiftool -ver` läuft, die Version stimmt mit der eingetragenen überein, das Skript ist unverändert (Prüfsumme der Quelldatei).
- **Risiko, das vor „fertig“ geprüft wird:** Aus dem Internet geladene App trägt die Quarantäne-Markierung; Test mit markierter Kopie, dass `perl` das Skript im Paket trotzdem startet (ein Skript, das Perl liest, ist kein „gestartetes Programm“, erwartet unproblematisch, **zu messen**).

---

## 3. Lesen

### 3.1 Aufruf

Je Datei ein Prozess (Messung IPTC: ca. 60 ms, Speicher 19 MB selbst bei 200-MB-Dateien, ExifTool liest nur die Strukturen):

```
perl -I <Resources>/exiftool/lib <Resources>/exiftool/exiftool
     -config <leere Datei mit "1;">  -json -G0:1:4 -a -u -struct  -- <Pfad>
```

- Zweiter Lauf nur für die ausgewählte Datei im Inspektor mit `-n -t -D` (Rohwert, Tag-Nummer, Tabelle), damit „Rohwert auf Abruf“ geht. Für viele Dateien (Plan, Vorschau) werden **nur die benötigten Felder** gelesen (`-Make -Model …`), das ist schneller.
- Umgebung bereinigt: `PERL5LIB`, `PERL5OPT`, `PERLIO` und ähnliche entfernt, feste Locale `en_US.UTF-8` (ExifTool-Texte stabil), `TZ` unverändert (nur `File:`-Zeiten hängen davon ab).
- **Datei über den Dateikennzahl-Weg** (`/dev/fd/N`) wie im IPTC-Block 5 ist nicht nötig; die App liest lokale Pfade direkt. Pfad immer nach `--`, nie als Optionstext.

### 3.2 Sicherheit des Prozesses

- **Zeitgrenze** (Vorschlag 30 s, bei NAS-Dateien 120 s), danach Prozess beenden; **Ausgabegrenze** (z. B. 20 MB), danach abbrechen; je Lauf ein Prozess, der beendet wird, nichts bleibt zurück. Ausführbarer Pfad kommt nur aus dem App-Paket (kein `PATH`).
- **Werte aus Dateien sind Text, nie Befehle.** Sie werden nur angezeigt (SwiftUI `Text`, keine Markdown-Auswertung, keine Links), Steuerzeichen werden sichtbar gemacht, sehr lange Werte werden gekürzt mit „Mehr anzeigen“. Schlüssel mit `:` im Namen kommen nicht vor (Messung IPTC).
- Fehlerbilder: `ExifTool:Error` → Datei „nicht lesbar“ mit Meldung; nur `Warning` → Anzeige mit Hinweiszeile; Datei fehlt → eigener Fehler. Exit-Code wird **nicht** ausgewertet (immer 0).

### 3.3 Feldmodell und Anzeige im Inspektor

- **Feld:** Schlüssel (`IPTC:Keywords`), Gruppe 0/1, Name, Anzeigewert, Rohwert (auf Abruf), Quellenklasse (`exif`, `iptc`, `xmp`, `maker`, `icc`, `file`, `composite`, `other`), Merker (`unknown`, `duplicate`, `charset_guessed`, `composite`), Datenschutzklassen (`location`, `device_id`, `person`), logischer Schlüssel.
- **Ansicht:** Info-Kopf (Dateiname, Maße, Kamera, Objektiv, Aufnahmedatum, „Ort vorhanden“), darunter **Gruppen zum Auf- und Zuklappen** (EXIF, IPTC, XMP, Hersteller, Weitere, Datei), **Suchfeld** (Name, Wert, Gruppe, „n von N“), Schalter „Technische Felder zeigen“. Reiter **Unstimmigkeiten**: gleiche logische Schlüssel mit verschiedenen Werten in EXIF/IPTC/XMP; die App wählt nie still einen Wert aus.
- **Datenschutz:** Marken „Standort“, „Gerätekennung“, „Person“ am Feld; Hinweiszeile „GPS und Seriennummern vorhanden“. Es wird nichts entfernt. (Eine Funktion „Standort/Seriennummer entfernen“ ist denkbar, aber **nicht Teil dieses Entwurfs**.)
- **Tasten:** `⌥⌘I` öffnet und schließt den Inspektor (wie in Vorschau/Fotos); folgt der Auswahl im Betrachter und der Datei unter dem Cursor im Commander („folgt dem Commander“-Muster des Betrachters). Pfeiltasten blättern wie bisher.
- **Mehrere Bilder gewählt:** Inspektor zeigt nur die **gemeinsamen** Felder mit „Verschiedene Werte“ (gleiche Logik wie im Bearbeiten-Blatt, Abschnitt 7).
- **Formate lesen:** alles, was ExifTool kennt (auch RAW, HEIC, PDF). Bei Ordnern, Videos u. a.: „Keine Bild-Metadaten“.

### 3.4 Tempo

Lesen läuft im Hintergrund, abbrechbar, für die **sichtbare/ausgewählte** Datei; kein Lesen aller Dateien eines Ordners beim Öffnen. NAS-Dateien nur auf Auswahl. iCloud-Platzhalter werden **nicht geladen** (wie im Betrachter), Anzeige „liegt nur in iCloud“.

---

## 4. Welche Dateien man schreiben darf

| Art | Verhalten | Begründung |
|---|---|---|
| **JPEG** (`.jpg`, `.jpeg`) | in der Datei: EXIF, IPTC-IIM, XMP | ExifTool schreibt hier sehr zuverlässig; Bilddaten werden nicht neu kodiert |
| **TIFF** (`.tif`, `.tiff`) | in der Datei | typisches Scanner-Format; **Datei wird komplett neu geschrieben** (Größe/Zeit/NAS, Abschnitt 9). **Sehr große Dateien und BigTIFF: zu messen**, sonst überspringen mit Grund |
| **PNG** | **nur XMP** (kein IPTC-IIM, EXIF nur als `eXIf`-Block) | PNG kennt IIM nicht sinnvoll |
| **RAW** (NEF, CR2, CR3, ARW, RAF, ORF …) | **nie in der Datei**, nur Begleitdatei `Name.xmp` | RAW-Container sind herstellerspezifisch, ein Fehler zerstört das Original |
| **DNG** | zunächst wie RAW (Begleitdatei) | später prüfbar (Frage 5) |
| HEIC, WebP, PSD, PDF, Video … | **nur Lesen** | nicht im ersten Umfang |
| Pakete, Mediatheken (Fotos, Lightroom), Cloud-Platzhalter, Sperr-Dateien | gesperrt, mit Grund | wie im Commander |

Die Erkennung geht **nach Inhalt** (`File:FileType` aus dem Lesen), nicht nur nach Endung; eine Datei `.jpg`, die in Wahrheit etwas anderes ist, wird nicht geschrieben. Dateien außerhalb der Liste kommen in der Vorschau als „übersprungen: <Grund>“, nie still.

---

## 5. Felder und Tags (verbindlich für den Bau, vor der Messung „zu prüfen“ markiert)

**Grundsatz:** Ordnerwerk schreibt jedes Feld in **alle passenden Container der Datei** (EXIF, IPTC-IIM, XMP), damit keine Unstimmigkeiten entstehen und jedes Programm seinen Teil findet. Wir schreiben **explizit** die einzelnen Tags (Vorschau zeigt jedes genau) und nicht über die zusammengesetzten MWG-Tags von ExifTool; wir halten uns aber an die MWG-Zuordnung (Leitlinie der Hersteller-Allianz). Optional pro Lauf: „Nur XMP schreiben“.

| Feld (Oberfläche) | EXIF | IPTC-IIM | XMP | Hinweis |
|---|---|---|---|---|
| **Kamera** (Hersteller, Modell) | `IFD0:Make`, `IFD0:Model` | – | `XMP-tiff:Make`, `XMP-tiff:Model` | z. B. „NIKON CORPORATION“ / „NIKON F2“ |
| **Objektiv** | `ExifIFD:LensMake`, `ExifIFD:LensModel`, `ExifIFD:LensInfo` (4 Zahlen: kleinste und größte Brennweite, kleinste und größte Blende; **`LensInfo` ist der ExifTool-Name, `LensSpecification` gibt es nicht**; ohne Gruppenangabe landet `LensInfo` in `IFD0`, deshalb `ExifIFD:` ausdrücklich) | – | `XMP-exifEX:LensMake`, `LensModel`, `LensInfo`, **`XMP-aux:Lens`** | `aux:Lens` zeigt Lightroom im Feld „Objektiv“ (zu prüfen). Ältere Programme lesen nur `LensModel`. Alte Nikkore haben keine Elektronik: der Name kommt aus der Voreinstellung |
| **Brennweite** | `ExifIFD:FocalLength` (mm), optional `ExifIFD:FocalLengthIn35mmFormat` (bei Kleinbild = gleicher Wert) | – | `XMP-exif:FocalLength`, `XMP-exif:FocalLengthIn35mmFormat` (ExifTool-Name; „…Film“ gibt es nicht) | Festbrennweite: kommt aus dem Objektiv; Zoom: je Bild eintragen |
| **Blende** | `ExifIFD:FNumber` | – | `XMP-exif:FNumber` | Dezimalzahl (2,8), Anzeige „f/2,8“; pro Bild verschieden, daher meist Einzelwert (Frage 7) |
| **Film (Empfindlichkeit)** | `ExifIFD:ISO` | – | `XMP-exif:ISO` (ExifTool-Name; `ISOSpeedRatings` ist nur der Name im XMP-Standard) | Nennempfindlichkeit des Films (z. B. 400). Gibt es nicht für „Filmname“ |
| **Filmname und Entwicklung** | *kein Standard-Tag* | – | siehe unten | Vorschlag: **als Stichwörter** (Vorschlag A), optional in die Beschreibung (B), eigener XMP-Namensraum nur auf Wunsch (C) |
| **Aufnahmejahr/-datum** | `ExifIFD:DateTimeOriginal` (voll: `JJJJ:MM:TT hh:mm:ss`) | `IPTC:DateCreated` (`JJJJ:MM:TT`) | `XMP-photoshop:DateCreated` (darf **nur das Jahr** sein, `1978`) | siehe 5.2; **`ExifIFD:CreateDate` (Scan-Zeit) bleibt unangetastet** |
| **Titel** | – (Windows-`XPTitle` optional, Frage 8) | `IPTC:ObjectName` (**max. 64 Byte**) | `XMP-dc:Title` | |
| **Beschreibung** | `IFD0:ImageDescription` | `IPTC:Caption-Abstract` (**max. 2000 Byte**) | `XMP-dc:Description` | EXIF ist laut Spezifikation ASCII, Umlaute: Abschnitt 6.3 |
| **Stichworte** | (`XPKeywords`, optional) | `IPTC:Keywords` (je **max. 64 Byte**) | `XMP-dc:Subject`; optional `XMP-lr:HierarchicalSubject` für Lightroom | Liste; Modi: hinzufügen, entfernen, ersetzen |
| **Ort** | – | `IPTC:Sub-location` (32), `City` (32), `Province-State` (32), `Country-PrimaryLocationName` (64), `Country-PrimaryLocationCode` (**3 Buchstaben**) | `XMP-iptcCore:Location`, `XMP-photoshop:City`, `State`, `Country`, `XMP-iptcCore:CountryCode` | Koordinaten **nicht** (Frage 9); Zahlen in Klammern = IIM-Grenzen in Byte (zu prüfen) |
| **Urheber, Copyright** (optional) | `IFD0:Artist`, `IFD0:Copyright` | `IPTC:By-line` (32), `IPTC:CopyrightNotice` (128) | `XMP-dc:Creator`, `XMP-dc:Rights` | gehört in den „Satz“, damit alle Bilder ihn tragen |

**Nie geschrieben:** MakerNotes, GPS, Seriennummern und Besitzernamen der Kamera, Vorschaubild (Thumbnail), ICC-Profil, Bilddaten, `CreateDate`/`DateTimeDigitized`.

### 5.1 Film und Entwicklung (Vorschlag)

Kein Standard kennt „Ilford HP5 Plus, Rodinal 1+50, 11 min“. Vorschlag **A** (empfohlen, in jedem Programm sichtbar und durchsuchbar):

- Damit man später filtern kann, schreibt die App Film und Entwicklung als Stichwörter **flach** (`Ilford HP5 Plus`, `Rodinal`) und zusätzlich **hierarchisch** (`Film|Ilford HP5 Plus`, `Entwicklung|Rodinal 1+50`, `Kamera|Nikon F2`) in `XMP-lr:HierarchicalSubject`, was Lightroom als Stichwortbaum zeigt. Flach geht in IIM und XMP-`Subject`.
- **B (zusätzlich, optional):** eine Zeile am Ende der Beschreibung („Film: Ilford HP5 Plus 400 · Entwicklung: Rodinal 1+50, 11 min, 20 °C“), steuerbar in der Voreinstellung.
- **C (nur auf Wunsch):** eigener XMP-Namensraum `ordnerwerk:` über eine ExifTool-Konfigurationsdatei. Andere Programme zeigen nichts; Vorteil: sauber maschinenlesbar. Aufwand und Risiko höher, **nicht im ersten Umfang**.

### 5.2 Aufnahmejahr statt genauem Datum

Bei alten Filmen kennt Lutz oft nur das Jahr. EXIF verlangt ein volles Datum, XMP erlaubt nur `1978`. Vorschlag: Eingabe „Jahr“ (und auf Wunsch Monat/Tag); geschrieben wird
- `XMP-photoshop:DateCreated` = `1978` (nur Jahr, ehrlich),
- `ExifIFD:DateTimeOriginal` = `1978:01:01 12:00:00` (damit Fotos, Lightroom und Finder sortieren können),
- `IPTC:DateCreated` = `1978:01:01`. (Gemessen mit ExifTool 11.87: ExifTool schreibt auch `1978:00:00` ohne Meldung. Ob andere Programme Nullen im IIM-Datum lesen, bleibt M5/M6; wegen der Gleichbehandlung aller Container bleibt `01:01` der Vorschlag.)

Die Vorschau sagt deutlich „Datum auf 01.01.1978 gesetzt (nur Jahr bekannt)“; zusätzlich Stichwort „1978“ (Standard an). So entsteht keine vorgetäuschte Genauigkeit unbemerkt. (Frage 6)

---

## 6. Zeichensatz und Lesbarkeit

### 6.1 Grundsatz

Texte werden vor dem Schreiben **NFC-normalisiert** (der Mac liefert Umlaute oft zerlegt), Steuerzeichen entfernt, führende/abschließende Leerzeichen gekürzt, Länge gegen die IIM-Grenzen geprüft. Alles in **UTF-8**.

### 6.2 Grenzen im IPTC-IIM

Passt ein Wert nicht in das IIM-Feld (z. B. Titel über 64 Byte), wird **nichts still gekürzt**. Die Vorschau zeigt „IPTC-Titel wird bei 64 Byte gekürzt, EXIF/XMP behalten den vollen Text“. Wahl je Lauf: *IIM kürzen* (Standard) oder *IIM-Feld auslassen*.

### 6.3 Die Falle (aus dem IPTC-Projekt, Messung 13.25)

- **IPTC ohne `CodedCharacterSet`** liest ExifTool als Latin-1. UTF-8-Text ohne Angabe erscheint als Zeichensalat **ohne Warnung**. Deshalb schreibt Ordnerwerk beim Schreiben von IIM-Text **immer `IPTC:CodedCharacterSet=UTF8`** (**gemessen mit ExifTool 11.87: `-charset iptc=UTF8` allein genügt nicht**, es schreibt UTF-8-Bytes, setzt aber **kein** `CodedCharacterSet`, danach liest ExifTool die Datei als Latin-1 und zeigt `MÃ¼ller`; `IPTC:CodedCharacterSet=UTF8` ist also **Pflicht** in jedem Aufruf, der IIM-Text schreibt. Ohne beide Angaben wandelt ExifTool nach Latin-1: Zeichen außerhalb davon (`Ł`, `€`) gehen mit Warnung verloren. Wiederholung mit der gewählten Version in M2).
- **Vorhandene** IIM-Felder ohne Angabe sind das Risiko: Schaltet man die Datei auf UTF-8, werden alte Latin-1-Werte zu Salat. Regel: Hat die Datei IIM-Text mit Nicht-ASCII ohne `CodedCharacterSet`, **warnt die Vorschau** und bietet an, den **gesamten IIM-Block neu in UTF-8 zu schreiben** (Werte vorher als Latin-1 gelesen und umkodiert). Ohne Zustimmung wird die Datei **übersprungen** (Fable prüft diese Stelle).
- **EXIF-`ImageDescription`/`Artist`/`Copyright`** sind laut Spezifikation ASCII. Viele Programme lesen UTF-8 trotzdem richtig, manche nicht. Vorschlag: Umlaute in UTF-8 in EXIF **und** vollständig in XMP/IIM, und in Block 1 messen, wie Fotos, Lightroom und Capture One das lesen (M6). Zeigt eines Salat, wird die EXIF-Beschreibung **nur geschrieben, wenn ASCII**, und die anderen Container tragen den Text.
- Die Übergabe der Werte an ExifTool (Argumentdatei oder `-json=Datei`) wird so gewählt, dass Zeilenumbrüche, `-`, `@`, `=` am Wertanfang und Anführungszeichen unverändert ankommen (M2), und **nie über eine Shell** (nur `Process` mit Argumentliste).

### 6.4 Welche Programme was lesen

Aus Erfahrung, **in diesem Entwurf nicht geprüft** und Gegenstand von Messreihe M6 mit den Programmen, die Lutz wirklich benutzt (Frage 4):

- **Lightroom/Photoshop:** liest XMP vor IIM, EXIF; `aux:Lens`, `lr:HierarchicalSubject`; Begleitdatei `Name.xmp` bei RAW. Findet Ordnerwerk-Änderungen über das Änderungsdatum der Datei (Abschnitt 9).
- **Apple Fotos:** liest IIM/XMP-Titel, -Beschreibung, -Stichwörter beim **Import**; **ignoriert** Begleitdateien. Spätere Änderungen an einer schon importierten Datei übernimmt Fotos nicht.
- **Capture One:** liest XMP/IIM eingebettet, bei RAW die Begleitdatei.
- **Finder/Spotlight:** durchsucht Stichwörter und Beschreibung (zu prüfen); **Finder-Tags (bunte Etiketten) sind etwas anderes** und werden nicht berührt.

---

## 7. Bearbeiten: Oberfläche

### 7.1 Auswahl

- **Betrachter** bekommt eine **Mehrfachauswahl** in Liste und Symbolansicht (`⌘`-Klick, `⇧`-Klick, `⌘A`); die Einzelauswahl bleibt Standard, Pfeiltasten blättern wie bisher. Mit Auswahl erscheinen im Kontextmenü und in der Symbolleiste **„Metadaten bearbeiten …“** (`⌘E`? Kürzel in Block 4 festlegen, Konflikt mit bestehenden prüfen).
- **Commander:** Markiertes → Menü „Metadaten bearbeiten …“ (wie die Übergabe an „Komprimieren“ aus 2.0.1).
- Nicht schreibbare Dateien in der Auswahl (Abschnitt 4) bleiben **sichtbar markiert** („wird übersprungen: RAW → Begleitdatei“ usw.), die Zahl steht im Blatt-Kopf: „36 Bilder, 34 werden geändert, 2 übersprungen“.
- Obergrenze je Lauf (Vorschlag 2000 Dateien), damit Plan und Journal klein bleiben.

### 7.2 Das Blatt

Aufbau wie ein Finder-Informationsfenster (Formular mit Abschnitten), kein Eigenbau-Look:

1. **Satz** (oben): Auswahl einer gespeicherten Voreinstellung („Nikon F2 · Nikkor 50 mm · HP5“) füllt die Felder; danach ist alles noch änderbar. „Als neuen Satz sichern“.
2. **Aufnahme:** Kamera (Auswahlliste aus den Kameras), Objektiv (Auswahlliste), Brennweite, Blende, Film (Auswahlliste), Entwicklung (Auswahlliste), Aufnahmejahr (und optional Monat/Tag).
3. **Inhalt:** Titel, Beschreibung, Stichworte (Chips, Modus: *Hinzufügen* / *Entfernen* / *Ersetzen*), Urheber, Copyright.
4. **Ort:** Ort (Detail), Stadt, Bundesland, Land (mit Ländercode aus Liste).
5. **Optionen:** in die Datei / nur Begleitdatei; IIM kürzen oder auslassen; Änderungsdatum der Datei (Abschnitt 9); Sicherung des Originals (Abschnitt 10).
6. Unten: **„Vorschau …“** (nie sofort Schreiben). Standardknopf ist „Vorschau“, nie „Schreiben“.

**Je Feld drei Zustände** (Menü am Feld): *Nicht ändern* (Standard, Feld grau), *Setzen auf …*, *Leeren*. Haben die Dateien der Auswahl verschiedene Werte, steht „Verschiedene Werte“ als Platzhalter; erst Tippen oder „Setzen“ macht daraus eine Änderung. Feld-Wirkung wird live in einer Zeile unter dem Blatt-Kopf gezählt: „5 Felder, 34 Dateien“.

### 7.3 Pro Bild verschiedene Werte

Brennweite und Blende sind je Bild anders. Das Blatt hat dafür eine **zweite Ansicht „Tabelle“**: eine Zeile je Datei, Spalten Blende, Brennweite, Titel, Beschreibung (editierbar, Tab-Taste springt weiter); Titel kann ein **Muster** sein (`Italien 1978 – Bild {Nr}`, `{Dateiname}`, Zähler mit Startwert und Stellen, nach Dateiname sortiert). **Erst in Block 6** (Frage 7).

### 7.4 Zahlen und Texte

Eingabe mit **Komma** (Systemsprache), intern Punkt; Blende nur 0,7 bis 128, Brennweite 1 bis 5000 mm, Jahr 1826 bis laufendes Jahr + 1; fehlerhafte Felder sind rot **und** mit Text, nicht nur Farbe; „Vorschau“ bleibt gesperrt, bis alle Felder gültig sind.

---

## 8. Plan und Vorschau

1. **Plan (reine Logik, ohne Oberfläche testbar):** liest die betroffenen Felder jeder Datei, berechnet je Datei und Feld **das fertige Ergebnis** (alt → neu), nicht „+=“-Befehle. Listen (Stichworte) werden von der App zusammengesetzt (Hinzufügen ohne Dublette, Entfernen exakt, Ersetzen), dann **vollständig gesetzt**. So ist die Vorschau gleich dem, was geschrieben wird.
2. **Vorschau:** Tabelle „Datei · Feld · alt → neu“, gefiltert auf „nur geänderte“; Warnungen je Zeile (IIM zu lang, Zeichensatz, Datum nur Jahr, schreibgeschützt, RAW → Begleitdatei, Unstimmigkeit EXIF/XMP wird angeglichen). Kopfzeile: Anzahl, Gesamtgröße der Dateien, geschätzter Zusatzplatz (Sicherung, temporäre Datei), Volume (NAS?).
3. **Bestätigung** mit **Token wie in `Zusammenfuehren.Vorschau.bestaetigen`**: Die Ausführung bekommt nur ein Bestätigungsobjekt, das entsteht, wenn die angezeigte Anzahl zur Vorschau passt. **Enter wählt „Abbrechen“ bei Warnungen**, bei sauberer Vorschau „Schreiben“ (nicht rot; Änderung ist über Rückgängig umkehrbar).
4. **Nichts außerhalb der Vorschau.** Die Ausführung rechnet nicht neu.

---

## 9. Schreiben: Ablauf je Datei (Risiko HOCH)

Gilt für „in die Datei“. Alle Regeln liegen in der **Logik** (testbar), nicht in der Oberfläche. Der Detailentwurf für Block 5 verfeinert das; Opus prüft ihn **vor** dem Bau.

**Vorab für den ganzen Lauf**
- **Aktionssperre** (`AktionsSperre.swift`): kein Commander-Vorgang, kein Spiegeln und kein zweiter Metadaten-Lauf an denselben Dateien.
- Ruhezustand verhindern; Beenden der App wird abgefangen: **die laufende Datei wird fertig, dann Halt**; Rest bleibt „offen“ im Journal.
- **Journal (Write-ahead)** je Lauf im Datenordner: Lauf-ID, Liste der Dateien mit Zustand `offen → vorbereitet → geschrieben → geprüft → ausgetauscht` bzw. `uebersprungen(Grund)` / `fehler(Grund)`; nach jedem Schritt fortgeschrieben. Beim nächsten Start: offener Lauf wird **gemeldet** (Fortsetzen oder Verwerfen), liegen gebliebene Zwischendateien werden **gefunden und gemeldet** (nur eigene, am Namen und Journal erkennbar).

**Je Datei (Abschnitt 17.1 ersetzt Reihenfolge und Journal-Regeln, die Schritte unten gelten nur noch, wo 17.1 nichts anderes sagt)**
1. **Vorabprüfung (jedes Mal direkt vor dem Schreiben):** noch dieselbe Datei wie im Plan (Gerät, Inode, Größe, Änderungszeit, Erstelldatum); Art noch erlaubt; kein Sperrflag (`uchg`/`UF_IMMUTABLE`); Datei **und** Ordner beschreibbar; **freier Platz** ≥ Dateigröße (temporäre Datei) + Dateigröße (Sicherung, falls dort) + Reserve; keine Cloud-Datei; sonst `uebersprungen(Grund)`. **Flags und Rechte werden nie geändert**, um doch schreiben zu können.
2. **Sicherung des Originals** (Abschnitt 10).
3. **ExifTool schreibt in eine neue Datei** im selben Ordner (versteckter Name im Format des Commanders `.ordnerwerk-tmp-<UUID>`; gemessen: ExifTool erkennt den Dateityp am Inhalt, die Endung der Ausgabedatei ist egal; Näheres 17.1 H4), mit `-o` und **ohne** `-overwrite_original`. `-m` (kleinere Fehler ignorieren) wird **nicht** gesetzt. Das Original bleibt bis Schritt 6 unverändert.
4. **Prüfung der neuen Datei** (Prüfstufe „Standard“): (a) ExifTool liest die neue Datei **ohne Fehler**, (b) alle geschriebenen Felder haben **genau** den Planwert, (c) **alle anderen Felder** (außer `File:*`, `ExifTool:*`, abgeleitete Composites) sind unverändert gegenüber dem Stand vorher, (d) **Bild-Hash gleich** (`ImageDataHash`; **Verfügbarkeit je Format zu messen**; bei Formaten ohne Hash genügt (a) bis (c) plus Größen-Plausibilität), (e) Größe liegt in einem plausiblen Rahmen (nicht kleiner als das Original minus der entfernten Felder). Stufe „Schnell“ (für NAS, Einstellung): nur (a) bis (c).
5. **Attribute übertragen:** Erstelldatum, Rechte, ACL, **erweiterte Attribute** (Finder-Tags, Farbe, Herkunft `kMDItemWhereFroms`, Quarantäne) und, je Einstellung, das Änderungsdatum auf die neue Datei. Verfahren (`copyfile` mit Metadaten oder `FileManager.replaceItemAt`) wird in M4 gemessen; **Anforderung:** nach dem Austausch zeigt der Finder dieselben Etiketten, Tags und dasselbe Erstelldatum wie vorher.
6. **Austausch:** atomar auf demselben Volume (`rename`/`renamex_np`), das Original ist vorher gesichert. **Nie** `unlink` des Originals ohne gesicherten Ersatz.
7. **Journal** auf `ausgetauscht`; Ergebnisstand (Größe, Änderungszeit der neuen Datei) wird fürs Rückgängig gemerkt.

**Fehlerverhalten**
- Fehler in einer Datei (ExifTool-Meldung, Prüfung fällt durch, Platz fehlt, Volume weg): **Zwischendatei weg** (eigene, noch unfertige Datei, die einzige erlaubte Löschung wie im Commander 3.1), **Original unberührt**, Datei wird mit Grund aufgeführt, **die anderen laufen weiter**.
- **Notbremse:** 3 Fehler hintereinander oder „Laufwerk nicht mehr da“ → Lauf stoppt, Bericht „X geändert, Y fehlgeschlagen, Z noch offen“.
- Der Bericht prüft am Ende jede fehlgeschlagene Datei: noch gleiche Größe/Zeit wie vorher? Wenn nicht, rote Meldung.
- **Abbruch durch Lutz:** zwischen zwei Dateien; innerhalb einer Datei bis Schritt 5 ohne Folgen (Zwischendatei weg).

**Schreibgeschützt, NAS, Sperren**
- Datei oder Ordner schreibgeschützt, Freigabe nur lesend, `uchg`: **Überspringen mit Grund**, im Bericht sammeln. Für Begleitdateien genügt ein beschreibbarer **Ordner**.
- **NAS (SMB):** erlaubt, mit Hinweis in der Vorschau („Laufwerk: <Name>, 36 Dateien, ca. 5,4 GB werden gelesen und geschrieben“). Die Dateien laufen **nacheinander** (nie parallel), ExifTool arbeitet auf einer lokalen Zwischendatei **auf dem Ziel-Volume** (nicht im lokalen Temp-Ordner, weil sonst beim Austausch eine Kopie über das Netz nötig wäre). Verbindungsabbruch: Zwischendatei bleibt liegen, Journal zeigt es, Original unberührt. WebDAV, FTP, AFP gesperrt, FAT/exFAT mit Hinweis (Zeitgenauigkeit), Mediatheken/Pakete gesperrt (wie `ENTWURF-Komprimieren.md`).
- **Zeitstempel:** Vorschlag **Standard: Änderungsdatum aktualisieren** (ehrlich). Grund: Spiegeln (rsync vergleicht Größe und Zeit), Nextcloud, Lightroom und andere Programme erkennen Änderungen über das Änderungsdatum; bleibt die Zeit gleich und die Größe zufällig auch, übersieht ein Backup die Änderung. Wahlweise **„Änderungsdatum beibehalten“** (z. B. wenn Lutz im Finder nach Datum sortiert hat), mit Warnung „Backups und Programme bemerken die Änderung evtl. nicht“. **Erstelldatum bleibt immer.** (Frage 10)
- **Spiegeln-Aufträge** von Lutz sehen die geänderten Dateien beim nächsten Lauf als „geändert“; Vorschau erwähnt das nicht, aber die Anleitung.

### 9.1 Begleitdatei (XMP-Sidecar)

- Für RAW (und auf Wunsch für alles): `Name.xmp` neben der Datei (Namensform wie Lightroom/Capture One: Endung ersetzt, nicht angehängt).
- ExifTool erzeugt/aktualisiert **nur XMP** (EXIF-Felder erscheinen als `XMP-tiff/exif/aux`, IIM-Felder gibt es dort nicht). Existiert die Begleitdatei schon (von Lightroom!), wird sie **gelesen und ergänzt**, nie ersetzt; Sicherung der alten `.xmp` wie bei Dateien; **fremde Inhalte (Entwicklungseinstellungen) bleiben erhalten** (Test mit Attrappe).
- Fotos ignoriert Begleitdateien (Abschnitt 6.4); die Vorschau weist darauf hin.

---

## 10. Sicherung und Rückgängig

- **Sicherung des Originals vor jedem Austausch** (Standard **an**, abschaltbar je Lauf): auf APFS als **Klon** (`clonefile`, kostet fast keinen Platz und keine Zeit), sonst Kopie. Ort: Datenordner der App `Application Support/Ordnerwerk/Metadaten/Sicherung/<Lauf>/`; liegt die Datei auf einem anderen Volume ohne Klon (NAS), ist eine **volle Kopie** nötig; die Vorschau nennt den Platzbedarf, und fehlt Platz, fällt die App auf **„nur Metadaten sichern“** zurück (nur mit Bestätigung im Blatt, nicht still).
- **Metadaten-Schnappschuss** immer (klein): vorheriger Wert **aller geschriebenen Felder** je Datei im Protokoll (`Metadaten/Protokoll/<Lauf>.json`). Das Protokoll enthält Texte der Nutzerdaten, bleibt **lokal**, wird nie in Meldungen oder Fehlerberichte kopiert.
- **Rückgängig (Lauf):** je Datei, in dieser Reihenfolge:
  1. Gesicherte Originaldatei da **und** die Datei ist noch genau die von uns geschriebene (Größe, Änderungszeit, Erstelldatum) → **Original zurücktauschen**, die geänderte Datei geht in den **Papierkorb** (`Papierkorb.swift`; auf Volumes ohne Papierkorb nach `Sicherung`, nie gelöscht).
  2. Sonst, wenn die Datei sich seitdem geändert hat, aber die geschriebenen Felder noch unseren Werten entsprechen → **nur diese Felder** auf den alten Wert zurückschreiben (gleiche Pipeline wie Schreiben, mit Vorschau).
  3. Sonst: überspringen mit Grund („Datei wurde seitdem geändert“).
- **Sicherungen aufräumen:** Einstellungen → Metadaten zeigt Größe der Sicherungen und Knopf „Sicherungen löschen …“ (Bestätigung, Papierkorb). **Kein automatisches Löschen.** (Frage 11)
- Rückgängig der Sätze (Voreinstellungen) ist nicht nötig; sie sind JSON und exportierbar.

---

## 11. Voreinstellungen: Datenmodell

Alles als JSON im Datenordner `Application Support/Ordnerwerk/Metadaten/`, wie die anderen Bausteine (Auftrag, Verlauf). Jede Datei hat `version` und wird mit `decodeIfPresent` gelesen, damit alte Stände lesbar bleiben; nichts davon enthält Pfade.

```
kameras.json      [{ id, name:"Nikon F2", hersteller:"NIKON CORPORATION", modell:"NIKON F2", bemerkung }]
objektive.json    [{ id, name:"Nikkor-S Auto 50 mm f/1,4", hersteller:"Nikon", modell:"Nikkor-S Auto 50mm f/1.4",
                     brennweiteVon:50, brennweiteBis:50, blendeKleinste:1.4, blendeGroesste:16,
                     baujahr?, bemerkung }]            // Zoom: Von≠Bis, Brennweite je Bild
filme.json        [{ id, name:"Ilford HP5 Plus 400", hersteller:"Ilford", iso:400, art:"s/w-Negativ", format:"35 mm" }]
entwicklungen.json[{ id, name:"Rodinal 1+50, 11 min, 20 °C" }]
saetze.json       [{ id, name:"Nikon F2 · 50 mm · HP5",
                     kamera:id?, objektiv:id?, film:id?, entwicklung:id?,
                     felder:{ titel?, beschreibung?, stichworte?:[…], stichwortModus?, jahr?, ort?:{ort,stadt,land,laenderCode,bundesland}, urheber?, copyright?,
                              filmAlsStichwort:true, entwicklungInBeschreibung:false } }]
```

- Ein **leeres (fehlendes) Feld im Satz heißt „nicht ändern“** (nicht „leeren“).
- Verweise auf Kamera/Objektiv/Film sind IDs; wird ein Eintrag gelöscht, zeigt der Satz „(gelöscht)“ und trägt seine Werte nicht mehr ein (nicht still weiterverwenden).
- **Start-Listen:** beim ersten Öffnen leer, mit einem Knopf „Beispiele laden“ (Nikon F2 und gängige Nikkor-Festbrennweiten, einige Filme); die Namen kommen von Lutz (Frage 3). Keine Liste ist fest eingebaut, die Beispiele liegen als mitgelieferte JSON-Datei.
- **Export/Import** als eine JSON-Datei („Metadaten-Voreinstellungen“), Import mit Vorschau und Zusammenführen nach `id`/Name, nie still überschreiben. Teilen mit anderen ist erwünscht (Objektivlisten), deshalb **keine persönlichen Angaben** (kein Urheber/Copyright) in Kameras, Objektiven und Filmen; die liegen nur in Sätzen.
- Speicherort der Einstellungen („zuletzt benutzter Satz“, Prüfstufe, Zeitstempel-Wahl, Sicherung an/aus, Begleitdatei) in den App-Einstellungen (`UserDefaults`).

---

## 12. Technik und Aufteilung in Blöcke

**Dateien (Vorschlag), Unterordner `Ordnerwerk/Sources/Bausteine/Metadaten/` wie `Commander/`:**
`ExifToolLocator.swift` (Perl- und Skriptpfad, Versionsprobe, Umgebung), `ExifToolProzess.swift` (Start, Zeitgrenze, Ausgabegrenze), `MetadatenFelder.swift` (Feldmodell, Quellenklassen, Datenschutz, logische Schlüssel, aus `Resources/Metadaten/*.json`), `MetadatenLesen.swift`, `MetadatenVoreinstellungen.swift`, `MetadatenAbbildung.swift` (Feld → Tags je Format), `MetadatenPlan.swift` (reine Logik), `MetadatenSchreiben.swift` (Ablauf aus Abschnitt 9), `MetadatenJournal.swift`, `MetadatenRueckgaengig.swift`, `MetadatenSteuerung.swift` (`@Observable`), `MetadatenInspektor.swift`, `MetadatenBlatt.swift`, Einstellungs-Reiter. Gleiche Bauweise wie `Zusammenfuehren*` und Commander: reine Logik als `enum` mit `Sendable`-Strukturen, Bestätigung als Token, Protokoll als JSON. Wiederverwendet: `DateiStat`, `echterPfad`, `AktionsSperre`, `Papierkorb`, `AppOrdner`, `Pruefsumme`.

**Texte** in fünf Sprachen (Oberfläche). ExifTool-Namen und -Meldungen bleiben Englisch (Hinweis „Meldung von ExifTool“), die eigenen Texte (Feldnamen im Blatt, Warnungen) sind übersetzt.

| Block | Inhalt | Risiko | Prüfung |
|---|---|---|---|
| **0 – Messreihen** (Spike, nichts im Produkt) | ExifTool-Version mit Systemperl starten, Größe/Startzeit; Messungen M1 bis M7 (Abschnitt 13): Tags, Zeichensätze, Datum nur Jahr, Hash, Attribute nach Austausch, Lesbarkeit in Lutz’ Programmen. Ergebnis: Ergänzung dieses Entwurfs | niedrig | Opus liest die Ergebnisse |
| **1 – ExifTool einbinden** | `Vendor/exiftool`, Skript, `project.yml`, `ExifToolLocator`, Test „Paket“, README, Info-Fenster, Lizenz | mittel | Opus-Prüfung (Lizenz, Paket) |
| **2 – Lesen** | Prozess, Feldmodell, Gruppen, Suche, Unstimmigkeiten, Datenschutz-Marken, Inspektor im Betrachter, Anbindung an den Commander | niedrig–mittel | Opus-Prüfung (Prozesssicherheit, Texte als Text) |
| **3 – Voreinstellungen** | JSON-Modell, Verwaltung in den Einstellungen, Export/Import, Beispiele | niedrig | Opus |
| **4 – Auswahl, Blatt, Plan, Vorschau** | Mehrfachauswahl im Betrachter, Blatt, Plan (reine Logik, **Trockenlauf ohne Schreiben**), Abbildung Feld → Tags, Grenzen, Zeichensatz-Regeln | mittel | Opus-Prüfung des Plans |
| **5 – Schreiben** | Pipeline Abschnitt 9, Journal, Sicherung, Rückgängig, Begleitdatei, Volumes | **hoch** | **Detailentwurf zuerst von Opus geprüft, Diff von Fable geprüft**; Opus `max`, wenn kein Fable im Konto |
| **6 – Feinschliff** | Tabelle für Einzelwerte und Titelmuster, Anleitung (5 Sprachen) und Bilder, Texte, Release | niedrig–mittel | Opus; **vor dem Release Fable** |

**Version:** Vorschlag **2.1.0** für Blöcke 1 bis 3 (Lesen, nach Freigabe), **2.2.0** für Blöcke 4 bis 6 (Bearbeiten). Lutz setzt die Version; Tag und Update-Signatur wie in CLAUDE.md. Veröffentlicht wird gesammelt am Ende, nicht je Block. Je Block eine frische Sonnet-Sitzung mit kurzem Auftrag.

---

## 13. Tests und Messreihen

### 13.1 Testbilder ohne private Metadaten

- **Alles wird zur Testzeit erzeugt** (kleine Bilder per ImageIO oder `sips` im Testcode, Metadaten per ExifTool aus den **erfundenen** Werten „Testkamera A“, „Testobjektiv 50 mm f/1,8“, „Teststraße 1“, „Müller“ für Umlaute). Keine echten Fotos, keine GPS-Werte, keine Namen von Lutz, keine Pfade im Repository. Falls Dateien eingecheckt werden, nur winzige selbst erzeugte (< 50 KB) mit erfundenen Werten.
- **Bestand:** JPEG ohne Metadaten · JPEG mit EXIF+IIM+XMP (mit absichtlichen Unstimmigkeiten) · JPEG mit **Latin-1-IIM ohne `CodedCharacterSet`** · TIFF (Strips, 16 Bit, mehrseitig) · großes TIFF (z. B. 150 MB, nur auf Anforderung) · PNG · abgeschnittene JPEG · Zufallsdaten mit Endung `.jpg` · RAW-Attrappe (TIFF-Inhalt mit Endung `.nef`) · Datei mit schon vorhandener Lightroom-artiger `.xmp` (mit fremden Einträgen) · Datei mit NFD-Namen und Leerzeichen · Datei mit Finder-Tag und Quarantäne-Attribut · iCloud-Platzhalter-Attrappe.
- **Dateisystem:** schreibgeschützte Datei (`chmod`), Datei mit `uchg`, schreibgeschützter Ordner, schreibgeschützt eingehängtes Disk-Image, volles Disk-Image (zu wenig Platz), Image mit APFS und eins mit exFAT (Klon ja/nein), eine Datei, die **während des Laufs** geändert wird (Prüfung greift), Abbruch zwischen und in einer Datei, Lauf wird beendet und neu gestartet (Journal). Die Muster liegen in den Commander-Tests (`CommanderVolumeTests`, `CommanderSKillPunktTests`).

### 13.2 Muss-Tests je Block

- **Block 1:** Paket enthält `exiftool` und `lib`, Version stimmt, Skript unverändert, `-ver` läuft, ohne Perl klare Meldung, kein Zugriff auf `~/.ExifTool_config`.
- **Block 2:** Doppelte Tags bleiben erhalten (`-G0:1:4`), Warnungen und Fehler getrennt, `Error` → „nicht lesbar“, Zeit- und Ausgabegrenze beenden den Prozess, Latin-1-IIM wird als `charset_guessed` markiert, Werte mit `<`, Zeilenumbruch, Steuerzeichen erscheinen als Text, 1000-Stichwörter-Warnung kommt an, Datenschutz-Klassen für GPS/Seriennummer.
- **Block 4:** Plan je Format und Feld, Listenmodi (Hinzufügen ohne Dublette, Entfernen, Ersetzen), Mehrfachauswahl „Verschiedene Werte“, Grenzen (64/2000 Byte, in **Byte**, nicht Zeichen, mit Umlauten), Zahlen mit Komma, Datum nur Jahr, Satz mit gelöschtem Objektiv, Bestätigungsobjekt nur bei passender Anzahl, **Trockenlauf verändert keine Datei** (Hash vorher/nachher).
- **Block 5:** Bild-Hash gleich, alle anderen Felder gleich, Original bis zum Austausch unverändert (auch bei Abbruch), fehlgeschlagene Datei hinterlässt keine Zwischendatei, Journal-Wiederanlauf, Rückgängig aller drei Stufen, Erstelldatum/Tags/Etiketten/Quarantäne bleiben, Zeitstempel je Einstellung, schreibgeschützt/`uchg`/zu wenig Platz/Datei verändert → übersprungen mit Grund, Begleitdatei ergänzt statt ersetzt, Notbremse, **kein `_original`** im Ordner, **kein `-overwrite_original`** (Test auf die Argumentliste), IIM mit `CodedCharacterSet=UTF8`.

### 13.3 Messreihen (Block 0)

| Nr | Frage |
|---|---|
| M1 | ExifTool (gewählte Version) mit Systemperl: Startzeit, Größe im Paket, mit Quarantäne-Markierung |
| M2 | Werteübergabe: Argumentdatei oder `-json=`; Umlaute, Zeilenumbrüche, Sonderzeichen; `CodedCharacterSet` und `-charset` bei IIM und EXIF |
| M3 | Listen: `+=`/`-=`-Verhalten, Dubletten; Grenzen IIM (Byte), Verhalten bei zu langen Werten (Warnung? Kürzen?) |
| M4 | Attribute nach Austausch: Erstelldatum, Finder-Tags, Etiketten, ACL, Quarantäne; `copyfile` oder `replaceItemAt`; auf APFS und SMB |
| M5 | Nur Jahr: IIM-Datum mit Nullen, XMP-Jahr; wie lesen Programme `1978:01:01 12:00:00` |
| M6 | Lesbarkeit der Felder aus Abschnitt 5 in den Programmen von Lutz (Fotos? Lightroom? Capture One? Finder-Info?): Kamera, Objektiv (`aux:Lens`), Brennweite, Blende, Stichwörter (flach/hierarchisch), Titel, Beschreibung mit Umlauten, Ort |
| M7 | TIFF: BigTIFF, 16 Bit, mehrseitig, sehr groß (Zeit auf SMB), `ImageDataHash` je Format (JPEG, TIFF, PNG) |

---

## 14. Offene Fragen an Lutz

**Entschieden von Lutz am 20.12.2026 (Empfehlung übernommen): Nr. 2, 6, 7, 8, 9, 10, 11, 12, 13.** Nr. 2: Systemperl (Weg A). Nr. 6: nur Jahr als 01.01. 12:00 in EXIF/IIM, echtes Jahr in XMP, Jahreszahl als Stichwort. Nr. 7: erst ein Satz je Film plus Einzelbearbeitung, Tabelle mit Block 6. Nr. 8: keine Windows-Felder. Nr. 9: nur Ortsnamen, GPS später und getrennt. Nr. 10: Änderungsdatum aktualisieren. Nr. 11: Sicherung an, bei „in die Datei“ nicht abschaltbar (E1), neben der Datei (E2), nie automatisch löschen, Hinweis ab 20 GB. Nr. 12: Vorschlag A plus optionale Zeile in der Beschreibung (B). Nr. 13: Lesen 2.1.0, Bearbeiten 2.2.0. **Ebenfalls am 20.12.2026 beantwortet:** Nr. 1: **kein eigener Seitenleisten-Punkt**; der Inspektor und das Bearbeiten-Blatt liegen im Betrachter (Aufruf auch aus dem Commander). Nr. 3: die Listen für Gehäuse, Objektive, Filme und Entwickler sind noch nicht vollständig; Lutz liefert sie nach, bis dahin leere bzw. frei erweiterbare Start-Listen. Nr. 4: Lutz liest die Bilder mit **verschiedensten Programmen**, ohne besonderen Schwerpunkt; daher alle drei Container (EXIF, IIM, XMP) nach MWG schreiben, wie im Entwurf vorgesehen, Messreihe M6 mit Fotos und Finder. Nr. 5: Scans sind in der Regel **TIFF**, andere Formate kommen vor; TIFF und JPEG in der Datei, RAW/DNG nur per Begleitdatei, dazu die Wahl „immer nur Begleitdatei“ (Empfehlung übernommen). Nr. 14: Urheber/Copyright ist **frei eintragbar** und Teil der Voreinstellungen, keine feste Schreibweise vorgegeben.
**Offen bleibt nur die Lieferung der Listen (Nr. 3)**; sie blockiert nur die Start-Listen, nicht den Bau.

1. **Wo im Programm?** Inspektor im Betrachter plus Bearbeiten-Blatt aus Betrachter und Commander (Empfehlung) oder ein **eigener Seitenleisten-Punkt** „Bild-Metadaten“ mit Ordnerwahl für „ganzen Film bearbeiten“?
2. **Perl:** Reicht für den Anfang das Systemperl (Weg A, Empfehlung), oder soll gleich ein eigenes Perl mit (Weg B, +15 bis 25 MB, Bauskript)? Zählt die App für andere Mac-Nutzer ohne Perl?
3. **Welche Objektive, Kameras, Filme und Entwicklungen** gehören in die Start-Listen? Brauche ich: Nikon F2 (und weitere Gehäuse?), die genauen Nikkor-Bezeichnungen (z. B. „Nikkor-S Auto 50 mm f/1,4“, Baujahr/Version), ob Zooms dabei sind, die Filme (Ilford, Kodak, Fomapan …), Entwickler und Zeiten.
4. **Mit welchen Programmen** liest du die Bilder später (Fotos, Lightroom, Capture One, nur Finder/Spotlight, Nextcloud/Fotos auf dem Server)? Daran hängt, welche Tags wichtig sind und wo Messreihe M6 prüft.
5. **Welche Dateiarten** haben deine Scans (TIFF, JPEG, DNG vom Scanner?) und kommen RAW-Dateien vor? Soll **DNG** in der Datei geschrieben werden dürfen oder nur per Begleitdatei? Soll es eine Wahl „immer nur Begleitdatei“ geben?
6. **Aufnahmedatum:** Reicht „nur Jahr“ mit 01.01. 12:00 in EXIF/IIM (und echtem Jahr in XMP), plus Stichwort mit der Jahreszahl? Oder soll das Datum **leer** bleiben, wenn nur das Jahr bekannt ist?
7. **Blende und Brennweite je Bild:** Reicht anfangs ein Satz für den ganzen Film (gleiche Werte) plus Einzelbearbeitung, oder brauchst du die **Tabelle mit Titelmuster** (Block 6) schon früher?
8. **Windows-Felder** (`XPTitle`, `XPKeywords`, UTF-16) auch schreiben? (Hilft nur beim Windows-Explorer, Empfehlung: nein.)
9. **Ort:** Nur Namen (Stadt, Land …) oder später auch **GPS-Koordinaten** (Datenschutzklasse „Standort“)? (Empfehlung: nur Namen, Koordinaten später und getrennt.)
10. **Änderungsdatum der Datei:** aktualisieren (Empfehlung, damit Spiegeln/Backup/Lightroom die Änderung sehen) oder beibehalten als Standard?
11. **Sicherungen** der Originale: Standard an? Wie lange behalten, und soll es eine **Obergrenze** (z. B. 20 GB) mit Hinweis geben? Nie automatisch löschen (so im Entwurf).
12. **Film und Entwicklung:** Vorschlag A (Stichwörter flach und hierarchisch) plus optionale Zeile in der Beschreibung (B) okay, oder doch ein eigener XMP-Namensraum (C)?
13. **Version und Reihenfolge:** Erst Lesen als 2.1.0 veröffentlichen und dann Bearbeiten als 2.2.0 (Empfehlung), oder alles zusammen?
14. **Urheber/Copyright** im Satz: Soll das Feld Teil der Voreinstellungen sein, damit alle Scans es tragen? Welche Schreibweise?

---

## 15. Grenzen und bewusst nicht Teil dieses Entwurfs

- Kein Schreiben in MakerNotes, GPS, Seriennummern; kein Entfernen von Standort/Seriennummer (später eigener kleiner Entwurf denkbar).
- Kein Bearbeiten von HEIC, WebP, PSD, PDF, Video.
- Keine Finder-Tags (bunte Etiketten) als Stichwörter; keine Synchronisation mit der Fotos-Mediathek.
- Kein Export der Metadaten als JSON/CSV (IPTC kannte das; hier erst auf Wunsch).
- Kein Hintergrund-Überwachen von Ordnern, kein automatisches Eintragen beim Import.
- Keine Netzwerkzugriffe durch ExifTool (Aufruf ohne Optionen, die URLs laden; Skript wird unverändert aus dem Paket gestartet).

## 16. Hinweise für die Prüfung

- **Opus (vor dem Bau):** Lücken in Abschnitt 9 (Reihenfolge, Zeitpunkt der Prüfungen), die Entscheidung gegen `-overwrite_original` und für `-o`, Perl-Weg, Rechtsfragen (Abschnitt 2.1), Annahmen in Abschnitt 5/6, die als „zu prüfen“ stehen. Widersprüche zu `ENTWURF-Commander.md` (Papierkorb, Sperren).
- **Fable (Block 5, vor Release):** Austausch und Sicherung auf allen Volumes, Rückgängig, Zeichensatz-Umkodierung des IIM-Blocks (6.3), Stellen, an denen Nutzerdaten (Texte der Metadaten) in Protokolle und Meldungen gelangen, Prozessstart (keine Shell, keine Pfade als Optionen), Journal-Wiederanlauf.

---

## 17. Ergebnis der Opus-Prüfung (20.12.2026) — verbindlich

**Vorrang:** Dieser Abschnitt gilt vor den Abschnitten 1–16, wo sie sich widersprechen. Sonnet baut nach ihm. Geprüft wurde gegen `CLAUDE.md`, `ENTWURF-Commander.md` (Abschnitt 10, vor allem 10.1, 10.2, 10.4, 10.6, 10.7, 10.15 O1–O4), `ENTWURF-rsync-einbinden.md` und die Vorlage aus dem Schwesterprojekt (Datenmodell und Messungen 13.25), dazu **eigene Messungen mit dem lokal installierten ExifTool 11.87** (nur auf selbst erzeugten 1×1-Testbildern in einem Wegwerf-Ordner, nichts im Projekt). Die Messwerte unten sind mit **11.87** erhoben, nicht mit 13.x; Block 0 wiederholt sie mit der gewählten Version, an den Aussagen ändert das voraussichtlich nichts. Es wurde kein Code geändert.

### 17.0 Gesamturteil

Der Entwurf ist in Aufbau, Sicherheitsdenken und Abgrenzung gut (Plan vor Schreiben, Original bleibt bis zum Austausch unberührt, Bild-Hash, feste Feldliste, kein MakerNote/GPS). Für das **Lesen (Blöcke 1–3)** ist er nach den Korrekturen unten baureif. **Das Schreiben (Block 5) ist nicht baureif**: Abschnitt 9 sagt „Write-ahead“, beschreibt aber ein nachträgliches Journal, enthält keine Dauerhaftigkeit (`fsync`) vor dem Austausch, hat ein Zeitfenster zwischen Prüfung und Austausch und behandelt Symlinks, Hardlinks und ExifTool-Warnungen nicht. Das ist der Detailentwurf, den Abschnitt 16 ohnehin vor Block 5 verlangt; 17.1 gibt ihm die Anforderungen vor.

### 17.1 Befunde HOCH (Datenverlust oder stille Fehler möglich)

| Nr. | Befund | Behebung (verbindlich für den Detailentwurf Block 5) |
|---|---|---|
| **H1** | **Kein `fsync` vor dem Austausch** (Commander O1). Schritt 6 ersetzt das Original per `rename`, die Zwischendatei und ihr Inhalt können aber noch im Cache liegen. Stromausfall oder Abziehen des Laufwerks danach: Name zeigt auf eine kaputte oder leere Datei, das Original ist nur noch in der Sicherung (die bei „Sicherung aus“ nicht existiert, siehe M1). | Vor dem Austausch: `fsync` der Zwischendatei (nach dem Prüfen, nach Schritt 5), bei Volumes ohne Klon-Sicherung auch der Sicherungskopie, dann **einmal `fcntl(F_FULLFSYNC)`** auf dem Zielvolume; nach dem `rename` `fsync` des Ordners. Reihenfolge wird über die Dateisystem-Schnittstelle getestet (wie Commander 10.13). Der Bericht sagt nicht „auf Platte geprüft“. |
| **H2** | **ExifTool meldet beim Schreiben Fehler als Warnung mit Exit-Code 0.** Gemessen: `-ExifIFD:FNumber=abc` ergibt nur `Warning: Not a floating point number`, Exit-Code 0, „1 image files copied“ (es wurde **nichts** geschrieben, die Ausgabedatei ist eine unveränderte Kopie). Zu lange IIM-Werte: `Warning: [Minor] … exceeds length limit (truncated)`, Exit-Code 0, Datei **geschrieben und gekürzt**. Ein Ablauf, der nur den Exit-Code prüft, meldet „geändert“. Auch die Aussage „`-m` weglassen genügt“ (Schritt 3) stimmt so nicht: ohne `-m` bleiben Minor-Meldungen **Warnungen**, die Datei entsteht trotzdem. Dazu: Der Exit-Code ist beim **Schreiben** nicht immer 0 (z. B. 1, wenn die `-o`-Zieldatei existiert), beim **Lesen** schon (aus IPTC). | **Jede** Zeile auf stderr beim Schreiben (`Warning`, `Error`) macht die Datei zu „fehlgeschlagen“, außer einer **Positivliste** bekannter harmloser Meldungen, die der Detailentwurf aus Messungen ableitet. Zusätzlich zählt die Zusammenfassungszeile („1 image files created“ vs. „…copied“/„…weren’t updated“). Maßgeblich bleibt die Prüfung (b) am Ergebnis (Planwert genau gleich), nicht die Ausgabe. Test: absichtlich ungültiger Wert, zu langer Wert, unbekannter Tag, Tag, den das Format nicht kennt. |
| **H3** | **Zeitfenster zwischen Vorabprüfung und Austausch.** Die Identitätsprüfung steht nur in Schritt 1. Bis Schritt 6 vergehen bei einem 200-MB-TIFF auf SMB Minuten (Sicherung, Schreiben, Prüfen, Attribute). Ändert in der Zeit ein anderes Programm die Datei (Lightroom, Nextcloud, Spiegeln), wird die Änderung durch den Austausch überschrieben; die Sicherung enthält sie nicht (sie wurde vorher gemacht). Das ist genau das Szenario von Commander H5/10.7. | **Unmittelbar vor dem Austausch** (nach `F_FULLFSYNC`) noch einmal `fstat`/`lstat` des Originals gegen den Plan: Art, Größe, mtime ns, **ctime ns** (ctime kann man nicht setzen, es zeigt jede spätere Änderung), Inode, Volume-UUID. Abweichung: Zwischendatei verwerfen, Datei „hat sich geändert“, Original unberührt. Das Rest-Zeitfenster (Mikrosekunden) wird wie Commander 10.14 als Restrisiko genannt. Die Sicherung wird **nach** der Prüfung und **kurz vor** dem Austausch gemacht (siehe 17.3 M2), nicht am Anfang. |
| **H4** | **Das Journal ist nicht Write-ahead.** Abschnitt 9 nennt es so, schreibt aber „nach jedem Schritt fortgeschrieben“; die Zustände `offen → … → ausgetauscht` sind nachträgliche Haken. Für den zerstörenden Schritt (Austausch) fehlt die **`absicht`-Zeile auf Platte vorher**. Nach einem Absturz zwischen `rename` und Journal-Eintrag ist nicht entscheidbar, ob getauscht wurde. Außerdem weicht der Name der Zwischendatei (`.ordnerwerk-<Lauf>-<Nr>.tmp`) vom Commander-Präfix `.ordnerwerk-tmp-<UUID>` ab, sodass dessen Wiederanlauf und Aufräumen sie nicht kennen, und der Text lässt das `unlink` eigener Zwischendateien ohne die engen Bedingungen aus Commander 10.4 zu. | Gleiches Verfahren wie Commander 10.1: JSON Lines je Lauf, **vor** dem Austausch eine `absicht`-Zeile mit Pfad (Rohbytes), Inode/Volume-UUID des Originals, Inode der Zwischendatei, Sicherungsort, **`F_FULLFSYNC`** (Journalordner nach dem Anlegen ebenfalls); `fertig` danach. Wiederanlauf entscheidet über den **Inode der Datei am Zielnamen** (= Zwischendatei: getauscht; = Original: nicht getauscht). Zwischendateien tragen **`.ordnerwerk-tmp-<UUID>`** und liegen in einem eigenen Unterordner `.ordnerwerk-tmp/` (Rechte `0700`, siehe H6); `unlink` nur nach Commander 10.4 (Journal, dieser Lauf, `lstat`, Präfix, `unlinkat`), Reste früherer Läufe in den **Papierkorb**, nie `unlink`. Kann das Journal nicht geschrieben werden, schreibt der Lauf nicht. |
| **H5** | **Symlinks und Hardlinks werden nicht behandelt.** Gemessen: ExifTool folgt einem Symlink beim Lesen und schreibt `-o` die Zieldatei; ein Austausch per `rename` auf den Link-Namen **ersetzt den Link durch eine reguläre Datei**, die Zieldatei bleibt unverändert, der Link ist weg. Bei Hardlinks (`st_nlink > 1`) bricht der Austausch die Verbindung: die anderen Namen behalten den alten Inhalt, Änderungen sind nur an einem Namen sichtbar. | Vorabprüfung (Schritt 1) per `lstat`: **Symlink, Alias-Datei und `st_nlink > 1` werden übersprungen** mit Grund („Verknüpfung“, „mehrfach verlinkt“). Kein Auflösen und Schreiben ins Ziel in Version 1. Tests: Symlink, Hardlink, Link auf RAW. |
| **H6** | **Zwischendatei zunächst mit den Standardrechten** (Commander O4). ExifTool legt die `-o`-Datei mit `umask` an (gemessen `0644`); eine private Datei (`0600`) ist während der Arbeit und nach einem Absturz für andere Benutzer lesbar. Und Rechte, Besitzer und ACL des Originals kommen erst in Schritt 5 dazu; eine ACL mit „deny delete“ kann Schritt 6 scheitern lassen (dann Zwischendatei weg, Datei „übersprungen“, das ist in Ordnung, muss aber getestet sein). | Zwischendateien in einem Unterordner `.ordnerwerk-tmp/` mit **`0700`** neben der Datei (gleiches Volume, damit der Austausch ein `rename` bleibt); ExifTool schreibt dorthin. Danach Rechte/Besitzer wie das Original (soweit möglich, nie `root`, nie Besitzer erzwingen), ACL **erst unmittelbar vor dem Austausch** (nicht schon beim Schreiben, Commander 10.4). Der Unterordner wird nach dem Lauf entfernt, wenn er leer ist. |

### 17.2 Befunde MITTEL

| Nr. | Befund | Behebung |
|---|---|---|
| **M1** | **„Sicherung abschaltbar“ widerspricht der Regel „nichts endgültig gelöscht“** (Abschnitt 0 Nr. 7, CLAUDE.md, Commander: Ersetzen legt das Original in den Papierkorb). Ohne Sicherung geht beim Austausch das **Original-Bytemuster** verloren; dagegen helfen nur die Prüfungen. Auch das stille Rückfallen auf „nur Metadaten sichern“ bei Platzmangel (Abschnitt 10) ist so ein Fall. | Sicherung bei „in die Datei“ ist **nicht abschaltbar**. Fehlt der Platz, wird die Datei **übersprungen**. „Nur Metadaten sichern“ gibt es nur als **ausdrückliche, je Lauf bestätigte** Wahl im Blatt mit klarem Satz („Das Original wird ersetzt und ist danach nicht mehr vorhanden“) und nie als Standard. Entscheidung für Lutz: 17.5 E1. |
| **M2** | **Reihenfolge Sicherung vor Schreiben** (Schritt 2) kopiert bei NAS-Dateien 5 GB, bevor klar ist, ob das Schreiben klappt, und lädt sie zusätzlich auf die kleine Mac-Platte (CLAUDE.md: 96 % voll, Regel „Speicherplatz“), wenn der Sicherungsort in `Application Support` liegt. Bei Fehlern ist die Arbeit umsonst. | Reihenfolge: ExifTool schreibt → Prüfung → **dann erst Sicherung** (Klon oder Kopie) → Prüfung des Originals (H3) → `fsync` → `absicht` → Austausch. **Sicherungsort standardmäßig auf dem Volume der Datei** (versteckter Ordner `.ordnerwerk-sicherung/<Lauf>/` neben dem Bild; auf APFS Klon, auf SMB Server-seitig oder Kopie), nicht im lokalen Datenordner; Vorschau nennt den Ort und den Platz. Das ist auch der Weg, Netzwerkverkehr zu sparen. Alternative für den Detailentwurf: `renamex_np(RENAME_SWAP)`, wo `VOL_CAP_INT_RENAME_SWAP` das Volume zusagt (APFS): tauscht Zwischendatei und Original **atomar** und lässt das Original als „Sicherung“ unter dem Zwischennamen zurück, ohne Kopie und ohne Zeitfenster mit fehlendem Namen; ohne Unterstützung Rückfall auf Klon/Kopie + `rename`. (Commander 10.2 lehnt SWAP für das Ersetzen ab, wegen unsicherer Unterstützung auf HFS+/exFAT/SMB; hier nur mit Fähigkeitsabfrage.) |
| **M3** | **Rückgängig Stufe 1** (Abschnitt 10) erkennt „noch genau die von uns geschriebene Datei“ an Größe, Änderungszeit und Erstelldatum. Bei „Änderungsdatum beibehalten“ ist die Änderungszeit gleich der alten, bei kleinen Metadaten-Änderungen oft auch die Größe: nicht unterscheidbar. Und: das Zurücktauschen aus einer Sicherung auf **anderem Volume** ist eine Kopie über das Volume, nicht atomar. | Identität zusätzlich über **ctime ns, Inode, Volume-UUID** und einen Hash der geschriebenen Datei im Protokoll (SHA-256 bei lokalen Volumes, bei NAS ersatzweise Größe + ctime + Teil-Hash Anfang/Ende, im Detailentwurf festlegen). Zurücktauschen immer über **Zwischendatei auf dem Zielvolume + `fsync` + Austausch** wie beim Schreiben (gleiche Pipeline, gleiche Prüfungen), nie als direktes Überschreiben. `ctime` ist auf SMB unzuverlässig; dann schwächere Identität und im Bericht gesagt. |
| **M4** | **Zeitgrenze für das Schreiben fehlt.** 3.2 nennt 30 s/120 s fürs Lesen. Ein 5-GB-TIFF auf SMB schreibt Minuten; eine feste Grenze bricht gültige Läufe ab, keine Grenze lässt hängende Verbindungen hängen. | Schreib-Zeitgrenze **abhängig von der Größe** (z. B. 60 s + Größe / 5 MB/s, einstellbar), nur **Fortschritt** (wachsende Zwischendatei) verlängert; bei Ablauf Prozess beenden, Zwischendatei verwerfen (eigene, bekannte Datei, H4), Original unberührt. |
| **M5** | **Bestehende Bausteine des Commanders werden nicht genutzt.** Abschnitt 12 baut `MetadatenJournal`, `MetadatenRueckgaengig` und eigene Volumenabfragen neu und nennt nur `DateiStat`, `echterPfad`, `AktionsSperre`, `Papierkorb`, `AppOrdner`, `Pruefsumme`. Es gibt aber schon `CommanderJournal`, `CommanderWiederanlauf`, `CommanderVolume` (Fähigkeiten: Papierkorb, `RENAME_EXCL`, dauerhafte IDs), `CommanderIdentitaet`, `CommanderPapierkorb` (Erkennung 10.6) und `CommanderSperre`. Eine zweite Fassung des heikelsten Codes ist ein Fehlerrisiko. | Der Detailentwurf stellt fest, was aus den `Commander*`-Dateien **unverändert wiederverwendet** werden kann (Journal mit `F_FULLFSYNC`, Volume-Fähigkeiten, Identität, Wiederanlauf, Papierkorb-Erkennung) und zieht es bei Bedarf in gemeinsame Dateien (nur additiv, Bestandsaufrufer bleiben unverändert). Eigene Journal-Logik für Metadaten nur für die zusätzlichen Zeilenarten. |
| **M6** | **Länder-Code**: IIM `Country-PrimaryLocationCode` ist **3 Buchstaben** (gemessen: Länge 3), der Entwurf schreibt „Ländercode aus Liste“ in IIM und XMP gleich. XMP `iptcCore:CountryCode` ist laut IPTC-Standard ebenfalls ein ISO-3166-Code, ob 2 oder 3 Buchstaben, ist nicht festgelegt (zu prüfen). | Eine einzige Liste mit **Alpha-3-Codes** (IIM verlangt sie) und denselben Wert in XMP; Alpha-2 nur, wenn eine Messung (M6) zeigt, dass Programme Alpha-3 dort nicht lesen. Mit Test „Code mit 2 Buchstaben im IIM wird gesperrt“. |
| **M7** | **Doppelte Schreib-Eingabe von Listen.** Gemessen: `-IPTC:Keywords+=a` zweimal ergibt `a, a` (keine Dublettenprüfung). Außerdem überschreibt `-IPTC:Keywords=a -IPTC:Keywords=b` statt anzuhängen. | Bestätigt die Regel in 8 Nr. 1 (App setzt fertige Listen zusammen, Dubletten selbst entfernt). Der Detailentwurf legt fest, wie die Liste übergeben wird (`-sep`, Wiederholung mit `+=`, Argumentdatei) und testet das mit Komma, `|`, `+` (z. B. „Rodinal 1+50“), Anführungszeichen und führendem `-`/`@`/`=`. |
| **M8** | **IIM-Kürzung durch ExifTool** schneidet nach Bytes (gemessen: 40×„Ä“ = 80 Byte → 64 Byte), also potenziell **mitten in einem UTF-8-Zeichen**, wenn man sie ExifTool überlässt. Der Entwurf sagt zu Recht „App prüft Länge“, es steht aber nirgends, dass die App selbst an einer **Zeichengrenze** kürzt. | Die App kürzt selbst (Byte-Grenze, auf Zeichengrenze zurückgesetzt, nach NFC), ExifTool bekommt nie einen zu langen Wert. Test mit Umlauten, Emoji (4 Byte), kombinierenden Zeichen an der Grenze. |
| **M9** | **Erwartete Unterschiede in Prüfung (c)** („alle anderen Felder unverändert“) sind nicht benannt. ExifTool ändert beim Schreiben bekannte Felder: `XMP-x:XMPToolkit`, den IPTC-Digest im Photoshop-Block, Offsets, Thumbnail-Offsets, `File:*`, bei TIFF Strip-Offsets, in der Regel Composites. Eine zu strenge Prüfung fällt bei jeder Datei durch, eine zu lockere sieht echte Änderungen nicht. | Block 0 erzeugt aus den Testbildern eine **Positivliste** erlaubter Abweichungen je Format; Prüfung (c) vergleicht gegen sie. Alles andere ist Fehler. Der Hash (d) bleibt das Hauptnetz für Bilddaten. |
| **M10** | **Lesen vieler Dateien im Inspektor.** 3.3 will bei Mehrfachauswahl die gemeinsamen Felder zeigen, 3.4 will nur die ausgewählte Datei lesen und bei NAS nur auf Auswahl. Bei 2000 Dateien auf SMB ergibt das 2000 Prozesse (je ≈ 60 ms lokal, über Netz mehr). | Ein ExifTool-Aufruf liest **mehrere** Dateien (`-json` liefert ein Feld je Datei); Mehrfachanzeige liest nur die ersten N (z. B. 200) oder arbeitet in Stapeln mit Fortschritt und Abbruch. Ausführliche Regel im Detailentwurf Block 2. |

### 17.3 Befunde NIEDRIG und Korrekturen im Text

**Im Text direkt korrigiert (20.12.2026):**
- **Falsche Tag-Namen** (gegen `exiftool -listx` 11.87 geprüft): `LensSpecification` gibt es nicht, richtig ist **`LensInfo`** (EXIF und `XMP-exifEX`), ohne Gruppenangabe schreibt ExifTool es nach `IFD0`, deshalb `ExifIFD:LensInfo` (Abschnitt 5 Zeile Objektiv). `XMP-exif:ISOSpeedRatings` heißt bei ExifTool **`XMP-exif:ISO`**. `XMP-exif:FocalLengthIn35mmFilm` heißt **`XMP-exif:FocalLengthIn35mmFormat`**. Alle anderen Tags der Tabelle in Abschnitt 5 sind richtig geschrieben (Make, Model, LensMake, LensModel, FocalLength, FNumber, ISO, DateTimeOriginal, IPTC-Namen, `XMP-dc`, `XMP-photoshop`, `XMP-iptcCore:Location/CountryCode`, `XMP-aux:Lens`, `XMP-lr:HierarchicalSubject`, Artist, Copyright).
- **`lib/Image/` genügt nicht** (Abschnitt 2.2): ExifTool braucht auch `lib/File/RandomAccess.pm`; es wird der ganze `lib/`-Ordner mitgeliefert. Der Test „Paket“ prüft das ohnehin (`-ver` läuft).
- **IIM-Grenzen** aus Abschnitt 5 stimmen (gemessen, ExifTool-Tabelle): ObjectName 64, Keywords 64, Caption-Abstract 2000, Sub-location 32, City 32, Province-State 32, Country-PrimaryLocationName 64, Country-PrimaryLocationCode 3, By-line 32, CopyrightNotice 128; das „zu prüfen“ dort kann entfallen.
- **Zeichensatz** (6.3): `-charset iptc=UTF8` allein genügt nicht, `IPTC:CodedCharacterSet=UTF8` ist Pflicht (gemessen, siehe Text). Latin-1 ohne Angabe: Zeichen außerhalb Latin-1 gehen verloren. **Vorhandenes** Latin-1-IIM wird beim Anhängen eines Stichworts erhalten (gemessen: `Müller, Neu`) und bleibt Latin-1, das heißt: ohne Umkodierung des gesamten Blocks mischt man **nicht**; die Regel 6.3 bleibt.
- **EXIF-ImageDescription**: ExifTool schreibt UTF-8-Bytes unverändert (gemessen); ob Fotos/Lightroom das richtig lesen, bleibt M6.
- **Jahr-only**: IIM-Datum `1978:00:00` und XMP `1978` werden von ExifTool 11.87 ohne Meldung geschrieben (siehe 5.2).
- **`-o` ohne `-overwrite_original`** (Prüfschwerpunkt 1): bestätigt. Erzeugt die neue Datei, **lässt das Original unberührt** (gemessen), legt keine `_original`-Datei an, **scheitert mit Fehler und Exit-Code 1, wenn die Zieldatei schon existiert** (gut: nie versehentlich ein bestehendes Ziel überschreiben). **Aber:** `-o` kopiert **keine erweiterten Attribute** (gemessen: Finder-Tags und Etiketten fehlen an der neuen Datei, nur `com.apple.provenance` kommt vom System), kopiert nicht Erstelldatum und Rechte. Das heißt, Schritt 5 ist keine Option, sondern Pflicht und gehört zu den Muss-Tests.

**Niedrig:**
- **N1** 2.3/2.4: Quarantäne: Dass `perl` ein Skript liest und kein Gatekeeper-Aufruf stattfindet, ist plausibel, wird aber ohnehin getestet (M1). Wichtig im Bau: **immer `perl <Skript>` aufrufen, nie das Skript selbst ausführen** (mit Shebang würde ein quarantäniertes Skript direkt ausgeführt). Zusätzlich zu `PERL5LIB`/`PERL5OPT`/`PERLIO` auch `PERLLIB`, `PERL_UNICODE`, `PERL5DB`, `VERSIONER_PERL_VERSION`/`VERSIONER_PERL_PREFER_32_BIT` entfernen.
- **N2** 2.3: Systemperl hier 5.34.1 (macOS 27.3) vorhanden. Ob Apple Perl entfernt, ist offen; die Haltung (Weg A, klare Meldung, Weg B später) ist vertretbar. Da die App **öffentlich** weitergegeben und über Sparkle verteilt wird (CLAUDE.md), sollte die Meldung „Perl fehlt“ wie bei rsync „zu alt“ **auch im Handbuch** stehen.
- **N3** 2.1 Lizenz: Die Aussage stimmt: ExifTool „unter denselben Bedingungen wie Perl“ (Artistic **oder** GPL ab Version 1, damit GPL-3.0 wählbar), ExifTool läuft als eigener Prozess, nichts wird gelinkt, unverändert mitgeliefert. Bei Weg B (eigenes Perl) kommen Perl-Lizenz und Quelltext-Angebot für Perl dazu. Der Wortlaut ist, wie im Entwurf selbst vermerkt, **vor dem Bau gegen die Originaldatei** zu prüfen (hier nicht geschehen). Keine Befunde.
- **N4** 2.4 Signatur: Perl-Dateien sind Daten und werden von der App-Signatur versiegelt (kein Einzelschritt nötig, anders als bei rsync). Test: **Ausführbares Bit** des Skripts bleibt im Paket erhalten, auch wenn es nur per `perl` gestartet wird. Tausende Dateien in `lib/` verlängern das Signieren und die Prüfung beim Update (Sparkle) etwas; nur zu messen (M1), kein Hindernis.
- **N5** PNG: In 4 steht „nur XMP, EXIF nur als `eXIf`“. Version 1: **PNG nur XMP** (wie die Begleitdatei-Logik), kein `eXIf`, keine IIM-Felder; die Vorschau zeigt die übersprungenen Felder je Datei.
- **N6** TIFF: Wo ExifTool IIM in TIFF ablegt (eigener Tag oder Photoshop-Block), richtet sich nach dem vorhandenen Ort; Test mit TIFF mit und ohne bestehenden IPTC-Block (M2/M7).
- **N7** XMP/EXIF-Datum: Mit dem Schreiben von nur „1978“ in `XMP-photoshop:DateCreated` und vollem Datum in `ExifIFD:DateTimeOriginal` meldet der **eigene Inspektor** (Reiter „Unstimmigkeiten“) die Unstimmigkeit selbst. Der logische Schlüssel für das Aufnahmedatum muss „Jahr genügt als Übereinstimmung“ kennen, sonst warnt die App vor ihren eigenen Änderungen. `XMP-exif:DateTimeOriginal` wird nicht geschrieben; das ist in Ordnung, solange `photoshop:DateCreated` die MWG-Rolle erfüllt (zu prüfen, M6).
- **N8** Sätze (Abschnitt 11): Sie enthalten Urheber/Copyright (persönlich); der Export „Metadaten-Voreinstellungen“ sollte Sätze mit solchen Feldern **markieren oder ausnehmen** („Persönliche Angaben nicht exportieren“), sonst widerspricht der Export dem Satz „keine persönlichen Angaben“ in 11. Beispiel-JSON im Paket nennt nur allgemeine Gerätebezeichnungen (Nikon F2, Nikkor) und keine Namen; in Ordnung.
- **N9** Nextcloud/Spiegeln: Liegen Bilder in einem synchronisierten Ordner (`~/Nextcloud`), kann der Client die versteckte Zwischendatei kurz hochladen oder den Austausch als „gelöscht + neu“ sehen. Messung in M4 mit einem Nextcloud-Testordner; keine Annahme im Entwurf.
- **N10** Abschnitt 9 „Abbruch … innerhalb einer Datei bis Schritt 5 ohne Folgen“ ändert sich durch 17.1 (Austausch ist ab `absicht` nicht mehr abbrechbar, wie Commander 10.2). `beginActivity`/⌘Q-Dialog wie Commander 10.11 (M9) sind schon genannt, richtig.
- **N11** Bei Mehrfachauswahl wählt `⌘E` in 7.1 ein Kürzel, das im Betrachter kollidieren kann (Commander 10.9 verbietet ohnehin Systemkürzel); in Block 4 gegen die bestehende Tastenliste prüfen.
- **N12** Die fünf Sprachen der Warnungen (Abschnitt 12) sind eingeplant; **Texte von ExifTool** bleiben Englisch (Hinweis ist vorhanden, gut).

### 17.4 Abgleich mit den anderen Entwürfen und mit CLAUDE.md

- **Finder-Designsprache:** keine Verletzung (Abschnitt 7: native SwiftUI, Systemschrift, Systemfarben). Nichts aus der lurohome-Designsprache. Die Wortmarke lu*ro* unten bleibt wie bisher.
- **Keine endgültige Löschung:** nur an zwei Stellen berührt (M1 Sicherung abschaltbar; Zwischendatei `unlink`, H4); beides oben geregelt. „Sicherungen löschen …“ geht in den Papierkorb, richtig.
- **Keine privaten Pfade:** der Entwurf enthält keine (nur generische `~/.ExifTool_config`, Wegwerf-Pfad im Namen `.ordnerwerk-…`). Testdaten sind erfunden (13.1). Gut.
- **Commander 10.x:** Widersprüche siehe H1, H3, H4, H6, M5. Übereinstimmend und richtig: Aktionssperre, Ruhezustand verhindern, ⌘Q, Plan-Token, Papierkorb-Regeln beim Rückgängig, nur eine Datei gleichzeitig. Zu ergänzen: **`F_GETPATH`/Identität (dev, ino) der Elternordner** wie 10.7 (Schutzliste, Pakete, Mediatheken wie Commander 10.5) auch für das Schreiben: Dateien im Inneren von Paketen/Mediatheken sind gesperrt (4. Tabelle sagt es schon, aber nicht „Elternordner-Identität prüfen“).
- **rsync-Entwurf:** das Muster (Quellarchiv + Prüfsumme + QUELLE.md + Lizenztext im Paket + Info-Fenster + Test „Paket“) wird richtig übernommen; Unterschied: kein Mach-O, daher keine Einzelsignatur (N4).
- **Version/Zeitplan:** 2.1.0 (Lesen) und 2.2.0 (Bearbeiten) gegen CLAUDE.md in Ordnung (neue Bausteine brauchen einen von Lutz freigegebenen Entwurf; Update-Signatur und Upload wie dort, nicht Teil dieses Entwurfs).

### 17.5 Tests, Blöcke, Risiken

**Ergänzungen zu den Muss-Tests Block 5 (Abschnitt 13.2):** (1) ExifTool-Warnung auf stderr (ungültiger Wert, zu langer Wert) macht die Datei zu „fehlgeschlagen“, Original unverändert (H2). (2) Datei wird zwischen Schreiben und Austausch geändert: Austausch unterbleibt (H3). (3) `fsync`/`F_FULLFSYNC` kommt vor dem `rename` (über die Dateisystem-Schnittstelle, wie Commander 10.13) (H1). (4) Symlink, Hardlink, Alias → übersprungen (H5). (5) Zwischendatei liegt in `.ordnerwerk-tmp/` mit `0700` und Präfix des Commanders, `unlink` nur nach 10.4, Reste früherer Läufe in den Papierkorb (H4, H6). (6) Wiederanlauf an jeder Stelle: Absturz nach `absicht`, nach `rename`, vor `fertig`, Entscheidung über den Inode (H4). (7) Rückgängig bei „Änderungsdatum beibehalten“ und bei Sicherung auf anderem Volume (M3). (8) Schreib-Zeitgrenze, beendeter Prozess hinterlässt keine Zwischendatei (M4). (9) IIM-Kürzung an Zeichengrenze (M8). (10) Eigene Prüfung (c) gegen Positivliste je Format (M9). (11) ACL mit „deny delete“ am Original → übersprungen, Zwischendatei weg. (12) `-o` mit vorhandener Zielnamen-Datei scheitert (Exit 1) und lässt Original und Ziel unberührt. (13) Private Datei `0600`: Zwischendatei nie lesbar für andere. (14) Datei mit NFD-Namen und Sonderzeichen: Pfad als Rohbytes an `perl` (gemessen: ExifTool öffnet NFD-Namen mit Sonderzeichen und `-o` einwandfrei).

**Block-Aufteilung:** Block 0 wird um die Messreihen H2 (Warnungen/Exit-Codes), M9 (Positivliste), M8/N6 (IIM, TIFF) erweitert und **verlangt vor Block 5 eine freigegebene Fassung des Detailentwurfs** (Abschnitt 17.1 bis 17.3 als Anforderungsliste, Opus prüft vorher). **Block 5 nicht vor Block 4 fertig und nicht ohne Detailentwurf starten.** Für Block 5 gilt wie bisher Fable (oder Opus `max`). Blöcke 1 bis 4 und 6 bleiben wie geplant, Block 2 ergänzt um M10.

**Entschieden von Lutz am 20.12.2026: alle Empfehlungen übernommen (E1 bis E5).** E1: keine Option „Original ohne Sicherung ersetzen“; „nur Metadaten sichern“ nur mit Bestätigung je Lauf, nie Standard. E2: Sicherung neben der Datei auf demselben Laufwerk (`.ordnerwerk-sicherung`). E3: Symlinks und Hardlinks in Version 1 überspringen. E4: Ländercode Alpha-3 in beiden Containern. E5: 2.1.0 (Lesen) erscheint öffentlich vor dem Schreiben; das Schreiben erst nach Block 5 und Fable. Die folgende Liste zeigt die Fragen samt Empfehlung als Begründung.

**Entscheidungen E1 bis E5 (zusätzlich zu Abschnitt 14):**
1. **E1 (M1):** Darf es überhaupt eine Option „Original ohne Sicherung ersetzen“ geben? Empfehlung: **nein** (nur „nur Metadaten sichern“ mit Bestätigung je Lauf, nie Standard).
2. **E2 (M2):** Sicherungsort: **neben der Datei auf demselben Laufwerk** (Empfehlung: schnell, kein Netzwerkverkehr, schont die Mac-Platte, hinterlässt aber einen versteckten Ordner `.ordnerwerk-sicherung` im Bildordner, auch im Nextcloud-Ordner) oder zentral im Datenordner der App (aufgeräumter, aber Netz und Platz auf dem Mac)?
3. **E3 (H5):** Symlinks/Hardlinks: in Version 1 **überspringen** (Empfehlung), oder später gezielt unterstützen?
4. **E4 (M6):** Ländercode **Alpha-3** (IIM-Pflicht) in beiden Containern, einverstanden?
5. **E5:** Soll die Version 2.1.0 (Lesen) schon **öffentlich** erscheinen, bevor das Schreiben geprüft ist? (Empfehlung: ja, das Lesen ist niedrig riskant; das Schreiben erst nach Block 5 und Fable.)

**Zusammenfassung der Messungen (ExifTool 11.87, lokal, nur lesend/auf Wegwerf-Dateien):** `-o` lässt das Original unberührt und scheitert bei vorhandenem Ziel; es kopiert keine erweiterten Attribute; Warnungen statt Fehlern bei ungültigen und zu langen Werten, Exit-Code 0; Zwischendatei mit beliebiger Endung/Punktname funktioniert; Symlinks werden gefolgt; NFD-Namen funktionieren; `-charset iptc=UTF8` ohne `CodedCharacterSet` erzeugt Zeichensalat beim Lesen; Listen ohne Dublettenschutz; IIM-Kürzung nach Bytes; IIM-Datum `1978:00:00` und XMP-Jahr `1978` werden geschrieben; `ImageDataHash` gibt es in 11.87 nicht (Block 0 prüft ab der gewählten 13.x-Version, M7).

---

## 18. Befunde aus dem Bau von Block 2 (20.12.2026) — verbindlich für Block 4 und 5

- **B2-1 (hoch für Block 5): `Process.arguments` wandelt Text in NFD um.** Gemessen: „Müller“ kommt im Kindprozess als `75 cc 88` (u + U+0308) an, nicht als `c3 bc`. Schreibt man Werte als Befehlszeilen-Argumente, landen zerlegte Zeichen in der Datei; in IPTC-IIM mit Latin-1 meldet ExifTool sogar „could not be encoded“. **Regel:** Werte, die geschrieben werden, gehen **nie** als Argument, sondern über eine **Argumentdatei** (`-@ datei`, UTF-8, vorher nach NFC gebracht, eine Zeile je Argument). Werte mit Zeilenumbruch gehen in Argumentdateien nicht (eine Zeile je Argument): dafür einen anderen Weg festlegen (z. B. `-TAG<=Datei` mit dem Wert in einer Textdatei) und messen. Dasselbe gilt für Pfade nur eingeschränkt: Dateinamen sind auf APFS ohnehin normalisierungsunempfindlich (gemessen: Öffnen und Lesen klappt), trotzdem Pfade auch im Schreibweg über den echten Pfad aus dem Dateisystem nehmen (`echterPfad`).
- **B2-2:** ExifTool beendet sich bei Fehlern mit Exit-Code 1 (kaputte Datei, fehlende Datei), bei Warnungen mit 0. Die App wertet den Code weiter nicht aus; „nicht lesbar“ kommt aus `ExifTool:Error` im JSON (Datei bleibt dann mit ihren `File:`-Feldern sichtbar).
- **B2-3:** Die Warnung „1000 Stichwörter“ aus dem IPTC-Projekt ließ sich mit 13.69 nicht auslösen (1001 Stichwörter schreiben und lesen ohne Meldung). Der Weg für Warnungen ist getestet; der Fall bleibt eine Messung für Block 0/5.
- **B2-4:** Doppelte Tags kommen mit `-G0:1:4` als `…:Copy1:…` an (z. B. `EXIF:IFD1:Copy1:Make`). **Berichtigt in der Opus-Prüfung (21.12.2026):** ExifTool zählt `Copy1` je Tagname über **alle** Gruppen; `XMP:XMP-tiff:Copy1:Make` ist nur das zweite „Make“ nach `EXIF:IFD0:Make`. Als „kommt mehrfach vor“ gilt darum nur, wenn dieselbe Quelle (Gruppe 0) den Namen mehrfach hat; sonst bleibt das Feld ein gewöhnliches und nimmt am Vergleich in „Unstimmigkeiten“ teil.
- **B2-5 (Abweichung vom Entwurf 3.1):** Der zweite Lauf für Rohwerte nutzt `-json -n -D` (Tag-Nummer und Rohwert je Schlüssel im JSON) statt `-t -D -n`; so passen die Schlüssel genau zu den Feldern.
- **B2-6 (M10):** Für mehrere Dateien liest `MetadatenLeser` in Stapeln zu höchstens 200 Dateien je ExifTool-Lauf, mit Abbruchprüfung zwischen den Stapeln und 120 s Zeitgrenze, sobald ein Pfad auf einem Netzlaufwerk liegt. Der Inspektor im Betrachter liest weiter nur die gezeigte Datei; die gemeinsame Anzeige (`MetadatenGemeinsam`) ist als reine Logik fertig und wartet auf die Mehrfachauswahl (Block 4).
- **B2-7:** Der Betrachter kennt nur **eine** gewählte Datei; es gibt keine Mehrfachauswahl und keinen eigenen Seitenleisten-Punkt (Entscheidung Lutz). Der Inspektor (⌥⌘I) hängt im Betrachter und folgt dort auch dem Commander-Cursor („folgt dem Commander“).
- **B2-8 (Opus-Prüfung 21.12.2026, behoben):** ExifTool schreibt zahlenähnliche Werte ohne Anführungszeichen ins JSON (`1.10`, `1e3`); `JSONSerialization` verfälschte sie zu `1.1`/`1000`. Zahlen werden vor dem Auswerten als Text gelesen (`zahlenAlsText`). Unbekannte Tags heißen `<Tabelle>_0x<Nr>` (`Exif_0xc999`). `GPSVersionID` allein ist kein Ort. Aufnahmedaten werden beim Vergleich auf Sekunden gekürzt (EXIF ohne Zeitzone gegen XMP mit Zeitzone ist kein Widerspruch). **Für Block 4 (N7):** „Jahr genügt als Übereinstimmung“ ist im Vergleich noch nicht eingebaut.

### 18.x Block 3 gebaut (21.12.2026)

Voreinstellungen als fünf JSON-Dateien (`kameras`, `objektive`, `filme`, `entwicklungen`, `saetze`, je `{version, eintraege}`) im Datenordner `Metadaten/`, Reiter „Metadaten“ in den Einstellungen, Export und Import als eine Datei (`art: ordnerwerk-metadaten-voreinstellungen`). Festlegungen beim Bau:
- Beschädigte Datei: wird zu `….defekt` zur Seite gelegt, nie überschrieben. Datei aus neuerer Version: bleibt unangetastet, es wird dann nichts gespeichert (Hinweis im Reiter).
- Export fragt ausdrücklich nach „Urheber und Copyright mitnehmen“ (Standard aus, N8). Kameras, Objektive, Filme haben keine persönlichen Felder.
- Import: Prüfung (Art, Version, 8 MB, 5000 Einträge), Texte gekürzt und von Steuerzeichen befreit, Vorschau neu/gleich/abweichend. Abweichende Einträge (gleiche Kennung oder gleicher Name, anderer Inhalt) werden standardmäßig behalten, wahlweise als Kopie „… (Import)“ angelegt; Verweise in Sätzen werden dabei umgestellt. Nichts wird überschrieben, Wiederholen ändert nichts.
- Beispiele (`Resources/metadaten-beispiele.json`: Nikon F2, zwei Nikkor, zwei s/w-Filme, Rodinal, ein Satz, ohne persönliche Angaben) laufen durch denselben Zusammenführungsweg. Die Listen von Lutz fehlen weiter.
- Noch nicht gebaut: Wahl des „zuletzt benutzten Satzes“ und die Schreib-Einstellungen (`UserDefaults`); sie gehören zu Block 4/5.

### 18.y Block 4 gebaut (21.12.2026): Auswahl, Blatt, Plan, Vorschau (ohne Schreiben)

- **Auswahl:** Der Betrachter kennt jetzt eine Mehrfachauswahl in der Übersicht (⌘-Klick, ⇧-Klick, ⌘A). „Metadaten bearbeiten“ (⌥⌘E, Knopf in beiden Leisten) gilt für die Mehrfachauswahl, sonst für die gezeigte Datei. Beim Neulesen eines Ordners wird die Auswahl geleert.
- **Plan (reine Logik):** `MetadatenEingabe` (drei Zustände je Feld, Grenzen aus 7.4), `MetadatenAbbildung` (Tabelle Feld → Tags je Container, Dateiarten nach `File:FileType`), `MetadatenPlaner` (alt → neu je Tag, fertige Listen, Jahr-Regel, IIM-Grenzen mit eigener Kürzung an Zeichengrenzen, Zeichensatz-Sperre, Übersprungsgründe, Zusammenfassung, Bestätigungsobjekt). Die Befehlszeilen für ExifTool (`MetadatenPlanDatei.argumentZeilen`, eine Zeile je Argument, Listen erst leeren und dann einzeln mit `+=`) liegen fertig im Plan, werden aber **nicht ausgeführt**; das Schreiben ist Block 5.
- **Festlegungen:** Zeilenumbrüche in Werten werden durch ein Leerzeichen ersetzt und gemeldet (Argumentdatei kennt keine mehrzeiligen Werte; der Weg `-TAG<=Datei` ist offen für Block 5). Ländercode nur Alpha-3 (M6). Obergrenze 2000 Dateien je Lauf. Symlink, Alias, mehrfach verlinkt, Paket/Mediathek, falsche Endung, nur-lesen-Formate werden mit Grund übersprungen. IIM mit geratenem Zeichensatz: Datei übersprungen, außer „Umkodieren erlauben“ (dann Warnung, Umkodieren ist Block 5).
- **Bewusst offen:** „Als neuen Satz sichern“ und die Tabelle für Einzelwerte (Block 6); Übergabe aus dem Commander (der Betrachter folgt dem Cursor, mehrere markierte Dateien aus dem Commander gibt es noch nicht); Block 5 muss eine vorhandene Begleitdatei `Name.xmp` selbst lesen (die Vorschau zeigt für Begleitdateien die Werte aus der Bilddatei und warnt, wenn die Begleitdatei schon existiert); die Oberfläche (Blatt, Auswahl) wurde nur gebaut, nicht in der laufenden App angesehen.

### 18.z Block 6 gebaut (31.12.2026): Tabelle, Titelmuster, Satz sichern, Übergabe aus dem Commander

- **Einzelwerte:** `MetadatenEingabe.einzelwerte` (Pfad → Text je Spalte) und `titelmuster`. `MetadatenEingabe.fuer(pfad:nummer:)` rechnet sie **vor** dem Planen in eine Eingabe je Datei um; Plan, Vorschau, Bestätigungsobjekt, Plan-Hash und Schreiben laufen unverändert. Der Schreib-, Journal- und Rückgängig-Weg wurde nicht angefasst. Vorrang: Zelle, dann Muster, dann Feld. Eine Zelle kann nur setzen, nicht leeren (Leeren gibt es unter „Felder“ für alle).
- **Grenzen:** wie 7.4; Zahlen mit Komma oder Punkt, höchstens zwei Nachkommastellen, Tausenderzeichen gelten als Fehler. Startwert 0 bis 999999, Stellen 1 bis 6.
- **Titelmuster:** Nummern nach Dateiname (Finder-Sortierung) über **alle** gewählten Aufnahmen, auch übersprungene und solche mit eigenem Titel. `{Dateiname}` ohne Endung. **Entschieden vom Nutzer (31.12.2026):** gleicher Ordner und Dateistamm (RAW + JPEG, verglichen wie das Begleitdatei-Ziel) = eine Nummer, ohne Lücke zur nächsten.
- **Gleiches Ziel:** Haben Dateien mit demselben Ziel verschiedene Werte, wird keine geschrieben (Opus-Prüfung M1).
- **Tabelle:** `NSTableView` (Tab, ⇧Tab, Eingabetaste laufen auch über den sichtbaren Ausschnitt hinaus). Sie zeigt nicht die vorhandenen Werte der Dateien; die stehen wie bisher in der Vorschau.
- **Satz sichern:** ein gleicher Name bekommt eine Zahl. Nicht speicherbar (wird gemeldet): „Leeren“, abweichende Brennweite, Blende, Monat und Tag, „Stichwörter entfernen“, Tabelle, Titelmuster. „Jahr als Stichwort“ ist kein Teil eines Satzes.
- **Commander:** „Metadaten bearbeiten …“ (Kontextmenü, Menü „Commander“) öffnet das Blatt **im Commander**, ohne Seitenwechsel; Ordner und Pakete werden nicht durchsucht.

