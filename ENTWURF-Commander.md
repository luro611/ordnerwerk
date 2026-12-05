# Entwurf: Baustein „Commander“ (Zwei-Panel-Dateimanager)

**Stand:** Entwurf vom 05.12.2026, von Opus geprüft und nachgearbeitet am 05.12.2026 (**Abschnitt 10 ist verbindlich und gilt bei Widerspruch vor den Abschnitten 1–7**). Zweite, unabhängige Prüfung auf Opus am 05.12.2026: Befunde und Änderungen in **10.15 (gilt vor 10.1–10.14)**, Stellen markiert mit „Nach Opus-Prüfung geändert“. Die Fragen aus Abschnitt 8 sind von Lutz entschieden. Nur Text, kein Code.
**Risiko:** HOCH (kopiert, verschiebt, benennt um und löscht Nutzerdaten).
**Ablauf (Modellregel von Lutz):** Opus prüft diesen Entwurf → Lutz entscheidet die offenen Fragen (Abschnitt 8) → Sonnet baut in Schritten → Opus prüft den Diff je Block → vor der Veröffentlichung Fable bzw. Opus `max`.
**Bezug im Code:** gleiche Bauweise wie `Zusammenfuehren*` und `Duplikate*` (reine Logik als `enum` mit `Sendable`-Strukturen, `@Observable`-Steuerung, SwiftUI-Ansicht, Protokoll als JSON, Bestätigung als Token). Wiederverwendet werden `DateiStat`, `echterPfad`, `Pruefsumme`, `Zusammenfuehren.namensSchluessel` / `freierName`, `AppOrdner`, `Anzeige`, `Theme`/`AppFont`/`Eyebrow` und das Muster aus `EintragsListe`.

## 0. Kurzfassung der wichtigsten Entscheidungen

1. **Eigener Baustein „Commander“** in der Seitenleiste (neuer Fall in `Baustein`), zwei Panels nebeneinander, F-Tasten-Leiste unten, Tastatur zuerst.
2. **Dateioperationen mit eigener Logik auf `copyfile(3)`/`FileManager`, nicht mit rsync** (Begründung in 4.2). rsync bleibt dem Baustein „Spiegeln“.
3. **Nichts wird endgültig gelöscht.** F8 heißt „Papierkorb“. Überschriebenes geht vorher in den Papierkorb. Eine Funktion „endgültig löschen“ gibt es nicht (Frage 3, entschieden). Einzige Ausnahme: eigene, noch unfertige Zwischendateien des laufenden Befehls (3.1, enger gefasst in 10.4).
4. **Nichts wird stillschweigend überschrieben.** Konflikte stehen vor dem Start in der Vorschau; Standardwahl ist „Überspringen“; „Ersetzen“ muss ausdrücklich gewählt werden.
5. **Immer Vorschau und Bestätigung** mit Anzahl und Größe (Token-Muster wie bei `Zusammenfuehren.Vorschau.bestaetigen`), bei F5, F6, F8 und Drag-and-drop gleich.
6. **Verschieben über Volumes = Kopieren, prüfen, erst dann Quelle in den Papierkorb.** Nie `moveItem` über Volumes (das löscht die Quelle nach dem Kopieren ohne Prüfung).
7. **Rückgängig-Protokoll** je Aktion (JSON im Datenordner), alles Rückgängige geht wieder über Papierkorb oder zurück an den alten Ort, nie durch Löschen.
8. **Schutzliste** für System- und Wurzelpfade, Pakete und Papierkorb; Symlinks werden nie verfolgt.
9. **Markierungen gelten nur im aktuellen Ordner des Panels** (wie im Norton Commander). Es wirkt immer nur, was man gerade sieht.

---

## 1. Funktionsumfang

### 1.1 Erste Version (Commander 1)

| Funktion | Taste (Mac) | Verhalten |
|---|---|---|
| Zwei Panels, aktives Panel | `Tab` wechselt | Aktives Panel mit Terrakotta-Haarlinie oben; Cursorzeile in `soft` mit Akzentbalken. |
| Navigation | `↑ ↓`, `Pos1/Ende`, `Bild↑/↓`, `Enter`, `⌘↓`, `⌘↑` (Ordner nach oben; `Rück` nur ohne laufende Schnellsuche) | Enter auf Ordner betritt ihn; Eintrag „..“ geht hoch. Auf Datei: öffnet mit Standard-App (siehe Frage 5). |
| Markieren | `Leertaste` (markiert, Cursor eine Zeile weiter), `Shift+↑/↓` (Bereich), `⌘A` alle, `*` Markierung umkehren | Auf dem Mac gibt es keine Einfg-Taste; Leertaste ersetzt sie (Wunsch von Lutz). „..“ ist nie markierbar. |
| Markieren nach Muster | `+` (Dialog, z. B. `*.jpg`), `−` (Markierung nach Muster aufheben) | Muster mit `*` und `?`, ohne Groß-/Kleinschreibung; wirkt nur auf Dateien im aktuellen Ordner. |
| Kopieren | `F5` | Von aktivem zum anderen Panel (links→rechts und rechts→links, je nach aktivem Panel). Dialog mit Zielpfad (änderbar), Vorschau, Konflikten. |
| Verschieben | `F6` | Wie F5. Gleiches Volume: Umbenennen/Verschieben. Anderes Volume: Kopieren, prüfen, Quelle in den Papierkorb. |
| Umbenennen | `F2` oder `Shift+F6` | Im Namensfeld in der Zeile. Nie ersetzen. |
| Ordner anlegen | `F7` | Name eingeben, Cursor springt auf den neuen Ordner. Existiert der Name, Fehler (nie ersetzen). |
| In den Papierkorb | `F8` (auch `⌘⌫`) | Nur Papierkorb. Dialog mit Anzahl und Größe. |
| Ansehen | `F3` oder `⌘Y` | Quick Look (`QLPreviewPanel`) für die Datei unter dem Cursor; bei einem Ordner: Größe und Anzahl berechnen (abbrechbar). |
| Öffnen | `F4` | Datei mit Standard-App öffnen; „Programm“ (`.app`, ausführbare Datei, Skript) nur nach Rückfrage. (Der Norton Commander „bearbeitet“ mit F4; wir öffnen.) |
| Vergleichen | `F9` | Aktiver mit anderem Ordner vergleichen: Unterschiede werden markiert (7.7). |
| Rückgängig | `F10` oder `⌘Z` | Letzte Commander-Aktion zurücknehmen (nach Bestätigung mit Anzahl). Liste „Verlauf der Aktionen“ als Blatt. |
| Hilfe | `F1` | Öffnet die Anleitung (Abschnitt Commander). |
| Orts-/Laufwerkswahl | `⌥F1` (links), `⌥F2` (rechts) und Knopf im Panelkopf | Menü: Volumes (`/Volumes` und Systemvolume), Benutzerordner, Schreibtisch, Dokumente, Downloads, Programme, iCloud Drive, Papierkorb (nur lesend, siehe 3.2), zuletzt besuchte Orte. |
| Pfadzeile | Panelkopf, Geist Mono | Klickbare Pfadteile; `⌘L` macht sie zum Eingabefeld (Pfad eintippen, Enter). Pfade mit `~` werden aufgelöst. |
| Historie | `⌘[` zurück, `⌘]` vor, `⌥F8` Liste | Je Panel eine eigene Historie (letzte 50). |
| Schnellsuche | einfach lostippen | Springt auf den ersten Eintrag, der so beginnt; `Esc` oder 1,5 s Pause beendet. Buchstaben lösen nie eine Aktion aus (Aktionen sind F-Tasten, `+ − *` und Befehlstasten). |
| Sortierung | Spaltenkopf anklicken, `⌥⌘1…⌥⌘4` (Name, Endung, Größe, Datum; Nach Prüfung geändert, 10.9: `⌃1…⌃4` sind Systemkürzel für Spaces) | „Ordner zuerst“ (Standard an). Natürliche Sortierung (`localizedStandardCompare`), Schlüssel einmal vorberechnet. |
| Versteckte Dateien | `⌘⇧.` | Wie im Finder; Einstellung wird gemerkt. Standard: aus. |
| Panels tauschen / angleichen | `⌃U` / `⌘⌥O` („anderes Panel auf diesen Ordner“) | Praktisch zum Aufräumen im selben Ordner. |
| Infozeile je Panel | unten im Panel | „3 von 120 markiert, 1,2 GB“, freier Platz des Volumes. |
| Drag-and-drop | Maus | Markierte Zeilen auf das andere Panel oder auf eine Ordnerzeile ziehen (Abschnitt 2.3). |
| Merken beim Beenden | – | Letzte Pfade, Sortierung, Versteckte, Fensteraufteilung (UserDefaults, lokal). Fehlt ein Ordner, wird der Benutzerordner genommen. |

### 1.2 Später (nicht in Version 1)

- **Rekursiver Verzeichnisvergleich** mit Unterordnern und Prüfsummen-Option (Version 1 vergleicht eine Ebene; Prüfsumme nur für gleich große Dateien auf Wunsch, siehe 7.7).
- **Suche in Ordnerbaum** (`⌥F7` im Original), Ergebnisse als Panel-Liste; teilt Logik mit „Duplikate“.
- **Dateiattribute** (Rechte, Besitzer, Zeiten, Flags) ändern; Symlink/Alias anlegen; Dateien teilen und zusammenfügen.
- **Packen/Entpacken** (`ditto`/zip), Archive als Ordner anzeigen.
- **Schnellansicht-Panel** (das andere Panel zeigt Vorschau/Info zur Datei, wie `Strg+Q`), **Ordnerbaum-Panel**.
- **Befehlszeile** unten mit Terminal-Übergabe („Im Terminal öffnen“); eine eingebaute Shell gibt es nicht.
- **Netz/SSH-Panel** (SFTP/SMB-Verbindung wie die FTP-Verbindung des Originals). Gehört in einen eigenen Entwurf, braucht Zugangsdaten (Schlüsselbund) und rsync/ssh.
- **Favoriten/Lesezeichen** (nicht nur Historie), **Auswahl speichern/laden**, **Mehrfach-Umbenennen** (Muster, Zähler), **Operationen im Hintergrund mit Warteschlange**, **FSEvents** (Panel aktualisiert sich selbst).
- **Als Auftrag speichern:** zwei Ordner aus dem Commander als Spiegeln-Auftrag übernehmen.
- **Endgültig löschen** gibt es nicht (Frage 3, am 05.12.2026 von Lutz entschieden: Nein).
- Bewusst nicht geplant: eigener Editor (F4 im Original), Benutzermenü (F2 im Original), Dateimanager-Skripting.

---

## 2. Bedienung und Gestaltung

### 2.1 Aufbau des Fensters

```
┌ Seitenleiste 230 ┬──────────── Commander ────────────────────────────┐
│ (wie bisher)     │ [Ort ▾] /Users/…/Fotos              [Ort ▾] /Vol… │
│                  │ Name           Größe   Geändert │ Name   Größe …  │
│                  │ ..                              │ ..              │
│                  │ ▸ 2024            Ordner  …     │ …               │
│                  │ ● IMG_0001.jpg    3,1 MB  …     │                 │
│                  │ 3 von 120 markiert · 1,2 GB     │ frei 420 GB     │
│                  │ F1 Hilfe F2 Umben. F3 Ansehen F4 Öffnen F5 Kopieren │
│                  │ F6 Versch. F7 Ordner F8 Papierkorb F9 Vergl. F10 ↶ │
└──────────────────┴───────────────────────────────────────────────────┘
```

- **Eyebrow und Titel:** Der Commander braucht kaum Kopfbereich (Platz!). Oben nur eine schmale Zeile mit Eyebrow „BAUSTEIN“ links und „Commander“ als `AkzentTitel` in kleiner Größe; auf dem Mindestmaß ohne Titel (nur Panelköpfe), wenn die Höhe unter ~700 pt liegt.
- **Panels:** zwei gleich breite Spalten mit einer 1-pt-Haarlinie dazwischen (`Theme.line`). Keine Schatten, Radien 2 pt.
- **Spalten:** Name (flexibel, Inter 13), Größe (Geist Mono 12, rechtsbündig, 72 pt), Geändert (Geist Mono 12, 104 pt, kurzes Datum je Systemsprache). Spalte „Art“ nur ab ~520 pt Panelbreite. Ordner zeigen „Ordner“ statt Größe, bis die Größe berechnet wurde.
- **Markierung:** Terrakotta-Text plus ein Punkt „●“ vor dem Namen (nicht nur Farbe, wegen Farbenblindheit). Cursorzeile: Hintergrund `soft`, linker 2-pt-Balken in `accent`. Aktives Panel: 2-pt-Linie oben in `accent`, inaktives in `line`.
- **Symbole je Zeile:** Datei-Symbol des Systems (`NSWorkspace.icon` nur für die sichtbaren Zeilen, zwischengespeichert nach Endung), Symlink-Pfeil „↪“ am Namen, Schloss bei fehlendem Zugriff, Paket-Marke bei `.app` & Co.
- **Pfadzeile:** Geist Mono 12, mittig gekürzt („…“); Tooltip mit vollem Pfad. Schreibgeschützte Orte zeigen ein Schloss.
- **F-Tasten-Leiste unten:** zehn Zellen, durch Haarlinien getrennt; Tastenname in Geist Mono (`accent`), Beschriftung in Archivo 11. Jede Zelle ist klickbar und zeigt ausgegraut, was gerade nicht geht. Auf Mac-Tastaturen brauchen F-Tasten oft `fn`; deshalb gibt es dieselben Befehle in der Menüleiste („Commander“-Menü) mit Befehlstasten-Kürzeln (Frage 6).
- **Hell und dunkel** beide über `Theme`; nicht die blau-türkise DOS-Optik, nur der Geist: zwei Panels, Leiste unten.
- **Marke:** Siegel kompakt gehört schon in die App (Info-Fenster/Startseite); im Commander nur die Wortmarke in der Fußleiste der Seitenleiste wie in den anderen Bausteinen.

### 2.2 Tastaturvorrang

- Der Commander arbeitet vollständig ohne Maus. Fokus liegt immer in einem der zwei Panels (kein Fokus in Textfeldern, außer Pfad/Umbenennen).
- Neue SwiftUI-Eingabe über `.onKeyPress` (macOS 15 ist Mindestversion), Befehle zusätzlich als Menü-`Commands`, damit Tastenkürzel auch im Menü stehen und VoiceOver sie findet.
- Dialoge: `Enter` = Standardknopf, `Esc` = Abbrechen. Bei Dialogen mit Löschwirkung (F8) ist der Standardknopf **nicht** rot und nicht „Löschen“, sondern „In den Papierkorb“ (rückholbar); bei „Ersetzen“ ist der Standardknopf immer „Überspringen“.

### 2.3 Maus zusätzlich

- Klick setzt Cursor und aktiviert das Panel; `⌘`-Klick markiert einzeln, `Shift`-Klick Bereich; Doppelklick = Enter.
- **Drag zwischen den Panels:** Ziehen markierter Zeilen (oder der Zeile unter dem Mauszeiger, falls nichts markiert ist) auf das andere Panel oder auf eine Ordnerzeile. **Standardaktion ist Kopieren**, mit `⌘` Verschieben (anders als der Finder, der auf demselben Volume verschiebt; Begründung: nie versehentlich verschieben, Frage 7). Das Loslassen öffnet **immer** denselben Bestätigungsdialog wie F5/F6, nie sofortiges Ausführen.
- **Drop aus dem Finder** in ein Panel: wie Kopieren in diesen Ordner, ebenfalls mit Dialog. **Drag aus dem Commander in andere Apps:** liefert Datei-URLs, aber **nur mit der Operation „Kopieren“** (Nach Prüfung geändert, 10.11: sonst würde z. B. der Finder am selben Volume verschieben, außerhalb des Schutzes).
- Rechtsklick: Kontextmenü mit denselben Befehlen (Kopieren in das andere Panel, Verschieben, Umbenennen, Papierkorb, Im Finder zeigen, Pfad kopieren, Informationen).

### 2.4 Rückmeldungen

- Vor längeren Schritten sagt die App, was läuft („Berechne Größe …“, „Kopiere 3 von 120 …“).
- Fertig-Meldung unter dem Panel als einzeilige Karte mit Knopf „Rückgängig“ (wie `bericht` bei „Zusammenführen“), bis die nächste Aktion beginnt; danach nur noch über F10/Verlauf.

---

## 3. Sicherheit (Risiko hoch)

Alle Regeln gelten in der **Logik** (testbar), nicht nur in der Oberfläche.

### 3.1 Grundsätze

1. **Kein endgültiges Löschen.** Löschen = `FileManager.trashItem`; der Ort im Papierkorb wird im Protokoll gespeichert. Einzige Ausnahme: **eigene, halbfertige Zwischendateien** (siehe 3.5), die der Commander selbst angelegt hat und die noch nicht Teil eines Ergebnisses sind.
2. **Kein stilles Überschreiben.** Alte Datei am Ziel wird nur ersetzt, wenn der Nutzer in der Vorschau für genau diesen Konflikt „Ersetzen“ gewählt hat. Die alte Datei geht vorher in den Papierkorb (Protokoll merkt den Ort).
3. **Vorschau und Bestätigung vor jeder verändernden Aktion** mit Anzahl und Größe. Die Ausführung verlangt ein `Bestaetigung`-Objekt, das nur entsteht, wenn die angezeigte Anzahl zur Vorschau passt (wie `Zusammenfuehren.Vorschau.bestaetigen`).
4. **Direkt vor jedem Einzelschritt prüfen:** Quelle noch da, Art/Größe/Änderungszeit/Inode unverändert; Ziel noch frei (oder genau der geplante Konflikt). Sonst wird der Eintrag mit Grund übersprungen und im Bericht aufgeführt.
5. **Nichts außerhalb der Vorschau.** Die Ausführung nimmt nur die Einträge aus dem Plan; sie berechnet nichts neu.
6. **Schreibt der Nutzer ein Ziel ins Zielfeld, wird es erneut geprüft** (existiert, ist Ordner, ist beschreibbar, keine gesperrte Stelle).

### 3.2 Schutzliste (Pfade)

Pfade werden mit `echterPfad` (realpath) aufgelöst, bevor sie geprüft werden; Symlinks auf geschützte Orte schützen also mit.

- **Stufe A, unantastbar** (Nach Prüfung geändert, 10.5: A1 = Eintrag selbst unantastbar, A2 = als Zielordner gesperrt; Benutzerordner, Standardordner und Volume-Wurzeln sind **erlaubte Kopierziele**, der Satz „nichts wird in ihn hineinkopiert“ gilt nur für A2): Der Eintrag selbst darf nie verschoben, umbenannt, in den Papierkorb gelegt oder als Ziel überschrieben werden, und nichts wird in ihn hineinkopiert, wenn er Wurzel ist: `/`, `/System`, `/Library`, `/Applications` (der Ordner selbst), `/Users`, `/Volumes`, `/usr`, `/bin`, `/sbin`, `/etc`, `/var`, `/private`, `/opt`, `/cores`, der Benutzerordner selbst, `~/Library`, `~/Desktop`/`~/Documents`/`~/Downloads`/… (die Standardordner selbst, nicht ihr Inhalt), Volume-Wurzeln (`/Volumes/<Name>`), Mountpunkte, das Datenvolume-Verzeichnis `/System/Volumes`, der Datenordner von Ordnerwerk. Dasselbe gilt für alle Vorfahren dieser Pfade.
- **Stufe B, Systembereich (nur lesen):** Alles unter `/System`, `/usr` (außer `/usr/local`), `/bin`, `/sbin`, `/private` (außer `/private/tmp` und `/private/var/folders`), `/etc`, `/var` (mit gleicher Ausnahme), `/cores`, `/Library/Apple`. Hier ändert der Commander nichts: F5 mit Ziel hier, F6, F7, F8, F2 sind gesperrt. Kopieren **aus** diesen Orten heraus ist erlaubt.
- **Stufe C, mit Zusatzwarnung** (Nach Prüfung geändert, 10.5: ganzer Teilbaum): Inhalt von `/Applications`, `/Library`, `~/Library`: erlaubt, aber der Bestätigungsdialog trägt eine zusätzliche Zeile „Dies ist ein Systemordner. Sicher?“ und Enter wählt dort den Knopf „Abbrechen“. Liegt der Eintrag in einem Programmpaket (3.4), gilt Stufe B für Änderungen.
- **Wurzelpfade als Kopierziel** (Nach Prüfung geändert, 10.5): gesperrt sind nur Stufe A2 (`/`, `/System`, `/Users`, `/Volumes` und die anderen Systemwurzeln). `/Applications`, `/Library`, `~/Library` sind mit Stufe-C-Warnung erlaubt; Benutzerordner, `~/Desktop`, `~/Documents`, `~/Downloads` und `/Volumes/<Name>` (USB-Stick-Wurzel) sind normale Ziele.
- **Papierkorb (`~/.Trash`, `.Trashes`):** Ansehen und Herausholen (Kopieren/Verschieben heraus) sind erlaubt, F8 dort **nicht** („Im Papierkorb löschen übernimmt der Finder“), ebenso kein Hineinkopieren (verhindert versehentliches Verbergen).
- Die Liste liegt als Daten in einer Datei (`Commander/Schutz.swift`) und hat Tests mit Beispielpfaden, darunter Symlink-Umwege, `..`, Groß-/Kleinschreibung und `/private`-Varianten.

### 3.3 Konflikte (Überschreiben)

- **Erkennung** in der Vorschau (nicht erst beim Ausführen): Namensvergleich mit `Zusammenfuehren.namensSchluessel` (Unicode- und Groß-/Kleinschreibung nach Volume: `volumeSupportsCaseSensitiveNames` beachten).
- **Pro Konflikt wählbar:** *Überspringen* (Standard), *Beide behalten* (neue Datei bekommt „Name 2.ext“ über `freierName`) und *Ersetzen* (vorhandene Datei am Ziel zuerst in den Papierkorb, dann neue an die Stelle). Dazu Sammelknöpfe über der Konfliktliste: „Alle überspringen“, „Alle behalten“, „Alle ersetzen, wenn Quelle neuer“, „Alle ersetzen“. „Alle ersetzen“ verlangt eine zweite, getrennte Bestätigung mit Anzahl.
- Die Konfliktliste zeigt je Zeile Name, Quelle (Größe, Datum) und Ziel (Größe, Datum) und markiert Quelle neuer/älter und „inhaltlich gleich“ (gleiche Größe und Zeit; mit Prüfsumme bestätigt, wenn der Nutzer sie anschaltet). Gleiche Dateien sind standardmäßig „Überspringen“ und erscheinen nur gezählt.
- **Ordner auf Ordner** (gleicher Name): Inhalte werden zusammengeführt (rekursiv), nur die Dateikonflikte darin werden abgefragt; der Ordner selbst wird nie ersetzt oder in den Papierkorb gelegt.
- **Datei gegen Ordner** mit gleichem Namen (oder umgekehrt): immer Konflikt „Art passt nicht“, nur Überspringen oder Beide behalten, **kein** Ersetzen.
- **Gleiche Datei:** Quelle und Ziel sind dieselbe Datei (gleicher Inode auf demselben Gerät, z. B. Hardlink oder zwei Panels im selben Ordner): immer Überspringen mit Hinweis „ist dieselbe Datei“. Kopieren auf sich selbst ist nur über „Beide behalten“ (Duplikat „Name 2“) möglich; Ersetzen dieser Datei ist ausgeschlossen (sonst würde die Quelle in den Papierkorb gehen).
- **Ziel liegt in der Quelle** (Ordner in sich selbst kopieren/verschieben): immer gesperrt mit klarer Meldung.
- **Mehrere Quellen mit gleichem Zielnamen** (z. B. beim Zusammenlegen): untereinander als Konflikt erkannt, nicht erst beim Ausführen.

### 3.4 Symlinks, Pakete, Besonderes

- **Symlinks:** Werden nie verfolgt. Kopieren/Verschieben behandelt den Link selbst (`COPYFILE_NOFOLLOW`), Papierkorb legt den Link selbst weg, nie sein Ziel. Ein Link auf einen Ordner wird in der Liste als Link angezeigt; Enter folgt ihm beim Navigieren (nur Ansicht), Operationen darauf wirken auf den Link. Beim Kopieren **in** einen Symlink-Ordner wird der aufgelöste Pfad gegen die Schutzliste geprüft.
- **Pakete** (`.app`, `.bundle`, `.photoslibrary`, `.pages` …, erkannt über `isPackageKey`): in der Liste ein Eintrag, kein Ordner. Kopieren, Verschieben, Papierkorb wirken auf das ganze Paket als eine Einheit. `⌘↓` betritt es; **innerhalb eines Pakets sind Änderungen gesperrt** (nur Ansehen und Herauskopieren), Hinweiszeile „Im Inneren eines Pakets – nur lesen“. So kann man ein Programm nicht versehentlich zerlegen. (Frage 13)
- **Hardlinks:** Beim Kopieren werden sie zu getrennten Dateien (Platz verdoppelt sich); die Vorschau weist bei `st_nlink > 1` darauf hin („n Dateien sind Hardlinks“).
- **Sonderdateien** (Sockets, Geräte, FIFOs): übersprungen, im Bericht aufgeführt (wie `.sonderdatei` bei „Zusammenführen“).
- **Metadaten:** `copyfile` mit `COPYFILE_ALL` (Rechte, Zeiten, erweiterte Attribute, ACLs, Ressourcen-Forks, Finder-Tags). Auf APFS am selben Volume zusätzlich `COPYFILE_CLONE` (sofort, kein zusätzlicher Platz). Nicht kopierbare Attribute sind kein Abbruchgrund, werden aber gezählt.
- **Gesperrte Dateien** (`uchg`, schreibgeschütztes Volume): Fehler wird angezeigt; der Commander entsperrt nichts und erzwingt nichts.
- **Namen:** Beim Umbenennen und Anlegen werden leere Namen, `.` und `..`, Namen mit `/` oder `:`, Namen über 255 UTF-8-Bytes abgelehnt; Namen mit Punkt am Anfang bekommen die Warnung „wird unsichtbar“. Reine Groß-/Kleinschreibungsänderung auf case-insensitiven Volumes („a“ → „A“) geht über einen Zwischennamen, mit Test.

### 3.5 Verschieben über Volumes, Abbruch

> **Nach Prüfung geändert:** Ersetzen siehe 10.2, Ordner über Volumes siehe 10.3 (Quelle nur ganz oder gar nicht), Zwischendateien und Flags siehe 10.4, Prüfung beider Papierkörbe 10.6, `RENAME_EXCL`-Unterstützung 10.7.

- **Gleiches Volume:** `rename(2)`/`renamex_np` mit `RENAME_EXCL` (schlägt fehl, wenn das Ziel existiert; es gibt also keine Race-Condition mit stillem Ersetzen). „Ersetzen“ = alte Datei erst in den Papierkorb, dann `rename`.
- **Anderes Volume:** je Eintrag: (1) in eine Zwischendatei im Zielordner kopieren (Name `.ordnerwerk-tmp-<UUID>` im selben Ordner, damit der letzte Schritt ein atomares `rename` ist), (2) prüfen (Größe und Änderungszeit; zusätzlich Prüfsumme wenn die Option an ist; Frage 4), (3) Zwischendatei auf den Zielnamen umbenennen (bei „Ersetzen“ vorher die alte Datei in den Papierkorb), (4) **erst dann** die Quelle in den Papierkorb, Ort im Protokoll. Bricht ein Schritt ab, bleibt die Quelle unverändert; eine Zwischendatei wird danach entfernt.
- **Zwischendateien** sind die einzige Stelle, an der der Commander selbst etwas endgültig entfernt (`unlink`), und nur Dateien mit seinem eigenen Präfix im Zielordner, die er in diesem Lauf angelegt hat. Das gilt als Teil der Regel „nichts endgültig löschen“ und ist im Test festgeschrieben. Nach einem Absturz verbleibende Zwischendateien listet der Commander beim nächsten Start im Verlauf („Reste eines abgebrochenen Laufs“) und bietet **den Papierkorb** an, nicht das Löschen.
- **Abbruch:** `Abbrechen` im Fortschrittsblatt wirkt zwischen Einträgen sofort und innerhalb großer Dateien über den `copyfile`-Rückruf (`COPYFILE_QUIT`). Der laufende Eintrag wird sauber beendet (Zwischendatei weg, Quelle unverändert), alles bis dahin Fertige bleibt fertig und steht im Protokoll; der Bericht sagt „abgebrochen nach 37 von 120“, und **Rückgängig** funktioniert für das Fertige.
- **Laufwerk verschwindet mitten im Lauf:** Fehler beim Lesen/Schreiben stoppt den Lauf, markiert den Rest als nicht ausgeführt (Muster aus dem Plan zu „Sync Folders Pro, Punkt 4“).
- **Platz:** Vor dem Start wird freier Platz gegen die Plangröße (plus 1 % Reserve) geprüft; zu wenig Platz verhindert den Start mit Meldung.

### 3.6 Rückgängig-Protokoll

> **Nach Prüfung geändert:** Format, Zeitpunkt des Schreibens und Wiederanlauf stehen verbindlich in 10.1 (Journal im Anhängeformat, Write-ahead mit `F_FULLFSYNC`, kein Gesamt-JSON alle 2 s); Rückgängig-Reihenfolgen in 10.10. Die Aufzählung unten bleibt als Eintragsarten gültig.

- **Datei je Aktion:** JSON im Datenordner `…/Ordnerwerk/Commander/<UUID>.json` (`ProtokollSpeicher`-Muster wie `Zusammenfuehren`), nie im Repository. Pfade stehen darin; Protokolle bleiben lokal und werden nicht in Protokolle der App oder Meldungen kopiert.
- **Inhalt je Eintrag** (Aufzählung, jeweils mit Größe und Änderungszeit in Nanosekunden zur späteren Prüfung): *kopiert* (von, nach), *verschoben* (von, nach), *verschobenÜberVolume* (von, nach, Papierkorbort der Quelle), *imPapierkorb* (von, Papierkorbort), *ersetzt* (nach, Papierkorbort der alten Datei), *umbenannt* (von, nach), *ordnerAngelegt* (pfad).
- **Rückgängig je Typ** (alles über Papierkorb oder zurückverschieben, nie endgültiges Löschen): kopiert → Kopie in den Papierkorb (nur wenn unverändert); verschoben → zurück an den alten Ort (nur wenn dort frei und Datei unverändert); verschobenÜberVolume → Datei zurück auf das Quell-Volume kopieren, prüfen, danach Zieldatei in den Papierkorb, dann Quelle aus dem Papierkorb an den alten Ort (oder, einfacher und sicherer: Quelle aus dem Papierkorb zurück, Kopie am Ziel in den Papierkorb); imPapierkorb → Papierkorbdatei an den alten Ort, wenn frei; ersetzt → alte Datei aus dem Papierkorb an die Stelle (neue Datei vorher in den Papierkorb); umbenannt → zurück; ordnerAngelegt → in den Papierkorb, nur wenn leer (außer `.DS_Store`, wie `istLeer`).
- **Nie überschreiben beim Rückgängig:** Ist der alte Platz belegt oder die Datei verändert, bleibt der Eintrag stehen und wird als „nicht zurückgenommen“ gemeldet; er bleibt im Protokoll, damit man es später noch einmal versuchen kann (wie `Zusammenfuehren.rueckgaengig`: nur „nameVorhanden“ und „fehler“ bleiben offen).
- **Zeitpunkt des Schreibens:** Protokoll wird vor dem ersten Schritt angelegt (Zustand „läuft“), danach zeitgesteuert alle 2 s und zusätzlich **vor jedem verändernden Schritt an einer Quelle** bei Verschieben über Volumes bzw. bei Einträgen über 100 MB, am Ende endgültig. Stürzt die App ab, steht der letzte Stand im Protokoll; der Verlauf zeigt „unvollständig“ und erlaubt Rückgängig des Verzeichneten. Einträge, die nach dem letzten Schreiben und vor dem Absturz liegen, sind die Restunsicherheit; sie betrifft nur Kopieren und Verschieben auf demselben Volume (alles andere sichert vorher). Dieser Punkt wird im Prüflauf gezielt getestet (Frage an Opus).
- **Aufbewahrung:** letzte 50 Aktionen, nicht älter als 30 Tage (Frage 10). Der Papierkorb des Nutzers kann geleert worden sein; der Eintrag wird dann „nicht mehr zurückholbar“.
- **Verlauf der Aktionen** als Blatt (Datum, Art, Anzahl, Größe, „Rückgängig“-Knopf je Zeile), nicht nur die letzte Aktion.

### 3.7 Papierkorb auf Volumes ohne Papierkorb

> **Nach Prüfung geändert:** Erkennung ohne Testdatei und Prüfung auch des **Quellvolumes** in 10.6.

`trashItem` schlägt bei manchen Netzlaufwerken oder FAT/exFAT-Volumes ohne `.Trashes` fehl. Der Commander **fällt dann nicht auf Löschen zurück**; er meldet „Auf diesem Laufwerk gibt es keinen Papierkorb. Der Commander löscht dort nichts endgültig.“ und überspringt den Eintrag. Auch „Ersetzen“ ist auf solchen Volumes gesperrt (Standard bleibt Überspringen/Beide behalten). Die Vorschau prüft das vorab pro Zielvolume (Probe: `trashItem` auf einer eigenen kleinen Testdatei ist **nicht** vorgesehen; stattdessen `volumeSupportsTrash`-Heuristik über Vorhandensein/Anlegbarkeit von `.Trashes` und notfalls Fehler beim ersten Eintrag, der dann den Lauf sauber stoppt).

### 3.8 Berechtigungen und Festplattenvollzugriff

- Ordnerwerk läuft ohne App Sandbox (`ENABLE_APP_SANDBOX: NO`), unterliegt aber dem macOS-Datenschutz (TCC): Schreibtisch, Dokumente, Downloads, Wechseldatenträger, Netzlaufwerke fragen beim ersten Zugriff; `~/Library/Mail`, Safari, Mitteilungen u. a. brauchen **Festplattenvollzugriff**.
- Bei `EPERM`/`EACCES` zeigt das Panel statt einer Liste eine ruhige Hinweiskarte („Kein Zugriff auf diesen Ordner“) mit Knopf „Datenschutz-Einstellungen öffnen“ (`x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles`). Die App fordert nichts von selbst an und wird **nie** mit Administratorrechten oder `sudo` arbeiten; einen privilegierten Helfer gibt es nicht.
- Einzelne nicht lesbare Einträge in einer Liste werden mit Schloss angezeigt und im Plan als „kein Zugriff“ übersprungen, nicht als Abbruch.

### 3.9 Weitere Schutzmaßnahmen

- Es läuft immer **nur eine verändernde Aktion** gleichzeitig; während des Fortschrittsblatts sind Panels nur zum Lesen offen.
- Aktionen wirken auf die **markierten Einträge des aktiven Panels** oder, wenn nichts markiert ist, auf den Eintrag unter dem Cursor; der Dialog nennt die Einträge ausdrücklich („`IMG_0001.jpg` und 4 weitere“). „..“ ist nie Ziel einer Aktion.
- Ist das aktive Panel gerade in einem Hintergrund-Lesevorgang (Liste noch nicht fertig), sind Aktionen gesperrt, damit nicht auf einer halben Liste gearbeitet wird.
- **Ordnerwerk-Hinweis:** Liegen Quelle oder Ziel in einem Ordner, der als Quelle/Ziel eines Spiegeln-Auftrags gespeichert ist, zeigt die Bestätigung einen Hinweis („Gehört zum Auftrag …“); später denkbar, nicht in Version 1 (Frage 14 klärt, ob überhaupt).

---

## 4. Technik

### 4.1 Aufteilung (testbar ohne Oberfläche)

Alle Dateien unter `Ordnerwerk/Sources/Bausteine/Commander/` (neuer Unterordner; `project.yml` nimmt `Sources` rekursiv):

| Datei | Inhalt | Art |
|---|---|---|
| `Commander.swift` | Namensraum `enum Commander` mit den gemeinsamen Typen (`Eintrag`, `Aktion`, `Grund`, `Fehler`) | Logik |
| `CommanderVerzeichnis.swift` | Ordner lesen (eine Ebene), Einträge mit Name, Art, Größe, Zeit, Inode, Paket/Symlink/Versteckt/Zugriff | Logik |
| `CommanderAnsicht.swift` | Filtern/Sortieren/Zwischenspeicher je Panel (Muster `EintragsListe`/`ListenZwischenspeicher`) | Logik |
| `CommanderSchutz.swift` | Schutzliste, Prüfungen A/B/C, Papierkorb/Paket/Symlink-Regeln | Logik |
| `CommanderPlan.swift` | Vorschau: Quellen aufzählen, Konflikte, Größe, Platzprüfung, `Bestaetigung`-Token | Logik |
| `CommanderAusfuehren.swift` | Kopieren, Verschieben, Papierkorb, Umbenennen, Ordner anlegen; Abbruch; Fortschritt | Logik (Dateisystem) |
| `CommanderProtokoll.swift` | Protokolltypen, Speicher (JSON), Rückgängig | Logik |
| `CommanderVergleich.swift` | Verzeichnisvergleich (eine Ebene) → Markierungsmengen | Logik |
| `CommanderSteuerung.swift` | `@MainActor @Observable`; zwei `PanelZustand`, Aktionsablauf, Task-Verwaltung | Steuerung |
| `CommanderView.swift`, `CommanderPanelView.swift`, `FTastenLeiste.swift`, `CommanderDialoge.swift` | SwiftUI | Ansicht |

Muster: Logik ist `enum` mit statischen Funktionen und `Sendable`-Strukturen (`Plan`, `Zug`, `Bericht`), das Dateisystem ist über eine kleine Schnittstelle austauschbar (`Papierkorb`-Funktion wie bei `Zusammenfuehren.Papierkorb`, `Kopierer`, `Volumes`), damit Tests Fehler, volle Platten und „anderes Volume“ simulieren können, ohne echte Laufwerke zu brauchen.

### 4.2 Dateioperationen: FileManager/copyfile statt rsync (Begründung)

- **Warum nicht rsync:** (a) Der Commander entscheidet pro Datei über Konflikte (überspringen, behalten, ersetzen mit Papierkorb); rsync kennt das nur als Gesamtregel (`--ignore-existing`, `--backup`), nicht pro Eintrag nach Rückfrage. (b) Der Papierkorb des Nutzers ist mit rsync nicht erreichbar (ein Finder-„Zurücklegen“ ist auch mit `trashItem` nicht zugesagt, der Rückweg ist das Journal, 10.10). (c) Prozessstart, Ausgabe-Parsing und Fortschritt je Auswahl sind für Einzeldateien und kleine Mengen schwerfällig und langsamer; (d) rsync „Verschieben“ (`--remove-source-files`) löscht die Quelle endgültig, was gegen die Grundregel verstößt. (e) APFS-Klone (`clonefile`) und alle Mac-Metadaten (Tags, Ressourcen-Forks, ACLs) bekommt man mit `copyfile` natürlicher als mit rsync (das mitgelieferte rsync 3.5.2 ist dafür nicht gebaut).
- **Was dafür spricht, rsync später zu nutzen:** Netz/SSH-Panel und Deltaübertragung bei sehr großen Dateien; das ist ein eigener Schritt „später“.
- **Gewählt:** Verzeichnisse selbst aufzählen (`FileManager.enumerator` mit vorab geholten Schlüsseln bzw. `DateiStat.lese` je Pfad, wie bei „Zusammenführen“), Dateien mit `copyfile(3)` und Rückruf kopieren (`COPYFILE_ALL | COPYFILE_NOFOLLOW`, gleiche Volumes mit `COPYFILE_CLONE`), Ordner anlegen mit `mkdir` und Rechten/Zeiten der Quelle, Verschieben auf demselben Volume mit `renamex_np(RENAME_EXCL)`, Papierkorb mit `FileManager.trashItem`.
- **Fortschritt:** Anzahl und Bytes (gesamt und aktuelle Datei) über den `copyfile`-Rückruf; die Oberfläche aktualisiert höchstens 10 Mal pro Sekunde (eigenes kleines `Observable`, **nicht** die Panelzustände), die Panels werden erst nach der Aktion einmal aktualisiert.
- **Swift 6:** Plan, Zug, Bericht, Protokoll sind `Sendable`; Ausführung läuft in `Task.detached(priority: .userInitiated)` wie in `ZusammenfuehrenSteuerung`; der Abbruch ist eine `@Sendable`-Funktion (`Task.isCancelled` bzw. Atom), die Ausführung prüft sie zwischen Einträgen und im Kopier-Rückruf.

### 4.3 Tempo bei Ordnern mit 100.000+ Einträgen

- Der Commander liest **nur eine Ebene**; 100.000 Einträge in einem Ordner sind der Härtefall. Lesen im Hintergrund, Einträge in einem flachen Array von kleinen Strukturen (Name, Art-Byte, Größe, Zeit, Inode, Flags), kein `URL`-Objekt je Eintrag; Ziel: Liste erscheint bei 100.000 Einträgen in unter 2 s (SSD) und die Oberfläche bleibt dabei bedienbar (Panel zeigt „Lese …“, erste Zeilen früh, wenn machbar).
- **Aufbereiten genau einmal pro Änderung:** Sortierschlüssel (Kleinschrift/Normalform) einmal je Eintrag berechnen; neu sortieren nur bei Änderung von Sortierung, Filter, „Versteckte“ oder Ordnerinhalt (Zwischenspeicher mit Schlüssel `(stand, sortierung, versteckte, filter)` wie `ListenZwischenspeicher`). **Keine** Neuaufbereitung bei Cursor, Markierung, Fortschritt oder Fenstergröße.
- **Markierungen** als `Set` der Namensschlüssel (nicht als Flag je Eintragskopie); Cursor als Index. Beim Aktualisieren einer Liste bleiben Markierungen erhalten, soweit der Name noch da ist.
- **Darstellung:** Nur sichtbare Zeilen werden erzeugt (`List`/`LazyVStack` mit stabilen Ids). Ob SwiftUI-`List` bei 100.000 Zeilen mit Tastatursteuerung ausreicht, wird in Schritt 1 mit einem Tempo-Test gemessen (`TempoTests`-Muster); fällt das durch, kommt ein `NSTableView` über `NSViewRepresentable`. Das ist eine bewusste Entscheidung nach Messung, nicht vorab.
- **Symbole** nur für sichtbare Zeilen und nach Endung zwischengespeichert; **Größe von Ordnern** wird nie automatisch berechnet.
- **Vorschau/Plan** bei großen Ordnern: Aufzählen mit `abbruch`, Fortschritt „n Einträge gezählt“; kein Aufbau von Zwischenlisten pro Zwischenstand. Konfliktliste der Vorschau wird nur als Zählung vorgehalten, die Zeilen entstehen lazy; Einzelentscheidungen stehen in einem Wörterbuch (nur Abweichungen von der Sammelregel).
- Aktualisierung des Panels nach einer Aktion: gezielt (einzelne Einträge ändern/entfernen/ergänzen) statt komplettes Neulesen, wo der Plan es erlaubt; sonst Neulesen im Hintergrund.
- **Automatische Aktualisierung** bei Änderungen von außen: Version 1 aktualisiert beim Aktivieren der App und per `⌘R`; FSEvents später.

### 4.4 Tests (Swift Testing/XCTest wie im Projekt, alles auf temporären Ordnern)

Neue Datei(en) im Muster der vorhandenen: `CommanderSchutzTests`, `CommanderPlanTests`, `CommanderAusfuehrenTests`, `CommanderProtokollTests`, `CommanderVergleichTests`, `CommanderTempoTests`, Erweiterung von `SprachenTests`. Jeder Schritt (Abschnitt 6) nennt seinen Testumfang. Pflichtfälle: alle Regeln aus 3.1–3.9 haben mindestens einen Test, besonders „stilles Überschreiben unmöglich“, „Quelle bleibt bei Fehler/Abbruch“, „Ziel in Quelle“, „Symlink wird nicht verfolgt“, „Rückgängig überschreibt nie“, „Papierkorb-Ausfall löscht nichts“, „Hardlink/dieselbe Datei“, „Unicode-/Groß-Kleinschreibung“, Abbruch mitten in großer Datei.

**„Anderes Volume“ in Tests:** Echte zweite Volumes (Disk-Image per `hdiutil`) sind unzuverlässig in CI; stattdessen kann der Plan das Gerät über eine Austauschfunktion bestimmen („Volumes“-Schnittstelle), sodass Tests Verschieben-über-Volume erzwingen, und es gibt **einen** optionalen Test, der ein Disk-Image anlegt und bei Fehlschlag übersprungen wird.

### 4.5 Neuer Baustein im Gerüst

- `Baustein` bekommt den Fall `commander` (Titel `nav.commander`, Symbol z. B. `rectangle.split.2x1`; das Symbol hat aktuell der Platzhalter `.vergleichen`, siehe Frage 11), `verfuegbar` wird ergänzt, `ContentView` zeigt `CommanderView()`.
- Fenster: Mindestgröße bleibt `1020 × 620` (`OrdnerwerkApp.swift`).

---

## 5. Lokalisierung und Fenstergröße

- **Fünf Sprachen** (de, en, fr, es, it) in `Resources/Localizable.xcstrings`; Schlüsselpräfix `cmd.*` und `nav.commander` („Commander“, in allen Sprachen gleich als Name). Geschätzt 130 Schlüssel (Dialoge, Konfliktarten, F-Tasten-Beschriftungen, Fehler, Bericht, Hinweise). Plural über `xcstrings`-Varianten („%lld Dateien“). `SprachenTests` prüft schon die Vollständigkeit aller Sprachen; neue Schlüssel müssen in allen fünf vorhanden sein.
- **F-Tasten-Beschriftungen** kurz halten (max. ~10 Zeichen je Sprache, Zellenbreite ~ 79 pt bei 789 pt Inhaltsbreite durch zehn Zellen); bei Platzmangel kürzt die Leiste auf Symbole plus Taste, der Tooltip nennt den vollen Namen. Beispiele: Ansehen/View/Voir/Ver/Vedi, Kopieren/Copy/Copier/Copiar/Copia, Verschieben/Move/Déplacer/Mover/Sposta, Ordner/Folder/Dossier/Carpeta/Cartella, Papierkorb/Trash/Corbeille/Papelera/Cestino.
- Datum, Zahlen, Größen immer systemformatiert (`Anzeige.bytes`, `FormatStyle`).
- **Mindestgröße 1020 × 620:** Inhaltsbreite = 1020 − 230 (Seitenleiste) − 1 = 789 pt. Zwei Panels mit 1 pt Trenner sind je ~394 pt breit; Spalten Größe 72 + Geändert 104 lassen ~200 pt für den Namen. Minimale Panelbreite 360 pt (darunter Datum-Spalte weg, dann Größe-Spalte kompakt). Höhe 620 − Kopf (~40) − Panelkopf (~32) − Infozeile (~22) − F-Leiste (~30) ≈ 460 pt = ~21 Zeilen à 22 pt; ausreichend. Die Seitenleiste lässt sich später im Commander ausblenden, um Platz zu schaffen (Frage 9).
- Die F-Tasten-Leiste und Dialoge laufen auch in Englisch/Französisch (längere Wörter) ohne Abschneiden im Mindestmaß; ein Test lädt die längsten Beschriftungen und prüft Zeichenanzahl-Grenzen.

---

## 6. Bauplan in Schritten

Sonnet baut; je Schritt ein kleiner Auftrag, eigene Tests grün, kein Veröffentlichen. Reihenfolge so, dass **zuerst nur gelesen** wird und Schreiben erst kommt, wenn Schutz, Plan und Protokoll stehen.

> **Nach Prüfung geändert:** Die Schrittfolge, der Inhalt je Schritt, der neue Schritt 5b (Ersetzen) und die Muss-Tests je Schritt stehen verbindlich in 10.12 und 10.13. Die ursprüngliche Tabelle ist entfallen, weil Papierkorb, Rückgängig und Wiederanlauf vor Kopieren/Verschieben gebaut sein müssen.

**Prüfplan:** Opus prüft (1) diesen Entwurf (erledigt am 05.12.2026, Abschnitt 10), (2) den Diff nach Block „1–2“ (leicht), (3) den Diff nach Block „S, 3–5b“ (schwer) mit `/code-review high`, (4) den Diff nach Block „6–8“ (leicht), (Nach Prüfung geändert, 10.12: der Detailentwurf von Schritt S ist durch 10.1–10.7 und 10.10 festgelegt, ein eigener Entwurfsdurchgang entfällt), danach **Fable** (alternativ Opus `max`) einmal vor der Veröffentlichung, weil Daten verändert werden. Eine zweite Runde nur bei Befunden mittleren oder höheren Risikos. Veröffentlicht wird gesammelt am Ende, nicht je Schritt. Je Block eine frische Sitzung.

---

## 7. Einzelentwurf der heiklen Abläufe

### 7.1 Plan (Vorschau)
Eingabe: Aktion (Kopieren, Verschieben, Papierkorb), Quellen (Einträge im aktiven Panel), Zielordner (nur bei Kopieren/Verschieben), Optionen (Konfliktregel, Prüfen, Versteckte). Ausgabe `Plan`: Liste von `Zug` (Quelle, Ziel, Art, Größe, Zeit, Inode, Gerät, Konfliktentscheidung), Übersprungenes mit Grund, Summen (Anzahl, Bytes, Konflikte), `Bestaetigung`-Erzeugung (`bestaetigen(angezeigteAnzahl:)`). Fehler früh: Ziel ungültig, Ziel in Quelle, gesperrter Pfad, zu wenig Platz. (Nach Prüfung geändert, 10.5: „Quelle im Papierkorb“ ist **kein** Fehler, Herausholen ist erlaubt.) Plan verändert nichts und ist abbrechbar.

### 7.2 Kopieren
> **Nach Prüfung geändert:** Ablauf und Reihenfolge von Ersetzen und Zwischendatei siehe 10.2 und 10.4 (Flags erst nach dem `rename`).

Je Zug: Prüfen (Quelle unverändert, Ziel frei) → Zwischendatei kopieren (Rückruf: Bytes/Abbruch) → prüfen → ggf. alte Zieldatei in den Papierkorb (Ort ins Protokoll) → Zwischendatei umbenennen → Protokolleintrag. Ordner: erst Ordner anlegen (Rechte/Zeiten der Quelle zuletzt setzen, nach den Dateien), dann Inhalt. Fehler bei einem Eintrag stoppt nicht den ganzen Lauf, wohl aber bei „Laufwerk weg“/„Platte voll“.

### 7.3 Verschieben
> **Nach Prüfung geändert:** Der folgende Absatz ist durch 10.3 ersetzt (Quelle nur als Ganzes und nur bei lückenlos geprüftem Baum, sonst bleibt sie vollständig stehen).

Wie 3.5. Ordner über Volumes: Kopie des ganzen Baumes, Prüfung Eintrag für Eintrag, **dann** der Quellordner als Ganzes in den Papierkorb, aber **nur wenn jeder Eintrag erfolgreich geprüft wurde**; sonst bleibt die Quelle komplett stehen und der Bericht sagt, was kopiert wurde (Kopien liegen dann zusätzlich am Ziel, Rückgängig nimmt sie zurück).

### 7.4 Papierkorb
Je Eintrag `trashItem`, Ort im Protokoll. Ordner werden als Ganzes (nicht Datei für Datei) in den Papierkorb gelegt, die Vorschau zählt aber Inhalte (Anzahl/Größe), damit die Zahl für den Nutzer greifbar ist.

### 7.5 Umbenennen/Ordner anlegen
Eigener kleiner Plan mit einem Zug; gleiche Prüfungen (Schutz, existiert, Namensregeln); Protokolleintrag; Sofort-Rückgängig über `⌘Z`.

### 7.6 Rückgängig
Siehe 3.6; Bestätigung mit Zahlen („12 Dateien zurückholen?“); Bericht mit „zurück“ und „nicht möglich, weil …“.

### 7.7 Vergleichen (F9)
Eine Ebene. Kriterium Standard: gleicher Name, gleiche Größe und Änderungszeit (Toleranz 2 s, einstellbar). Ergebnis: im aktiven Panel werden die Einträge markiert, die **neuer** oder **nur hier** sind; im anderen Panel die, die nur dort oder neuer sind (Original: Dateien, die sich unterscheiden, werden markiert). Menüoption „Nur in diesem Panel“, „Neuere“, „Unterschiede“. Optionale Prüfsumme (`Pruefsumme.sha256`) nur für gleich große Dateien. Ergebnis ändert nichts am Dateisystem; erst F5/F6 über den normalen Plan. Ordner werden nur nach Name verglichen (rekursiv später).

---

## 8. Entschiedene Fragen (Lutz, 05.12.2026)

**Lutz hat am 05.12.2026 alle 16 Empfehlungen übernommen.** Ausdrücklich: der Name ist nur „Commander“ und „Norton“ kommt nirgends vor; es gibt kein endgültiges Löschen, nur den Papierkorb; Verschieben über Volumes immer mit Prüfsumme; auf Laufwerken ohne Papierkorb wird Löschen und Ersetzen verweigert; alles Weitere wie in der jeweiligen Empfehlung.

1. **Name und Marke. Entschieden:** Der Baustein heißt „Commander“; „Norton“ kommt nirgends in App, Anleitung, Webseite vor; Beschreibung „Zwei-Fenster-Dateimanager im Geist der klassischen Commander“.
2. **Version/Veröffentlichung. Entschieden:** Commander ist erst mit den Schritten 0–8 komplett; Veröffentlichung gesammelt als **0.5.0**; Schritte 1–2 bleiben intern.
3. **Endgültig löschen? Entschieden: Nein.** Es gibt in der App kein endgültiges Löschen; wer das will, nutzt den Finder.
4. **Prüfen nach dem Kopieren. Entschieden:** Standard Größe und Zeit; bei Verschieben über Volumes immer zusätzlich Prüfsumme; Option „Auch beim Kopieren per Prüfsumme prüfen“.
5. **Enter auf Dateien. Entschieden:** Enter öffnet mit der Standard-App; Programme (`.app`, ausführbare Dateien, `.command`, `.sh`) nur nach Rückfrage.
6. **F-Tasten am Mac. Entschieden:** Leiste klickbar, dazu Menübefehle mit Befehlstasten-Kürzeln (z. B. ⌘⌥C, ⌘⌥V, ⌘⌥N, ⌘⌫); Anleitung erklärt „F1, F2 usw. als Standardtasten“; Kürzel im Detail beim Bau, geprüft gegen Systemkürzel (10.9).
7. **Drag-Standard. Entschieden:** Kopieren (mit ⌘ Verschieben), immer mit Bestätigungsdialog.
8. **Laufwerke ohne Papierkorb. Entschieden:** Löschen und Ersetzen dort verweigern, Hinweis zeigen; ersatzweise „Beide behalten“. Nach Prüfung ergänzt (10.6): auch Verschieben über Volumes ist verweigert, wenn das **Quell**volume keinen Papierkorb hat.
9. **Seitenleiste ausblenden. Entschieden:** Ja, aber erst nach Version 1.
10. **Protokoll-Aufbewahrung. Entschieden:** Letzte 50 Aktionen oder 30 Tage (was zuerst erreicht ist), lokal im Datenordner (Nach Prüfung ergänzt, 10.1: nie ein Journal ohne Ende löschen, bevor der Nutzer es gesehen hat).
11. **Platzhalter „Vergleichen“. Entschieden:** Platzhalter `.vergleichen` entfernen, im Commander aufgehen lassen; der Probelauf-Vergleich bleibt in „Spiegeln“.
12. **Netz/SSH-Panel. Entschieden:** Später und als eigener Entwurf; in Version 1 nur lokale und vom System eingebundene Laufwerke.
13. **Pakete nur lesend. Entschieden:** Ja, Inneres von `.app` & Co. ist gesperrt.
14. **Hinweis auf Spiegeln-Aufträge. Entschieden:** Später, nicht in Version 1.
15. **Startzustand. Entschieden:** Letzte Pfade der Panels wiederherstellen, Rückfall auf den Benutzerordner.
16. **Mehrere Aktionen gleichzeitig. Entschieden:** Version 1 nur eine Aktion zur Zeit mit Fortschrittsblatt; Hintergrund-Warteschlange später (Nach Prüfung ergänzt, 10.11: App-weite Sperre über alle Bausteine).

---

## 9. Hinweise für die Prüfung (Opus)

> **Erledigt am 05.12.2026:** Die zehn Punkte sind in Abschnitt 10 beantwortet (9.1 → 10.1, 9.2 → 10.2, 9.3 → 10.3, 9.4 → 10.4, 9.5 → 10.5, 9.6 → 10.6, 9.7 → 10.7, 9.8 → 10.8, 9.9 → 10.9, 9.10 → 10.10). Der ursprüngliche Fragetext bleibt zur Nachvollziehbarkeit.

Bitte besonders prüfen:

1. **Rückgängig-Protokoll bei Absturz:** Reicht „zeitgesteuert alle 2 s plus vor Quellveränderung bei Verschieben über Volumes“? Bleibt eine Lücke bei Kopieren/Verschieben auf demselben Volume ohne Schutz?
2. **Ersetzen:** Ist die Reihenfolge (Zwischendatei → alte Datei in den Papierkorb → `rename`) sicher gegen Fehler zwischen Schritt 2 und 3 (alte Datei weg, neue noch nicht am Platz)? Wie holt Rückgängig/Wiederanlauf das auf?
3. **Verschieben über Volumes bei Ordnern:** Ist „ganzen Quellordner erst nach vollständiger Prüfung in den Papierkorb“ richtig, oder soll je Eintrag in den Papierkorb gelegt werden?
4. **Zwischendateien und `unlink`:** Vertretbare Ausnahme von „nie endgültig löschen“? Sicherung gegen ein versehentliches Löschen fremder Dateien mit ähnlichem Namen (Präfix plus UUID, nur im aktuellen Lauf angelegte).
5. **Schutzliste:** Fehlen Pfade (z. B. `/Library/Application Support`, iCloud-Verzeichnisse `~/Library/Mobile Documents`, Time-Machine-Volumes, Fotos-Mediathek, Docker-Volumes)? Passt Stufe C?
6. **Papierkorb-Heuristik** (3.7): Wie wird „Volume ohne Papierkorb“ zuverlässig erkannt, ohne eine Testdatei zu löschen?
7. **TOCTOU:** Zwischen Plan und Ausführung kann sich alles ändern; reicht die Prüfung direkt vor dem Schritt (inkl. `RENAME_EXCL`, `O_EXCL`)?
8. **Tempo:** SwiftUI-`List` bei 100.000 Zeilen mit Tastatursteuerung realistisch? Entscheidungspunkt nach Messung in Schritt 1 richtig gesetzt?
9. **Doppelbelegung der Tasten:** Leertaste markiert, Buchstaben suchen; kollidiert das mit Befehlen oder mit Eingabemethoden (IME)?
10. **Rückgängig für „kopiert“ legt die Kopie in den Papierkorb**: akzeptabel, oder soll nur ein Hinweis erscheinen, wenn die Kopie verändert wurde?

---

## 10. Nach Prüfung geändert (Opus, 05.12.2026) — verbindlich

**Vorrang:** Dieser Abschnitt gilt vor den Abschnitten 1–7, wo sie sich widersprechen. Kleine Korrekturen stehen zusätzlich dort im Text, markiert mit „(Nach Prüfung geändert, 10.x)“. Sonnet baut nach diesem Abschnitt.

### 10.0 Befunde nach Risiko

**Hoch (Datenverlust möglich, vor dem Bau behoben):**

| Nr. | Befund | Behebung |
|---|---|---|
| H1 | **Ordner über Volumes ganz in den Papierkorb (7.3)** auch dann, wenn Teile nicht kopiert wurden (übersprungene Konflikte, Sonderdateien, kein Zugriff, Mountpunkte, später neu hinzugekommene Dateien). Die übersprungenen Dateien wären mit weg. 7.3 prüfte nur „jeder Eintrag erfolgreich geprüft“, nicht „alles war im Plan, nichts übersprungen, Quelle seitdem unverändert“. | 10.3 |
| H2 | **Ersetzen ohne Write-ahead (9.2):** Zwischen „alte Datei in den Papierkorb“ und „rename“ fehlt das Ziel; ein Absturz dort hinterlässt keinen Hinweis, wo die alte Datei liegt (der Papierkorbort steht erst nach `trashItem` fest). Abbruch durch den Nutzer darf dort auch nicht eingreifen. | 10.1, 10.2 |
| H3 | **Journal (3.6):** „alle 2 s einen Gesamt-JSON schreiben“ ist bei 100.000 Einträgen quadratisch langsam, ohne `fsync` bei Stromausfall wertlos, und lässt bei Ersetzen/Papierkorb genau die gefährlichen Schritte ungesichert. Ein Wiederanlauf nach Absturz ist nirgends im Bauplan. | 10.1 |
| H4 | **Unsichtbare Markierungen:** Markierungen als `Set` bleiben beim Umschalten von „Versteckte“/Filter erhalten. F8/F6 würden Einträge treffen, die man nicht sieht. Dazu: Markierungsschlüssel `namensSchluessel` (kleingeschrieben, normalisiert) macht aus `a` und `A` (case-sensitives Volume) oder NFC/NFD denselben Schlüssel, eine Markierung trifft zwei Dateien. | 10.11 (Markieren) |
| H5 | **Quelle ändert sich während der Kopie:** Vor dem Papierkorb der Quelle (Verschieben über Volumes) wird nur vor dem Start geprüft. Eine Datei, die während der Kopie weiterwächst, würde mit unvollständiger Kopie in den Papierkorb gehen. | 10.7 |
| H6 | **Mountpunkte in Quellbäumen** (z. B. gemountetes Netzlaufwerk in einem Ordner): rekursives Kopieren würde in fremde Volumes laufen; Verschieben wäre dann „über Volumes“, `rename` scheitert mit `EXDEV`. | 10.11 (Mountpunkte) |
| H7 | **`uchg`-Flag und Zwischendatei:** `copyfile(COPYFILE_ALL)` setzt die Flags der Quelle auf die Zwischendatei; eine unveränderliche Datei lässt sich weder umbenennen (Schritt 3) noch entfernen (Aufräumen), die Zwischendatei bliebe liegen. | 10.4 |
| H8 | **Bauplan: Papierkorb und Rückgängig kommen zu spät.** Schritt 3 (Ersetzen) und 4 (Quelle in den Papierkorb) brauchen `trashItem`, Volume-ohne-Papierkorb-Erkennung, Rückholen und Wiederanlauf; die baut Schritt 5. Ersetzen ist das riskanteste Stück und stünde damit vor seinen eigenen Sicherungen. | 10.12 (Reihenfolge) |
| H9 | **Drag in andere Apps** liefert Datei-URLs ohne Einschränkung der Operation: ein Ziehen ins Finder-Fenster verschiebt dort am selben Volume, außerhalb jeder Commander-Sicherung (2.3 behauptete „nur lesend“). | 10.11 (Drag) |

**Mittel:**

| Nr. | Befund | Behebung |
|---|---|---|
| M1 | **Widerspruch 3.2:** Stufe A sperrt als Kopierziel den Benutzerordner, `~/Desktop`, `~/Documents`, `~/Downloads` und jede Volume-Wurzel (`/Volumes/<Name>`), also die häufigsten Ziele überhaupt (USB-Stick-Wurzel!). | 10.5 |
| M2 | **Widerspruch 3.2 gegen 7.1:** 3.2 erlaubt Herausholen aus dem Papierkorb, 7.1 meldet „Quelle im Papierkorb“ als Fehler. | 10.5 |
| M3 | **Schutz von Symlinks als Quelle:** Löst man den Eintrag selbst mit `realpath` auf, ist ein Link `x → ~/Documents` nicht wegwerfbar (Link wird wie sein Ziel behandelt). Für Quellen gilt der Ort des Eintrags, für Zielordner der aufgelöste Pfad. | 10.5 |
| M4 | **Papierkorb-Prüfung nur für das Zielvolume (3.7).** Beim Verschieben über Volumes ist das **Quellvolume** entscheidend (dort landet die Quelle im Papierkorb). Außerdem schafft der Papierkorb auf dem Quellvolume keinen Platz, bis er geleert ist. | 10.6 |
| M5 | **`RENAME_EXCL` wird nicht von allen Dateisystemen unterstützt** (FAT/exFAT/SMB/NFS je nach Treiber). Ohne Abfrage bricht der Plan mit `ENOTSUP` mitten im Lauf oder fällt unbemerkt auf ein überschreibendes `rename` zurück. | 10.7 |
| M6 | **Tasten:** Schnellsuche über `.onKeyPress` kennt keine Tottasten/IME; Leertaste, `+`, `−`, `*`, Rück kollidieren mit der Schnellsuche (Dateiname „Mein Foto“); Tastenwiederholung und Type-ahead können einen Bestätigungsdialog sofort bestätigen; `⌃1…⌃4` sind Systemkürzel für Spaces; `⌘Z` könnte Aktionen von gestern zurücknehmen. | 10.9 |
| M7 | **Namensschlüssel nicht volume-bewusst:** `Zusammenfuehren.namensSchluessel` (`precomposedStringWithCanonicalMapping.lowercased()`) behandelt immer wie case-insensitiv (konservativ, aber zu streng auf case-sensitiven Volumes) und ist kein echtes Case-Folding (z. B. `ß`). Entscheidend ist am Ende nur das Dateisystem (`O_EXCL`/`RENAME_EXCL`). | 10.11 (Namen) |
| M8 | **Nur-Groß/Klein-Umbenennen über Zwischennamen (3.4)** erzeugt ein Fenster mit fremdem Namen; auf APFS genügt ein einzelnes `rename(2)`. | 10.11 (Namen) |
| M9 | **Abbruch/Beenden:** Abbrechen zwischen den zwei Schritten von Ersetzen; ⌘Q, Ruhezustand oder App Nap während des Laufs; zwei Fenster/Prozesse; ein anderer Baustein (z. B. „Spiegeln --delete“) läuft gleichzeitig. | 10.11 (Lauf) |
| M10 | **Platzprüfung** nutzt „1 % Reserve“; bei APFS zählt `volumeAvailableCapacityForImportantUsage` auch löschbaren Platz mit. Journal kann bei vollem Datenvolume selbst nicht mehr geschrieben werden. | 10.11 (Platz) |
| M11 | **iCloud-Dateien ohne Inhalt** (`SF_DATALESS`): Kopieren/Prüfen lädt sie herunter (Platz, Zeit, Netz). | 10.11 (iCloud), Lutz-Entscheidung E4 |
| M12 | **Rückgängig-Reihenfolge** bei „ersetzt“ und „verschobenÜberVolume“ lässt kurze Zustände zu, in denen nur eine Kopie im Papierkorb liegt. | 10.10 |

**Niedrig:** Verweise „Begründung in 5.1“ (richtig: 4.2) und „siehe 3.8“ beim Papierkorb in 1.1 (richtig: 3.2); `⌘↑` zweimal in der Tabelle; 1.2 führt „Endgültig löschen“ noch als offen, obwohl entschieden; 4.2 verspricht „Zurücklegen“ im Finder (`trashItem` garantiert das nicht); Kurzfassung Nr. 3 erwähnt die Ausnahme „eigene Zwischendatei“ nicht; DateiStat kennt weder `st_mode`, `st_flags` noch Mountpunkt (muss für Schritt 1/S erweitert werden, nur additiv, Bestandsaufrufer bleiben unverändert).

### 10.1 Journal statt Gesamt-JSON, Write-ahead, Wiederanlauf (ersetzt 3.6, Zeitpunkt des Schreibens)

- **Format:** eine Datei je Aktion, `…/Ordnerwerk/Commander/<UUID>.jsonl`, **anhängend** (JSON Lines), nie komplett neu geschrieben. Kopfzeile: Version, Aktion, Start, Quell-/Zielwurzel, Plan-Hash. Zeilen: `absicht` (Nummer, Art, Pfade als lesbarer Text **und** als Rohbytes `fileSystemRepresentation` in Base64, Stat der betroffenen Dateien: Art, Größe, mtime ns, Inode, Gerät **und Volume-UUID**, Nach Opus-Prüfung geändert, 10.15 O2), `fertig` (Nummer, Ergebnis, bei Papierkorb `resultingItemURL`, Stat der **entstandenen** Datei), `fehler` (Nummer, Grund), `ende` (fertig, abgebrochen, fehler). Pfade nie normalisieren oder umschreiben, die Rohbytes sind maßgeblich (Swift `String` vergleicht NFC und NFD als gleich; ein Pfad, der aus einem `String` neu gebaut wird, kann auf einem normalisierungsempfindlichen Volume auf eine andere Datei zeigen).
- **Write-ahead-Regel:** Vor **jedem Schritt, der Daten unerreichbar machen oder überschreiben kann** (Papierkorb jeder Art, `rename` auf ein existierendes Ziel, Ersetzen, Anlegen einer Zwischendatei, Umbenennen, Verschieben) steht die `absicht`-Zeile **auf Platte**: Schreiben, dann `fcntl(F_FULLFSYNC)` (`fsync` reicht auf APFS nicht gegen Stromausfall). Absichten dürfen für die nächsten bis zu 64 Züge gebündelt mit **einem** Sync geschrieben werden („absicht“ heißt „kann schon passiert sein“). `fertig` wird nach dem Schritt nachgetragen und braucht keinen eigenen Sync (nur alle ~500 ms oder am Ende).
- **Kann das Journal nicht geschrieben werden** (Platte voll, Fehler): **kein** verändernder Schritt, der Lauf stoppt mit Meldung. Das Journal liegt auf dem Datenvolume der App, die Platzprüfung (10.11) berücksichtigt dessen freien Platz (mind. 50 MB frei, sonst Start verweigert).
- **Wiederanlauf beim nächsten Start** (Teil von Schritt S, nicht erst Schritt 5): Journale ohne `ende` werden gelesen; jede `absicht` ohne `fertig` wird gegen den **tatsächlichen Dateisystemzustand** geprüft und eingeordnet: *nicht begonnen* (alles wie vorher), *vollendet* (Ergebnis da, nur `fertig` fehlte), *halb* (Sonderfall Ersetzen, siehe 10.2), *unklar*. Die Oberfläche zeigt „Unterbrochene Aktion vom …“ mit Einordnung; **nichts geschieht automatisch.** Angeboten werden nur: Rückgängig des sicher Erledigten, Zwischendateien in den Papierkorb legen (nie löschen), bei „halb“ die zwei Wege aus 10.2. Der Papierkorbort einer in `absicht` stehenden Datei, deren `fertig` fehlt, wird im Papierkorb **über Inode und Gerät** gesucht (`rename` ändert den Inode nicht); nicht gefunden heißt: Hinweis „alte Datei nicht auffindbar“, kein Raten.
- **Restunsicherheit** nach diesem Verfahren: nur noch nicht-zerstörende Schritte (neue Kopie angelegt, aber nicht verzeichnet): sie hinterlassen eine `.ordnerwerk-tmp-…`-Datei oder eine Kopie ohne Protokoll, nie verlorene Daten. Das ist hinnehmbar und wird im Wiederanlauf gefunden (Zwischendateien) bzw. im Bericht erwähnt.
- **Aufbewahrung:** 50 Journale oder 30 Tage, nie ein Journal ohne `ende` löschen, bevor der Nutzer den Wiederanlauf gesehen hat.

### 10.2 Ersetzen (Antwort auf 9.2, ersetzt Reihenfolge in 3.3/3.5/7.2)

Reihenfolge je Zug, jede Zeile mit `absicht`/`fertig` laut 10.1:

1. Zwischendatei neben dem Ziel anlegen und vollständig kopieren (`COPYFILE_EXCL`; Rechte, Zeiten, Flags erst nach Schritt 5, siehe 10.4).
2. Zwischendatei prüfen (Größe, mtime, bei Verschieben über Volume Prüfsumme) und Quelle erneut prüfen (10.7). **Schlägt etwas fehl: Zwischendatei weg, die alte Zieldatei ist unberührt.**
3. (Nach Opus-Prüfung geändert, 10.15 O1/O3: vorher `F_FULLFSYNC` auf dem Zielvolume; nur auf Volumes mit dauerhaften IDs.) Alte Zieldatei mit `trashItem(at:resultingItemURL:)` in den Papierkorb; `resultingItemURL` muss **nicht nil** sein und die Datei dort muss existieren (Prüfung per Inode), sonst gilt der Schritt als fehlgeschlagen und es wird weder ersetzt noch weitergemacht (Zwischendatei bleibt als Rest für den Wiederanlauf).
4. Zwischendatei auf den Zielnamen: `renamex_np(RENAME_EXCL)`.
5. Flags, Zeiten der neuen Datei setzen (10.4).
6. Quelle ggf. in den Papierkorb (nur bei Verschieben, 10.3).

- **Zustand nach Absturz zwischen 3 und 4** („halb“): Ziel fehlt, alte Datei im Papierkorb, neue als Zwischendatei im Zielordner; **kein Datenverlust**, beide Fassungen vorhanden. Wiederanlauf bietet: (a) „Fertigstellen“ (Zwischendatei auf den Zielnamen, nur wenn der Name frei ist), (b) „Alte Fassung zurückholen“ (aus dem Papierkorb an den Zielnamen, Zwischendatei in den Papierkorb), nie beides automatisch.
- **Abbruch durch den Nutzer** wirkt nur **vor Schritt 3** (zwischen Zügen und im Datenkopieren). Ab Schritt 3 wird der Zug bis Schritt 4 zu Ende geführt (der Kopierrückruf ist dann schon fertig); `Abbrechen` ist in dieser Zeit „wird nach diesem Eintrag wirksam“.
- **`RENAME_SWAP`** wird nicht verwendet (HFS+/exFAT-Unterstützung unsicher, Papierkorbname der alten Datei wäre die Zwischendatei, Finder-Rückgängig verwirrend).
- **Ersetzen ist gesperrt**, wenn das Zielvolume keinen Papierkorb kennt (10.6) oder `RENAME_EXCL` nicht unterstützt (10.7); dann nur Überspringen/Beide behalten.
- **Ersetzen wird in Version 1 erst in Schritt 5b freigeschaltet** (10.12), Schalter im Code, bis dahin nur Überspringen/Beide behalten.

### 10.3 Verschieben über Volumes bei Ordnern (Antwort auf 9.3, ersetzt 7.3)

Je **oberstem** markierten Eintrag (Datei oder Ordner) gilt „alles oder nichts“ für die Quelle:

- **Phase A:** gesamten Baum kopieren (Dateien über Zwischendatei, jede Datei geprüft; bei Verschieben über Volumes **immer Prüfsumme**).
- **Phase B:** Quellbaum **erneut aufzählen** und mit dem Plan vergleichen (keine neuen, keine fehlenden, keine geänderten Einträge nach Stat inklusive Inode, keine Mountpunkte; 10.11).
- **Phase C** (Nach Opus-Prüfung geändert, 10.15 O1/O8: davor `F_FULLFSYNC` auf dem Zielvolume; identische Einträge innerhalb des Ordners und Attributfehler siehe O8): Die Quelle geht **nur dann** und dann **als Ganzes** (Wurzel der Auswahl, ein `trashItem`) in den Papierkorb, wenn: jeder Eintrag des Baums „kopiert und geprüft“ oder „am Ziel vorhanden und per Prüfsumme gleich“ ist, **nichts** übersprungen wurde (Konflikt „Überspringen“ eines **ungleichen** Eintrags, Sonderdatei, kein Zugriff, Mountpunkt, Fehler) und Phase B sauber war. **Sonst bleibt die Quelle vollständig stehen**; der Bericht sagt „kopiert, Quelle bleibt, weil n Einträge nicht verschoben wurden“ (Liste), die Kopien am Ziel sind im Journal und per Rückgängig zurücknehmbar. Es wird **nie** teilweise je Datei in den Papierkorb gelegt (verstreute Einzeldateien im Papierkorb, nicht nachvollziehbar).
- **Einzelne Datei** (kein Ordner): wie Phase A–C für den einen Eintrag.
- **Gleiches Volume, Ordner auf Ordner (Zusammenführen):** pro Datei `renamex_np(RENAME_EXCL)` (verschiebt das echte Objekt, nichts geht verloren), Übersprungenes bleibt im Quellordner. Der Quellordner kommt in den Papierkorb **nur**, wenn er danach leer ist (bis auf `.DS_Store`, `istLeer`).
- **Identisch am Ziel** (Prüfsumme gleich): bei **Kopieren** übersprungen, bei **Verschieben bleibt die Quelle stehen** und wird als „Duplikat, Quelle nicht entfernt“ gezählt (Standard, Lutz-Entscheidung E1). „Gleich nach Größe und Zeit“ ohne Prüfsumme ist nur „wahrscheinlich gleich“ und für Verschieben **nie** Grund, die Quelle zu entfernen.
- **Platz auf dem Quellvolume** wird durch den Papierkorb nicht frei (der Papierkorb liegt auf demselben Volume). Die Bestätigung sagt es: „Platz wird erst nach dem Leeren des Papierkorbs frei.“
- **`EXDEV` bei `rename`** (Mountpunkt im Baum, Volume-Grenze, die `st_dev` nicht zeigt): kein Fehler und **kein `moveItem`**, sondern der Weg „anderes Volume“ (Phase A–C). Gleiches Volume wird aus `st_dev` von Quelle und Ziel**ordner** (nicht vom Zielnamen) bestimmt.

### 10.4 Zwischendateien, `unlink`, Flags (Antwort auf 9.4)

- Das **`unlink` eigener Zwischendateien ist vertretbar**, aber eng gefasst: nur für Dateien, die (1) im Journal als `absicht: tmpAnlegen` mit Name, Inode und Gerät verzeichnet sind, (2) in **diesem** Lauf angelegt wurden (Prozess-Speicher, nicht nur Name), (3) per `lstat` noch regulär sind und Inode/Gerät mit dem Verzeichnis übereinstimmen, (4) den Präfix `.ordnerwerk-tmp-` samt vollständiger UUID tragen. Stimmt eines nicht: nichts entfernen, Hinweis. Entfernt wird mit `unlinkat` relativ zum geöffneten Zielordner (kein erneutes Auflösen des Pfads). Alles aus früheren Läufen (Wiederanlauf) geht in den **Papierkorb**, nicht in `unlink`.
- **Anlegen** (Nach Opus-Prüfung geändert, 10.15 O4: **ohne** `COPYFILE_ACL`, ACL erst nach dem `rename`; Zwischendatei mit `0600`): `copyfile(…, COPYFILE_EXCL | COPYFILE_DATA | COPYFILE_XATTR | COPYFILE_NOFOLLOW_SRC | COPYFILE_NOFOLLOW_DST)` bzw. `clonefile` (scheitert von selbst, wenn der Name existiert). **`COPYFILE_STAT`** (Rechte, Besitzer, **Flags wie `uchg`**, Zeiten) wird **nach** dem `rename` auf den Zielnamen angewandt, damit eine unveränderliche Datei nicht schon als Zwischendatei unumbenennbar und unentfernbar ist. Schlägt das Nachziehen fehl, bleibt die Datei vollständig am Zielnamen (Inhalt zuerst, Attribute danach), der Bericht zählt „Attribute nicht gesetzt“.
- Die Zwischendatei beginnt mit Punkt und ist damit im Finder unsichtbar, aber Spotlight, Time Machine und iCloud können sie sehen; kurze Lebensdauer, Name eindeutig.
- **Ordner** werden unter ihrem **echten Namen** direkt angelegt (neu, `mkdir` ohne Ersetzen, Rechte vorläufig `0700`), Inhalt hinein, **danach** Rechte/Flags/Zeiten der Quelle; bei **Zusammenführen in einen existierenden Zielordner** wird dessen Rechte/Zeiten **nicht angefasst**. Ein Ordner mit `0555` der Quelle lässt sich so befüllen.

### 10.5 Schutzliste (Antwort auf 9.5, ersetzt Stufe A in 3.2 teilweise)

- **Auflösung:** Vergleich nicht über Zeichenketten, sondern **über Identität `(st_dev, st_ino)`** der geschützten Ordner plus den **kanonischen Pfad** (`fcntl(F_GETPATH)` bzw. `URLResourceKey.canonicalPathKey`, liefert die echte Groß-/Kleinschreibung, anders als `realpath` auf case-insensitiven Volumes). Datenvolume-Entsprechungen (`/System/Volumes/Data/Users/…` = `/Users/…`) gehören dazu.
- **Quelle und Ziel getrennt (M3):** Für den **Eintrag selbst** (Quelle, Umbenennen, Papierkorb) zählt sein **Ort**: kanonischer Pfad des Elternordners plus Name; ein Link wird **nicht** aufgelöst. Für **Zielordner** (Kopieren/Verschieben nach, Anlegen, Ziel von Ersetzen) wird vollständig aufgelöst.
- **Stufe A1 (Eintrag selbst unantastbar: nicht verschieben, umbenennen, in den Papierkorb, ersetzen):** wie bisher die Liste in 3.2, dazu `~/Library/Mobile Documents`, `~/Library/CloudStorage` und seine Unterordner erster Ebene, `~/.ssh`, `~/Library/Keychains`, `/Users/Shared`, `/Volumes/.timemachine`, `/Library/Application Support` (der Ordner selbst), `/Library/Preferences`, die Datei-Systemordner `.Trashes`, `.Trash`, `.Spotlight-V100`, `.fseventsd`, `.DocumentRevisions-V100`, `.TemporaryItems`, `.MobileBackups`, `.vol`, `Backups.backupdb`. **Kopieren aus diesen Orten und von ihnen als Ganzes (Lesen) bleibt erlaubt.**
- **Stufe A2 (als Zielordner gesperrt):** nur `/`, `/System` und alles darunter, `/usr` (außer `/usr/local`), `/bin`, `/sbin`, `/etc`, `/var`, `/private` (Ausnahmen wie in Stufe B), `/cores`, `/dev`, `/Users` (die Wurzel), `/Volumes` (die Wurzel), alle Ordner von A1, der Datenordner von Ordnerwerk, **Paketinhalte**, Papierkorb. **Nicht** gesperrt, aber so gewollt: der **Benutzerordner**, `~/Desktop`, `~/Documents`, `~/Downloads` und die anderen Standardordner, **Volume-Wurzeln** `/Volumes/<Name>`, `/Users/<anderer>` nur wenn beschreibbar (sonst Berechtigungsfehler), `/Applications`, `/Library`, `~/Library` (mit Stufe-C-Warnung). Das behebt M1 (USB-Stick-Wurzel, Dokumente als Ziel).
- **Stufe C (Warnung, Enter = Abbrechen):** gilt für den **ganzen Teilbaum** von `/Applications`, `/Library`, `~/Library` (nicht nur direkten Inhalt). Docker-/Container-Daten (`~/Library/Containers`, `~/Library/Group Containers`) und Fotos-/Musik-Mediatheken (Pakete) gehören dazu bzw. zu den Paketen (Inneres gesperrt). Zeit-Machine-Volumes: Stufe B (nur lesen).
- **Papierkorb (M2):** Herausholen (Kopieren **und** Verschieben aus dem Papierkorb) ist erlaubt, auch beim Plan; F8 im Papierkorb und Hineinkopieren nicht. 7.1 „Quelle im Papierkorb“ ist **kein** Fehler mehr.
- **Tests für die Liste** (Schritt 1): jede Stufe mit einem Beispielpfad, plus Umwege: Symlink auf `/System`, Pfad mit `..`, andere Groß-/Kleinschreibung (`/users/…`, `/SYSTEM`), `/private/etc` vs `/etc`, `/System/Volumes/Data/Users`, Link auf `~/Documents` als **Quelle** (darf in den Papierkorb) und als **Ziel** (wird zu `~/Documents`, erlaubt), Volume-Wurzel als Ziel (erlaubt), Ordner in Paket als Ziel (gesperrt).

### 10.6 Papierkorb-Erkennung (Antwort auf 9.6, ersetzt 3.7)

- **Ohne Testdatei:** `FileManager.url(for: .trashDirectory, in: .userDomainMask, appropriateFor: <Ordner auf dem Volume>, create: false)` liefert den Papierkorb des Volumes oder wirft; dazu `volumeIsReadOnlyKey`, `volumeIsLocalKey` und der Dateisystemtyp (`statfs.f_fstypename`, bekannt gute: `apfs`, `hfs`, `exfat`, `msdos`, `smbfs`). Unbekannter Typ oder Fehler = „kein Papierkorb“ (verweigern). **Der erste echte `trashItem` ist die endgültige Probe**: scheitert er, stoppt der Lauf sauber (10.1) und nichts wird gelöscht.
- **Beide Volumes prüfen:** Ziel (nur wenn Ersetzen) und **Quelle** (immer bei Verschieben und F8). Fehlt der Papierkorb auf dem Quellvolume, ist **Verschieben über Volumes verweigert** (sonst wäre es Kopieren); Kopieren bleibt erlaubt.
- Das Ergebnis liegt im Plan je Volume (`PapierkorbFaehigkeit`), im Test per Fähigkeits-Schnittstelle simulierbar.

### 10.7 TOCTOU, `RENAME_EXCL`, Änderungen während der Aktion (Antwort auf 9.7, ergänzt 3.1 Punkt 4)

- **Dateien über Dateideskriptor:** Quelle öffnen mit `O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC` (kein Hängen an FIFOs), `fstat` am **offenen** Deskriptor gegen den Plan (Art, Größe, mtime ns, Inode, Gerät), dann `fcopyfile` auf Deskriptoren (Ziel `O_CREAT | O_EXCL | O_NOFOLLOW`). Symlinks: `readlink` + `symlink` (nicht `copyfile` auf Pfaden). `Pruefsumme.sha256` öffnet heute ohne `O_NOFOLLOW`; für den Commander eine Fassung mit `O_NOFOLLOW`.
- **Nach der Kopie** Quelle erneut `fstat`/`lstat`: Größe, mtime ns, Inode unverändert, sonst **wird die Zwischendatei verworfen**, der Eintrag übersprungen („hat sich während des Kopierens geändert“), die Quelle bleibt. Bei Verschieben unmittelbar vor dem Papierkorb der Quelle **noch einmal**.
- **Elternordner:** Der Plan speichert Identität `(dev, ino)` von Quell- und Zielordner; vor jedem Zug wird sie per `fstatat` gegen den Plan geprüft (nicht neu aufgelöst) und der Zielordner wird beim Wechsel erneut gegen die Schutzliste geprüft (zwischen Plan und Ausführung darf nicht ein Symlink auf `/System` an seine Stelle getreten sein).
- **`RENAME_EXCL`/`COPYFILE_EXCL` ist die Wahrheit, nicht der Plan:** Der Konflikt aus dem Plan ist eine Vorhersage; das Dateisystem entscheidet beim Ausführen. Scheitert ein `EXCL` mit `EEXIST`, wird der Zug übersprungen (nicht ersetzt), im Bericht „Ziel ist inzwischen belegt“.
- **Unterstützung abfragen:** `getattrlist` mit `ATTR_VOL_CAPABILITIES` (`VOL_CAP_INT_RENAME_EXCL`) je Zielvolume im Plan. Nicht unterstützt: **Ersetzen gesperrt**; Kopieren/Verschieben ohne Ersetzen darf mit `lstat` + `rename` arbeiten (Restrisiko: ein Name, der in der Millisekunde dazwischen entsteht, würde überschrieben; wird in 10.14 genannt und im Bericht vermerkt „Volume ohne atomares Anlegen“).
- **Plan-Token** bindet an einen Hash über alle Züge und Konfliktentscheidungen (nicht nur die Anzahl); ändert der Nutzer eine Entscheidung nach der Bestätigung, ist das Token ungültig.
- **Fernzugriff auf geöffnete/geschriebene Dateien:** keine Sperren in Version 1; die Nachher-Prüfung oben fängt es.

### 10.8 Tempo (Antwort auf 9.8)

- Die Zielgröße „unter 2 s bei 100.000 Einträgen“ ist ein **Richtwert**, kein Pass/Fail; verbindlich ist: Oberfläche bleibt bedienbar, Lesen und Sortieren laufen im Hintergrund, der Messwert wird in der Doku festgehalten. Lesen mit **`getattrlistbulk`** (oder `fts`), nicht mit `contentsOfDirectory(includingPropertiesForKeys:)` je Eintrag; Sortieren mit vorberechneten Schlüsseln; `localizedStandardCompare` erst für die Anzeige-Reihenfolge, Zwischenergebnis „unsortiert, Ordner zuerst“ darf früh erscheinen.
- **Entscheidungspunkt (Gate) in Schritt 1:** Die Messung `List`/`LazyVStack` gegen `NSTableView` (`NSViewRepresentable`) mit Tastatursteuerung, 100.000 Zeilen und Markierung findet **vor** den Schritten 2 ff. statt und das Ergebnis steht im Entwurf. Bei Zweifel: `NSTableView` von Anfang an (Tastaturereignisse, Schnellsuche und IME laufen dort ohnehin besser, siehe 10.9).
- Markierungen, Plan und Journal dürfen bei 100.000 Zügen nicht quadratisch werden (daher Anhänge-Journal, 10.1).

**Ergebnis Gate G1 (gemessen 05.12.2026, Debug-Build, 100.000 Dateien in einem Temp-Ordner, Test `CommanderTempoTests`):**

- Lesen mit `getattrlistbulk`: **0,16 s**. Sortieren (vorberechnete Schlüssel, im Hintergrund): Name 2,5 s, Größe 2,2 s, Datum 0,6 s (Debug; Richtwert 2 s, Oberfläche bleibt bedienbar, Release-Wert noch nicht gemessen).
- Markieren: alle 0,15 s, Muster 0,31 s, Bereinigen 0,09 s, Summe 0,07 s.
- `NSTableView`: erstes Anzeigen 5 ms, 2000 Cursorschritte 0,22 s (0,11 ms je Schritt), Sprünge (Home/End/Seite) 3 ms, Markierung neu zeichnen 1 ms, Neuaufbau nach Sortierwechsel 3 ms.
- `LazyVStack` (nur Textzeilen): erste Zeile 0,02 s, Sprung ans Ende nach 30 s nicht erreicht (Abbruch).
- Beim ersten Release-Lauf blockierte das Laden, weil die Schutzliste Home-Unterordner (Desktop, Dokumente, Papierkorb) mit `open()` kanonisierte und das die Datenschutzabfrage (TCC) auslöste. Behoben: unterhalb des Home-Ordners wird nichts geöffnet (`kanonischImHome`).
- **Entscheidung: `NSTableView` (`NSViewRepresentable`) mit eigenen Zeilen.** Die SwiftUI-Liste scheitert beim Sprung ans Ende bei 100.000 Zeilen. Tastatur, Schnellsuche und Typ-Auswahl laufen in `NSTableView` ohnehin besser (10.9).

### 10.9 Tasten, IME, Sicherheit der Eingabe (Antwort auf 9.9)

- **Schnellsuche und Texteingabe** über ein Ansichtselement, das `NSTextInputClient` bzw. `interpretKeyEvents` unterstützt (NSTableView-Unterklasse oder kleines Eingabefeld, das beim ersten Zeichen erscheint). Damit funktionieren **Tottasten** (´ + e) und **IME** (Japanisch, Chinesisch) ohne Sonderbehandlung. Befehlszeichen `+`, `-`, `*` (ASCII `-`, nicht U+2212) sind **Tastaturlayout-abhängig** (Deutsch: `*` = ⇧+`+`) und gelten nur, wenn **keine Schnellsuche läuft**; während der Schnellsuche sind Leertaste, `+`, `-`, `*` und Rück **Zeichen der Suche** („Mein Foto“). Die Schnellsuche endet nach 1,5 s Pause oder mit Esc/Pfeiltaste.
- **Bestätigungsdialoge** ignorieren Enter/Leertaste in den ersten **400 ms** nach dem Erscheinen und alle **Tastenwiederholungen** (`NSEvent.isRepeat`), damit Type-ahead („F8, Enter“) oder festgehaltene Tasten nie sofort bestätigen. Der Dialog zeigt die Namen der Einträge (scrollbar, nicht nur „und 4 weitere“).
- **`⌘Z`/`F10` nur für Aktionen dieser Sitzung** (seit Start der App, E5) und nur die letzte; ältere nur über den Verlauf-Knopf (kein Rückgängig-Überraschungseffekt am nächsten Tag). In Textfeldern (Pfad, Umbenennen) gilt `⌘Z` als Text-Rückgängig.
- **Systemkürzel:** `⌃1…⌃4` (Spaces) ersetzt durch **`⌥⌘1…⌥⌘4`**; `⌥F1/⌥F2` können mit Anzeigen-Tasten kollidieren, die Menübefehle (`Commander ▸ Ort links/rechts…`) sind der Weg, die Kürzel werden beim Bau gegen System und Menüleiste geprüft (Test in Schritt 8). `⌘↑` steht nur einmal (Ordner nach oben); Rück (Löschtaste) geht nur nach oben, wenn keine Schnellsuche läuft.
- Buchstaben lösen nie Aktionen aus; das bleibt.
- **Manueller Test (Pflicht vor Freigabe, nicht automatisierbar):** deutsche Tastatur (Tottaste, `*`, `+`), Japanisch Hiragana, Chinesisch Pinyin: Schnellsuche, Leertaste markiert, Enter bestätigt nicht sofort.

### 10.10 Rückgängig (Antwort auf 9.10 und M12)

> **Nach Opus-Prüfung geändert (10.15 O6):** Rückgängig läuft streng rückwärts in Journal-Reihenfolge und schreibt seine Zeilen in das Journal der Aktion.

- **Kopie zurücknehmen** (Antwort auf 9.10): **Papierkorb, aber nur wenn unverändert**: Prüfung gegen den **Stat der entstandenen Kopie** laut `fertig`-Zeile (nicht den der Quelle), Inode inklusive; geändert, umbenannt oder weg → Eintrag bleibt „nicht zurückgenommen“ mit Grund, nichts wird angefasst. Nicht nur ein Hinweis. Eine **kopierte Ordnerstruktur** wird **je Eintrag** zurückgenommen (jede verzeichnete Datei, danach die leeren Ordner), **nie** der Ordner als Ganzes, sobald etwas Unverzeichnetes darin liegt.
- **ersetzt zurücknehmen:** (1) alte Datei aus dem Papierkorb als Zwischendatei neben das Ziel zurückholen (gleiches Volume, `rename`), (2) neue Datei in den Papierkorb, (3) Zwischendatei auf den Zielnamen (`RENAME_EXCL`). Jeder Schritt mit `absicht`; zwischen 2 und 3 liegt kein Datenverlust (alte als Zwischendatei, neue im Papierkorb), nur ein sichtbares Loch, das der Wiederanlauf erkennt.
- **verschobenÜberVolume zurücknehmen:** **eine** Variante, die einfachere: (1) Quelle aus dem Papierkorb an den alten Ort zurück (nur wenn dort frei; `rename` auf dem Quellvolume, Kontrolle per Inode), (2) **erst danach** die Kopie am Ziel in den Papierkorb (nur unverändert). Schlägt (1) fehl, bleibt die Kopie am Ziel unberührt.
- **Verschieben (gleich) zurücknehmen:** zurückverschieben mit `RENAME_EXCL`, nur wenn der alte Platz frei und die Datei unverändert ist.
- **Nicht mehr zurückholbar** (Papierkorb geleert oder Datei dort verschoben): Eintrag bleibt stehen, Hinweis; der Papierkorbort wird zusätzlich über Inode gesucht (10.1), bevor er „nicht mehr zurückholbar“ heißt.
- **`trashItem` verspricht kein Finder-„Zurücklegen“.** In 4.2 und der Anleitung nicht zusagen; das Journal ist der Rückweg.

### 10.11 Weitere Lücken und ihre Behebung

**Markieren (H4):**
- Der Markierungsschlüssel ist der **exakte Dateiname als Rohbytes** (nicht `namensSchluessel`). Aktionen wirken **nur auf sichtbare markierte Einträge**; Umschalten von Versteckten, Filtern oder Muster entfernt unsichtbar gewordene Markierungen (und die Infozeile zählt nur Sichtbares). Änderte sich der Inode einer Zeile seit der Markierung (Datei ersetzt), fällt die Markierung weg.
- **Aktionen arbeiten auf dem Plan, der Plan auf einer frischen Aufzählung des Ordners**, nicht auf dem angezeigten Zustand; die Zeilen werden gegen Inode/Gerät der Anzeige geprüft, Abweichung = Eintrag übersprungen („Liste war veraltet“).

**Namen, Groß-/Kleinschreibung, Unicode (M7, M8):**
- Neue volume-bewusste Funktion `Commander.namensSchluessel(_:, caseSensitive:, normalisierend:)` (Bestand `Zusammenfuehren.namensSchluessel` bleibt für „Zusammenführen“ unverändert). Maßgeblich sind die Eigenschaften des **Zielvolumes** (`volumeSupportsCaseSensitiveNames`; Normalisierung aus dem Dateisystemtyp, **keine Probe**: Nach Opus-Prüfung geändert, 10.15 O5). Der Schlüssel dient der Vorschau; entscheidend bleibt `EXCL`.
- **Nur Groß/Klein ändern** (`a` → `A`, gleiches Inode): ein einzelnes `rename(2)` (APFS/HFS+ ändern die Schreibweise direkt), **kein** Zwischenname; `renamex_np(EXCL)` würde hier mit `EEXIST` scheitern und darf dafür nicht benutzt werden. Dasselbe für Normalisierungsänderungen.
- Namen aus der Quelle werden **bytegenau** verwendet (kein Neubau über `String`); `freierName` prüft gegen belegte Schlüssel **und** gegen andere Züge desselben Plans.
- Tests: NFD-Quelle auf NFC-Ziel (APFS), `é` und `é` als zwei Quellen im selben Lauf, `ß`, `a`/`A` auf case-sensitivem Disk-Image (optionaler Test).

**Symlinks (ergänzt 3.4):**
- Symlink-Ordner mit Enter: Das Panel zeigt danach den **aufgelösten Pfad** (nicht den Link-Pfad), damit Anzeige und Wirkung übereinstimmen. Relative Links, die beim Kopieren in einen anderen Ordner ins Leere zeigen, werden **unverändert kopiert** (kein Umschreiben), die Vorschau zählt „n Links, davon m ins Leere“. Beim Verschieben in einen anderen Ordner können absolute Links auf die Quelle zeigen; nur Hinweis. `trashItem` auf einen Symlink legt den **Link** weg: eigener Test, weil `FileManager` je nach Pfadform das Ziel meinen könnte (Pfad nicht auflösen).

**Mountpunkte (H6):** Beim Aufzählen werden Verzeichnisse mit **abweichendem `st_dev`** oder Mount-Flag **nicht betreten** (wie `rsync -x`), als „anderes Volume, übersprungen“ gelistet; ein Baum mit Mountpunkt verhindert nach 10.3 den Papierkorb der Quelle. Der Papierkorb eines Ordners mit eingebundenem Volume wird zusätzlich **verweigert** („Ordner enthält ein eingebundenes Laufwerk“).

**Pakete (ergänzt 3.4):** Ziel im Inneren eines Pakets, Umbenennen/Anlegen dort, F8 dort: gesperrt (Test). Pakete in Ordnern, die kopiert/verschoben werden, gehen als Teil des Baums mit (kein Eingriff in ihr Inneres).

**Rechte (ergänzt 3.8):** `access(W_OK)` im Plan für das Ziel; echte Fehler (`EACCES`, `EPERM`, `EROFS`) pro Zug, nicht pro Lauf; Besitzer fremder Benutzer wird nicht verändert (kein root). Ein Ordner, in dem der Nutzer nicht schreiben darf, lässt auch den Papierkorb seiner Einträge scheitern: Zug übersprungen, keine Rechteausweitung. `SF_RESTRICTED`/SIP-Dateien: Kopieren der Daten ja, Attribute nicht (zählt „Attribute nicht gesetzt“).

**iCloud-Dateien ohne Inhalt (`SF_DATALESS`, M11):** Die Vorschau zählt „n Dateien liegen nur in iCloud (≈ x GB), Kopieren lädt sie herunter“ und braucht dafür die Zeile in der Bestätigung. Standard ohne Entscheidung: Warnung, Herunterladen nach Bestätigung erlaubt (E4).

**Platz (M10):** Die Prüfung nimmt `volumeAvailableCapacity` (konservativ, ohne löschbaren Platz); Reserve = max(1 %, 100 MB); bei Ersetzen und Verschieben über Volumes wird der Platz für die **neue** Datei gerechnet, weil der Papierkorb keinen Platz freigibt; `ENOSPC` beendet den Lauf (kein Weitermachen mit kleineren Dateien), die Zwischendatei wird sofort verworfen, das Journal bekommt den Grund.

**Lauf, Beenden, Sperre (M9):**
- `ProcessInfo.beginActivity(options: .userInitiated)` (kein App Nap, kein Idle-Schlaf) während eines Laufs. **⌘Q und Fensterschließen:** `applicationShouldTerminate` fragt „Läuft noch (n von m): abbrechen und beenden?“ und bricht sauber ab (nie einfach beenden).
- **App-weite Aktionssperre** (`flock` auf eine Datei im Datenordner) für alle verändernden Läufe, auch zwischen Bausteinen („Spiegeln“, „Zusammenführen“, „Duplikate“): zweiter Start meldet „Es läuft schon eine Aktion“. (Falls es eine solche Sperre in der App schon gibt: wiederverwenden.)
- Laufwerk verschwindet / Ruhezustand: Fehler beim Lesen/Schreiben stoppt den Lauf (3.5), das Journal sagt, wo.

**Drag (H9):** Die Ziehquelle erlaubt **nur `.copy`** (`draggingSession(_:sourceOperationMaskFor:)`), damit Finder & Co. nie selbst verschieben; Drops von außen werden nur als Kopieren angenommen. Verschieben per Drag nur zwischen den zwei Panels (⌘), mit Dialog.

**Weitere:** Ziel muss existieren (kein stilles Anlegen eines nicht vorhandenen Zielpfads; Fehler mit Angebot „Ordner anlegen“, getrennter Schritt). „Alle ersetzen, wenn Quelle neuer“ vergleicht mtime in ns und zeigt „neuer, aber kleiner“ gesondert. Das Wort „gleich“ in der Konfliktliste heißt ohne Prüfsumme „wahrscheinlich gleich“. Plan-Fehler „Ziel in Quelle“ wird über die **Identitätskette** der Elternordner (dev/ino bis zur Wurzel) bestimmt, nicht über Pfadpräfixe (Symlinks, Firmlinks, Groß/Klein). `DateiStat` wird um `mode`, `flags`, Mountmarke erweitert (nur neue Felder mit Standardwerten).

### 10.12 Bauplan (ersetzt die Tabelle in Abschnitt 6, Reihenfolge und Inhalt)

| Schritt | Inhalt | Risiko |
|---|---|---|
| **0** | Gerüst (`Baustein.commander`, leere Ansicht, Schlüssel-Rahmen, Platzhalter `.vergleichen` entfernen) | niedrig |
| **1** | **Lesen und Navigieren** (`CommanderVerzeichnis` mit `getattrlistbulk`, Ansicht/Sortierung, Pfadzeile, Historie, Ortsauswahl, Tab, Zugriffs-Karte) **plus `CommanderSchutz` (nur Klassifizieren, reine Logik) und Volume-Fähigkeiten lesen** (Papierkorb, `RENAME_EXCL`, Case/Normalisierung, Mountpunkt; Nach Opus-Prüfung geändert, 10.15: dazu `PERSISTENTOBJECTIDS` und Volume-UUID, Normalisierung nur aus dem Dateisystemtyp, ohne Probedatei). **Gate G1:** Tempo/Listentyp/Tastatureingabe-Messung (10.8, 10.9). Keine Schreib-API im Code. | niedrig–mittel (Schutz: hoch, daher vollständig getestet) |
| **2** | **Markieren** (Rohbytes-Schlüssel, nur Sichtbares, Muster, Infozeile) | niedrig |
| **S** | **Plan, Journal, Wiederanlauf, Dateisystem-Schnittstelle** (austauschbar, mit **Fehlerinjektion an jedem Teilschritt**), **Papierkorb- und Rückhol-Primitive** (`trashItem` mit `resultingItemURL`, Inode-Suche im Papierkorb, Volume ohne Papierkorb), **Rückgängig-Motor für alle Eintragsarten** (noch ohne Oberfläche). Reine Logik und Testwerkzeuge; keine Taste löst etwas aus. Nach Opus-Prüfung geändert (10.15): dazu Sync-Primitive (`fsync`/`F_FULLFSYNC` über die Schnittstelle), Volume-UUID im Journal, app-weite Aktionssperre und `beginActivity` als Primitive. | **hoch** |
| **3** | **Kopieren** (F5, Drag), **ohne Ersetzen** (nur Überspringen/Beide behalten), Fortschritt, Abbruch, Rückgängig-Kopie; Nach Opus-Prüfung geändert (10.15 O7): Aktionssperre in alle verändernden Läufe einbauen, auch in Spiegeln, Zusammenführen, Duplikate | **hoch** |
| **4** | **Verschieben** (F6, ⌘-Drag): gleiches Volume, anderes Volume nach 10.3, Rückgängig | **hoch** |
| **5** | **F8 (Papierkorb)**, Verlauf-Blatt, **Wiederanlauf-Oberfläche** („Unterbrochene Aktion“), Papierkorbansicht gesperrt | **hoch** |
| **5b** | **Ersetzen freischalten** (Schalter) mit allen Tests aus 10.2/10.10; erst nach grünem Wiederanlauf-Test | **hoch** |
| **6** | Umbenennen (F2) und Ordner anlegen (F7) mit Journal | mittel |
| **7** | Vergleichen (F9) | mittel |
| **8** | Ansehen/Öffnen, Info, Ordnergröße, F-Leiste, Kontextmenü, Tastenprüfung (10.9), Anleitung, fünf Sprachen, Bilder | niedrig–mittel |

**Reihenfolgeregeln:** (a) Vor Schritt S gibt es **keinen** schreibenden Aufruf auf Nutzerdateien im Code (Schritt-1-Diff wird darauf geprüft). (b) S kommt vor 3, weil Schutz, Plan, Journal, Papierkorb und Rückgängig in jeder Schreibaktion gebraucht werden. (c) Ersetzen ist Schritt 5b, nicht 3, weil es Papierkorb, Journal-Wiederanlauf und Rückgängig voraussetzt. (d) Rückgängig-Motor entsteht in S, die Oberfläche je Schritt. (e) **Prüfplan angepasst:** Opus prüft den Diff von „1–2“ leicht, den von „S, 3–5b“ schwer (`/code-review high`), den von „6–8“ leicht; Fable (oder Opus `max`) einmal vor der Veröffentlichung. Der Detailentwurf von S ist mit 10.1/10.2/10.5–10.7/10.10 so weit festgelegt, dass Sonnet ihn ohne weiteren Opus-Entwurfsdurchgang bauen kann; Opus prüft ihn erst im Diff.

### 10.13 Muss-Tests vor Freigabe je Bauschritt (verbindlich)

Ein Schritt gilt erst als fertig, wenn seine Muss-Tests existieren und grün sind. Alle Tests auf temporären Ordnern; nach `chflags uchg` immer im Aufräumen `nouchg`.

- **Schritt 0:** `SprachenTests` (alle fünf Sprachen vollständig, `nav.commander`); Start ohne Absturz; kein toter Verweis auf den entfernten Platzhalter.
- **Schritt 1:** Lesen: Symlink, Paket, versteckt, unlesbar (`EACCES`), Datei mit NFD-Name, Mountpunkt erkannt (über die Fähigkeits-Schnittstelle); Sortierung (Umlaute, Zahlen, Groß/Klein); Tempo 100.000 Einträge mit Messwert (Gate G1); Historie. **`CommanderSchutz`: jede Stufe mit Beispielpfad, alle Umwege aus 10.5, Quelle-Link ≠ Ziel-Link, Volume-Wurzel und `~/Documents` als erlaubtes Ziel, Paketinneres gesperrt, Papierkorb nur lesen.** Prüfung, dass kein Schreibaufruf im Diff steht.
- **Schritt 2:** Muster (`*`, `?`, Groß/Klein); `..` nie markierbar; Markierung mit Rohbytes (`a`/`A` getrennt, NFC/NFD getrennt); **Versteckte aus → unsichtbare Markierung entfällt und wirkt nicht**; Markierung bleibt beim Neusortieren/Aktualisieren, fällt bei geändertem Inode weg.
- **Schritt S:** Plan: Konfliktarten (Unicode, Groß/Klein nach Volumeeigenschaft, Datei/Ordner, gleiche Datei, Ziel-in-Quelle über Symlink/Firmlink, mehrere Quellen gleiches Ziel), Mountpunkt ausgeschlossen, Platzprüfung (inkl. Journal-Volume), Token bindet an Plan-Hash, Anzahl falsch = kein Token. Journal: Rundlauf, Anhängen, `F_FULLFSYNC` wird aufgerufen (Schnittstelle), **Journal-Schreibfehler → kein verändernder Schritt**. **Kill-Punkt-Test:** Für jeden Ablauf (Kopieren, Ersetzen, Verschieben gleich/über Volume, Papierkorb, Umbenennen, jeder Rückgängig-Typ) bricht die Fehlerinjektion nacheinander **vor und nach jedem Teilschritt** ab; danach muss die Invariante gelten: *der Inhalt jeder beteiligten Datei existiert mindestens einmal an Quelle, Ziel, Papierkorb oder als Zwischendatei*, und der Wiederanlauf ordnet den Zustand richtig ein. Papierkorb-Primitive: `resultingItemURL` gesetzt, Fehler löscht nichts, Symlink wird selbst weggelegt, Inode-Suche im Papierkorb. Zwischendatei-`unlink`: fremde Datei mit ähnlichem Namen bleibt, Inode-Wechsel verhindert `unlink`. Rückholen überschreibt nie. **Nach Opus-Prüfung ergänzt (10.15):** Journal mit anderem `st_dev` als heute, aber gleicher Volume-UUID → richtig eingeordnet; Volume nicht eingebunden → „nicht angeschlossen“, nichts geschieht; Volume ohne dauerhafte IDs (Fähigkeits-Schnittstelle) → Ersetzen gesperrt, Papierkorbsuche nur eindeutige Treffer; Sync-Reihenfolge: vor jedem Papierkorb einer Quelle (Verschieben) und vor Schritt 3 von Ersetzen ist `F_FULLFSYNC` auf dem Zielvolume aufgerufen; Rückgängig rückwärts in Journal-Reihenfolge, ein gescheiterter Eintrag sperrt abhängige, `zurueckFertig` verhindert doppeltes Zurücknehmen; Token einmalig; zweiter verändernder Lauf bei gehaltener Sperre wird abgewiesen, Sperre nach Absturz (Prozessende) frei.
- **Schritt 3:** Datei/Ordner/rekursiv; Konflikte Überspringen/Beide behalten; **Quelle ändert sich während der Kopie** (Hook im Kopierrückruf) → Eintrag verworfen, Zwischendatei weg; **`uchg`-Quelle** (Kopie gelingt, Rename gelingt, Flag erst danach); Ordner `0555`; Zusammenführen lässt Attribute des Zielordners unberührt; Hardlinks; Symlink wird nicht verfolgt (auch Symlink auf Ordner im Baum); Mountpunkt im Baum nicht betreten; Metadaten (xattr, Zeiten) übernommen; `ENOSPC` (injiziert) stoppt den Lauf; Abbruch mitten in großer Datei; Quelle bleibt bei Fehler/Abbruch; Rückgängig-Kopie: unverändert → Papierkorb, geändert/umbenannt → bleibt; Ordner-Rückgängig je Eintrag; `⌘Q`-Rückfrage (manuell). **Nach Opus-Prüfung ergänzt (10.15):** Zwischendatei entsteht mit `0600`, Rechte der Quelle erst nach dem `rename`; Quelle mit ACL `everyone deny delete` → Kopie gelingt, `rename` gelingt, ACL erst danach; Drag-Quelle nur `.copy`, Drop von außen nur Kopieren; Spiegeln/Zusammenführen/Duplikate verweigern den Start, während ein Commander-Lauf die Sperre hält (und umgekehrt).
- **Schritt 4:** gleiches Volume: `EEXIST` bei belegtem Ziel, kein Überschreiben; `EXDEV` → Weg „anderes Volume“, nie `moveItem`; anderes Volume: Fehler **in jedem** Teilschritt → Quelle bleibt; Quelle ändert sich **zwischen Kopie und Papierkorb** → Quelle bleibt; **Ordner mit einem übersprungenen ungleichen Eintrag → Quelle bleibt vollständig, nichts im Papierkorb**; Ordner vollständig → als Ganzes in den Papierkorb; identisch am Ziel → Quelle bleibt; Prüfsumme immer an; Quellvolume ohne Papierkorb → Verschieben verweigert, Kopieren geht; Rückgängig: **Quelle zuerst zurück, dann Kopie weg** (bei Fehler in (1) bleibt Kopie); optionaler Disk-Image-Test. **Nach Opus-Prüfung ergänzt (10.15):** `F_FULLFSYNC` auf dem Zielvolume vor Phase C (Reihenfolge über die Schnittstelle geprüft); Ordner mit einer am Ziel identischen Datei → Quelle als Ganzes in den Papierkorb, einzelne identische Datei → Quelle bleibt (E1); Attribut, das das Zielvolume nicht kennt (`ENOTSUP`) → Phase C läuft, Hinweis in der Bestätigung; anderer Attributfehler → Quelle bleibt; Zusammenführen gleiches Volume rückgängig: leerer Quellordner kommt zuerst zurück, dann die Dateien.
- **Schritt 5:** `trashItem`-Ausfall löscht nichts; Papierkorbort im Journal; Rückholen; Volume ohne Papierkorb (Fähigkeits-Schnittstelle) verweigert; Ordner nur als Ganzes, Zählung der Inhalte; F8 im Papierkorb gesperrt; Verlauf/Aufbewahrung (50/30 Tage); **Wiederanlauf-Oberfläche: unterbrochener Lauf mit Zwischendatei und halbem Ersetzen wird erkannt, bietet nur Papierkorb/Zurückholen an, tut nichts automatisch**.
- **Schritt 5b:** Ersetzen: Zwischenzustand „Ziel fehlt, alt im Papierkorb, neu als Zwischendatei“ → beide Wiederanlauf-Wege (Fertigstellen, Alte zurückholen) funktionieren und überschreiben nie; Abbruch wirkt nicht zwischen Schritt 3 und 4; Ersetzen gesperrt bei Volume ohne Papierkorb und ohne `RENAME_EXCL`; „Alle ersetzen“ verlangt zweite Bestätigung; Rückgängig „ersetzt“ in der Reihenfolge aus 10.10; Datei gegen Ordner nie ersetzbar; dieselbe Datei nie ersetzbar. **Nach Opus-Prüfung ergänzt (10.15):** Ersetzen gesperrt auf Volume ohne dauerhafte IDs; `F_FULLFSYNC` vor Schritt 3; Rückgängig „ersetzt“ bei Ersetzen innerhalb eines Verschiebens über Volumes in Journal-Rückwärtsfolge.
- **Schritt 6:** Ungültige Namen (`/`, `:`, leer, `.`, `..`, > 255 Bytes), existierender Name → Fehler; Nur-Groß/Klein ein einzelnes `rename(2)`; NFD/NFC; Paket/Stufe A/B gesperrt; Rückgängig; Journal.
- **Schritt 7:** neu/geändert/nur drüben/gleich; Zeittoleranz 2 s; Prüfsumme bei gleicher Größe; Symlink/Paket; Vergleich ändert nichts am Dateisystem.
- **Schritt 8:** Öffnen-Rückfrage bei Programm/Skript; Ordnergröße mit Abbruch; **Enter-Wiederholung/Type-ahead bestätigt nie sofort**; `⌘Z` nur Sitzung; Drag-Quelle nur `.copy`; Schnellsuche mit Leerzeichen, `+`, `-`; Layout im Mindestmaß in allen Sprachen; **manuelle Tastenprüfung nach 10.9 (deutsch, Hiragana, Pinyin)**; Kürzel gegen Systemkürzel geprüft.

### 10.15 Nach Opus-Prüfung geändert (zweite, unabhängige Prüfung, 05.12.2026) — verbindlich

Die erste Prüfung (10.0–10.14) lief versehentlich nicht auf Opus. Diese zweite Prüfung auf Opus hat 10.0–10.14 bestätigt und folgende Fehler gefunden. **10.15 gilt vor 10.1–10.14, wo sie sich widersprechen.**

**Hoch:**

| Nr. | Befund | Behebung |
|---|---|---|
| O1 | **Prüfsumme prüft den Cache, nicht die Platte.** Beim Verschieben über Volumes wird die Kopie nach dem Schreiben geprüft und dann die Quelle in den Papierkorb gelegt. Die Prüfsumme liest aber aus dem Seitencache; die Daten können noch nicht auf dem Zielmedium liegen. Zieht Lutz danach den USB-Stick ohne Auswerfen ab oder fällt der Strom aus, ist die Kopie kaputt, die Quelle im Papierkorb – und wird mit dem nächsten Leeren endgültig weg, obwohl der Bericht „verschoben und geprüft“ sagte. Dasselbe gilt für Ersetzen beim Verschieben. | **Dauerhaftigkeit vor jedem Schritt, der die letzte andere Fassung unerreichbar macht:** jede Zieldatei nach dem Kopieren `fsync`, der Zielordner nach dem `rename` `fsync`, und **vor Phase C** (Quelle in den Papierkorb, 10.3) sowie **vor Schritt 3 von Ersetzen** (10.2) einmal `fcntl(F_FULLFSYNC)` auf einen Deskriptor des Zielvolumes (z. B. den Zielordner). Bei Ordnern genügt ein `F_FULLFSYNC` je oberstem Eintrag vor Phase C, nicht je Datei (Tempo). Die Prüfsumme belegt die Richtigkeit der Kopie, der Sync ihre Dauerhaftigkeit; der Bericht sagt nicht „auf Platte geprüft“. Die Reihenfolge „sync → Papierkorb“ wird über die Dateisystem-Schnittstelle getestet (10.13, Schritt S und 4). |
| O2 | **Gerätenummer `st_dev` ist kein dauerhafter Schlüssel.** 10.1, 10.2 und 10.10 erkennen Dateien im Journal über „Inode und Gerät“. `st_dev` wird beim Einbinden vergeben: nach einem Neustart (typisch nach Absturz oder Stromausfall!) oder nach Ab- und Wiederanstecken eines Laufwerks kann sie anders sein, und eine frei gewordene Nummer kann ein **anderes** Volume bekommen. Folge: Der Wiederanlauf ordnet nach einem Neustart alles als „unklar“ ein, Rückgängig von Aktionen auf USB-Laufwerken geht nach dem Wiederanstecken nie mehr, und im ungünstigen Fall passt ein Inode auf einem fremden Volume. | Das Journal speichert je Pfad die **Volume-UUID** (`URLResourceKey.volumeUUIDStringKey`; fehlt sie, den Einhängepunkt plus Volume-Name und Erstelldatum `volumeCreationDateKey`) **zusätzlich** zu `st_dev`. Beim Prüfen gilt: erst Volume über UUID finden, dann dessen aktuelles `st_dev` verwenden. Ist das Volume nicht eingebunden: „Laufwerk nicht angeschlossen“, nichts tun. Volume ohne UUID und mit anderem `st_dev` als im Journal: „unklar“, kein Raten. `st_dev` allein dient nur noch innerhalb eines Laufs. |

**Mittel:**

| Nr. | Befund | Behebung |
|---|---|---|
| O3 | **Inode ist nicht auf jedem Dateisystem dauerhaft.** Auf FAT/exFAT (`msdos`, `exfat`), SMB und NFS erzeugt der Treiber oder Server Inode-Nummern; sie können sich beim Umbenennen oder Verschieben (also auch beim Weg in den Papierkorb) ändern oder nach dem Wiederanstecken anders sein. 10.2 Schritt 3 („Prüfung per Inode“) würde dort scheitern oder schlimmstenfalls eine fremde Datei als „dieselbe“ ansehen. | Im Plan je Volume `VOL_CAP_FMT_PERSISTENTOBJECTIDS` lesen (`getattrlist`, wie `RENAME_EXCL` in 10.7). **Ohne dauerhafte IDs:** Ersetzen gesperrt (wie ohne Papierkorb, 10.2); Identität = Art + Größe + mtime ns + Name; die Papierkorbsuche (10.1) nimmt `resultingItemURL` und sonst nur einen **eindeutigen** Treffer nach Name/Größe/mtime im Papierkorb dieses Volumes, bei mehreren Treffern „nicht eindeutig“, nichts tun. Kopieren, Verschieben und F8 bleiben erlaubt. |
| O4 | **ACL der Quelle auf der Zwischendatei** (Gegenstück zu H7). 10.4 setzt `COPYFILE_ACL` schon beim Anlegen. Eine ACL mit „deny delete“ (z. B. `everyone deny delete`, wie auf `~/Documents` selbst oder in kopierten Ordnern) verhindert dann das `rename` auf den Zielnamen und das Entfernen der Zwischendatei; Reste bleiben liegen. Außerdem entsteht die Zwischendatei mit den Standardrechten (umask, oft `0644`): eine private Datei (`0600`) ist während des Kopierens und nach einem Absturz dauerhaft für andere Benutzer lesbar (z. B. unter `/Users/Shared`, auf USB-Laufwerken). | Zwischendatei mit Rechten **`0600`** anlegen (`open(…, O_CREAT|O_EXCL|O_NOFOLLOW, 0600)`). Beim Anlegen nur **Daten und erweiterte Attribute** (`COPYFILE_DATA | COPYFILE_XATTR`); **ACL zusammen mit `COPYFILE_STAT` erst nach dem `rename`** (10.4 gilt sinngemäß für ACL wie für Flags). Ordner: ACL wie Rechte/Flags/Zeiten erst nach dem Inhalt, von innen nach außen (Kinder vor Eltern). Ein Absturz zwischen `rename` und Attributen hinterlässt eine vollständige Datei mit `0600` ohne Attribute; der Wiederanlauf meldet „Attribute fehlen“ und bietet an, sie nachzuziehen. |
| O5 | **„Normalisierung per Probe“ (10.11) schreibt Testdateien** auf Nutzer-Volumes und steht laut 10.12 in Schritt 1, wo es **keinen** schreibenden Aufruf geben darf (Regel a). Widerspruch im Bauplan. | **Keine Probe.** Normalisierung aus dem Dateisystemtyp (`statfs.f_fstypename`): `apfs` = normalisierungsunempfindlich und -erhaltend, `hfs` = speichert NFD, alle anderen = unbekannt und werden **konservativ** behandelt (Schlüssel normalisiert **und** kleingeschrieben, wie `Zusammenfuehren.namensSchluessel`). Groß-/Kleinschreibung aus `VOL_CAP_FMT_CASE_SENSITIVE`. Entscheidend bleibt `EXCL` (10.7). |
| O6 | **Rückgängig-Reihenfolge innerhalb einer Aktion ist nicht festgelegt.** 10.10 regelt jede Eintragsart einzeln. Bei Ordnern hängen Einträge voneinander ab: Beim Zusammenführen auf demselben Volume wurde der leere Quellordner zuletzt in den Papierkorb gelegt; nimmt Rückgängig zuerst die Dateien zurück, fehlt ihr Zielordner. Angelegte Zielordner dürfen erst nach ihren Dateien weg. Außerdem: Rückgängig einer reinen Groß-/Kleinschreibungs-Umbenennung mit `RENAME_EXCL` scheitert immer (`EEXIST`, siehe 10.11). Und es steht nirgends, wo Rückgängig selbst sein Journal schreibt und wie ein erledigter Eintrag markiert wird. | (1) Rückgängig arbeitet **streng rückwärts in Journal-Reihenfolge**; ein gescheiterter Eintrag sperrt die von ihm abhängigen (Einträge in diesem Ordner und dessen Eltern), sie bleiben „nicht zurückgenommen“ mit Grund. (2) Rückgängig einer Umbenennung nur in der Schreibweise oder Normalisierung nach derselben Regel wie die Umbenennung selbst (einfaches `rename(2)` nur bei gleichem Objekt). (3) Rückgängig hängt seine Zeilen (`zurueckAbsicht`, `zurueckFertig`, Write-ahead wie 10.1) an **das Journal der Aktion** an; ein Eintrag mit `zurueckFertig` wird nie ein zweites Mal zurückgenommen; der Wiederanlauf liest diese Zeilen mit. |
| O7 | **Lücken im Bauplan:** Die app-weite Aktionssperre (`flock`) und `beginActivity` (10.11, M9) sind keinem Schritt und keinem Muss-Test zugeordnet; die Sperre berührt auch die bestehenden Bausteine Spiegeln, Zusammenführen und Duplikate. Die Drag-Quelle „nur `.copy`“ (H9) wird erst in Schritt 8 getestet, gebaut wird Drag aber in Schritt 3. | Sperre und `beginActivity` gehören zu **Schritt S** (Primitive) und werden in **Schritt 3** in alle verändernden Läufe eingebaut, auch in die bestehenden Bausteine; Muss-Tests in 10.13 ergänzt. Der Test „Drag-Quelle nur `.copy`, Drop von außen nur Kopieren“ gehört zu **Schritt 3**. |
| O8 | **E1 widerspricht sich bei Ordnern, Attributfehler sind offen.** 10.3 lässt bei einer einzelnen, am Ziel schon identischen Datei die Quelle stehen (E1), zählt aber in Phase C einen identischen Eintrag **innerhalb eines Ordners** als erledigt, sodass der ganze Quellordner samt dieser Datei in den Papierkorb geht. Ob „Attribute nicht gesetzt“ (10.4) Phase C verhindert, steht nirgends. | E1 gilt für **oberste** markierte Einträge; **innerhalb** eines Ordners zählt „am Ziel vorhanden und per Prüfsumme gleich“ als erledigt (sonst ließe sich ein Ordner nie in ein teilweise vorhandenes Ziel verschieben; die Quelle liegt danach als Ganzes im Papierkorb, nichts geht verloren). Attribute: Kann das **Zieldateisystem** ein Attribut gar nicht speichern (`ENOTSUP`, z. B. ACL oder Flags auf exFAT), verhindert das Phase C nicht, steht aber vorher in der Bestätigung („ACLs/Flags gehen auf diesem Laufwerk verloren“). Jeder andere Attributfehler zählt als „nicht verschoben“, die Quelle bleibt. |

**Niedrig (Klarstellungen, beim Bau beachten):**
- `fcopyfile` kann nicht klonen: auf gleichem APFS-Volume `fclonefileat(quellFD, zielOrdnerFD, name, CLONE_NOFOLLOW)` (scheitert selbst bei belegtem Namen), sonst `fcopyfile` wie in 10.7.
- Alle Schritte auf Nutzerdateien **relativ zu geöffneten Ordner-Deskriptoren** (`openat`, `renameatx_np(…, RENAME_EXCL)`, `unlinkat`, `fstatat`), damit die Identitätsprüfung der Elternordner (10.7) nicht durch erneutes Auflösen des Pfads unterlaufen wird. `trashItem` ist pfadbasiert; davor wird die Identität des Eintrags noch einmal geprüft.
- Journal: nach dem Anlegen einer Journaldatei auch den Journalordner `F_FULLFSYNC` (sonst kann der Verzeichniseintrag der neuen Datei fehlen).
- Das Plan-Token ist **einmalig**: nach Beginn der Ausführung verbraucht, ein zweites Ausführen mit demselben Token schlägt fehl.
- Papierkorb-Erkennung im Plan mit `create: false` (Plan schreibt nichts). Ein Volume mit passendem Typ, beschreibbar, lokal, aber noch ohne `.Trashes` (frischer USB-Stick) gilt als „Papierkorb anlegbar“; angelegt wird er erst von `trashItem` bei der Ausführung nach der Bestätigung.

### 10.14 Restrisiken (bewusst hingenommen)

- Ein Name, der auf einem Volume **ohne** `RENAME_EXCL` in der Millisekunde zwischen Prüfung und `rename` entsteht, kann überschrieben werden (nur Kopieren/Verschieben ohne Ersetzen; Ersetzen dort gesperrt).
- Nicht verzeichnete **neue Kopien** nach einem Absturz (Datei angelegt, Journal-Zeile noch nicht geschrieben): bleibt als Zwischendatei oder Kopie ohne Rückgängig, nie Datenverlust.
- `trashItem` auf Netzlaufwerken kann je nach Server unerwartet scheitern oder nur den Papierkorb des Servers nutzen; dann Verweigern (10.6).
- Sperren auf Dateien gibt es nicht; die Nachher-Prüfung (10.7) fängt Änderungen, aber eine Datei, die zwischen Nachher-Prüfung und Papierkorb der Quelle noch wächst, hat ihren letzten Stand im Papierkorb (Rückholen möglich).
- Tastaturkürzel können mit Nutzer-Einstellungen kollidieren; die Menübefehle bleiben der Ausweg.

---

## 11. Von Lutz zu entscheiden (neu aus der Prüfung)

Keine dieser Fragen blockiert Schritte 0–2. E1 und E2 sollten vor Schritt 4 bzw. 5b feststehen. Bis zur Antwort gilt die jeweils sichere Vorgabe.

- **E1. Verschieben, Datei am Ziel schon vorhanden und per Prüfsumme gleich:** Quelle bleibt stehen („Duplikat, Quelle nicht entfernt“; sicher, aber das Ergebnis ist kein echtes „Verschieben“) oder Quelle in den Papierkorb (aufgeräumt, aber die Quelle verschwindet, obwohl nichts kopiert wurde). *Vorgabe bis zur Antwort:* Quelle bleibt. *Empfehlung:* so lassen.
- **E2. Ersetzen in Version 1:** Beibehalten (nach 10.2, erst als Schritt 5b mit Wiederanlauf-Tests, durch Fable/Opus `max` geprüft) oder aus Version 1 streichen (nur Überspringen/Beide behalten; Ersetzen später)? Ersetzen ist das riskanteste Stück des Bausteins und für Nutzer nicht unverzichtbar. *Vorgabe:* eingebaut, aber ein Schalter, der bis 5b aus bleibt. *Empfehlung:* beibehalten, Entscheidung nach Schritt 5.
- **E3. Eigener Opus-Review nur für Schritt S** (Journal, Wiederanlauf, Plan) vor Schritt 3, zusätzlich zum Review „S, 3–5b“? Kostet eine Runde, fängt Fehler im Fundament früher. *Vorgabe:* nein (Regel „weniger Prüfrunden“). *Empfehlung:* nein, außer Sonnet meldet bei S Abweichungen vom Entwurf.
- **E4. iCloud-Dateien ohne Inhalt** (nur in der Cloud): Beim Kopieren herunterladen nach Bestätigung (Vorgabe) oder solche Einträge grundsätzlich überspringen?
- **E5. `⌘Z`/F10 nur für Aktionen seit dem Start der App** (Vorgabe, 10.9) oder auch für Aktionen früherer Sitzungen? *Empfehlung:* Vorgabe, Verlauf-Blatt für ältere.
- **E6 (Nach Opus-Prüfung neu, 10.15 O3). Ersetzen auf FAT/exFAT-Sticks und Netzlaufwerken:** Dort sind Inode-Nummern nicht dauerhaft, die Sicherung „alte Datei sicher im Papierkorb gefunden“ ist schwächer. *Vorgabe:* Ersetzen dort gesperrt (nur Überspringen/Beide behalten), Kopieren, Verschieben und F8 gehen. *Empfehlung:* so lassen. Vor Schritt 5b entscheiden.

## 12. Ergebnis der Prüfung

- **Bau darf beginnen** mit Schritt 0, 1 und 2 (nur Lesen, ohne Schreibaufruf auf Nutzerdateien; Schutz-Klassifizierung gehört zu Schritt 1). Gate G1 (Tempo/Listentyp/Tasteneingabe) in Schritt 1 entscheidet `List` oder `NSTableView`.
- **Schritt S und folgende:** erst bauen, wenn Sonnet 10.1–10.7, 10.10 und die Muss-Tests aus 10.13 umsetzt; Reihenfolge nach 10.12 (S vor 3, Ersetzen in 5b).
- **Vor jeder Veröffentlichung:** Fable (oder Opus `max`) über den Diff, dazu die manuellen Tastentests aus 10.9.
- **Nach Opus-Prüfung (zweite Prüfung, 05.12.2026):** Schritte 0–2 können sofort beginnen; in Schritt 1 zusätzlich `PERSISTENTOBJECTIDS` und Volume-UUID lesen und **keine** Probedatei für die Normalisierung anlegen (10.15 O5). Schritt S und folgende erst mit 10.15 (O1–O8). Vor Schritt 3 sollte E4 feststehen, vor Schritt 4 E1, vor Schritt 5b E2 und E6; bis dahin gelten die sicheren Vorgaben.
