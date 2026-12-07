# Updates: Testergebnisse

## U0: Handtest mit der Wegwerf-App „Updateprobe“ (07.12.2026)

Aufbau: `Tools/updateprobe/bauen.sh`, Sparkle 2.10.1 (Release-Archiv, SHA-256 geprüft), App ohne Sandbox und ohne Hardened Runtime, alle Teile von innen nach außen mit „Ordnerwerk Signatur“ signiert, Probe-Schlüssel als Datei, Server nur auf 127.0.0.1. Mac mit macOS 27.2.1, App in `/Applications`.

| Frage aus ENTWURF-Updates.md | Ergebnis | Beleg |
|---|---|---|
| Update 1.0 → 2.0 lädt, ersetzt, startet neu | Ja | Lutz; installierte Version 2.0 nachgeprüft |
| Quarantäne nach dem Update | Keine `com.apple.quarantine`-Markierung | `xattr -lr` |
| Gatekeeper-Warnung, Passwortabfrage beim Update | Keine | Lutz („alles geklappt“) |
| Festplattenvollzugriff bleibt | Ja | Lutz („alles geklappt“) |
| `SURequireSignedFeed` und `SUVerifyUpdateBeforeExtraction` ohne Developer-ID | Funktionieren | Update lief mit beiden Schaltern |
| Mitgeschickte Abfrageparameter | Keine (nur `GET /appcast.xml` und die ZIP) | Server-Protokoll; Kopfzeilen nicht mitgeschnitten |
| Sparkle-Sprachen | de, es, fr, it und Englisch (Base) liegen im Framework | `Sparkle.framework/Resources` |

**Entscheidung nach U0: Sparkle 2 (Variante A).** Plan B („nur Hinweis“) wird nicht gebraucht.

**Nicht abgedeckt, bleibt für U5:** erste Installation als Browser-Download (hier ohne Quarantäne kopiert), App außerhalb von `/Applications`, Abbruch mitten im Ersetzen, kaputte Signatur, ältere Nummer, HTTP-Kopfzeilen, laufender Auftrag während des Updates.
