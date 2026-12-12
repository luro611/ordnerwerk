# Übergabe: Ordnerwerk 1.5.0 bauen (frische Sitzung)

Stand: 1.4.4 veröffentlicht (Tag v1.4.4; Entpacken über versteckten Zwischenordner mit Fortschritt): Passwort-ZIPs öffnet „Archive“ bereits (7-Zip, Passwort über Standardeingabe, Nachzählen). Regeln: CLAUDE.md. Lutz hat am 12.12.2026 über den Koordinator alles freigegeben („Alles freigeben und weiter wie empfohlen“).

## Bauen (in dieser Reihenfolge, ein Release 1.5.0)
1. **„Archive“ öffnet auch 7z und RAR** (Passwort-ZIP ist fertig) mit dem mitgelieferten 7-Zip (ENTWURF-Archive-Formate.md): Passwortabfrage, Passwort nie in Befehlszeile oder gespeichert (über Standardeingabe), Zip-Slip und Links nach außen selbst absichern, Vorschau/Bestätigung wie heute, Fehler nie als „fertig“. 7zz nur Apple Silicon.
2. **Komprimieren Teil A „Am selben Ort packen“** (ENTWURF-Komprimieren.md).
3. **Komprimieren Teil B „Packen und Originale löschen“** (ENTWURF-Komprimieren.md, nach Opus-Prüfung überarbeitet; Befunde in der Notiz `opus-pruefung-entwurf-loeschen.md`). Zahl der Dateien eintippen: ja. Prüfkopie auf dem Mac (Startvolume): ja, vorher freien Platz prüfen (Lutz' Mac ist knapp) und verständlich melden, Prüfkopie danach sicher entfernen. Löscht Daten: nur mit Tests aus dem Entwurf bauen.

Betrachter-Umbau ist zurückgestellt, am Betrachter nichts ändern.

## Danach
Anleitung, Texte 5 Sprachen, Tests, eine Opus-Prüfung des ganzen 1.5.0-Diffs (Teil B hoch: gründlich), Release 1.5.0 nach CLAUDE.md, Upload-Auftrag an die lurohome-Sitzung local_17509db2-3966-43b7-a24d-122063af470d.

Hinweis: Das Verzeichnis für Lutz' Testdaten ist nicht zu benutzen; Tests nur mit eigenen Demodaten.

Noch unveröffentlicht auf main: Betrachter aus Seitenleiste und Menüleiste genommen (⌥⌘Y im Commander bleibt). Kommt mit 1.5.0; in die Release-Notizen aufnehmen.
