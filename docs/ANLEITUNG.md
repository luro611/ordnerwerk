# Ordnerwerk: Anleitung

*Werkzeugkasten für deine Ordner (Folder toolkit for Mac)*

Für Einsteiger, Schritt für Schritt. Stand: Version 0.10.0.

Ordnerwerk ist ein Werkzeugkasten für deine Ordner. Der Baustein **Aufträge** (früher „Spiegelwerk“) kopiert einen Ordner (die **Quelle**) in einen anderen Ordner (das **Ziel**), zum Beispiel von deinem Mac auf eine externe Festplatte. Dazu kommen **Duplikate** (gleiche Dateien finden), **Ordner zusammenführen** (alle Dateien aus Unterordnern in einen Ordner) und der **Commander** (zwei Ordner nebeneinander zum Kopieren, Verschieben und Aufräumen). Im Hintergrund arbeitet für das Kopieren rsync, das die App mitbringt. Du brauchst kein Terminal.

## 1. Installieren

1. Lade `Ordnerwerk-0.10.0.zip` von der [Release-Seite](https://github.com/luro611/ordnerwerk/releases/latest) oder von [lurohome.de](https://lurohome.de).
2. Doppelklick auf die ZIP-Datei entpackt sie. Es entsteht `Ordnerwerk.app`.
3. Ziehe die App in den Ordner **Programme**.
4. **Erster Start:** Die App ist nicht von Apple „notarisiert“ (dafür braucht es ein Entwicklerkonto, das es hier nicht gibt). Deshalb zeigt macOS eine Warnung. So öffnest du sie trotzdem:
   - Rechtsklick (oder Control-Klick) auf `Ordnerwerk` in „Programme“ → **Öffnen** → im Fenster noch einmal **Öffnen**.
   - Klappt das nicht: Systemeinstellungen → **Datenschutz & Sicherheit**, nach unten scrollen, bei Ordnerwerk auf **Trotzdem öffnen** klicken.
   - Das ist nur beim ersten Mal nötig.
5. Optional prüfst du die Datei vor dem Öffnen im Terminal mit `shasum -a 256 Ordnerwerk-0.10.0.zip`. Die Prüfsumme steht auf der Release-Seite.

Voraussetzung: macOS 15 oder neuer, Apple Silicon oder Intel.

## 2. Zugriff auf deine Ordner erlauben

macOS schützt Ordner wie Dokumente, Schreibtisch, externe Laufwerke und Netzwerklaufwerke und fragt je Bereich, ob Ordnerwerk darauf zugreifen darf. Das kann bei jedem neuen Laufwerk wieder kommen.

**Empfehlung: Gib Ordnerwerk einmal den Festplattenvollzugriff.** Dann fragt macOS nicht mehr nach, und Ordnerwerk darf alle Ordner und Laufwerke lesen und beschreiben, die du als Quelle oder Ziel wählst. Ordnerwerk arbeitet nur mit den Ordnern, die du in einem Auftrag einträgst.

1. Systemeinstellungen öffnen → **Datenschutz & Sicherheit** → **Festplattenvollzugriff**.
2. Auf **+** klicken, `Ordnerwerk` aus „Programme“ wählen (oder den Schalter bei Ordnerwerk einschalten, falls es schon in der Liste steht). Das Passwort oder Touch ID bestätigen.
3. Ordnerwerk beenden und neu starten. macOS verlangt das, damit die Freigabe wirkt.

Ohne Festplattenvollzugriff geht es auch: Antworte bei jeder Abfrage mit **Erlauben**. Dann kann es aber vorkommen, dass der Vergleich Fehler meldet („nicht lesbar“) oder Ordner leer wirken. Der Festplattenvollzugriff behebt das.

Hinweis zur Freigabe nach einem Update: Ordnerwerk ist nicht von Apple notarisiert (siehe Abschnitt 1), aber mit einem eigenen, gleichbleibenden Zertifikat signiert. Dadurch erkennt macOS die App nach einem Update als dieselbe wieder, und der Festplattenvollzugriff **sollte** erhalten bleiben. Beim ersten Update von einer älteren Fassung (bis 0.4.1, ohne dieses Zertifikat) geht die Freigabe einmal verloren: dann Festplattenvollzugriff neu geben. Fragt die App trotzdem wieder nach Zugriff, schalte den Festplattenvollzugriff für Ordnerwerk aus und wieder ein, oder entferne den Eintrag mit **−** und füge ihn neu hinzu.

## 3. Der erste Auftrag

![Ein Auftrag mit Quelle, Ziel und den Knöpfen Vergleichen, Kopieren und Exakte Kopie](bilder/01-auftrag.png)

Ein **Auftrag** ist eine gespeicherte Kopier-Einstellung: Name, Quelle, Ziel, Ausnahmen.

So ist die Seite aufgebaut: Links stehen deine Aufträge als Liste (mit **+** legst du einen neuen an). Rechts steht oben der **Name**, darunter die Gruppe **Quelle und Ziel** und die Gruppe **Weitere Einstellungen**, in der Vergleich, Ausnahmen und Technik (rsync) eingeklappt sind. **Unten** steht eine feste Leiste mit den Knöpfen **Vergleichen**, **Kopieren**, **Exakte Kopie** und **Papierkorb …**. Auch die anderen Bausteine folgen diesem Muster: oben Titel und Hauptknopf, darunter gruppierte Einstellungen. Ist noch nichts gewählt, zeigt die Seite in der Mitte einen Knopf zum Starten.

1. Links im Menü **Aufträge** wählen, dann **Neuer Auftrag**.
2. **Name:** zum Beispiel „Fotos auf Festplatte“.
3. **Quelle:** **Wählen …**, dann den Ordner, den du sichern willst.
4. **Ziel:** **Wählen …**, dann den Ordner, in den kopiert werden soll. Am besten ein eigener, leerer Ordner auf der Backup-Festplatte, zum Beispiel `/Volumes/Backup/Fotos`.
5. **Ausnahmen** (unter **Weitere Einstellungen**): Dateien, die nicht kopiert werden sollen, ein Muster pro Zeile (zum Beispiel `*.tmp` oder `node_modules`). Vorgegeben sind typische Mac-Dateien wie `.DS_Store`, `.Trash` und `.Spotlight-V100`. Zeilen mit `+`, `-`, `!` oder `:` am Anfang sind aus Sicherheitsgründen nicht erlaubt.

6. **Vergleich** (unter **Weitere Einstellungen**, normalerweise nichts ändern): **Nach Inhalt vergleichen** liest jede Datei ganz und findet auch Änderungen, bei denen Größe und Zeit gleich geblieben sind (dauert viel länger). **Zeiten großzügig vergleichen** hilft bei USB-Platten mit FAT oder exFAT: Sie speichern Zeiten nur auf 2 Sekunden genau, sonst würden unveränderte Dateien immer wieder kopiert. Ändert sich eine dieser Einstellungen, musst du neu vergleichen.

Die Quelle wird **ohne** den Ordnernamen kopiert: Der Inhalt der Quelle landet direkt im Ziel.

## 4. Vergleichen: erst ansehen, dann kopieren

![Vergleich: neue Dateien im Ziel](bilder/02-vergleichen-neu.png)

![Vergleich: Einträge, die nur im Ziel liegen](bilder/03-vergleichen-nur-im-ziel.png)

Klicke **Vergleichen**. Das ändert **nichts**. Ordnerwerk zeigt nur, was passieren würde. Das Ergebnis hat drei Ansichten, zwischen denen du oben umschaltest (mit der Anzahl dahinter):

- **Neu:** gibt es in der Quelle, aber noch nicht im Ziel.
- **Geändert:** gibt es in beiden, ist in der Quelle aber anders (Größe oder Datum).
- **Nur im Ziel:** gibt es im Ziel, aber nicht (mehr) in der Quelle.

Oben zeigt eine Zeile die Summe, zum Beispiel „12 neu · 3 geändert · 5 nur im Ziel“. Mit **Suche** und der Sortierung (Pfad oder Größe) findest du einzelne Einträge. Die vierte Ansicht **Protokoll** zeigt die Ausgabe von rsync.

Eine Vorschau gilt **15 Minuten**. Ist sie älter oder hast du die Einstellungen geändert, musst du neu vergleichen. So kopiert die App nie etwas, was du nicht gesehen hast.

## 4a. Einzelne Einträge abwählen

Nach dem Vergleichen steht vor jedem Eintrag in **Neu** und **Geändert** ein Haken. Nimmst du ihn weg, wird dieser Eintrag beim Kopieren **ausgelassen**; bei einem Ordner gilt das für alles darin. Unter der Liste steht, wie viele Einträge abgewählt sind, mit **Alle wieder anwählen**. Das gibt es nur im Modus „Spiegel“ (bei „Mit Ständen“ soll jeder Stand vollständig sein), und die Auswahl gilt nur für diesen Lauf: Nach einem neuen Vergleich sind wieder alle angehakt.

## 5. Kopieren

![Nach dem Kopieren: Lauf fertig](bilder/04-kopieren-fertig.png)

**Kopieren** überträgt alles aus „Neu“ und „Geändert“ ins Ziel. Es gibt zwei Regeln:

- Im Ziel wird **nichts gelöscht**. Was nur im Ziel liegt, bleibt liegen.
- Eine Datei, die im Ziel überschrieben wird, landet vorher im **Papierkorb im Ziel** (siehe Abschnitt 7).

Beim ersten Kopieren legt Ordnerwerk im Ziel die Markierungsdatei `.rbm-ziel` an. Sie gehört zum Auftrag und schaltet die Exakte Kopie frei. Bis dahin ist der Knopf bei einem neuen Ziel gesperrt, darunter steht der Grund.

Nach jedem Kopieren zeigt die Seite eine Übersicht: neue und geänderte Dateien, bei der Exakten Kopie auch die in den Papierkorb verschobenen, dazu Menge, Dauer und Tempo im Schnitt.

Verschwindet das Ziel mitten im Lauf (Platte abgezogen, Netzlaufwerk getrennt), hält Ordnerwerk den Lauf an und sagt es dir. Schließe das Laufwerk wieder an und starte neu; was schon kopiert war, bleibt erhalten. Im Verlauf steht dann „Ziel fehlt“.

Während des Laufs siehst du Fortschritt und Geschwindigkeit. **Abbrechen** stoppt den Lauf. Eine halb übertragene Datei bleibt dabei nicht als „gute“ Datei im Ziel zurück.

### Mehrere Aufträge nacheinander

Über dem Auftragsverzeichnis links gibt es ein Symbol **Mehrere Aufträge nacheinander kopieren**. Hake an, welche Aufträge laufen sollen, dann **Nacheinander kopieren**. Jeder Lauf ist eine normale Kopie (nichts wird im Ziel gelöscht) und steht im Verlauf. Einen Vergleich vorher gibt es dabei nicht; wer erst sehen will, was passiert, vergleicht den Auftrag einzeln. Mit **Nach dem aktuellen stoppen** lässt du die übrigen aus.

## 5a. Zeitplan: automatisch kopieren

Im Baustein **Zeitplan** wählst du links einen Auftrag und schaltest **Automatisch kopieren** ein. Du stellst **stündlich**, **täglich** oder bestimmte **Wochentage** mit Uhrzeit ein und wählst, ob es eine **Mitteilung** gibt (nie, nur bei Fehlern, immer). Darunter siehst du den nächsten Start und das Ergebnis des letzten Laufs.

**Verpasste Läufe nachholen** (Standard: an): War dein Mac zur Planzeit aus oder das Ziel nicht da (Platte nicht angeschlossen, NAS nicht verbunden), holt Ordnerwerk den Lauf später nach: beim Anmelden und danach alle 30 Minuten, bis zu **36 Stunden** nach dem Termin. Hat der Lauf schon geklappt (auch von Hand), passiert nichts. Nach einem **Fehler** oder Abbruch wird nichts wiederholt. Fehlt das Ziel weiter, steht nur **einmal** „Ziel fehlt“ im Verlauf, die Wiederholungen bleiben still. Es wird auch hier nur kopiert und nie gelöscht.

**Warnung „überfällig“:** Hat ein Auftrag mit eingeschaltetem Zeitplan seit mehr als **zwei Planabständen** keinen erfolgreichen Lauf (täglich: 2 Tage, wöchentlich: 14 Tage, stündlich: 24 Stunden), zeigt der Zeitplan eine Warnung, an **Zeitplan** in der Seitenleiste steht eine Zahl, und es gibt höchstens einmal am Tag eine Mitteilung. Ein frisch eingeschalteter Plan ist nicht sofort überfällig. Mit dem Schalter **Warnen, wenn überfällig** stellst du das pro Auftrag ab.

**Symbol in der Menüleiste:** In den **Einstellungen (⌘,)** kannst du **Symbol in der Menüleiste zeigen** einschalten (Standard: aus). Das Menü zeigt je geplantem Auftrag den Stand (OK, Fehler, überfällig) und öffnet Ordnerwerk, den Zeitplan und den Betrachter. Es kopiert und löscht nichts. Bei Überfälligem oder einem Fehler zeigt das Symbol ein Warndreieck.

**Netzlaufwerk automatisch verbinden:** Im Auftrag unter **Weitere Einstellungen → Netzlaufwerk automatisch verbinden** trägst du die Adresse ein, zum Beispiel `smb://nas.local/Freigabe` (ohne Benutzer und Passwort). Fehlt vor einem Lauf die Quelle oder das Ziel, verbindet Ordnerwerk diese Adresse (höchstens 20 Sekunden, ohne Fenster). **Ordnerwerk speichert kein Passwort.** Verbinde das Laufwerk einmal im Finder (Menü **Gehe zu → Mit Server verbinden**) und setze den Haken **Passwort im Schlüsselbund sichern**. Ohne gespeichertes Passwort bleibt es bei „Ziel fehlt“. Mit **Verbindung testen** siehst du sofort, ob es klappt. Nach dem Lauf wird das Laufwerk nicht getrennt.

- **Geplant wird nur kopiert, nie gelöscht.** Die Exakte Kopie startet nie von allein.
- Das Fenster muss nicht offen sein. macOS startet den Lauf selbst; der Mac muss an und angemeldet sein. Was verpasst wurde, holt Ordnerwerk nach (siehe „Verpasste Läufe nachholen“ unten).
- Ist das **Ziel nicht erreichbar** (Platte nicht angeschlossen), wird nichts kopiert und im Verlauf steht „Ziel nicht erreichbar“.
- Läuft gerade eine andere Aktion, wird der geplante Lauf **übersprungen** und im Verlauf vermerkt.
- **Jetzt ausführen** startet denselben Lauf sofort, ohne zuerst zu vergleichen. Zum Ausprobieren des Plans.
- Beim ersten Plan meldet macOS ein neues **Hintergrundobjekt**. Erlaube es unter Systemeinstellungen → Allgemein → Anmeldeobjekte, sonst läuft der Plan nicht. Die Mitteilungen erlaubst du beim ersten Einschalten.
- Die App muss in **Programme** liegen und bleiben. Beim Start gleicht Ordnerwerk die Pläne mit dem Ort der App ab.

## 5b. Verlauf: was lief wann?

Der Baustein **Verlauf** listet jeden echten Lauf (Kopie und Exakte Kopie, von Hand oder nach Zeitplan) mit Ergebnis, Beginn, Dauer, Zahlen (neu, geändert, gelöscht), übertragener Menge und dem **Protokoll** zum Nachlesen. Du kannst nach Auftrag filtern, nur Probleme zeigen und das Protokoll im Finder zeigen. Einträge bleiben standardmäßig **90 Tage** (wählbar: 30, 365 Tage oder unbegrenzt, höchstens 2000 Einträge). Beim Aufräumen löscht Ordnerwerk nur eigene Verlaufs- und Protokolldateien.

## 5c. Mehrere Stände: Backups mit Verlauf in der Zeit

Im Auftrag wählst du bei **Sicherung** zwischen **Spiegel** (wie bisher) und **Mit Ständen**. Mit Ständen legt jeder Lauf im Ziel einen eigenen Ordner an, zum Beispiel `Staende/2026-12-11_030000Z`. So hast du „gestern“, „letzte Woche“ und so weiter. Unveränderte Dateien sind Hardlinks auf den vorigen Stand und kosten keinen zusätzlichen Platz.

- Es wird **nie etwas gelöscht**. Die Exakte Kopie gibt es mit Ständen nicht.
- **Vergleichen** zeigt, was gegenüber dem neuesten Stand neu oder geändert ist. Ohne Stand ist alles neu.
- Das Ziel muss **Hardlinks** können (Mac-Platten mit APFS oder Mac OS Extended, NAS, Server). **exFAT und FAT können das nicht.** Dann bleibt „Mit Ständen“ gesperrt, und die App sagt es dir.
- Ein Lauf schreibt zuerst in `Staende/laufend.unfertig` und benennt den Ordner erst nach einem fehlerfreien Lauf um. Ein Abbruch hinterlässt nie einen halben Stand, der wie ein guter aussieht; der nächste Lauf macht dort weiter.
- Der **Zeitplan** funktioniert auch hier: Jeder geplante Lauf legt einen neuen Stand an.
- **Alte Stände entfernen** geht nur von Hand: im Baustein **Wiederherstellen** über „Alte Stände entfernen …“. Du siehst, wie viel mindestens frei wird, und musst das Wort tippen. Die **neuesten drei Stände** sind immer geschützt. Entfernte Stände sind endgültig weg.
- Wechselst du einen Auftrag mit Ständen zurück auf **Spiegel**, bleibt der Ordner `Staende` im Ziel geschützt und wird auch von der Exakten Kopie nie gelöscht.

## 5d. Wiederherstellen: Dateien aus dem Backup zurückholen

Im Baustein **Wiederherstellen** wählst du links einen Auftrag und oben den **Stand** (bei „Spiegel“ gibt es nur das aktuelle Backup). Du gehst durch die Ordner (Pfeil rechts oder Doppelklick, Pfeil nach oben zurück), filterst nach Namen und wählst mit Klick oder ⌘-Klick, was du zurückhaben willst.

Dann entscheidest du, **wohin**:

1. **In einen neuen Ordner** (sicher): Du wählst einen Ordner, darin entsteht „Wiederhergestellt …“ mit Datum und Uhrzeit. Nichts wird überschrieben.
2. **An den alten Ort**: Die Dateien kommen zurück in die Quelle des Auftrags. Gleichnamige Dateien werden überschrieben; die überschriebene Fassung landet vorher im versteckten Ordner `.Ordnerwerk-Ueberschrieben` in der Quelle. Hier musst du das Wort **ZURÜCKHOLEN** tippen.

Zuerst klickst du **Vorschau**: Sie zeigt, wie viele Dateien neu wären und wie viele überschrieben würden, und kopiert nichts. Danach **Wiederherstellen**. Das Backup selbst wird nur gelesen, nie verändert, und es wird nie etwas gelöscht. Jeder Lauf steht im **Verlauf**.

## 5e. Backup prüfen: ist alles wirklich unverändert?

Ein Backup kann still kaputtgehen (Plattenfehler, Übertragungsfehler), ohne dass es jemand merkt. Der Baustein **Backup prüfen** vergleicht Dateien der Quelle **Byte für Byte** (SHA-256) mit denen im Backup. Er liest nur und verändert nichts.

1. Wähle links einen Auftrag.
2. Wähle den **Umfang**: eine **Stichprobe** (100, 500 oder 2000 zufällige Dateien, schnell) oder **Alle Dateien** (kann bei großen Backups Stunden dauern).
3. **Prüfen** startet. Zuerst liest Ordnerwerk die Dateiliste (mit denselben Ausnahmen wie beim Kopieren), dann wird geprüft. **Abbrechen** ist jederzeit möglich.

Das Ergebnis zählt: **in Ordnung**, **Verdacht auf Schaden** (Inhalt verschieden, obwohl Größe und Zeit gleich sind, das ist das Alarmzeichen), **Fehlt im Backup**, **Nicht lesbar**, **In der Quelle nicht mehr da** und **Seit dem Backup geändert** (harmlos: Das Backup ist nur noch nicht aktuell, kopiere erneut). Die Liste darunter zeigt die Dateien, die schlimmsten zuerst; das Lupe-Symbol zeigt sie im Finder. Bei einem Auftrag „Mit Ständen“ wird der neueste Stand geprüft.

## 5f. Ziel auf einem Server (SSH)

Statt in einen Ordner auf dem Mac kannst du auf einen **Server oder ein NAS** kopieren. Wähle im Auftrag bei **Ziel** den Punkt **Server (SSH)**.

1. **Server**, **Benutzer**, **Port** (meist 22) und **Ordner auf dem Server** eintragen, zum Beispiel `/volume1/backup/mac`.
2. **Schlüssel anlegen:** Ordnerwerk meldet sich nie mit einem Passwort an, sondern nur mit einem eigenen Schlüssel (liegt im Ordner `~/.ordnerwerk-ssh`). Klicke auf **Schlüssel anlegen**, dann **Kopieren**, und trage die Zeile auf dem Server in die Datei `~/.ssh/authorized_keys` des Benutzers ein. Ordnerwerk ändert auf dem Server nie etwas. Sicherer ist ein **eigener Benutzer nur für Backups** (nicht `root`) und eine Einschränkung vor der Zeile, zum Beispiel `restrict ssh-ed25519 AAAA…`; was sonst möglich ist, hängt von deinem Server ab.
3. **Verbindung testen:** Beim ersten Mal zeigt Ordnerwerk den **Fingerabdruck** des Servers. Vergleiche ihn mit der Anzeige auf dem Server und bestätige nur, wenn er stimmt. Danach prüft der Test Anmeldung und Ordner. Ändert sich der Schlüssel des Servers später, stoppt Ordnerwerk mit einer Warnung (das kann ein Angriff sein); **Vertrauen zurücksetzen** gibt es nur, wenn du die Änderung kennst.

Zu einem Server kann Ordnerwerk **vergleichen und kopieren** (auch nach Zeitplan und in der Folge mehrerer Aufträge), mehr nicht: **keine Exakte Kopie, keine Stände, kein Wiederherstellen, kein Backup prüfen, kein Papierkorb-Aufräumen**. Es wird auf dem Server nie etwas gelöscht. Was beim Kopieren überschrieben wird, landet vorher im Ordner `.rbm-papierkorb` auf dem Server. Reißt die Verbindung mitten im Lauf ab, steht im Verlauf „Ziel fehlt“.

## 6. Exakte Kopie: das Ziel wird zum Spiegelbild

![Bestätigung vor der Exakten Kopie](bilder/05-exakte-kopie-bestaetigen.png)

**Exakte Kopie** macht das Ziel **genau gleich** wie die Quelle. Was in der Quelle fehlt, wird **im Ziel gelöscht**. Das ist mächtig, deshalb gibt es mehrere Sicherungen:

1. **Erst vergleichen.** Die Exakte Kopie ist gesperrt, wenn der Vergleich Fehler hatte, älter als 15 Minuten ist oder die Einstellungen sich geändert haben.
2. **Erst einmal Kopieren.** Das Ziel muss zum Auftrag gehören (Markierung `.rbm-ziel`). Ein fremder Ordner wird nie geleert.
3. **Gesperrte Ziele.** Systemordner, dein Home-Ordner, Ordner direkt darin (zum Beispiel `Dokumente`) und die Wurzel eines Laufwerks (`/Volumes/Backup`) sind als Ziel gesperrt. Nimm einen Unterordner, zum Beispiel `/Volumes/Backup/Fotos`.
4. **Quelle und Ziel prüfen.** Sie dürfen nicht derselbe Ordner sein und nicht ineinander liegen. Die Quelle muss lesbar und darf nicht leer sein (sonst würde das Ziel geleert).
5. **Bestätigung.** Ein Fenster zeigt, wie viele Einträge im Ziel gelöscht werden. Betrifft es mehr als die Hälfte aller Einträge, musst du zusätzlich das Wort **LÖSCHEN** eintippen.
6. **Höchstzahl.** Hat sich das Ziel seit dem Vergleich geändert und würden mehr Einträge gelöscht als gezeigt, **bricht der Lauf ab**, ohne zu löschen. Dann neu vergleichen.
7. **Papierkorb.** Alles, was gelöscht oder überschrieben wird, wandert vorher in den Ordner `.rbm-papierkorb` im Ziel, nicht ins Nichts.

Tipp: Mach beim ersten Mal einen Test mit einem kleinen Ordner, bevor du dein echtes Archiv spiegelst.

## 7. Papierkorb im Ziel

![Papierkorb im Ziel ansehen und aufräumen](bilder/06-papierkorb.png)

Jeder Lauf, der etwas überschreibt oder löscht, legt einen Stand im Ordner `.rbm-papierkorb` im Ziel ab, benannt nach Datum und Uhrzeit (zum Beispiel `2026-12-05_1432`). Du kannst ihn im Finder öffnen (unsichtbare Ordner zeigst du mit ⇧⌘.) und Dateien zurückholen.

Der Papierkorb wächst mit der Zeit. Mit dem Knopf **Papierkorb …** unten rechts in der Leiste des Auftrags räumst du ihn auf:

- **Älter als** 7, 30 oder 90 Tage, oder **Alle Stände**.
- Es erscheint eine Liste mit Zahl der Stände und Speicherplatz.
- **Aufräumen** fragt noch einmal nach. **Endgültig löschen** lässt sich nicht rückgängig machen.

Ist das Ziel nicht angesteckt, zeigt die App „Ziel nicht erreichbar“.

## 8. Duplikate finden

Der Baustein **Duplikate** sucht in einem Ordner oder auf einem ganzen Volume nach Dateien mit **gleichem Inhalt**. Verglichen wird immer der Inhalt, nie nur der Name.

1. Im Menü **Duplikate**, dann **Ordner wählen und suchen …** und den Ordner wählen.
2. Ordnerwerk sortiert nach Größe, vergleicht dann den Anfang und zuletzt die ganze Datei (Prüfsumme SHA-256). Bei großen Ordnern kannst du den Fortschritt sehen und die Suche abbrechen.
3. Der Schalter **Nur bei gleichem Namen** ist **eingeschaltet**: Du siehst nur Dateien, die gleichen Inhalt **und** gleichen Namen haben. Anders benannte Dateien sind ausgeblendet; sie werden nicht markiert, nicht mitgezählt und nie in den Papierkorb gelegt. Groß- und Kleinschreibung spielt dabei keine Rolle. Schaltest du ihn aus, siehst du auch diese: Sie sind **gelb** markiert („gleicher Inhalt, anderer Name“).
4. Oben steht, wie viele Dateien doppelt sind und wie viel Platz frei werden kann. Darunter hast du zwei Ansichten:
   - **Ordner:** welche zwei Ordner gleiche Dateien teilen, die größten zuerst. So erkennst du ganze doppelte Ordner.
   - **Einzeln:** jeder Block ist ein eigener Kasten, „**N Dateien mit gleichem Inhalt**“. Je Zeile steht der ganze Dateiname, darunter der Ordner, und ob die Datei **bleibt** oder in den **Papierkorb** kommt. Blöcke lassen sich einklappen, und mit der Lupe zeigst du eine Datei im Finder.

   ![Duplikate, Ansicht Ordner: welche Ordner gleiche Dateien teilen](bilder/07-duplikate-ordner.png)

   ![Duplikate, Ansicht Einzeln: ein Kasten je Block, mit Warnung bei einem Layoutprojekt](bilder/08-duplikate-einzeln.png)

5. Pro Block bleibt immer **mindestens eine Kopie**. Nach der Suche ist schon ein Vorschlag markiert (die älteste Kopie bleibt). Mit **Diese behalten** bestimmst du die Kopie selbst, **Nichts markieren** hebt alle Markierungen auf. Hast du selbst etwas geändert, fragt Ordnerwerk, bevor ein Vorschlag deine Auswahl ersetzt.
6. **In den Papierkorb …** legt die markierten Dateien nach einer Bestätigung in den **Papierkorb des Macs**. Von dort holst du sie zurück. Vor dem Verschieben prüft Ordnerwerk, ob sich die Dateien seit der Suche geändert haben.

**Layoutprojekte (InDesign, QuarkXPress, Affinity Publisher):** Liegt eine Datei in einem Ordner wie `Links`, `Fonts` oder `Document fonts` neben einer Layoutdatei, braucht jedes Projekt seine eigene Kopie. Ordnerwerk warnt dort und markiert solche Dateien **nie von allein**. Von Hand kannst du sie einzeln markieren.

> Filterst du nach Mindestgröße oder nach einem Ordnerpaar, kommt nur das in den Papierkorb, was der Filter zeigt. Ausgeblendete Dateien bleiben.

Nicht als Duplikate gelten leere Dateien, Verknüpfungen (Aliasse, Symlinks) und Dateien, die dieselbe Datei auf der Platte nur unter zwei Namen zeigen (Hardlinks).

## 9. Ordner zusammenführen

Der Baustein **Ordner zusammenführen** holt alle Dateien aus den Unterordnern (beliebig tief) in **einen** Ordner. Praktisch, wenn Fotos oder Downloads auf viele Ordner verteilt sind.

1. Im Menü **Ordner zusammenführen**, **Ordner wählen …**.
2. **Ziel:** standardmäßig der gewählte Ordner selbst, du kannst einen anderen Ordner auf demselben Laufwerk wählen.
3. **Gleiche Namen:** **Umbenennen (Name 2)** hängt eine Zahl an („img1 2.jpg“), **Überspringen** lässt die Datei, wo sie ist. Es wird **nie etwas überschrieben**.
4. **Leere Unterordner in den Papierkorb legen** räumt danach auf (nur in den Papierkorb, nie endgültig). **Versteckte Dateien einbeziehen** ist standardmäßig aus; Paketinhalte (zum Beispiel `.app` oder Fotomediathek) fasst Ordnerwerk nicht an.

![Optionen](bilder/09-zusammenfuehren-optionen.png)

5. **Vorschau erstellen** zeigt Zeile für Zeile „von → nach“ und die Zahl der Dateien. Es passiert noch nichts.

![Vorschau von → nach](bilder/10-zusammenfuehren-vorschau.png)

6. **Zusammenführen …** fragt noch einmal nach.

![Bestätigung](bilder/11-zusammenfuehren-bestaetigen.png)

7. Danach siehst du das Ergebnis. **Rückgängig** schiebt alle Dateien an ihren alten Platz zurück, soweit sie noch da sind. Das Protokoll dafür liegt im Datenordner (Abschnitt 16).

![Ergebnis mit Rückgängig](bilder/12-zusammenfuehren-fertig.png)

## 9a. Dateien umbenennen

Der Baustein **Umbenennen** benennt viele Dateien auf einmal um. Praktisch für Fotos, gescannte Bilder, CDs, Rechnungen oder Downloads.

1. Im Menü **Umbenennen**, **Ordner wählen …**. Wahlweise **Mit Unterordnern**, **Versteckte Dateien** und **Nur Endungen** (zum Beispiel `jpg, png`).
2. **Welche Dateien:** Mit **Nummer von … bis** nimmst du nur Dateien, deren Nummer im Namen in diesem Bereich liegt (leer = alle). Einzelne Dateien wählst du unten in der Vorschau mit dem Häkchen ab. Was abgewählt ist, bleibt unberührt, und sein Name gilt als vergeben.
3. Stelle unter **Regeln** zusammen, was geschehen soll. Die Regeln wirken **von oben nach unten** auf jeden Namen. Mit den Pfeilen änderst du die Reihenfolge, mit **−** nimmst du eine Regel weg:
   - **Neuer Name + Nummer** (die erste Regel, schon voreingestellt): Der **ganze Name** wird durch deinen neuen ersetzt und bekommt eine Nummer, z. B. `Urlaub_001.jpg`. Du wählst **neu nummerieren** (mit **Start** und **Stellen**, je Ordner in der Reihenfolge der Namen) oder **alte Nummer behalten** (0 Stellen = so breit wie bisher; Dateien ohne Zahl bleiben). Mit **Trenner** bestimmst du das Zeichen dazwischen. Solange kein neuer Name eingetragen ist, ändert die Regel nichts. Die Endung bleibt, RAW und JPEG mit gleichem Namen bekommen dieselbe Nummer,
   - **Neuer Name (Muster)** (siehe unten),
   - **Nummer ändern:** Nur die letzte Zahl im Namen wird neu, der Rest bleibt. Du gibst **Start** und **Stellen** an (0 = so breit wie bisher). Gezählt wird je Ordner **ohne Lücken**. Beispiel mit Start 100 und 3 Stellen: `xxxxx1000`, `xxxxx1001`, `xxxxx1005` werden zu `xxxxx100`, `xxxxx101`, `xxxxx102`,
   - **Suchen und ersetzen** (mit oder ohne Beachten der Groß-/Kleinschreibung),
   - **Groß-/Kleinschreibung** (alles klein, ALLES GROSS, Jedes Wort Groß, Erster Buchstabe groß),
   - **Nummerieren** (Start, Schritt, Stellen, Trenner, vorn oder hinten),
   - **Datum einfügen** (Änderungs- oder Erstellungsdatum der Datei, in drei Schreibweisen),
   - **Text davor/dahinter** und **Leerzeichen ersetzen**.
4. Die **Endung** bleibt, wie sie ist. Nur mit **Endung mit ändern** gilt eine Regel auch für sie.
5. Unten siehst du sofort **vorher und nachher**. Es passiert noch nichts. Rot markierte Zeilen haben einen **Konflikt** (Name doppelt, schon vergeben, leer, zu lang). Solange einer offen ist, bleibt **Umbenennen …** gesperrt; ändere dann die Regeln.

![Muster mit Serien-Tabelle, unten vorher und nachher](bilder/17-umbenennen-vorschau.png)

6. **Umbenennen …** fragt noch einmal nach. Es wird **nie etwas überschrieben**, und nur die Namen ändern sich.
7. **Rückgängig** gibt allen Dateien ihren alten Namen zurück, soweit sie noch da und unverändert sind. Das Protokoll liegt im Datenordner (Abschnitt 16).

### Neuer Name aus Bausteinen

Mit **Baustein hinzufügen** setzt du den Namen in beliebiger Reihenfolge zusammen: **Freier Text**, **Zähler** (Stellen, Start, wahlweise **je Ordner neu**), **Alte Nummer** (die letzte Zahl im alten Namen), **Ordnername** (Leerzeichen und Punkte lassen sich ersetzen), **Datum**, **Alter Name** und **Serie**.

**Serien:** In der Tabelle gibst du Nummernbereichen einen Namen, zum Beispiel 1–157 = `Serie1`, 158–300 = `Serie2`. Gemeint ist die Nummer im alten Namen. Jede Serie zählt neu. Dateien außerhalb aller Bereiche bleiben unberührt.

Drei Beispiele:

| Du hast | Bausteine | Ergebnis |
|---|---|---|
| `MarjanvanGessel00001-vi.tif` … | Text `Marjan_`, Serie, Text `_`, Zähler (3 Stellen) | `Marjan_Serie1_001.tif` |
| `DSC_0001.NEF` im Ordner „2004.10.10 Amsterdam“ (**Mit Unterordnern**) | Ordnername, Text `_`, Zähler (3 Stellen, je Ordner neu) | `2004-10-10_Amsterdam_001.NEF` |
| Doppel-CD `01` … `20`, Serien 1–10 = `1` und 11–20 = `2` | Serie, Text `-`, Zähler (2 Stellen) | `1-01` … `1-10`, `2-01` … `2-10` |

**Vorlagen:** Unter **Vorlagen** speicherst du die Regeln samt Optionen unter einem Namen und lädst sie später wieder.

**Begleitdateien:** Gehört zu einer Datei eine `.xmp`-Datei (Bearbeitungen aus Fotoprogrammen), wird sie mit umbenannt. Dateien mit gleichem Namen und anderer Endung (RAW und JPEG) bekommen beim Zähler im Muster dieselbe Zahl. **Fotos aus einem Lightroom-Katalog benennst du besser in Lightroom um**, sonst findet der Katalog sie nicht mehr.

## 9b. Platz belegt: was frisst den Speicher?

Der Baustein **Platzbelegung** zeigt, welche Ordner und Dateien den meisten Platz belegen. Er **liest nur** und verändert nichts.

1. Im Menü **Platzbelegung**, **Ordner wählen …** (ein Ordner oder ein ganzes Laufwerk). Das Messen läuft im Hintergrund, mit **Abbrechen**.
2. Du bekommst eine **Rangliste**: das Größte steht oben, ein Balken und eine Prozentzahl zeigen den Anteil am Ordner.
3. Ein **Klick auf einen Ordner** geht eine Ebene tiefer. Oben führen der Pfeil und die Pfadleiste zurück.
![Rangliste der größten Ordner](bilder/18-platzbelegung.png)

4. **Im Finder zeigen** (auch im Rechtsklick-Menü einer Zeile) öffnet die Stelle im Finder. Gelöscht wird hier nichts; dafür gibt es den Commander und die Duplikate.

Gezählt wird der **wirklich belegte Platz** auf der Platte. Eine Datei mit mehreren festen Verknüpfungen zählt nur einmal, Verknüpfungen (Symlinks) werden nicht verfolgt, Programme wie `Foto.app` erscheinen als **eine** Zeile, und andere Laufwerke innerhalb des Ordners werden übersprungen.

## 9c. Aufräumen: sortieren und leere Ordner

Der Baustein **Aufräumen** hat zwei Reiter. Bei beiden siehst du **vorher**, was passiert, und es gibt **Rückgängig**. Nichts wird überschrieben oder endgültig gelöscht.

**Sortieren**
1. Im Menü **Aufräumen**, **Ordner wählen …**, Reiter **Sortieren**.
2. Wähle, wonach sortiert wird: **nach Jahr/Monat** (Änderungs- oder Erstellungsdatum, es entstehen Ordner wie `2026/12`) oder **nach Art** (Bilder, Dokumente, Filme, Musik, Archive, Sonstiges).
3. Die Liste zeigt für jede Datei den Zielordner. Ist dort der Name schon vergeben, bekommt die Datei eine Nummer („Foto 2.jpg“).
![Sortieren nach Jahr und Monat, Vorschau mit Zielordnern](bilder/19-aufraeumen-sortieren.png)

4. **Sortieren …** fragt noch einmal nach und verschiebt dann. Sortiert werden nur die Dateien direkt im gewählten Ordner. Unterordner auflösen geht im Baustein **Ordner zusammenführen**.

**Leere Ordner**
1. Reiter **Leere Ordner**. Die App listet Ordner ohne Inhalt. Eine versteckte `.DS_Store` zählt als leer, auch bei ineinander liegenden leeren Ordnern. Programme (`.app`) und Verknüpfungen gelten nie als leer.
2. Hake ab, was in den **Papierkorb** soll, und bestätige. Seit dem Suchen neu gefüllte Ordner bleiben stehen.

**Rückgängig** setzt die letzte Aktion zurück, soweit die Dateien oder Ordner noch da und unverändert sind. Beim Sortieren verschwinden dabei auch die neu angelegten, wieder leeren Ordner.

## 9d. Archive wie Ordner ansehen und entpacken

Der Baustein **Archive** zeigt den Inhalt eines **ZIP-**, **7z-**, **RAR-** oder **TAR-Archivs** (auch `.tgz`, `.tar.gz`, `.tar.bz2`, `.tar.xz`) wie einen Ordner, ohne etwas zu entpacken.

1. **Archiv wählen …** Die Liste zeigt die oberste Ebene. Ein Doppelklick auf einen Ordner geht hinein, „Eine Ebene nach oben“ und die Pfadleiste oben gehen zurück. Zu jedem Eintrag siehst du Größe und Datum, bei Ordnern die Anzahl der Einträge darin.
2. **Alles entpacken …** oder, nach Markieren, **Auswahl entpacken …**: Du wählst einen Zielordner. Die App legt darin einen **neuen Ordner** an (Name des Archivs, bei Bedarf „Name 2“) und zeigt zuerst, wie viele Einträge und wie viel Platz es sind. Ist nicht genug Platz frei, ist „Entpacken“ gesperrt.
3. Erst nach deiner **Bestätigung** wird entpackt. Es wird nie etwas überschrieben. Pfade mit `..` oder aus dem Archiv heraus werden abgelehnt, und Besitzer aus dem Archiv werden nicht übernommen.
4. **Rückgängig** legt den neuen Ordner in den Papierkorb, aber nur, wenn darin nichts hinzugekommen oder verändert wurde. Während des Entpackens siehst du den Fortschritt, danach prüft die App, ob alles da ist. Entpackt wird in einen versteckten Zwischenordner im Ziel; erst am Ende bekommt er seinen Namen. Brichst du ab oder gibt es einen Fehler, wird er wieder entfernt. Nur wenn die App mitten im Entpacken beendet wird oder abstürzt, bleibt ein versteckter Ordner `.ordnerwerk-entpacken-…` im Ziel; den kannst du löschen (im Finder mit ⌘⇧. sichtbar). Auf ein Netzlaufwerk dauern viele kleine Dateien einige Minuten; auf den Mac geht es viel schneller.

**Mit Passwort (ZIP, 7z, RAR):** Ordnerwerk fragt bei der Bestätigung danach. Sind bei 7z oder RAR auch die Dateinamen verschlüsselt, fragt es schon beim Öffnen. Das Passwort wird nicht gespeichert. Ist es falsch, wird nichts entpackt.

**7z, RAR und ZIP mit Passwort** brauchen einen Mac mit Apple-Chip. Enthält ein Archiv Verknüpfungen, die nach außen zeigen, wird es nicht entpackt.

Archive werden hier nur gelesen, nie verändert. 7z- und RAR-Archive erzeugen kann Ordnerwerk nicht.

![Archive: ein ZIP wie einen Ordner ansehen, mit den Knöpfen zum Entpacken](bilder/21-archive.png)

## 9e. Dateien teilen und zusammenfügen

Der Baustein **Teilen** zerlegt eine große Datei in gleich große Teile (zum Verschicken oder für kleine Datenträger) und fügt Teile wieder zusammen. Das Original und die Teile bleiben dabei unverändert.

Während des Teilens und Zusammenfügens zeigt ein Balken Prozent, Größe und nach einigen Sekunden die Restzeit.

**Teilen:** Datei wählen, **Größe je Teil** eintragen (oder eine Schnellwahl wie 700 MB oder 4 GB) und einen **Zielordner** wählen. Die Vorschau nennt die Zahl der Teile. Nach der Bestätigung entsteht im Zielordner ein **neuer Ordner** „Name (geteilt)“ mit den Teilen `Name.part001`, `Name.part002` … und der Datei `Name.teile.json`. Darin stehen Name, Größe und SHA-256-Prüfsummen von jedem Teil und vom Ganzen. Ändert sich die Datei währenddessen, wird nichts behalten.

**Zusammenfügen:** Wähle die Datei `….teile.json` (oder irgendeinen Teil `….part001` bzw. `….001`; auch Teile aus anderen Programmen mit `.001`, `.002` gehen) und einen Zielordner. Die App findet alle Teile im selben Ordner und zeigt, was fehlt oder die falsche Größe hat. Zusammengefügt wird erst in eine Hilfsdatei; stimmt eine Prüfsumme nicht (ein Teil beschädigt), entsteht **keine** Datei, und die App nennt den beschädigten Teil. Gibt es den Namen im Zielordner schon, heißt die neue Datei „Name 2.ext“; es wird nie etwas überschrieben.

**Rückgängig** legt den neuen Ordner oder die neue Datei in den Papierkorb, aber nur, wenn sie noch unverändert sind. Abbrechen ist jederzeit möglich; Unfertiges geht in den Papierkorb.

![Teilen: Vorschau mit Anzahl der Teile und Zielordner](bilder/22-teilen.png)

## 9f. Komprimieren: Dateien zu ZIP packen

Der Baustein **Komprimieren** packt Dateien und Ordner zu einer ZIP-Datei. Es wird nichts überschrieben, und die Originale bleiben: Gibt es den Namen schon, heißt das neue ZIP „Name 2.zip“.

![Komprimieren: gewählter Ordner, Optionen, Vorschau und der Knopf zum Packen](bilder/20-komprimieren.png)

1. **Dateien und Ordner wählen …**. Ohne weitere Angabe landet das ZIP **am selben Ort**, neben den gewählten Dateien. Für einen anderen Platz: **Anderer Ordner …** (mit ✕ wieder zurück). Liegen die Dateien in verschiedenen Ordnern, musst du einen Ordner wählen. Der Zielordner darf nicht in einer der gewählten Quellen liegen. Unter **Name des Archivs** kannst du dem ZIP einen eigenen Namen geben; „.zip“ kommt von selbst dazu. Ohne Angabe heißt es wie die gewählte Datei bzw. „Archiv“. Gibt es den Namen schon, wird eine Zahl angehängt.
2. **Für Windows aufräumen** (eingeschaltet): lässt Mac-Hilfsdateien weg (`.DS_Store`, `._`-Dateien, `__MACOSX`). Sonst sehen Windows-Nutzer lauter fremde Dateien im ZIP.
3. **Mit Passwort verschlüsseln (AES-256):** verschlüsselt den Inhalt. Die Dateinamen bleiben sichtbar. Das Passwort wird zweimal eingegeben und nirgends gespeichert; ohne Passwort ist der Inhalt nicht zu retten. Der Windows-Explorer kann solche ZIPs nicht öffnen, dafür braucht man 7-Zip oder WinZip. Der Finder fragt auf neueren macOS-Versionen nach dem Passwort. Mit Passwort müssen alle gewählten Dateien im selben Ordner liegen. Entpacken kannst du sie in Ordnerwerk mit dem Baustein **Archive**.
4. **Gleich in Teile zerlegen:** schneidet das ZIP in Stücke (z. B. 700 MB oder 4 GB), etwa für Mail, USB-Stick oder FAT32. Das Ergebnis ist ein Ordner wie im Baustein „Teilen“ und lässt sich dort wieder zusammenfügen. Ist das ZIP kleiner als ein Teil, bleibt es ganz.
5. **Am selben Ort packen …** bzw. **Packen …** zeigt vorher, wie viele Einträge gepackt werden, und fragt noch einmal nach. **Rückgängig** legt das Ergebnis in den Papierkorb, aber nur, wenn es unverändert ist.

**Fortschritt:** Beim Packen zeigt ein Balken die Prozentzahl und wie viel von der gesamten Größe schon verarbeitet ist. Nach einigen Sekunden kommt die geschätzte Restzeit dazu; sie wird genauer, je länger es läuft, und schwankt auf einem Netzlaufwerk etwas. Vorher siehst du „Dateien werden gezählt“, am Ende „ZIP wird fertig geschrieben“ und gegebenenfalls „Wird in Teile zerlegt“. **Abbrechen** geht jederzeit, dabei bleibt nichts zurück.

Gepackt wird mit dem Systemwerkzeug `bsdtar` (große ZIPs über 4 GB und über 100.000 Dateien sind getestet), mit Passwort mit 7-Zip.

**Originale löschen:** Das macht Ordnerwerk beim Packen nie. Wenn du Platz brauchst, prüfe das ZIP (zum Beispiel mit **Archive**) und lösche die Originale danach selbst im Finder oder im **Commander**. Der Knopf „Packen und Originale löschen“ aus Version 1.7.0 wurde wieder entfernt.

## 10. Commander: zwei Ordner nebeneinander

Der Baustein **Commander** zeigt zwei Ordner nebeneinander (links und rechts), wie die klassischen Zwei-Fenster-Dateimanager. Du kopierst, verschiebst, benennst um, legst Ordner an und räumst auf, am liebsten mit der Tastatur. Die Maus geht auch. Der Commander verändert nur, was du ausdrücklich bestätigst, und **löscht nie etwas endgültig**, mit einer Ausnahme beim Verschieben (siehe unten).

### Der Aufbau

- Oben in jedem Panel stehen **Ort** (Ordner-Symbol: Benutzerordner, Schreibtisch, Laufwerke, zuletzt besucht), **Zurück/Vor** und der **Pfad**. Mit **⌘L** tippst du einen Pfad ein.
- In der Mitte die Liste mit **Name, Größe, Geändert**. Ein Klick auf die Spaltenüberschrift sortiert. Ordner stehen zuerst. Das **aktive** Panel hat oben eine Linie in der Akzentfarbe des Systems.
- Unter dem Panel zeigt eine Zeile, wie viele Einträge **markiert** sind und wie viel Platz frei ist. Darunter steht die **Leiste mit den Funktionstasten** (F2 bis F10). Jede Zelle ist anklickbar und grau, wenn der Befehl gerade nicht geht.

> Auf Mac-Tastaturen sind F-Tasten oft Helligkeit und Lautstärke. Halte **fn** dazu (zum Beispiel **fn+F5**), oder stelle in den Systemeinstellungen unter Tastatur ein, dass F-Tasten Standardtasten sind. Alle Befehle stehen auch im Menü **Commander** in der Menüleiste.

### Bewegen und markieren

| Taste | Wirkung |
|---|---|
| **↑ ↓**, **Pos1**, **Ende**, **Bild↑/↓** | Cursor bewegen |
| **Tab** | Zum anderen Panel wechseln |
| **Enter** (oder Doppelklick) | Ordner betreten; auf einer Datei: öffnen |
| **⌘↓** / **⌘↑** oder **Rück** | Ordner betreten (auch Pakete wie `.app`) / eine Ebene nach oben |
| **⌘[** / **⌘]** | Zurück / Vor im Verlauf des Panels |
| **Leertaste** | Eintrag markieren, Cursor eine Zeile weiter |
| **⇧↑ / ⇧↓** | Bereich markieren |
| **⌘A**, **\***, **+**, **−** | Alle markieren, Markierung umkehren, nach Muster markieren (`*.jpg`), Markierung nach Muster aufheben |
| **⌘⇧.** | Versteckte Dateien zeigen |
| **⌥⌘1 … ⌥⌘4** | Sortieren nach Name, Endung, Größe, Datum |
| **⌘R** | Neu einlesen |

**Schnellsuche:** Tippe einfach los. Der Cursor springt zum ersten Eintrag, der so beginnt. Solange du tippst (bis etwa eineinhalb Sekunden Pause), sind **Leertaste, +, − und \*** Zeichen der Suche („Mein Foto“) und lösen nichts aus. Auch Tottasten (´ + e) und Eingabemethoden für Japanisch oder Chinesisch funktionieren. **Esc** beendet die Suche. Buchstaben lösen nie einen Befehl aus.

Befehle wirken auf die **markierten** Einträge des aktiven Panels, und wenn nichts markiert ist, auf den Eintrag unter dem Cursor. Die Markierung gilt nur für den Ordner, den du gerade siehst.

### Ansehen, Öffnen, Info

- **F3 (Ansehen, auch ⌘Y)** zeigt eine Datei in der **Schnellansicht** des Macs (wie Leertaste im Finder). Bei einem **Ordner** öffnet F3 das **Info-Blatt** und rechnet die **Ordnergröße** aus. Das kann bei großen Ordnern dauern; **Abbrechen** beendet die Rechnung und zeigt den Zwischenstand. Eingebundene Laufwerke im Ordner werden nicht mitgezählt, Links nicht verfolgt.
- **F4 (Öffnen)** und **Enter** auf einer Datei öffnen sie mit dem Programm, das der Mac dafür vorsieht. **Programme** (`.app`, Installer, ausführbare Dateien) und **Skripte** (zum Beispiel `.sh`, `.py`, `.command`) öffnet der Commander **nur nach Rückfrage**. Der Standardknopf ist dort **Abbrechen**, und die Rückfrage reagiert erst nach einem Moment, damit ein schnelles „F4, Enter“ nie etwas startet.
- **Rechtsklick** auf einen Eintrag öffnet das **Kontextmenü**: Öffnen, Ansehen, in das andere Panel kopieren oder verschieben, Umbenennen, In den Papierkorb, **Komprimieren …**, **Im Finder zeigen**, **Pfad kopieren**, **Terminal hier öffnen** (öffnet das Terminal im Ordner unter dem Cursor, sonst im Ordner des Panels), **Informationen**. Wer auf einen nicht markierten Eintrag klickt, hebt die übrige Markierung auf, damit das Menü genau auf das wirkt, was du angeklickt hast.

### Komprimieren aus dem Commander

Markiere Ordner oder Dateien (oder stelle den Cursor darauf) und klicke unten auf **Komprimieren** (auch im Rechtsklick-Menü und unter **Commander → Markierte komprimieren …**). Die Seite **Komprimieren** (Abschnitt 9f) öffnet sich mit dieser Auswahl. Dort kannst du einen Namen angeben oder gleich auf **Am selben Ort packen …** klicken. Gepackt wird erst nach deiner Bestätigung.

### Kopieren und Verschieben (F5, F6)

1. Markiere Einträge im aktiven Panel. Das **andere Panel** ist das Ziel (du kannst den Zielpfad im Blatt ändern).
2. **F5** kopiert, **F6** verschiebt, und zwar **sofort**, ohne Rückfrage. Nur wenn etwas zu entscheiden ist, erscheint ein **Blatt**: bei gleichen Namen am Ziel (Konflikt), bei Dateien, die erst aus iCloud geladen werden müssen, bei Systemordnern und bei zu wenig Platz. Fortschritt und Ergebnis siehst du unter den Panels, und über **⌘Z** oder **F10** nimmst du die letzte Aktion zurück.
3. **Gleiche Namen am Ziel** sind **Konflikte**. Das Blatt führt sie auf. Wähle je Eintrag **Überspringen** (Standard), **Beide behalten** (die neue Datei heißt „Name 2“) oder **Ersetzen**. Ordner mit gleichem Namen werden zusammengeführt; ein Ordner wird nie durch eine Datei ersetzt.
4. Ein Fortschrittsblatt zeigt den Lauf. **Abbrechen** beendet sauber: was fertig ist, bleibt fertig, der laufende Eintrag wird verworfen.
5. Danach steht unter den Panels eine Karte mit dem Ergebnis und dem Knopf **Rückgängig**.

Verschieben auf demselben Laufwerk benennt nur um. Zwischen **zwei Laufwerken** wird erst kopiert, die Kopie geprüft und auf die Platte geschrieben, und **erst dann** kommt das Original in den Papierkorb. Bricht etwas ab, bleibt das Original unberührt.

**Ausnahme: Laufwerk ohne Papierkorb.** Netzlaufwerke (zum Beispiel SMB-Freigaben von einem NAS) haben oft keinen Papierkorb. Verschiebst du von so einem Laufwerk auf ein anderes, zeigt das Fenster vorher einen roten Hinweis. Nach dem geprüften Kopieren wird das Original dann **endgültig gelöscht**. Dasselbe gilt für **F8 (Papierkorb)** auf einem Laufwerk ohne Papierkorb: Die Einträge werden nach der Bestätigung endgültig gelöscht. Das lässt sich nicht rückgängig machen. Die Kopie liegt zu diesem Zeitpunkt schon am Ziel.

**Drag-and-drop:** Du kannst markierte Zeilen auf das andere Panel oder auf einen Ordner ziehen. Das kopiert (mit **⌘** gedrückt: Verschieben) und läuft wie F5 und F6 sofort, solange nichts zu entscheiden ist. Nach außen, zum Beispiel in den Finder, gibt der Commander nur Kopien ab.

### Ersetzen

**Ersetzen** ist die einzige Wahl, die eine vorhandene Datei am Ziel verdrängt. Die alte Datei geht dabei **zuerst in den Papierkorb**, dann wird die neue an ihre Stelle gesetzt, und der Commander merkt sich, wo die alte liegt. „**Alle ersetzen**“ fragt ein zweites Mal nach, mit der Zahl. Ersetzen ist gesperrt, wenn das Laufwerk keinen Papierkorb hat (zum Beispiel manche USB-Sticks und Netzlaufwerke), und für **dieselbe Datei** sowie bei **Datei gegen Ordner**. Standard bleibt immer Überspringen.

### Umbenennen, Ordner anlegen, Papierkorb (F2, F7, F8)

- **F2** (oder **⇧F6**) benennt den Eintrag unter dem Cursor um. Es wird nie etwas ersetzt; ist der Name belegt oder ungültig (leer, mit `/` oder `:`), sagt das Blatt es sofort.
- **F7** legt einen Ordner im Ordner des aktiven Panels an.
- **F8** legt die markierten Einträge in den **Papierkorb des Macs**. Es geschieht sofort und lässt sich mit ⌘Z zurücknehmen. Endgültig gelöscht wird nur auf Laufwerken ohne Papierkorb, mit rotem Hinweis vorher (siehe oben). Hat sich ein Ordner seit dem Hinweis geändert, bleibt er stehen. Im Papierkorb selbst ist F8 gesperrt; Dateien **herausholen** geht dort mit Kopieren (F5).
- Der **Papierkorb** wird dabei vom Mac verwaltet. Ordnerwerk kann nicht zusagen, dass die Funktion „Zurücklegen“ im Finder funktioniert. Der Weg zurück ist **Rückgängig** im Commander, das sich den Ort im Papierkorb merkt. Wurde der Papierkorb inzwischen geleert, steht das dort: „nicht mehr zurückholbar“.

### Rückgängig (F10, ⌘Z) und Verlauf

- **F10** und **⌘Z** nehmen die **letzte Aktion dieser Sitzung** zurück, also seit du Ordnerwerk gestartet hast. Danach fragt der Commander nach. In einem Textfeld (Pfad, Name) gilt ⌘Z wie gewohnt für den Text.
- Ältere Aktionen stehen im **Verlauf** (Knopf oben rechts, oder Menü **Commander → Verlauf**). Dort nimmst du sie einzeln zurück. Der Verlauf hält die letzten 50 Aktionen, nicht älter als 30 Tage.
- Rückgängig geht **rückwärts** in der Reihenfolge der Aktion und **überschreibt nie**: Ist der alte Platz belegt oder wurde die Datei inzwischen geändert, bleibt der Eintrag stehen und wird als „nicht zurückgenommen“ gemeldet. Eine kopierte Datei geht dabei in den Papierkorb, die Quelle bleibt. Bei „ersetzt“ kommt die alte Datei aus dem Papierkorb zurück.
- Bricht der Mac oder die App mitten in einer Aktion ab, erscheint beim nächsten Start ein Hinweis **„Unterbrochene Aktion“**. Der Commander ordnet ein, was passiert ist, und bietet nur sichere Schritte an (Reste in den Papierkorb legen, Ersetzen fertigstellen oder die alte Fassung zurückholen). Er tut nichts von selbst.

### Vergleichen (F9)

**F9** vergleicht den Ordner des aktiven Panels mit dem des anderen und **markiert** die Unterschiede: neue, geänderte oder nur hier vorhandene Dateien (Menü **Commander → Vergleichen**). Gleich große Dateien lassen sich auf Wunsch mit Prüfsumme vergleichen. Der Vergleich ändert nichts.

### Suchen (⌘F)

**⌘F** (oder **Commander → Suchen …**) öffnet die Suche. Sie sucht im Ordner des aktiven Panels und in allen Unterordnern und **ändert nichts**.

- **Name:** ein Teil des Namens oder ein Muster (`*` für beliebig viele Zeichen, `?` für eines, zum Beispiel `Rechnung*.pdf`). Groß-/Kleinschreibung und Akzente zählen nicht.
- **Text in der Datei:** sucht im Inhalt von Textdateien bis 20 MB. Programme, Bilder und andere Binärdateien werden dabei übersprungen.
- **Filter:** nur Dateien oder nur Ordner, Größe von/bis (in MB), geändert von/bis, Versteckte mit einbeziehen.
- Die Treffer erscheinen während der Suche in der Liste (höchstens 5000). **Zum Ordner** (oder Doppelklick) springt das aktive Panel in den Ordner des Treffers und setzt den Cursor darauf. Von dort aus kopierst, verschiebst und löschst du wie gewohnt. Die Lupe zeigt den Treffer im Finder.
- Verknüpfungen werden nicht verfolgt, und in Programme (`.app`) wird nicht hineingesucht.

![Suche im Commander mit Trefferliste](bilder/23-commander-suche.png)

### Prüfsummen (SHA-256)

Markiere eine oder mehrere Dateien (oder stelle den Cursor darauf) und wähle im Menü **Commander → Prüfsummen …** oder im Rechtsklick-Menü **Prüfsummen**. Das Blatt rechnet die SHA-256-Summe jeder Datei aus (bis zu 20 Dateien, mit Fortschritt und Abbrechen). Sind **zwei oder mehr Dateien** gewählt, steht unten, ob alle Summen **gleich** sind; gleiche Summen heißen: gleicher Inhalt. Auf einer Download-Seite steht oft eine Summe: Füge sie im Feld darunter ein, dann zeigt jede Datei **passt** oder **passt nicht**. Die Summe darf auch als `sha256:…` oder mit Dateinamen dahinter eingefügt werden. **Summen kopieren** legt sie als Text in die Zwischenablage. Ordner, Links und Pakete werden ausgelassen. Das Blatt liest nur und verändert nichts.

### Betrachter (⌥⌘Y)

Stelle den Cursor im Commander auf eine Datei und drücke **⌥⌘Y** (oder wähle **Commander → Im Betrachter öffnen**, oder im Rechtsklick-Menü **Im Betrachter öffnen**). Es öffnet sich das Betrachter-Fenster und zeigt die Datei groß. Solange oben **Folgt dem Commander** steht, zeigt es immer die Datei unter dem Cursor. Sonst funktioniert es wie in Abschnitt 10a. **F3 und ⌘Y** öffnen weiter die schwebende Schnellansicht, die sich schließt, wenn du wegklickst.

### Sicherheitsregeln

- Es läuft immer nur **eine** verändernde Aktion. Auch die anderen Bausteine starten nicht, solange eine läuft.
- **Geschützt** sind Systemordner (`/System`, `/Library`, `/Applications` selbst, der Benutzerordner selbst, `~/Library` und Ähnliche) und die **Wurzel jedes Laufwerks**: Diese Einträge verschiebt, benennt und löscht der Commander nie. Inhalte in `/Applications`, `/Library` und `~/Library` verändert er nur nach einer zusätzlichen Warnung. Im **Inneren eines Pakets** (`.app` und Ähnliches) ist nichts veränderbar.
- Verknüpfungen (Symlinks) werden **nie verfolgt**: Der Commander arbeitet mit dem Link selbst. Eingebundene Laufwerke innerhalb eines Ordners werden nicht betreten.
- Vor dem Verändern prüft der Commander noch einmal, ob die Quelle unverändert ist. Sonst überspringt er den Eintrag und nennt den Grund im Bericht.
- Beendest du Ordnerwerk mit **⌘Q** mitten in einem Lauf, fragt die App und bricht sauber ab.
- Der Commander braucht keine Administratorrechte. Fehlt der **Festplattenvollzugriff**, zeigt das Panel eine Karte mit dem Weg zu den Einstellungen (Abschnitt 2).

## 10a. Betrachter: Bilder und Videos ansehen

In der Seitenleiste steht unter **Dateimanager** der Eintrag **Betrachter**. Links siehst du den Ordnerbaum (Favoriten wie Bilder und Downloads, darunter alle Laufwerke, auch dein NAS), rechts alle Bilder, Videos und PDFs des gewählten Ordners als „Wasserfall“: dicht gepackt und im echten Seitenverhältnis. Vorbild für Aussehen und Bedienung ist das Programm [FlowVision](https://github.com/netdcy/FlowVision).

Die linke Spalte kannst du am Trenner breiter oder schmaler ziehen; die App merkt sich die Breite.

![Betrachter mit Ordnerbaum und Vorschaubildern](bilder/24-betrachter.png)

- **Ordner wählen:** links anklicken (mit dem Pfeil davor aufklappen), oder einen Ordner oder eine Datei auf das Fenster ziehen. Der zuletzt benutzte Ordner wird gemerkt, beim ersten Mal erscheint „Bilder“.
- **Mit Unterordnern** zeigt alles aus allen Ordnern darunter zusammen. Versteckte Dateien, Programme und die Foto-Mediathek werden nicht durchsucht. Es werden höchstens 30.000 Dateien gezeigt.
- Mit dem **Schieberegler** stellst du die Größe der Vorschaubilder ein. **Neu laden** (⌘R) liest den Ordner noch einmal.
- **Doppelklick** (oder Eingabe und Leertaste) zeigt eine Datei groß. Mit den **Pfeiltasten** blätterst du, **Esc** oder **Übersicht** geht zurück.
- **Vergrößern:** mit zwei Fingern auf dem Trackpad, mit den Lupen-Knöpfen oder ⌘+ / ⌘− / ⌘0. Ein Doppelklick auf das große Bild wechselt zwischen „ganz“ und vergrößert, mit der Maus verschiebst du den Ausschnitt.

![Ein Bild groß im Betrachter](bilder/25-betrachter-gross.png)

- Angezeigt wird, was macOS selbst kann, auch **RAW-Fotos**. Videos laufen direkt im Fenster (Leertaste: Pause). Manche Videoformate (zum Beispiel MKV) kann macOS nicht abspielen.
- Dateien, die **nur in iCloud** liegen, lädt der Betrachter nicht herunter (Wolken-Zeichen). Lade sie zuerst im Finder.
- Der Betrachter löscht und verschiebt nichts. Geändert werden Dateien nur, wenn du ihre Metadaten bearbeitest und das Schreiben bestätigst (Abschnitt 10b).
- Das eigene Fenster öffnest du auch über das Symbol in der Menüleiste. Dort schaltet die **Stecknadel** „Immer im Vordergrund“ ein.

## 10b. Bild-Metadaten: ansehen und bearbeiten

Metadaten sind die Angaben, die in einem Foto mitgespeichert sind: Aufnahmedatum, Kamera, Titel, Stichwörter, Ort, Urheber und mehr. Du findest sie im **Betrachter**.

### Ansehen

Der Knopf **Metadaten** (ⓘ, **⌥⌘I**) blendet rechts die Angaben zur gezeigten Datei ein: die Felder, eine Suche darin und unter **Unstimmigkeiten** Werte, die sich widersprechen. Ein Hinweis erscheint, wenn die Datei **Standort** oder **Seriennummern** enthält. Ansehen verändert nichts.

### Bearbeiten

1. Markiere die Bilder (**⌘-Klick** für mehrere, **⌘A** für alle) und klicke auf **Metadaten bearbeiten** (**⌥⌘E**). Aus dem **Commander** geht es genauso: Dateien markieren, dann **Metadaten bearbeiten …** im Kontextmenü (Rechtsklick) oder im Menü **Commander**. Ordner werden dabei nicht mitgenommen.
2. Trage ein, was sich ändern soll. Für jedes Feld wählst du zum Beispiel „Setzen“, „Leeren“ oder bei Stichwörtern „Hinzufügen“. Alles andere bleibt, wie es ist.
3. **Vorschau** zeigt je Datei, was sich ändert und was übersprungen wird (mit Grund).
4. **Schreiben** fragt noch einmal nach. Danach siehst du einen Bericht.

#### Werte je Bild: die Tabelle

Oben im Blatt wechselst du zwischen **Felder** (gilt für alle Bilder) und **Tabelle** (eine Zeile je Bild, nach Dateiname sortiert). In der Tabelle trägst du **Blende, Brennweite, Titel und Beschreibung** einzeln ein. **Tab** springt zur nächsten Zelle (**⇧Tab** zurück), die **Eingabetaste** eine Zeile tiefer. Eine leere Zelle übernimmt, was unter „Felder“ steht; das siehst du grau in der Zelle. Zahlen gibst du mit Komma oder Punkt ein. Ungültige Werte sind rot, unter der Tabelle steht warum, und **Vorschau** bleibt gesperrt.

Das **Titelmuster** über der Tabelle benennt viele Bilder auf einmal, zum Beispiel „Italien 1978 – Bild {Nr}“. `{Nr}` ist eine laufende Nummer (mit **Startwert** und **Stellen**, etwa 01, 02 …), `{Dateiname}` der Name ohne Endung. Das Muster gilt vor dem Feld „Titel“, eine ausgefüllte Titel-Zelle vor dem Muster. Dateien derselben Aufnahme (gleicher Ordner, gleicher Name vor der Endung, etwa RAW und JPEG) bekommen dieselbe `{Nr}`, die nächste Aufnahme die nächste Zahl. Teilen sich zwei gewählte Dateien dasselbe Ziel (etwa dieselbe Begleitdatei) und hätten verschiedene Werte, wird keine von beiden geschrieben; die Vorschau sagt das.

#### Sätze

Mit **Als neuen Satz sichern …** speicherst du, was gerade unter „Felder“ steht. Ein Satz merkt sich keine Blende, keine Werte aus der Tabelle, kein Titelmuster, kein „Leeren“ und beim Datum nur das Jahr; Ordnerwerk sagt nach dem Sichern, was nicht enthalten ist.

Wiederkehrende Angaben (Kameras, Objektive, Filme, Entwicklungen und ganze **Sätze**, praktisch für eingescannte Filme) legst du unter **Einstellungen → Metadaten** an. Dort kannst du sie auch exportieren und importieren.

Manche Formate werden nur gelesen. Dort legt Ordnerwerk, wo möglich, eine **Begleitdatei (.xmp)** neben das Bild; Programme wie Lightroom lesen sie, die Mac-App „Fotos“ nicht.

### Sicherung und Rückgängig

- Vor jeder Änderung bleibt das **Original als Sicherung** im Ordner `.ordnerwerk-sicherung` neben der Datei. Er ist im Finder unsichtbar (**⌘⇧.** zeigt ihn). Sicherungen belegen Platz und werden **nie von allein gelöscht**. Unter **Einstellungen → Metadaten schreiben** siehst du, wie viel es ist, und kannst sie in den Papierkorb legen; danach gibt es dafür kein Rückgängig mehr.
- **Rückgängig …** im Bericht holt die Originale zurück, solange die Datei seitdem nicht geändert wurde. Die geschriebene Fassung geht in den Papierkorb; hat das Laufwerk keinen (NAS), bleibt sie im Ordner `.ordnerwerk-sicherung`.
- Wird ein Lauf unterbrochen (Absturz, Stromausfall, Netzlaufwerk weg), zeigt Ordnerwerk beim nächsten Mal den **unterbrochenen Lauf** an und sagt, was mit jeder Datei ist. Es entscheidet nichts von allein.

Probiere es beim ersten Mal mit **Kopien** einiger Bilder aus.

## 11. Wie sicher ist das?

- Ordnerwerk arbeitet nur **von der Quelle zum Ziel**. Die Quelle wird nie verändert.
- Alle Löschvorgänge sind begrenzt und gehen zuerst in den Papierkorb im Ziel.
- **Duplikate** und leere Ordner beim **Zusammenführen** gehen nur in den Papierkorb des Macs, nie endgültig gelöscht. Beides zeigt vorher eine Vorschau und fragt nach.
- Trotzdem gilt wie bei jedem Backup: **Eine einzige Kopie ist kein Backup.** Halte ein zweites Backup an einem anderen Ort und prüfe ab und zu, ob sich Dateien wirklich zurückholen lassen.

## 12. Das rsync in der App

Ordnerwerk bringt **rsync 3.5.2** mit. Im Auftrag siehst du Pfad und Version, daneben „mitgeliefert“, unter **Weitere Einstellungen → Technik (rsync)**. Der Knopf **Testen** prüft es. Du musst nichts installieren. Auf Macs, die rsync in den Einstellungen anders eingetragen haben, kannst du den Pfad leeren, dann nimmt die App wieder das eigene.

Für ZIP mit Passwort ist außerdem **7-Zip 26.06** (Igor Pavlov, nur Apple Silicon, GNU LGPL, siehe [7-zip.org](https://7-zip.org)) eingebaut. Der RAR-Teil von 7-Zip darf nicht zum Bau eines RAR-kompatiblen Packers verwendet werden. Der Lizenztext liegt im Programmpaket und im Info-Fenster steht der Hinweis.

## 13. Was noch nicht geht

- Bei **Server-Zielen (SSH)** gibt es nur Vergleichen und Kopieren (siehe Abschnitt 5f). Exakte Kopie, Stände, Wiederherstellen und Backup prüfen arbeiten mit Zielen auf dem Mac, einer Platte oder einem eingebundenen Netzlaufwerk.
- Eine Mail bei Fehlern gibt es nicht; die Mitteilung kommt über die Mitteilungszentrale des Macs.
- Alte Stände räumt Ordnerwerk nicht von selbst auf; das machst du im Baustein **Wiederherstellen** von Hand.
- Den Stand findest du im [Projektplan](../PROJEKTPLAN.md).

## 14. Einstellungen und Sprache

Im Menü **Ordnerwerk → Einstellungen …** (oder mit **⌘,**) öffnet sich ein kleines Fenster. Dort wählst du die **Sprache**: Systemsprache (Standard), Deutsch, English, Français, Español oder Italiano. Die Systemsprache folgt der Sprache deines Macs. Die neue Sprache gilt nach einem Neustart; dafür gibt es im Fenster den Knopf **Jetzt neu starten**. Deine Aufträge und Daten bleiben dabei unverändert. Einen rsync-Pfad musst du nicht einstellen, rsync ist in der App eingebaut.

## 15. Updates

Ab Version 0.6.0 kann sich Ordnerwerk selbst aktualisieren. Wer eine ältere Version hat, lädt die neue **einmal von Hand** (Abschnitt 1), danach nicht mehr.

- **Beim ersten Start** fragt Ordnerwerk, ob es automatisch nach Updates suchen soll. Du kannst ruhig Nein sagen und später selbst suchen.
- **Selbst suchen:** Menü **Hilfe → Nach Updates suchen …**.
- **Ein- und ausschalten:** **Einstellungen** (⌘,) → **Updates** → „Täglich automatisch nach Updates suchen“. Dort steht auch, wann zuletzt gesucht wurde.
- **Installiert wird nur, wenn du zustimmst.** Ordnerwerk spielt nichts still ein.
- **Läuft gerade ein Auftrag**, wartet das Update, bis er fertig ist.
- **Sicherheit:** Jedes Update und die Liste der Versionen sind unterschrieben. Stimmt die Unterschrift nicht, wird nichts installiert.
- **Was dabei übertragen wird:** Ordnerwerk ruft die Liste der Versionen und gegebenenfalls das Update von lurohome.de ab. Ein Systemprofil deines Macs (Modell, Speicher und so weiter) wird nicht mitgeschickt. Wie bei jedem Abruf sieht der Webserver deine IP-Adresse und technische Angaben der Anfrage, etwa Programmname und Version.

Klappt es nicht:

- Die App muss in **Programme** liegen (nicht im Download-Ordner oder auf dem Schreibtisch).
- In den Einstellungen unter **Updates** steht, was beim letzten Mal schiefging. Ohne Internet findet Ordnerwerk keine Updates, sonst läuft alles normal weiter.
- Notfalls lädst du die neue Version von Hand (Abschnitt 1).

## 16. Wo liegen meine Daten?

Aufträge, Verlauf (`Verlauf/`), Protokolle und das Rückgängig-Protokoll des Zusammenführens liegen unter `~/Library/Application Support/Ordnerwerk/`. Passwörter oder Zugangsdaten speichert die App nicht.

## 17. Hilfe und Fehler

- **„Bitte zuerst vergleichen …“:** Vorschau fehlt oder ist älter als 15 Minuten. Neu vergleichen.
- **„Der Vergleich hatte Fehler, die Exakte Kopie ist gesperrt“:** meist fehlt der Festplattenvollzugriff (Abschnitt 2).
- **„Das Ziel ist noch nicht markiert“:** erst einmal **Kopieren**.
- **„Dieses Ziel ist gesperrt“:** einen Unterordner als Ziel nehmen.
- **„Löschen wurde gestoppt …“:** das Ziel hat sich seit dem Vergleich geändert. Neu vergleichen.

Fragen oder Fehler: [GitHub-Issues](https://github.com/luro611/ordnerwerk/issues) oder info(at)lurohome.de.

## Lizenz

GPL-3.0. Enthält rsync 3.5.2 (GPL-3.0), Quelltext unter `Vendor/rsync/`, und Sparkle 2.10.1 für die Updates (MIT-Lizenz, Text unter `Vendor/Sparkle/LICENSE`).
