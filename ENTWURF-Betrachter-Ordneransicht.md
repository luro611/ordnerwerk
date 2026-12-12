> Ersetzt: Der Betrachter wurde in 1.7.0 nach dem Vorbild FlowVision neu gebaut.

# Entwurf: Betrachter wie ein kleiner Finder (zur Freigabe durch Lutz)

**So soll er funktionieren:** Klick auf „Betrachter“ öffnet ein Fenster. Links siehst du den Ordner wie im Finder, rechts die gewählte Datei groß. Keine Schalter, die man erklären muss.

```
┌──────────────────────────────────────────────────────────────┐
│ ‹ ›  ▲   Bilder / Urlaub 2026            [☰ Liste ⊞ Symbole] 📌│
├───────────────────────────┬──────────────────────────────────┤
│  📁 Strand                │                                  │
│  📁 Berge                 │                                  │
│  🖼 IMG_001.jpg   ◀ gewählt│        (großes Bild /            │
│  🖼 IMG_002.jpg           │         PDF / Video / Text)      │
│  📄 Liste.pdf             │                                  │
│  🎬 Film.mov              │                                  │
│                           │        IMG_001.jpg · 3 von 24    │
└───────────────────────────┴──────────────────────────────────┘
```

**Bedienung**
- **Öffnen:** Es erscheint gleich der zuletzt benutzte Ordner (beim ersten Mal der Ordner „Bilder“). Anderer Ordner: oben auf den Ordnernamen klicken, oder Ordner ins Fenster ziehen.
- **Ordner:** Doppelklick geht hinein, **‹ ›** zurück und vor, **▲** eine Ebene höher. Auch Festplatten und NAS-Freigaben (unter /Volumes).
- **Datei ansehen:** einmal anklicken, sie erscheint rechts. **Pfeiltasten** blättern.
- **Liste oder Symbole** mit kleinen Vorschaubildern.
- **📌 bleibt im Vordergrund**, z. B. neben Mail.
- **Commander:** Öffnest du den Betrachter aus dem Commander (⌥⌘Y), zeigt er die Datei unter dem Cursor und folgt ihm, mit einer kleinen Zeile „folgt dem Commander“. Kein Schalter; ein Klick in die eigene Liste beendet das Folgen.

**Nur ansehen:** Es wird nichts verändert, verschoben oder gelöscht.

**Anzeigefehler:** Er wird dabei mit behoben. Vermutung: Über die Seitenleiste geöffnet folgt der Betrachter dem Commander nicht. Mit der eigenen Liste fällt das weg; danach prüfe ich die Anzeige in der App mit lokalen und NAS-Dateien.

**Technik:** Ordner werden im Hintergrund gelesen (NAS hängt die App nicht auf), Vorschaubilder nur für sichtbare Einträge, Dateien nur in iCloud werden nicht geladen. Risiko niedrig, Opus prüft nach dem Bau.
