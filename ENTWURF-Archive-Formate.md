# Vorschlag: „Archive“ öffnet auch Passwort-ZIP, 7z und RAR (zur Freigabe durch Lutz)

**Zuerst: ein Fehler, unabhängig vom Vorschlag (als 1.4.2):** Beim Entpacken eines Passwort-ZIP in „Archive“ legt `bsdtar` Dateien an, die nur aus Nullbytes bestehen (nachgestellt mit 6 Byte). Die App behält sie und meldet „fertig“ mit Hinweisen, weil sie einen Fehlerstatus hinnimmt, sobald etwas entpackt wurde. Vorschlag: verschlüsselte ZIPs erkennen und abbrechen, und bei Fehlerstatus nie „fertig“ melden (entstandenen Ordner in den Papierkorb, klare Meldung).

**Lücke (gemessen am 12.12.2026):** Ein ZIP mit Passwort, das „Komprimieren“ selbst erzeugt, lässt sich in „Archive“ nicht entpacken (die Liste der Namen geht). 7z-Dateien mit verschlüsselten Namen und RAR gehen dort ebenfalls nicht. Unverschlüsseltes 7z könnte das Systemwerkzeug lesen, „Archive“ bietet die Endung aber nicht an.

**Vorschlag:** „Archive“ nutzt für ZIP mit Passwort, 7z und RAR das mitgelieferte 7-Zip.
- Passwort-Abfrage beim Öffnen; das Passwort wird nicht gespeichert und nicht in Befehlszeilen geschrieben.
- Wie heute: erst Vorschau, dann Bestätigung, Entpacken in einen neuen Ordner, nichts wird überschrieben, Pfade außerhalb des Zielordners werden abgelehnt.
- Nur Entpacken, kein Erzeugen von 7z oder RAR. Archive mit Passwort lassen sich nicht in einzelne Dateien „hineinschauen“ ohne Passwort.
- Einschränkung: Das mitgelieferte 7-Zip läuft nur auf Apple-Silicon-Macs.

**Aufwand:** ein kleiner bis mittlerer Block, etwa eine Stunde meiner Arbeitszeit einschließlich Tests und Opus-Prüfung. Risiko mittel (fremde Archive: Pfadprüfung).
