# Entwurf Block 3+4 (für Version 1.4.0, zur Freigabe durch Lutz)

Version 1.4.0 enthält erst den **Betrachter als eigenen Seitenleisten-Punkt** (freigegeben, gebaut), danach diesen Block.

## Teil A: Warnung „Backup überfällig“
Heute meldet Ordnerwerk nur, wenn ein Lauf fehlschlägt. Läuft **gar nichts** mehr (Zeitplan aus, Mac lange aus, Platte nie angeschlossen), merkt das niemand. Das soll auffallen.

1. **Regel:** Ein Auftrag mit **eingeschaltetem Zeitplan** gilt als **überfällig**, wenn sein **letzter erfolgreicher Lauf** älter ist als **2 Planabstände** (stündlich: 2 Stunden, täglich: 2 Tage, wöchentlich: 2 Wochen), mindestens aber 24 Stunden. Seit dem Einschalten des Plans wird gerechnet, ein frisch eingeschalteter Plan ist nicht sofort überfällig.
2. **Anzeige:** Roter Hinweis im **Zeitplan** („Letzter erfolgreicher Lauf vor 5 Tagen, überfällig“), ein **Punkt** am Seitenleisten-Eintrag Zeitplan und in der Auftragsliste. Aufträge ohne Zeitplan werden nie als überfällig gemeldet.
3. **Mitteilung:** Einmal pro Tag höchstens, wenn die App oder ein geplanter Lauf gestartet wird und etwas überfällig ist („Backup „Bilder“ ist überfällig“). Pro Auftrag abschaltbar im Zeitplan (Schalter **„Warnen, wenn überfällig“**, Standard an).
4. **Mitteilung bei Erfolg:** gibt es schon (Zeitplan → Mitteilung: Nie, Nur bei Fehlern, Immer). Neu ist nur, dass die Wahl **„Immer“** auch beim Nachholen (1.3.0) greift; sonst ändert sich dort nichts.

## Teil B: Symbol in der Menüleiste
1. **Neu:** Kleines Ordnerwerk-Symbol rechts oben in der Menüleiste (SwiftUI `MenuBarExtra`). **Standard: aus**, einschaltbar in den **Einstellungen** („Symbol in der Menüleiste zeigen“). Die App läuft weiter wie bisher (Dock, Fenster).
2. **Inhalt des Menüs:** pro Auftrag mit Zeitplan eine Zeile mit Status (OK / Fehler / überfällig, letzter Lauf, nächster Start), **Ordnerwerk öffnen**, **Zeitplan öffnen**, **Betrachter öffnen**, **Beenden**. Kein Knopf, der etwas kopiert oder löscht. Das Symbol bekommt einen Punkt, wenn etwas überfällig ist oder der letzte Lauf fehlschlug.
3. Daten kommen aus dem vorhandenen Verlauf und den Aufträgen (nur Lesen).

## Technik
- Reine, getestete Regel `Ueberfaellig.pruefe(plan:letzterErfolg:jetzt:)`, Daten aus `VerlaufSpeicher`.
- Mitteilung über das vorhandene `Mitteilungen`; Merker „zuletzt gemeldet“ je Auftrag in den Einstellungen (nur Datum).
- Neue Felder (`warnenUeberfaellig`) mit `decodeIfPresent`, alte Aufträge bleiben lesbar. Risiko: niedrig (nichts wird kopiert oder gelöscht).

## Offene Fragen an Lutz
- Schwelle „2 Planabstände, mindestens 24 Stunden“ in Ordnung?
- Menüleisten-Symbol **Standard aus** (so wie im Entwurf) oder an?

## Danach
Anleitung, Texte in 5 Sprachen, Tests, eine Opus-Prüfung für den ganzen 1.4.0-Stand (Betrachter und Block 3+4), Release 1.4.0 nach CLAUDE.md.
