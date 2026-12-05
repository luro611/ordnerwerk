# Entwurf: Baustein „Commander“ (Zwei-Panel-Dateimanager)

**Stand:** Entwurf vom 05.12.2026, nicht freigegeben. Nur Text, kein Code.
**Risiko:** HOCH (kopiert, verschiebt, benennt um und löscht Nutzerdaten).
**Ablauf (Modellregel von Lutz):** Opus prüft diesen Entwurf → Lutz entscheidet die offenen Fragen (Abschnitt 8) → Sonnet baut in Schritten → Opus prüft den Diff je Block → vor der Veröffentlichung Fable bzw. Opus `max`.
**Bezug im Code:** gleiche Bauweise wie `Zusammenfuehren*` und `Duplikate*` (reine Logik als `enum` mit `Sendable`-Strukturen, `@Observable`-Steuerung, SwiftUI-Ansicht, Protokoll als JSON, Bestätigung als Token). Wiederverwendet werden `DateiStat`, `echterPfad`, `Pruefsumme`, `Zusammenfuehren.namensSchluessel` / `freierName`, `AppOrdner`, `Anzeige`, `Theme`/`AppFont`/`Eyebrow` und das Muster aus `EintragsListe`.

## 0. Kurzfassung der wichtigsten Entscheidungen

1. **Eigener Baustein „Commander“** in der Seitenleiste (neuer Fall in `Baustein`), zwei Panels nebeneinander, F-Tasten-Leiste unten, Tastatur zuerst.
2. **Dateioperationen mit eigener Logik auf `copyfile(3)`/`FileManager`, nicht mit rsync** (Begründung in 5.1). rsync bleibt dem Baustein „Spiegeln“.
3. **Nichts wird endgültig gelöscht.** F8 heißt „Papierkorb“. Überschriebenes geht vorher in den Papierkorb. Eine Funktion „endgültig löschen“ gibt es in Version 1 nicht (Frage 3).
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
| Navigation | `↑ ↓`, `Pos1/Ende`, `Bild↑/↓`, `Enter`, `⌘↓`, `⌘↑`, `Rück`/`⌘↑` | Enter auf Ordner betritt ihn; Eintrag „..“ geht hoch. Auf Datei: öffnet mit Standard-App (siehe Frage 5). |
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
| Orts-/Laufwerkswahl | `⌥F1` (links), `⌥F2` (rechts) und Knopf im Panelkopf | Menü: Volumes (`/Volumes` und Systemvolume), Benutzerordner, Schreibtisch, Dokumente, Downloads, Programme, iCloud Drive, Papierkorb (nur lesend, siehe 3.8), zuletzt besuchte Orte. |
| Pfadzeile | Panelkopf, Geist Mono | Klickbare Pfadteile; `⌘L` macht sie zum Eingabefeld (Pfad eintippen, Enter). Pfade mit `~` werden aufgelöst. |
| Historie | `⌘[` zurück, `⌘]` vor, `⌥F8` Liste | Je Panel eine eigene Historie (letzte 50). |
| Schnellsuche | einfach lostippen | Springt auf den ersten Eintrag, der so beginnt; `Esc` oder 1,5 s Pause beendet. Buchstaben lösen nie eine Aktion aus (Aktionen sind F-Tasten, `+ − *` und Befehlstasten). |
| Sortierung | Spaltenkopf anklicken, `⌃1…⌃4` (Name, Endung, Größe, Datum) | „Ordner zuerst“ (Standard an). Natürliche Sortierung (`localizedStandardCompare`), Schlüssel einmal vorberechnet. |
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
- **Endgültig löschen** nur, falls Lutz es überhaupt will (Frage 3).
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
- **Drop aus dem Finder** in ein Panel: wie Kopieren in diesen Ordner, ebenfalls mit Dialog. **Drag aus dem Commander in andere Apps:** liefert Datei-URLs (nur lesend, keine Veränderung).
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

- **Stufe A, unantastbar:** Der Eintrag selbst darf nie verschoben, umbenannt, in den Papierkorb gelegt oder als Ziel überschrieben werden, und nichts wird in ihn hineinkopiert, wenn er Wurzel ist: `/`, `/System`, `/Library`, `/Applications` (der Ordner selbst), `/Users`, `/Volumes`, `/usr`, `/bin`, `/sbin`, `/etc`, `/var`, `/private`, `/opt`, `/cores`, der Benutzerordner selbst, `~/Library`, `~/Desktop`/`~/Documents`/`~/Downloads`/… (die Standardordner selbst, nicht ihr Inhalt), Volume-Wurzeln (`/Volumes/<Name>`), Mountpunkte, das Datenvolume-Verzeichnis `/System/Volumes`, der Datenordner von Ordnerwerk. Dasselbe gilt für alle Vorfahren dieser Pfade.
- **Stufe B, Systembereich (nur lesen):** Alles unter `/System`, `/usr` (außer `/usr/local`), `/bin`, `/sbin`, `/private` (außer `/private/tmp` und `/private/var/folders`), `/etc`, `/var` (mit gleicher Ausnahme), `/cores`, `/Library/Apple`. Hier ändert der Commander nichts: F5 mit Ziel hier, F6, F7, F8, F2 sind gesperrt. Kopieren **aus** diesen Orten heraus ist erlaubt.
- **Stufe C, mit Zusatzwarnung:** Direkter Inhalt von `/Applications`, `/Library`, `~/Library`: erlaubt, aber der Bestätigungsdialog trägt eine zusätzliche Zeile „Dies ist ein Systemordner. Sicher?“ und Enter wählt dort den Knopf „Abbrechen“. Liegt der Eintrag in einem Programmpaket (3.4), gilt Stufe B für Änderungen.
- **Wurzelpfade als Kopierziel:** Kopieren in Stufe-A-Orte (z. B. direkt nach `/` oder `/Applications`) ist gesperrt; der Nutzer kann stattdessen in einen Unterordner kopieren.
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

- **Gleiches Volume:** `rename(2)`/`renamex_np` mit `RENAME_EXCL` (schlägt fehl, wenn das Ziel existiert; es gibt also keine Race-Condition mit stillem Ersetzen). „Ersetzen“ = alte Datei erst in den Papierkorb, dann `rename`.
- **Anderes Volume:** je Eintrag: (1) in eine Zwischendatei im Zielordner kopieren (Name `.ordnerwerk-tmp-<UUID>` im selben Ordner, damit der letzte Schritt ein atomares `rename` ist), (2) prüfen (Größe und Änderungszeit; zusätzlich Prüfsumme wenn die Option an ist; Frage 4), (3) Zwischendatei auf den Zielnamen umbenennen (bei „Ersetzen“ vorher die alte Datei in den Papierkorb), (4) **erst dann** die Quelle in den Papierkorb, Ort im Protokoll. Bricht ein Schritt ab, bleibt die Quelle unverändert; eine Zwischendatei wird danach entfernt.
- **Zwischendateien** sind die einzige Stelle, an der der Commander selbst etwas endgültig entfernt (`unlink`), und nur Dateien mit seinem eigenen Präfix im Zielordner, die er in diesem Lauf angelegt hat. Das gilt als Teil der Regel „nichts endgültig löschen“ und ist im Test festgeschrieben. Nach einem Absturz verbleibende Zwischendateien listet der Commander beim nächsten Start im Verlauf („Reste eines abgebrochenen Laufs“) und bietet **den Papierkorb** an, nicht das Löschen.
- **Abbruch:** `Abbrechen` im Fortschrittsblatt wirkt zwischen Einträgen sofort und innerhalb großer Dateien über den `copyfile`-Rückruf (`COPYFILE_QUIT`). Der laufende Eintrag wird sauber beendet (Zwischendatei weg, Quelle unverändert), alles bis dahin Fertige bleibt fertig und steht im Protokoll; der Bericht sagt „abgebrochen nach 37 von 120“, und **Rückgängig** funktioniert für das Fertige.
- **Laufwerk verschwindet mitten im Lauf:** Fehler beim Lesen/Schreiben stoppt den Lauf, markiert den Rest als nicht ausgeführt (Muster aus dem Plan zu „Sync Folders Pro, Punkt 4“).
- **Platz:** Vor dem Start wird freier Platz gegen die Plangröße (plus 1 % Reserve) geprüft; zu wenig Platz verhindert den Start mit Meldung.

### 3.6 Rückgängig-Protokoll

- **Datei je Aktion:** JSON im Datenordner `…/Ordnerwerk/Commander/<UUID>.json` (`ProtokollSpeicher`-Muster wie `Zusammenfuehren`), nie im Repository. Pfade stehen darin; Protokolle bleiben lokal und werden nicht in Protokolle der App oder Meldungen kopiert.
- **Inhalt je Eintrag** (Aufzählung, jeweils mit Größe und Änderungszeit in Nanosekunden zur späteren Prüfung): *kopiert* (von, nach), *verschoben* (von, nach), *verschobenÜberVolume* (von, nach, Papierkorbort der Quelle), *imPapierkorb* (von, Papierkorbort), *ersetzt* (nach, Papierkorbort der alten Datei), *umbenannt* (von, nach), *ordnerAngelegt* (pfad).
- **Rückgängig je Typ** (alles über Papierkorb oder zurückverschieben, nie endgültiges Löschen): kopiert → Kopie in den Papierkorb (nur wenn unverändert); verschoben → zurück an den alten Ort (nur wenn dort frei und Datei unverändert); verschobenÜberVolume → Datei zurück auf das Quell-Volume kopieren, prüfen, danach Zieldatei in den Papierkorb, dann Quelle aus dem Papierkorb an den alten Ort (oder, einfacher und sicherer: Quelle aus dem Papierkorb zurück, Kopie am Ziel in den Papierkorb); imPapierkorb → Papierkorbdatei an den alten Ort, wenn frei; ersetzt → alte Datei aus dem Papierkorb an die Stelle (neue Datei vorher in den Papierkorb); umbenannt → zurück; ordnerAngelegt → in den Papierkorb, nur wenn leer (außer `.DS_Store`, wie `istLeer`).
- **Nie überschreiben beim Rückgängig:** Ist der alte Platz belegt oder die Datei verändert, bleibt der Eintrag stehen und wird als „nicht zurückgenommen“ gemeldet; er bleibt im Protokoll, damit man es später noch einmal versuchen kann (wie `Zusammenfuehren.rueckgaengig`: nur „nameVorhanden“ und „fehler“ bleiben offen).
- **Zeitpunkt des Schreibens:** Protokoll wird vor dem ersten Schritt angelegt (Zustand „läuft“), danach zeitgesteuert alle 2 s und zusätzlich **vor jedem verändernden Schritt an einer Quelle** bei Verschieben über Volumes bzw. bei Einträgen über 100 MB, am Ende endgültig. Stürzt die App ab, steht der letzte Stand im Protokoll; der Verlauf zeigt „unvollständig“ und erlaubt Rückgängig des Verzeichneten. Einträge, die nach dem letzten Schreiben und vor dem Absturz liegen, sind die Restunsicherheit; sie betrifft nur Kopieren und Verschieben auf demselben Volume (alles andere sichert vorher). Dieser Punkt wird im Prüflauf gezielt getestet (Frage an Opus).
- **Aufbewahrung:** letzte 50 Aktionen, nicht älter als 30 Tage (Frage 10). Der Papierkorb des Nutzers kann geleert worden sein; der Eintrag wird dann „nicht mehr zurückholbar“.
- **Verlauf der Aktionen** als Blatt (Datum, Art, Anzahl, Größe, „Rückgängig“-Knopf je Zeile), nicht nur die letzte Aktion.

### 3.7 Papierkorb auf Volumes ohne Papierkorb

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

- **Warum nicht rsync:** (a) Der Commander entscheidet pro Datei über Konflikte (überspringen, behalten, ersetzen mit Papierkorb); rsync kennt das nur als Gesamtregel (`--ignore-existing`, `--backup`), nicht pro Eintrag nach Rückfrage. (b) Der Papierkorb des Nutzers (mit „Zurücklegen“ im Finder) ist mit rsync nicht erreichbar. (c) Prozessstart, Ausgabe-Parsing und Fortschritt je Auswahl sind für Einzeldateien und kleine Mengen schwerfällig und langsamer; (d) rsync „Verschieben“ (`--remove-source-files`) löscht die Quelle endgültig, was gegen die Grundregel verstößt. (e) APFS-Klone (`clonefile`) und alle Mac-Metadaten (Tags, Ressourcen-Forks, ACLs) bekommt man mit `copyfile` natürlicher als mit rsync (das mitgelieferte rsync 3.5.2 ist dafür nicht gebaut).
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

| Schritt | Inhalt | Risiko | Testumfang |
|---|---|---|---|
| **0** | Baustein-Gerüst: `Baustein.commander`, leere `CommanderView`, Lokalisierungsschlüssel-Rahmen, Menü-Befehle als Hüllen | niedrig | Sprachen-Test, Start-Test |
| **1** | **Panels lesen und navigieren:** `CommanderVerzeichnis`, Ansicht/Sortierung/Versteckte, Pfadzeile, Historie, Ortsauswahl, Tab, Schnellsuche, Tempo-Test mit 100.000 Einträgen, Zugriffsfehler/Festplattenvollzugriff-Karte | niedrig–mittel (nur lesend; Tempo/Technikrisiko) | Lesen mit Symlink/Paket/versteckt/unlesbar, Sortierung (Umlaute, Zahlen), Tempo 100.000, Historie |
| **2** | **Markieren:** Leertaste, Bereich, `+`/`−`/`*`, `⌘A`, Infozeile, Markierungen überleben Neusortieren | niedrig | Mustervergleich (`*`, `?`, Groß/Klein), Markierung bei Aktualisieren, „..“ nie markierbar |
| **S** | **Schutz und Plan (reine Logik, noch keine Aktion):** `CommanderSchutz`, `CommanderPlan` (Aufzählung, Konflikte, Größe, Platz, Token), `CommanderProtokoll` (Typen, Speicher) | **hoch** (Herzstück der Sicherheit) | Schutzliste mit allen Stufen und Umwegen, Konflikterkennung (Unicode, Groß/Klein, Datei/Ordner, gleiche Datei, Ziel-in-Quelle), Token nur bei passender Anzahl, Protokoll-Rundlauf |
| **3** | **Kopieren (F5, Drag):** Dialog mit Ziel, Konfliktliste, Fortschrittsblatt, Abbruch, `copyfile`-Ausführer, Protokoll, Rückgängig-Kopie | **hoch** | Kopieren Datei/Ordner/rekursiv, Konfliktarten (skip/behalten/ersetzen mit Papierkorb), Metadaten, Symlink, Abbruch mitten in der Datei, voller Platz, Quelle unverändert, Rückgängig überschreibt nie |
| **4** | **Verschieben (F6, ⌘-Drag):** gleiches Volume (`RENAME_EXCL`), anderes Volume (Kopie→prüfen→Quelle in Papierkorb), Rückgängig | **hoch** | Verschieben gleiches Volume; simuliertes anderes Volume inkl. Fehler in jedem Teilschritt (Quelle bleibt), Prüfsummenoption, Abbruch, Rückgängig, optionaler Disk-Image-Test |
| **5** | **Papierkorb (F8) und Rückgängig-Verlauf:** Ausführer, Volume ohne Papierkorb, Papierkorbansicht gesperrt, Verlauf-Blatt, Aufbewahrung | **hoch** | `trashItem`-Ausfall löscht nichts, Papierkorbort im Protokoll, Rückholen, Verlauf/Aufräumen, Reste-Liste |
| **6** | **Umbenennen (F2/Shift+F6) und Ordner anlegen (F7):** Namensprüfung, nur ohne Ersetzen, Groß-/Kleinschreibungs-Umbenennen | mittel | Ungültige Namen, existierender Name, case-only rename, Unicode, Rückgängig |
| **7** | **Vergleichen (F9):** eine Ebene, Name+Größe+Zeit (Toleranz einstellbar für FAT/exFAT), Option Prüfsumme; Ergebnis als Markierung in beiden Panels, danach F5/F6 | mittel (nur Markierung, aber Fehlmarkierung führt zu falscher Aktion; Aktion läuft ohnehin über den Plan) | Fälle neu/geändert/nur drüben/gleich, Zeittoleranz 2 s, Prüfsumme bei gleicher Größe, Symlink/Paket |
| **8** | **Ansehen/Öffnen (F3/F4/Quick Look), Info-Fenster, Ordnergröße, F-Leiste, Kontextmenü, Feinschliff, Anleitung, alle fünf Sprachen, Bilder** | niedrig–mittel (Öffnen von Programmen mit Rückfrage) | Öffnen-Rückfrage bei Programm/Skript, Ordnergröße mit Abbruch, Sprachen, Layout im Mindestmaß |

**Prüfplan:** Opus prüft (1) diesen Entwurf, (2) den Detailentwurf von Schritt S (Schutz, Plan, Protokoll) bevor Sonnet danach baut, (3) den Diff nach Block „1–2“ (leicht), (4) den Diff nach Block „S, 3–6“ (schwer) mit `/code-review high`, danach **Fable** (alternativ Opus `max`) einmal vor der Veröffentlichung, weil Daten verändert werden. Eine zweite Runde nur bei Befunden mittleren oder höheren Risikos. Veröffentlicht wird gesammelt am Ende, nicht je Schritt. Je Block eine frische Sitzung.

---

## 7. Einzelentwurf der heiklen Abläufe

### 7.1 Plan (Vorschau)
Eingabe: Aktion (Kopieren, Verschieben, Papierkorb), Quellen (Einträge im aktiven Panel), Zielordner (nur bei Kopieren/Verschieben), Optionen (Konfliktregel, Prüfen, Versteckte). Ausgabe `Plan`: Liste von `Zug` (Quelle, Ziel, Art, Größe, Zeit, Inode, Gerät, Konfliktentscheidung), Übersprungenes mit Grund, Summen (Anzahl, Bytes, Konflikte), `Bestaetigung`-Erzeugung (`bestaetigen(angezeigteAnzahl:)`). Fehler früh: Ziel ungültig, Ziel in Quelle, gesperrter Pfad, zu wenig Platz, Quelle im Papierkorb. Plan verändert nichts und ist abbrechbar.

### 7.2 Kopieren
Je Zug: Prüfen (Quelle unverändert, Ziel frei) → Zwischendatei kopieren (Rückruf: Bytes/Abbruch) → prüfen → ggf. alte Zieldatei in den Papierkorb (Ort ins Protokoll) → Zwischendatei umbenennen → Protokolleintrag. Ordner: erst Ordner anlegen (Rechte/Zeiten der Quelle zuletzt setzen, nach den Dateien), dann Inhalt. Fehler bei einem Eintrag stoppt nicht den ganzen Lauf, wohl aber bei „Laufwerk weg“/„Platte voll“.

### 7.3 Verschieben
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

## 8. Offene Fragen an Lutz (mit Empfehlung)

1. **Name und Marke.** „Norton Commander“ ist eine geschützte Marke (Symantec/Broadcom). Soll der Baustein „Commander“ heißen und „Norton“ nirgends in App, Anleitung, Webseite vorkommen? *Empfehlung:* Ja, „Commander“, beschrieben als „Zwei-Fenster-Dateimanager im Geist der klassischen Commander“.
2. **Version/Veröffentlichung.** Wann und als welche Version? *Empfehlung:* Commander ist erst mit den Schritten 0–8 komplett; Veröffentlichung gesammelt als **0.5.0**; Schritte 1–2 bleiben intern (nur lesend, kein Wert für Nutzer allein).
3. **Endgültig löschen?** Soll es in der App jemals „endgültig löschen“ geben (z. B. für Laufwerke ohne Papierkorb)? *Empfehlung:* **Nein.** Konsequent halten, wie der Löschschutz von Ordnerwerk. Wer endgültig löschen will, nutzt den Finder.
4. **Prüfen nach dem Kopieren.** *Empfehlung:* Standard Größe und Zeit; bei **Verschieben über Volumes** immer zusätzlich Prüfsumme (Quelle geht danach in den Papierkorb, ein stiller Fehler wäre dann ein Datenverlust); Option „Auch beim Kopieren per Prüfsumme prüfen“ (langsamer).
5. **Enter auf Dateien.** Soll Enter eine Datei mit der Standard-App öffnen (wie im Original und Finder)? *Empfehlung:* Ja, aber Programme (`.app`, ausführbare Dateien, `.command`, `.sh`) nur nach Rückfrage.
6. **F-Tasten am Mac.** Viele Mac-Tastaturen brauchen `fn`. *Empfehlung:* Leiste klickbar, dazu Menübefehle mit Befehlstasten-Kürzeln (z. B. ⌘⌥C Kopieren, ⌘⌥V Verschieben, ⌘⌥N Ordner anlegen, ⌘⌫ Papierkorb); Anleitung erklärt die Einstellung „F1, F2 usw. als Standardtasten“. Kürzel im Detail beim Bau festlegen.
7. **Drag-Standard.** Kopieren (mit ⌘ Verschieben) statt Finder-Verhalten (Verschieben auf demselben Volume). *Empfehlung:* Ja, Kopieren als Standard, immer mit Bestätigungsdialog.
8. **Laufwerke ohne Papierkorb.** Löschen/Ersetzen dort verweigern (keine Rückfall auf endgültiges Löschen). *Empfehlung:* Ja, verweigern, Hinweis zeigen; ersatzweise „Beide behalten“.
9. **Seitenleiste ausblenden.** Soll sich die Seitenleiste im Commander einklappen lassen, damit die Panels mehr Platz bekommen? *Empfehlung:* Ja, aber erst nach Version 1 (Schritt 8 oder später); das Mindestmaß 1020 reicht für Version 1.
10. **Protokoll-Aufbewahrung.** *Empfehlung:* Letzte 50 Aktionen oder 30 Tage (je nachdem, was zuerst erreicht ist); Protokolle bleiben lokal im Datenordner.
11. **Platzhalter „Vergleichen“.** Der bestehende Platzhalter-Baustein `.vergleichen` (Symbol `rectangle.split.2x1`) deckt sich teilweise mit F9. *Empfehlung:* Platzhalter entfernen und im Commander aufgehen lassen; der Probelauf-Vergleich bleibt im Baustein „Spiegeln“.
12. **Netz/SSH-Panel.** *Empfehlung:* Später und als eigener Entwurf; in Version 1 nur lokale und gemountete Laufwerke (SMB/AFP/WebDAV, die macOS schon einbindet, gehen mit).
13. **Pakete nur lesend.** Im Inneren von `.app` & Co. sind Änderungen gesperrt. *Empfehlung:* Ja.
14. **Hinweis auf Spiegeln-Aufträge.** Soll die Bestätigung warnen, wenn Quelle oder Ziel zu einem gespeicherten Auftrag gehören? *Empfehlung:* Später (nicht Version 1), weil es die Bausteine koppelt.
15. **Startzustand.** Letzte Pfade der Panels beim Start wiederherstellen (sonst Benutzerordner)? *Empfehlung:* Ja, mit Rückfall auf den Benutzerordner, wenn ein Ordner fehlt.
16. **Mehrere Aktionen gleichzeitig.** *Empfehlung:* Version 1: nur eine Aktion zur Zeit mit Fortschrittsblatt; Hintergrund-Warteschlange später.

---

## 9. Hinweise für die Prüfung (Opus)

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
