# Entwurf Block 1 + 8 (11.12.2026, zur Freigabe durch Lutz)

## Block 1: Kleinigkeiten (Risiko niedrig)
1. Pluralformen: „%lld Einträge“ in `Localizable.xcstrings` auf Plural-Varianten (eine/andere) umstellen, in allen 5 Sprachen (de, en, fr, es, it). Zählt alle Stellen mit „Einträge/Entries/…“.
2. Seitenleistenfuß verdeckt bei Mindesthöhe „Commander“: Fuß so bauen, dass die Liste darüber scrollt (oder Fuß kleiner), Mindestfenster 1020x620 prüfen.
3. Prüfen (nicht blind ändern): Papierkorb-Knopf in den Auftragslisten, echter Update-Dialog (Handprüfung, Ergebnis melden).
Tests: Plural-Test je Sprache (1 und 2), Layout am Bild geprüft.

## Block 8: Betrachter (Risiko niedrig, nur lesen)
- Eigenes Fenster „Betrachter“ (SwiftUI-Fenster, `QLPreviewView` aus QuickLookUI): Bilder, PDF, Video, Text, Office ohne eigenen Code.
- Folgt der Auswahl im **aktiven Panel** des Commanders (Cursor wechselt, Betrachter zeigt die neue Datei). Pfeiltasten im Betrachter blättern durch den Ordner des aktiven Panels (nur Dateien; Ordner werden übersprungen).
- Schalter „Immer im Vordergrund“ (Fensterebene), Fenster bleibt offen, wenn andere Apps aktiv sind.
- Öffnen: Menü Commander > „Im Betrachter öffnen“, Kontextmenü, Kürzel **⌥⌘Y** (Vorschlag). Leertaste ist im Commander schon „Markieren“ und bleibt so. ⌘Y/F3 bleibt die bisherige Schnellansicht (schwebendes Quick-Look-Fenster).
- Nur lesen: keine Datei wird verändert; Pfade nur aus dem Panel; iCloud-Dateien ohne Inhalt werden nicht automatisch geladen (Hinweis statt Anzeige).
- Später (nicht in 1.2.0): Miniaturleiste, Zoom/Drehen-Knöpfe, Info-Leiste.
- Tests: Dateiliste aus Ordner (Ordner übersprungen, sortiert wie das Panel), Weiter/Zurück an den Rändern, Folgen der Auswahl; Anleitung und Texte in 5 Sprachen.
