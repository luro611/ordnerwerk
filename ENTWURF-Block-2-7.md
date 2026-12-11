# Entwurf Block 2+7 (11.12.2026): Zuverlässige Zeitpläne (zur Freigabe durch Lutz)

Version 1.3.0. Risiko mittel: Es wird nur kopiert (nie gelöscht), aber die Startregeln im System (LaunchAgents) ändern sich für alle Aufträge mit Zeitplan.

## Teil A: Nachholen (Nummer 2)

**Problem heute:** War der Mac zur Planzeit aus, fällt der Lauf still aus. Fehlte das Ziel (Platte nicht dran, NAS nicht verbunden), steht „Ziel fehlt“ im Verlauf und es passiert bis zum nächsten Termin nichts.

**Neu:** Jeder Zeitplan hat einen Schalter **„Nachholen“** (Standard: an, auch für bestehende Pläne). Der LaunchAgent startet dann zusätzlich beim Anmelden und bei Täglich/Wöchentlich alle 30 Minuten (`RunAtLoad`, `StartInterval 1800`) mit dem Zusatz `--nachholen`. Bei jedem solchen Start entscheidet die App selbst (reine, getestete Funktion):
1. Letzter Plantermin T (≤ jetzt). Kein T, T liegt vor dem Einschalten des Plans, oder T ist älter als **36 Stunden** (stündlich: immer nur der letzte Termin): nichts tun, ohne Eintrag im Verlauf.
2. Gibt es seit T einen Lauf mit Ergebnis „OK“ (auch von Hand): nichts tun.
3. Gab es seit T einen Fehler oder Abbruch: **nicht** automatisch wiederholen (keine Endlosschleife bei echten Fehlern).
4. Sonst (nichts gelaufen, „Ziel fehlt“ oder „übersprungen“): Lauf versuchen. Ist das Ziel weiter weg, wird **nur der erste** „Ziel fehlt“ seit T im Verlauf eingetragen und gemeldet, die Wiederholungen bleiben still. Sobald das Ziel da ist, läuft der Lauf und ist ein normaler Eintrag.
Alle Schutzregeln des Kopierens bleiben (Notbremse, Aktionssperre, nie löschen). „Jetzt ausführen“ ändert sich nicht.

## Teil B: Netzlaufwerk vor dem Lauf verbinden (Nummer 7)

- Im Auftrag (unter „Mehr“) neues Feld **„Netzlaufwerk automatisch verbinden“**: Adresse `smb://nas.local/Freigabe`. Nur `smb://`, ohne Benutzer und Passwort in der Adresse (so eine Adresse wird abgelehnt).
- **Zugangsdaten nur im Schlüsselbund:** Ordnerwerk speichert und liest kein Passwort. Der Mac verbindet mit dem Eintrag, den du im Finder einmal angelegt hast („Verbinden als …“, Haken „Passwort im Schlüsselbund sichern“). Ohne gespeicherten Eintrag fragt die App im Hintergrund nicht, der Lauf endet wie heute mit „Ziel fehlt“. Ein Knopf „Verbindung testen“ zeigt das Ergebnis und erklärt es in einfachem Deutsch.
- Vor dem Lauf (geplant und „Jetzt ausführen“): Fehlt Quelle oder Ziel, wird einmal verbunden (höchstens 20 Sekunden, ohne Fenster, ohne Passwortabfrage, über `NetFS`), dann wird das Ziel erneut geprüft. Getrennt wird nach dem Lauf **nicht**.
- Gespeichert wird nur die Adresse im Auftrag (kein Geheimnis). Es wird nichts anderes gemountet als diese Adresse.
- Grenze: Ich kann das Verbinden ohne echtes NAS nicht vollständig testen. Die Logik und die Adressprüfung bekommen Tests; **Lutz prüft einmal von Hand an seinem NAS**.

## Teil C: Restliche Pluralformen
Rund 25 weitere Texte („1 Eintrag/Datei/Link/Teil …“, auch mit Verb, z. B. „1 Datei wird übersprungen“) bekommen von Hand geschriebene Einzahlformen in allen 5 Sprachen. Bei Sätzen mit mehreren Zahlen ändert sich nur die erste.

## Umsetzung und Tests
`Zeitplan.swift` (Feld `nachholen`, `aktivSeit`, LaunchAgent-Argumente), neue Datei `Nachholen.swift` (Entscheidung), `NetzLaufwerk.swift` (Adressprüfung, Verbinden mit Zeitgrenze), `GeplanterLauf` (Entscheidung und Verbinden vor der Zielprüfung), `ZeitplanView` und Auftragsseite (Schalter, Feld, Test-Knopf), Texte in 5 Sprachen, Anleitung. Tests: Entscheidung (alle Fälle oben, Zeitgrenzen, Plan neu eingeschaltet), Plist-Inhalt, Adressprüfung (smb ja; Benutzer/Passwort, andere Schemata, Leerzeichen nein), Altdaten ohne die neuen Felder.
