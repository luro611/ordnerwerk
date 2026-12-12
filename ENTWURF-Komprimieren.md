# Entwurf: Komprimieren „am selben Ort“ und „Packen und Originale löschen“ (zur Freigabe durch Lutz)

## Teil A: Am selben Ort packen (Risiko niedrig)
1. **Standard:** Ohne gewählten Zielordner ist der Knopf aktiv und heißt **„Am selben Ort packen“**; das ZIP landet neben den gewählten Dateien. Liegen die Quellen in **verschiedenen Ordnern**, ist ein Zielordner nötig (Hinweis).
2. **Woanders hin:** Knopf **„Anderer Ordner …“** wie heute; ist er gewählt, heißt der Hauptknopf **„Packen“**, ein „×“ setzt zurück auf „am selben Ort“.
3. Nichts wird überschrieben (freier Name wie heute). Ist der Quellordner nicht beschreibbar, Hinweis, anderen Ordner zu wählen.

## Teil B: Packen und Originale löschen (verworfen)

**Verworfen von Lutz am 12.12.2026, nach dem Test von 1.7.0:** Ordnerwerk löscht nie automatisch Originale. Man packt und löscht danach selbst im Finder oder Commander. Die Funktion war nur in 1.7.0 und ist wieder entfernt; geblieben sind die Meldung eines dort unterbrochenen Löschlaufs (`AlterLoeschlauf.swift`) und dass „Rückgängig“ das einzige ZIP nicht wegräumt. Der Text unten ist nur noch die Vorgeschichte.

(Nach der Opus-Prüfung überarbeitet.) Eigener, abgesetzter Knopf **„Packen und Originale löschen …“**, nie der Standard.

**Wann gesperrt** (mit verständlichem Grund)
- Quellen nicht alle im selben Ordner, gleiche Namen oben oder ineinander verschachtelt; Mac-Hilfsdateien ausgeschlossen (Windows-Modus); Teilen in Stücke.
- Cloud-Platzhalter (auch alte `.icloud`), Sonderdateien (z. B. FIFO), Namen, die sich nur in Groß/Klein oder Umlaut-Schreibweise unterscheiden, gesperrte Dateien oder fehlende Schreibrechte.
- Dateisysteme: erlaubt APFS/HFS+ und SMB; FAT/exFAT nur mit Hinweis; WebDAV, FTP, AFP gesperrt. Mediatheken und Apps (`.app`, Fotos, Lightroom) gesperrt.
- Mit Passwort: gesperrt, wenn Dateien erweiterte Attribute oder Ressourcengabeln haben (7-Zip speichert sie nicht).
- Nicht genug Platz: ZIP am Ziel und Prüfkopie **auf dem Startvolume** getrennt geprüft.

**Reihenfolge**
1. Liste aller Einträge per `readdir` mit rohen Namen (auch `._`), Gerät, Inode, Größe, mtime, ctime; Links mit Linkziel.
2. Packen (7-Zip mit `-snl`, Passwort-Wiederholung wie heute). Jede Warnung oder Exit ≠ 0 ⇒ kein Löschen (nicht `Archive.entpacken` verwenden, der hinnimmt das).
3. ZIP mit `F_FULLFSYNC` sichern; zweiter Leser als Gegenprobe (`7zz t` bzw. `bsdtar -t`).
4. Prüfweise auf das Startvolume entpacken und jede Datei lesen (`F_NOCACHE`, `O_NOFOLLOW`): SHA-256 gegen das Original, Links über `readlink`, erweiterte Attribute mitvergleichen. Anzahl, Namen und Struktur müssen stimmen. Es zählt nur die Prüfsumme, nicht die Zeit.
5. **Deutliche Warnung mit Bestätigung:** Originale sind **unwiederbringlich weg** (kein Papierkorb), Erstelldatum und Rechte bleiben nicht erhalten, „Passwort vergessen = alles weg“, Pfad des ZIP, Zeichen die Windows nicht kennt werden genannt. Die **Anzahl der Dateien eintippen**; „Löschen“ ist nie der Standardknopf.
6. **Löschen:** vorher eine Laufliste (Journal) speichern und nach jeder Datei fortschreiben. Je Datei direkt davor: noch dieselbe Datei (Gerät, Inode, Größe, mtime, ctime) und das ZIP noch da und unverändert; gelöscht wird mit `unlinkat` ohne Links zu folgen. Dann leere Ordner von unten (`.DS_Store` darf mit), nur `rmdir`, nie über die gewählten Quellen hinaus. Neues bleibt stehen.
7. Abbruch nur zwischen zwei Dateien, Ruhezustand verhindern, Beenden abfangen. Bericht **„X gelöscht, Y noch da“**, offener Lauf wird beim nächsten Start gezeigt.
8. **Kein „Rückgängig“** (es würde das ZIP, die einzige Kopie, in den Papierkorb legen); höchstens „an den alten Ort entpacken“.

**Vor dem Bau festgelegt:** Tests für Änderung während des Ablaufs, Symlinks, Hardlinks, Datei über 4 GB, NFC/NFD, Abbruch mitten im Löschen.

## Offene Fragen an Lutz
- Zahl eintippen als Bestätigung in Ordnung?
- Ist die Prüfkopie auf dem Startvolume in Ordnung (braucht Platz in Höhe der Quelle)? Vorschlag: ja.

## Danach
Opus prüft den Code vor dem Release.
