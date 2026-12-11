# Entwurf 1.3.1: Betrachter als eigener Punkt (zur Freigabe durch Lutz)

**Ziel:** Der Betrachter ist ein eigener Eintrag in der Seitenleiste mit eigenem Fenster, unabhängig vom Commander. Er hat seine eigene Ordnerwahl.

## Wie es aussieht und funktioniert
1. **Seitenleiste:** Neuer Eintrag **„Betrachter“** im Bereich **Dateimanager**, unter „Commander“. Ein Klick öffnet das Betrachter-Fenster (die Seite selbst zeigt nur einen kurzen Hinweis mit Knopf „Fenster öffnen“, weil das Fenster extra ist).
2. **Ordner wählen:** Im Fenster oben der Knopf **„Ordner wählen …“** (Auswahlfenster). Man kann auch einen **Ordner auf das Fenster oder auf den Seitenleisten-Eintrag ziehen**; ein gezogenes Bild öffnet seinen Ordner und zeigt dieses Bild.
3. **Zuletzt benutzter Ordner** wird gemerkt und beim nächsten Öffnen wieder angezeigt (fehlt er, kommt die Ordnerwahl).
4. **Blättern und Vordergrund wie bisher:** Pfeiltasten, „immer im Vordergrund“, Hinweis bei Dateien nur in iCloud.
5. **Commander-Folgemodus bleibt:** Öffnet man den Betrachter mit ⌥⌘Y, aus dem Menü oder dem Kontextmenü im Commander, folgt er wie heute dem aktiven Panel. Wählt man im Betrachter selbst einen Ordner, folgt er **nicht mehr** dem Commander (Schalter **„Commander folgen“** im Fenster, damit man wieder zurückwechseln kann).
6. Nur Ansehen: keine Datei wird verändert, verschoben oder gelöscht.

## Technik (klein)
- `BetrachterSteuerung` bekommt eine Quelle: `.commander` (wie bisher) oder `.ordner(URL)`; die Dateiliste kommt im zweiten Fall aus dem Ordner (gleiche Regeln: keine Unterordner, sortiert).
- Neuer `Baustein`-Fall `betrachter` mit Hinweisseite; `openWindow` wie bisher.
- Merken über UserDefaults (nur ein Pfad, kein Geheimnis). Zugriff nur lesend; bei Sandbox/Zugriffsrechten bleibt es beim normalen Auswahlfenster.
- Risiko: niedrig (nur Lesen, bestehender Code). Opus-Prüfung nach dem Bau, dann Release.

## Version
Vorschlag **1.3.1, klein vorgezogen** (vor Block 3+4): ein kurzer Block, ein Release. Alternative: mit Block 3+4 als 1.4.0 bündeln (ein Update weniger, aber der Betrachter kommt später).

## Zusatz
Anleitung (Abschnitt Betrachter), Texte in 5 Sprachen, Tests für Quelle/Ordnerliste/Merken.
