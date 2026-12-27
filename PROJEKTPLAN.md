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

Seit 09.12.2026 (Ausnahme von der globalen lurohome-Designsprache, siehe CLAUDE.md): Apple-Designsprache wie der Finder, native SwiftUI-Steuerelemente, Systemschrift und Systemfarben, Hell und Dunkel automatisch. Eigen bleiben nur das Ordnerwerk-Siegel und die Wortmarke lu*ro* mit Link zu lurohome.de.

## Sprache

Oberfläche auf **Deutsch, Englisch, Französisch, Spanisch und Italienisch** (folgt der Systemsprache).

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

### Entwürfe der neuen Ordner-Bausteine (09.12.2026, Reihenfolge mit Lutz festgelegt)

**Reihenfolge (Lutz, 09.12.2026):** 1 Umbenennen, 2 Platzbelegung, 3 Aufräumen (Sortieren, Leere Ordner), 4 Suche im Commander, danach die „später“-Punkte. Jeder Baustein bekommt einen **eigenen Eintrag in der Seitenleiste** (Ausnahme: die Suche kommt in den Commander). Kein Schreddern.

**Gemeinsame Regeln für alle verändernden Bausteine** (Vorbild: Baustein „Zusammenführen“, `Zusammenfuehren.swift`):
- Erst **Vorschau** (verändert nichts), dann **ausdrückliche Bestätigung** (Bestätigungsobjekt, das nur entsteht, wenn die angezeigte Anzahl zur Vorschau passt), dann Ausführen.
- **Nie überschreiben**, nie endgültig löschen (Papierkorb), nur innerhalb eines Volumes.
- Jede Ausführung schreibt ein **Protokoll** (JSON im Datenordner der App, je Baustein ein Unterordner) und ist mit „Rückgängig“ umkehrbar, soweit die Dateien noch unverändert sind.
- Die app-weite Aktionssperre (`AktionsSperrenHalter`) gilt; Ordnerzugriff über `Zugriff.bereitMachen`.
- Tests mit Swift Testing, alle Texte in de/en/fr/es/it, Abschnitt in `docs/ANLEITUNG.md` mit Bild.

**1. Umbenennen (Mehrfach-Umbenennen)** – `Umbenennen.swift`, `UmbenennenSteuerung.swift`, `UmbenennenView.swift`
- Eingabe: Ordner wählen (nur Dateien direkt darin, optional mit Unterordnern), Filter „nur Endung …“, versteckte Dateien aus.
- Regeln, die nacheinander wirken (Liste, Reihenfolge änderbar): Suchen/Ersetzen (Text), Groß-/Kleinschreibung (alles klein, GROSS, Erster Buchstabe), Nummerieren (Start, Schritt, Stellen, vorn/hinten), Datum einfügen (Änderungsdatum oder Aufnahmedatum, Format wählbar), Text vorn/hinten anhängen, Leerzeichen zu Unterstrich. Die Endung bleibt unberührt (Schalter „Endung mit ändern“ aus).
- **Vorschau-Tabelle** „Alt → Neu“ live beim Tippen. Zeilen mit Konflikt (Name doppelt, schon vorhanden, leer, zu lang, enthält „/“) sind rot und werden nicht ausgeführt; „Start“ ist gesperrt, solange Konflikte offen sind (Lutz kann sie über die Regeln beheben).
- Ausführen: Zug für Zug mit `renamex_np(RENAME_EXCL)` (überschreibt nie). Tauschen (a→b, b→a) über Zwischennamen. Wird ein Name mitten im Lauf belegt, wird dieser Eintrag übersprungen und im Bericht genannt.
- Protokoll mit Alt/Neu, Größe, Änderungszeit; **Rückgängig** benennt zurück, wenn die Datei noch unter dem neuen Namen und unverändert ist.
- Risiko mittel (nur Namen, nie Inhalt).

**2. Platzbelegung** – `Platzbelegung.swift`, `…Steuerung`, `…View`
- Ordner oder ganzes Volume wählen; Lauf im Hintergrund mit Fortschritt und Abbrechen; liest nur (verändert nichts, keine Sperre nötig).
- Anzeige: **Rangliste** der größten Unterordner und Dateien (Balken mit Anteil), Klick geht eine Ebene tiefer, „Im Finder zeigen“. Zählt echte Belegung (`st_blocks`), Hardlinks nur einmal, Symlinks nicht folgen, Pakete (.app) als eine Zeile.
- Später optional: Treemap-Bild. Löschen gehört nicht hierher (dafür Commander/Duplikate).
- Risiko niedrig.

**3. Aufräumen** – zwei Reiter in einem Baustein
- **Sortieren nach Regeln:** Dateien eines Ordners in Unterordner einsortieren: nach Jahr/Monat (Änderungs- oder Aufnahmedatum), nach Typ (Bilder, Dokumente, Filme, Musik, Archive, Sonstiges). Vorschau als Liste „Datei → Zielordner“, Namenskonflikte mit „Name 2“ wie beim Zusammenführen. Verschieben auf demselben Volume, Protokoll, Rückgängig.
- **Leere Ordner finden:** Liste der leeren Ordner (nur `.DS_Store` zählt als leer, auch verschachtelt leer); Auswahl in den **Papierkorb** nach Bestätigung, Rückgängig holt sie zurück.
- **Unterordner auflösen** gibt es schon: Baustein „Zusammenführen“. Im Aufräumen steht dafür nur ein Hinweis mit Sprung dorthin.
- Risiko mittel (verschiebt viele Dateien; Vorschau und Rückgängig sind Pflicht).

**4. Suche im Panel (Commander)**
- Suchfeld im aktiven Panel (⌘F): Name (Teil oder Muster mit `*`/`?`), Größe von/bis, Änderungsdatum von/bis, Dateityp, **Inhalt** (Text, nur Textdateien bis 20 MB). Läuft im Hintergrund unterhalb des Panelordners, abbrechbar.
- Ergebnis als Liste im Panel (Spalte „Ordner“), Eintrag lässt sich markieren und wie jeder andere Panel-Eintrag kopieren, verschieben, in den Papierkorb legen. „Zum Ordner springen“ beendet die Suche.
- Risiko niedrig bis mittel (Eingriff in die Panel-Tabelle des Commanders; verändert selbst nichts).

**Später (je ein kleiner Block, Reihenfolge nach Nutzen):** Pfad kopieren und „Terminal hier öffnen“ (Commander-Menü); Prüfsummen anzeigen und vergleichen (SHA-256, Datei oder zwei Dateien); Rechte und Besitzer ändern (auch rekursiv, mit Vorschau, Risiko hoch: Rechte, nur nach ausdrücklicher Bestätigung); Links anlegen und anzeigen (Symlink, Alias, Hardlink); Archive wie Ordner betreten (ZIP/TAR, nur lesen, Entpacken in einen Ordner); Dateien teilen und zusammenfügen. Je Punkt vor dem Bau ein eigener kurzer Entwurf.

### Später, Punkt 1: Pfad kopieren und „Terminal hier öffnen“ (09.12.2026, gebaut)

- „Pfad kopieren“ gab es schon (`pfadKopieren`, Kontextmenü und Menü Commander).
- Neu: **„Terminal hier öffnen“** (Kontextmenü und Menü Commander, `terminalHier`). Ziel: Steht der Cursor auf einem Ordner (ohne Markierung, kein Paket), dieser Ordner, sonst der Ordner des Panels. Öffnet die Terminal-App über `NSWorkspace` (Protokoll `CommanderOeffner.oeffneTerminal`, im Test ersetzt). Verändert nichts, keine Sperre nötig. Risiko niedrig.

### Später, Punkt 2: Prüfsummen anzeigen und vergleichen (09.12.2026, gebaut)

- Im Commander (Sheet wie die Suche, Menü „Prüfsummen …“ und Kontextmenü auf Dateien): SHA-256 der markierten Dateien (bis 20), streamend mit der vorhandenen `Pruefsumme.sha256`, Fortschritt, abbrechbar.
- Vergleich: bei zwei oder mehr Dateien „alle gleich“ oder „verschieden“; zusätzlich Feld „Erwartete Summe“ (nimmt auch `sha256:…`, sha256sum- und shasum-Zeilen), je Datei „passt“ oder „passt nicht“. „Summen kopieren“ im Format von `shasum -a 256`.
- Liest nur, keine Sperre, kein Protokoll. Risiko niedrig. Kein eigener Seitenleisten-Eintrag (eine Datei- und Panel-Funktion wie die Suche).

### Später, Punkt 3: Links anlegen und anzeigen (09.12.2026, gebaut)

Baustein „Links“ mit eigenem Eintrag in der Seitenleiste (`Links.swift`, `LinksSteuerung.swift`, `LinksView.swift`), zwei Reiter.
- **Anlegen:** ein oder mehrere Originale, Zielordner, Art **Symlink** (absolut oder relativ), **Alias** (Finder-Alias, erst unter Hilfsnamen geschrieben, dann `renamex_np(RENAME_EXCL)`) oder **Hardlink** (nur Dateien, nur dasselbe Volume). Vorschau je Link mit Konflikten (Original fehlt, Ordner fehlt, Name leer/ungültig/vorhanden/doppelt, Hardlink auf Ordner oder anderes Volume); Bestätigungsobjekt nur bei passender Anzahl und ohne Konflikt. Überschreibt nie (`symlink`, `link` und `RENAME_EXCL` scheitern bei vorhandenem Namen). Protokoll (JSON, Unterordner `Links`), Aktionssperre.
- **Rückgängig:** Link in den Papierkorb, nur wenn noch unverändert (Symlink: gleiches Ziel; Hardlink/Alias: gleiche Inode, bei Alias auch Größe und Zeit). Original wird nie angefasst.
- **Anzeigen:** Ordner (optional mit Unterordnern und versteckten Dateien): Symlinks mit Ziel und „Ziel fehlt“, Aliase mit aufgelöstem Ziel, Hardlinks (Dateien mit mehr als einem Namen) mit Anzahl. Liest nur, höchstens 5000 Funde.
- Risiko niedrig bis mittel (legt nur neue Namen an).

### Später, Punkt 4: Rechte (und Gruppe) ändern, Detailentwurf, Risiko HOCH (09.12.2026, von Lutz freigegeben und gebaut: Besitzer weglassen, Wörter-Bestätigung, eigener Baustein „Rechte“)

Ziel: Zugriffsrechte (lesen, schreiben, ausführen für Besitzer, Gruppe, Andere) und die Gruppe von Dateien und Ordnern ändern, auch rekursiv. Falsche Rechte können Programme kaputtmachen oder Daten freigeben. Deshalb die strengsten Regeln der App.

**Umfang**
- Eigener Baustein „Rechte“ mit Eintrag in der Seitenleiste. Auswahl: ein oder mehrere Dateien/Ordner (Auswahlfenster) oder ein Ordner mit Inhalt („mit Unterordnern“).
- Rechte als 3×3-Kästchen (lesen/schreiben/ausführen für Besitzer, Gruppe, Andere) mit Anzeige der Oktalzahl; bei Ordnern mit Inhalt **getrennt für Ordner und für Dateien** (typisch Ordner 755, Dateien 644). Schalter „Unverändert lassen“ je Spalte.
- **Gruppe** wechseln nur auf eine Gruppe, in der der angemeldete Benutzer selbst Mitglied ist (das darf macOS ohne Administrator).
- **Besitzer (`chown`) wird nicht gebaut:** Er lässt sich auf macOS nur als Administrator ändern. Die App fragt nie nach einem Administratorpasswort. Der Besitzer wird nur angezeigt. (Frage 1 an Lutz.)
- Nicht angefasst werden nie: die Sonderbits (setuid, setgid, sticky), ACLs, Flags (z. B. „gesperrt“) und erweiterte Attribute. Symlinks werden nie verfolgt und nie verändert (übersprungen und gezählt). Mountpunkte und andere Volumes werden bei „mit Unterordnern“ nicht betreten.

**Sperren (Konflikte, rot, nicht ausführbar)**
- Nur Einträge, die dem angemeldeten Benutzer gehören (`st_uid` gleich Benutzer). Fremde Einträge werden in der Vorschau als „gehört nicht dir“ gezeigt und übersprungen.
- **Kein Aussperren:** Das Ergebnis muss dem Besitzer Lesen enthalten, bei Ordnern Lesen und Ausführen; sonst Konflikt.
- Gesperrte Orte: `/System`, `/usr`, `/bin`, `/sbin`, `/etc`, `/var`, `/private`, `/Library`, `/Applications`, `/Volumes` selbst, die Wurzel `/`, der Benutzerordner selbst und `~/Library` (nur Unterordner davon sind wählbar, nie rekursiv der Benutzerordner), der Datenordner von Ordnerwerk. Dieselbe Schutzliste wie im Commander (`CommanderSchutz`), soweit passend.
- Warnung (kein Verbot, gelb, verlangt die Wörter-Bestätigung): Ergebnis ist für „Andere“ schreibbar; Ordner bekommen kein „ausführen“ mehr (nicht mehr betretbar); mehr als 1000 Einträge.

**Ablauf**
1. **Vorschau** (verändert nichts): Tabelle Pfad, Art, alt → neu (z. B. `rw-r--r--` → `rwxr-xr-x`, Gruppe alt → neu), Zähler „wird geändert / ist schon so / übersprungen“. Läuft im Hintergrund mit Abbrechen.
2. **Bestätigung:** Bestätigungsobjekt nur bei passender angezeigter Anzahl und ohne Konflikt. Bei „mit Unterordnern“, bei Warnungen oder ab 100 Einträgen zusätzlich die **Wörter-Bestätigung** (Wort eintippen, wie bei Löschläufen; Wort in allen fünf Sprachen, geprüft vom `SprachenTests`).
3. **Ausführen** (`AktionsSperrenHalter`): Das **Protokoll wird vor dem Ändern geschrieben** (alter und neuer Wert je Eintrag, Inode, Gerät, Änderungszeit) und danach fortgeschrieben, damit auch ein Abbruch oder Absturz mittendrin rückgängig zu machen ist. Je Eintrag: öffnen mit `O_NOFOLLOW` (kein Link), `fstat` noch einmal prüfen (gleiche Inode/Gerät, Modus unverändert gegenüber der Vorschau, sonst überspringen und melden), dann `fchmod`/`fchown` auf dem offenen Handle (kein Wettlauf mit dem Pfad). Abbruch jederzeit zwischen zwei Einträgen.
4. **Rückgängig:** stellt alten Modus und alte Gruppe wieder her, **nur** wenn der Eintrag noch dieselbe Inode hat und Modus/Gruppe noch dem neuen Wert entsprechen (sonst hat jemand dazwischen etwas geändert: überspringen und melden). Ein Lauf ist nur einmal rückgängig zu machen.

**Tests (Swift Testing, nur temporäre Ordner)**: Vorschau ändert nichts; Konflikte (Aussperren, fremder Besitzer per `st_uid`-Ersatz, gesperrter Ort); Bestätigung nur bei passender Anzahl; Rekursion ohne Symlinks und ohne Volume-Wechsel; Sonderbits bleiben; Protokoll steht vor der Änderung; Rückgängig mit und ohne Änderung dazwischen; Abbruch mittendrin; Wörter-Bestätigung.

**Prüfung:** Wegen Risiko hoch prüft Opus zuerst diesen Entwurf, danach den Diff; vor einem Release zusätzlich Fable (Rechte und Rollen).

**Umsetzung:** `Rechte.swift`, `RechteSteuerung.swift`, `RechteView.swift`. Abweichung vom Entwurf: Ändern per `lstat`-Prüfung und `fchmodat`/`fchownat` mit `AT_SYMLINK_NOFOLLOW` statt über ein offenes Handle, weil sich Dateien ohne jedes Recht (000) auf macOS nicht öffnen lassen. Wort: ÄNDERN/CHANGE/MODIFIER/CAMBIAR/MODIFICA.

**Fragen an Lutz (beantwortet: 1 ja, 2 ja, 3 ja):**
1. Besitzer (`chown`) weglassen, weil er Administratorrechte bräuchte? (Empfehlung: ja, weglassen.)
2. Wörter-Bestätigung bei „mit Unterordnern“, Warnungen und ab 100 Einträgen so in Ordnung?
3. Eigener Baustein „Rechte“ in der Seitenleiste (Empfehlung) oder nur ein Punkt im Commander-Menü?

### Später, Punkt 5: Archive wie Ordner betreten (09.12.2026, Entwurf und Bau)

Baustein „Archive“ mit eigenem Eintrag in der Seitenleiste (`Archive.swift`, `ArchiveSteuerung.swift`, `ArchiveView.swift`). Risiko mittel (nur das Entpacken schreibt, in einen neuen Ordner).
- **Betreten (nur lesen):** ZIP, TAR, TGZ, TAR.GZ, TAR.BZ2, TAR.XZ. Der Inhalt wird mit dem Systemwerkzeug `/usr/bin/bsdtar` (libarchive, `-tvf`, UTF-8) aufgelistet und wie ein Ordner gezeigt: Ebene für Ebene mit Pfadleiste, „..“, Größe, Datum, Links als Link. Fehlende Zwischenordner (ZIP) werden ergänzt. Einträge mit „..“ oder absolutem Pfad werden abgelehnt und gezählt. Obergrenze 2.000.000 Einträge (bis 2.1.0: 200.000). Nichts wird beim Betreten entpackt oder geschrieben.
- **Entpacken in einen Ordner:** alles oder die Auswahl (Dateien/Ordner der Ansicht). Es entsteht **immer ein neuer Ordner** (Name des Archivs ohne Endung, bei Bedarf „Name 2“) im gewählten Zielordner; nie wird etwas überschrieben (`bsdtar -k`, neuer Ordner). `bsdtar` verweigert von sich aus „..“, absolute Pfade und das Schreiben durch Links nach außen (Zip-Slip); Besitzer aus dem Archiv wird nicht übernommen (`--no-same-owner`).
- **Vorschau und Bestätigung:** Zielordner, Anzahl der Einträge und entpackte Größe; gesperrt, wenn der Platz nicht reicht (Größe plus 10 %), der Zielordner fehlt oder nichts gewählt ist. Bestätigungsobjekt nur bei passender Anzahl. Aktionssperre. Abbrechen jederzeit; ein unvollständiger Ordner geht in den Papierkorb.
- **Protokoll und Rückgängig:** Protokoll (JSON, Unterordner `Archive`) mit Zielordner und einem Fingerabdruck (SHA-256 über Pfad, Größe, Zeit aller entpackten Einträge). Rückgängig legt den neuen Ordner in den Papierkorb, aber nur, wenn der Fingerabdruck noch stimmt (nichts hinzugekommen, nichts geändert).
- **Nicht dabei:** Archive schreiben oder ändern, RAR/7z, verschlüsselte Archive (bsdtar meldet einen Fehler).

### Später, Punkt 6: Dateien teilen und zusammenfügen (09.12.2026, Entwurf und Bau)

Baustein „Teilen“ mit eigenem Eintrag in der Seitenleiste (`Teilen.swift`, `TeilenSteuerung.swift`, `TeilenView.swift`), zwei Reiter. Risiko mittel (legt nur Neues an).
- **Teilen:** Datei, Größe je Teil (MB), Zielordner. Es entsteht ein neuer Ordner „Name (geteilt)“ mit `Name.partNNN` und `Name.teile.json` (Manifest: Name, Größe, SHA-256 gesamt und je Teil). Höchstens 10.000 Teile, Platzprüfung, Quelle wird vor und nach dem Lesen auf Größe und Zeit geprüft (sonst wird alles verworfen). O_EXCL für jede Teildatei.
- **Zusammenfügen:** Manifest oder irgendein Teil (`.partNNN`, `.NNN`) wählen; alle Teile im selben Ordner werden gesucht (Lücken, falsche Größen gesperrt). Schreiben in eine Hilfsdatei im Zielordner, dabei SHA-256 je Teil und gesamt prüfen, dann `renamex_np(RENAME_EXCL)` an den Namen; bei falscher Prüfsumme keine Datei, der beschädigte Teil wird genannt. Manifest-Namen mit „/“ oder „..“ werden abgelehnt.
- Vorschau, Bestätigungsobjekt nur bei passender Anzahl, Aktionssperre, Protokoll (Unterordner `Teilen`), Rückgängig in den Papierkorb nur bei unverändertem Ergebnis (Ordner: Fingerabdruck, Datei: Inode, Größe, Zeit). Abbruch: Unfertiges in den Papierkorb.

### Später, Punkt 7: Komprimieren (0.8.1, gebaut)

Baustein „Komprimieren“ in der Seitenleiste (`Komprimieren.swift`, `KomprimierenSteuerung.swift`, `KomprimierenView.swift`). Risiko mittel (legt nur Neues an). ZIP mit `bsdtar`; Mac-Hilfsdateien (`.DS_Store`, `._`, `__MACOSX`) lassen sich weglassen; Passwort (AES-256) über das mitgelieferte 7-Zip (arm64, auf Intel-Macs ausgeblendet); optional gleich in Teile zerlegen (wie Baustein „Teilen“). Vorschau, Bestätigung, Aktionssperre, Protokoll, Rückgängig in den Papierkorb nur bei unverändertem Ergebnis. Offen: Der Baustein „Archive“ kann verschlüsselte ZIPs noch nicht öffnen.

### Seitenleiste (10.12.2026, Wunsch von Lutz)

Vier Bereiche: **Backup und Restore** (Aufträge, Zeitplan, Verlauf, Wiederherstellen, Backup prüfen), **Ordneraktionen** (Duplikate, Ordner zusammenführen, Umbenennen, Platzbelegung), **Komprimieren** (Komprimieren, Teilen, Archive), **Dateimanager** (Commander).

### Verlauf und Zeitplan (10.12.2026, von Lutz freigegeben und gebaut, Risiko mittel)

Bisher: Platzhalter in der Seitenleiste; ein Lauf schreibt nur eine `.log`-Datei in `Protokolle/` (Name: Zeitstempel + Auftrags-ID), ohne Ergebnis, Dauer oder Zahlen.

**Block A: Verlauf (zuerst, auch einzeln nützlich)**
- Jeder echte Lauf (Kopie, Exakte Kopie, später auch geplant) schreibt einen **Lauf-Eintrag** (JSON in `Verlauf/`): Auftrag (ID und Name), Start, Dauer, Art, rsync-Exit-Code, Ergebnis (OK / Fehler / abgebrochen), Zahl neu/geändert/gelöscht, Bytes, Pfad zum Protokoll, ausgelöst von (Hand / Zeitplan).
- Baustein **Verlauf**: Liste, neueste oben, Filter nach Auftrag und Ergebnis, Detail mit Protokoll zum Lesen, „Im Finder zeigen“. Aufbewahrung wählbar (Standard 90 Tage / 200 Einträge), alte Protokolle werden damit aufgeräumt (nur eigene Dateien im App-Ordner).
- Alte `.log`-Dateien ohne Eintrag bleiben unberührt und erscheinen nicht.

**Block B: Zeitplan**
- Je Auftrag ein Zeitplan: aus, täglich (Uhrzeit), wöchentlich (Wochentage, Uhrzeit) oder stündlich. Umsetzung als **LaunchAgent** unter `~/Library/LaunchAgents/de.lurohome.ordnerwerk.auftrag.<ID>.plist` (`StartCalendarInterval`), der die App-Datei mit `--auftrag <ID>` ohne Fenster startet. Läuft auch bei geschlossenem Fenster; verpasste Läufe (Mac aus) holt macOS beim Aufwachen nach.
- Geplanter Lauf = **nur Kopie ohne Löschen**. Exakte Kopie (`--delete`) startet nie unbeaufsichtigt. Alle anderen Schutzregeln bleiben (Aktionssperre, Ziel muss erreichbar sein, sonst Abbruch mit Meldung und Verlaufseintrag „Ziel fehlt“).
- **Mitteilung** (macOS-Mitteilungszentrale) bei Fehler; wählbar auch bei Erfolg. Klick öffnet den Verlauf.
- Baustein **Zeitplan**: Liste aller Aufträge mit Plan, nächster Start, letztes Ergebnis; Knöpfe „Jetzt ausführen“ und „Plan an/aus“. Beim Löschen eines Auftrags wird sein Plan mit entfernt. Pfad der App wird bei jedem Start der App im LaunchAgent nachgezogen (falls verschoben).
- Test: Plan-Berechnung und plist-Erzeugung als Unit-Tests; echter Lauf mit kurzem Intervall auf Testordnern.

**Umsetzung:** `Verlauf.swift`, `VerlaufView.swift`, `Zeitplan.swift` (Modell und `LaunchAgents`), `ZeitplanView.swift`, `GeplanterLauf.swift` (Lauf ohne Fenster, Einstieg `OrdnerwerkStart` mit `--auftrag <ID>` und `--hand`). Abweichungen vom Entwurf: Höchstzahl 2000 statt 200 Einträge (ein stündlicher Plan füllt 200 in 8 Tagen); ein Klick auf die Mitteilung öffnet nur die App, nicht den Verlauf; geplante Läufe prüfen vorher selbst, ob Ziel und Quelle da sind (kein Vergleich). Die Pläne werden beim Start der App und bei jeder Änderung mit den LaunchAgents abgeglichen (`ZeitplanAbgleich`); fremde Dateien in `~/Library/LaunchAgents` bleiben unberührt.

### Mehrere Stände und Wiederherstellen (11.12.2026, von Lutz freigegeben und gebaut, Risiko mittel bis hoch)

**Ausgangslage:** Ein Auftrag spiegelt Quelle → Ziel in einen Ordner (Papierkorb im Ziel schützt Überschriebenes). Es gibt keine älteren Stände und keinen Weg zurück außer von Hand im Finder.

**Block A: Mehrere Stände (`rsync --link-dest`)**
- Je Auftrag wählbar: **Spiegel** (wie bisher, Standard, ändert nichts an bestehenden Aufträgen) oder **Mit Ständen**.
- Mit Ständen: Das Ziel enthält `Staende/2026-12-11_0300/` je Lauf und einen Verweis `Staende/neuester`. Ein Lauf kopiert zuerst nach `…_0300.unfertig` mit `--link-dest=<vorheriger Stand>` (unveränderte Dateien sind Hardlinks und kosten keinen Platz) und benennt erst nach Erfolg um. Abbruch oder Fehler hinterlässt nie einen halben Stand, der wie ein guter aussieht.
- **Hardlink-Prüfung** vor dem ersten Lauf (Testdatei und Link im Ziel): Kann das Ziel keine Hardlinks (exFAT, FAT, manche Netzlaufwerke), ist „Mit Ständen“ gesperrt und die App sagt warum.
- **Vergleichen** zeigt, was gegenüber dem neuesten Stand neu oder geändert ist („Nur im Ziel“ entfällt: Stände löschen nichts). Die Exakte Kopie (`--delete`) gibt es im Stände-Modus nicht.
- **Zeitplan** funktioniert unverändert: Jeder geplante Lauf legt einen neuen Stand an, löscht also nichts.
- **Alte Stände entfernen:** nur von Hand im Baustein, mit Liste (Datum, Größe, was dabei frei wird; Hardlinks beachtet), Wörter-Bestätigung und Papierkorb-Hinweis; die letzten 3 Stände und der neueste sind geschützt. Keine automatische Aufbewahrungsregel in dieser Version.
- Protokoll und Verlauf nennen den Stand (Name des Ordners).

**Block B: Wiederherstellen (Baustein ist schon in der Seitenleiste)**
1. Auftrag wählen, **Stand wählen** (Liste mit Datum und Größe; bei Spiegel gibt es nur den einen Stand).
2. **Durchsuchen:** Ordnerbaum des Standes (nur lesen), Suche, Mehrfachauswahl von Dateien und Ordnern.
3. **Wohin:** (a) in einen **neuen Ordner** (Standard, nichts wird überschrieben) oder (b) **an den alten Ort**: Vorschau mit `--dry-run`, was überschrieben würde; Überschriebenes wandert vorher in den Papierkorb (`--backup`). Beides nur nach Bestätigung, ohne `--delete`, mit Aktionssperre, Protokoll und Verlaufseintrag.
4. Wiederherstellen liest nur aus dem Backup und verändert es nie.

**Umsetzung (geplant):** `Staende.swift` (Namen, Hardlink-Test, link-dest-Argumente), `Wiederherstellen*.swift`; `RsyncArguments` bekommt einen Modus mit Ziel-Unterordner und `--link-dest`; `GeplanterLauf` und `VergleichsSteuerung` wählen den Stand-Ordner. Tests: Argumente, Umbenennen erst nach Erfolg, Hardlink-Sperre, Wiederherstellen ohne Überschreiben, Papierkorb beim Überschreiben, Pfadausbruch (`..`, Links im Stand).

**Umsetzung:** `Rsync/Staende.swift` (Liste, Hardlink-Test, Abschließen per `renamex_np` mit `RENAME_EXCL`, Entfernen mit Schutz der neuesten 3, `kopierArgumente` für beide Modi), `RsyncArguments` (`--link-dest`, kein `--delete`/`--backup` im Stände-Modus, `--filter=P /Staende/` schützt den Ordner im Spiegel-Modus vor dem Löschen), `Wiederherstellen*.swift` (rsync mit `--files-from … --from0`, also ohne Wildcards, und `-r`). Abweichungen vom Entwurf: kein Verweis `Staende/neuester` (der neueste Stand wird nach dem Namen bestimmt, ein Link wäre eine Fehlerquelle); der Stand-Ordner heißt beim Lauf `laufend.unfertig` (feste Namen, damit ein abgebrochener Lauf weitermachen kann) und bekommt den Stempel des **Abschlusses**; „Suche“ beim Wiederherstellen nur als Namensfilter im geöffneten Ordner; Überschriebenes beim Wiederherstellen an den alten Ort geht nach `.Ordnerwerk-Ueberschrieben/<Stempel>` in der Quelle (immer ausgeschlossen, nie gesichert); Stände entfernen endgültig (kein Papierkorb, wegen Größe und Netzlaufwerken), mit Wort ENTFERNEN. Version 0.10.0.

## Offene Fragen

- Xcode einrichten: Auf dem Mac zeigt `xcode-select` noch auf die
  Command Line Tools (geprüft 03.12.2026). Einmalig nötig (Lutz, mit Passwort):
  `sudo xcode-select -s /Applications/Xcode.app/Contents/Developer`
  Nötig erst zum Bauen, nicht für den Entwurf.
- **Duplikate-Finder:** Name und Ort klären (siehe Abschnitt „Idee: Duplikate auf einer Platte finden“).

## Entscheidungen Commander (Lutz, 05.12.2026)

Alle Vorgaben aus `ENTWURF-Commander.md` (Abschnitt 10.15, Fragen E1 bis E6) übernommen: E1 Verschieben mit schon vorhandener, gleicher Datei am Ziel: Quelle bleibt stehen. E2 Ersetzen bleibt in Version 1 (Schalter, mit Schritt 5b freigeschaltet; auf demselben Volume beim Verschieben gesperrt). E4 iCloud-Dateien ohne Inhalt: Herunterladen nach Bestätigung. E6 Ersetzen auf FAT/exFAT und Netzlaufwerken gesperrt. E3 und E5 nach Empfehlung (kein Extra-Review für Schritt S, Rückgängig nur seit App-Start plus Verlauf-Blatt).


## Version 1.0.0 (11.12.2026)

Blöcke seit 0.10.0: **A** Vergleichsoptionen (Prüfsumme, Zeittoleranz) und Ziel-Wächter; **A2** Aufräumen wieder in der Seitenleiste; **B** Baustein „Backup prüfen“ (nur lesen, SHA-256); **C** Einträge vor dem Kopieren abwählen, Aufträge nacheinander (Folge); **D** SSH-Ziele (Entwurf: `ENTWURF-SSH.md`; nur Vergleichen und Kopieren, eigener Schlüssel in `~/.ordnerwerk-ssh`, known_hosts nur nach bestätigtem Fingerabdruck, kein Passwort). Geprüft von Opus (Blöcke A bis D, Entwurf SSH) und Fable (vor dem Release). Nicht in 1.0.0: Mail bei Fehlern, Netzlaufwerke automatisch verbinden, automatische Aufbewahrung der Stände, SSH für Exakte Kopie, Stände, Wiederherstellen und Backup prüfen.

**1.0.1 (11.12.2026):** SSH-Fehlerursachen unterscheiden, root-Warnung, mehr gesperrte Systemordner, Hinweis zur Schlüssel-Einschränkung, Vertrauensdialog mit Abbrechen als Standard (Fable-Befunde).

**1.1.0 (11.12.2026):** Alle Seiten im Stil des Mac neu gestaltet (gemeinsame Bausteine in `Design/Komponenten.swift`: Seitentitel, Startzustand, Gruppen, Auftragsliste, feste Aktionsleiste); keine Funktion geändert; Anleitungsbilder neu aufgenommen.
