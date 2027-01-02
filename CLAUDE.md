# Ordnerwerk

Native Mac-App (Swift/SwiftUI), früher „rsync Backup Manager“, dann „Spiegelwerk“, umbenannt am 05.12.2026 in **Ordnerwerk** (Programm für mehrere Finder-Funktionen, passt zu Lenkwerk). Das bisherige Spiegelwerk ist der Baustein „Spiegeln“. Sie nutzt rsync (mitgeliefert, 3.5.2), das nur erwähnt wird, nicht im Namen steht. Damit Lutz Backups über rsync einrichten, planen, überwachen und wiederherstellen kann, ohne Befehle im Terminal. Modular gebaut wie ein „Schweizer Taschenmesser“: jede Funktion ist ein eigener Baustein.

## Stand

- **Phase:** Version 2.2.2 (02.01.2027: Übersicht nach dem Kopieren, gesperrte Exakte Kopie nennt den Grund; 2.2.1: Stände auf SMB-Netzlaufwerken werden fertiggestellt, Exakte Kopie schont Stände; 2.2.0 neu: Bild-Metadaten mit Tabelle für Einzelwerte, Titelmuster, „Als neuen Satz sichern“ und Übergabe aus dem Commander; 2.1.2: Packen, Zerlegen, Zusammenfügen und Umbenennen auf SMB-Netzlaufwerken repariert; 2.1.1: Komprimieren und Entpacken bis 2.000.000 Einträge statt 200.000; 2.1.0 vom 23.12.2026 neu: Bild-Metadaten im Betrachter ansehen und bearbeiten; Updates über Sparkle). Die Seitenleiste hat vier Bereiche: Backup und Restore, Ordneraktionen (mit Aufräumen), Komprimieren (mit Teilen und Archiven), Dateimanager (Commander und Betrachter). Aus dem Commander lässt sich Markiertes direkt an „Komprimieren“ übergeben. Links und Rechte sind ausgeblendet und werden in Anleitung und README nicht erwähnt. SSH-Ziele gibt es nur für Vergleichen und Kopieren. Neue Bausteine brauchen vorher einen Entwurf, den Lutz freigibt.
- Plan: [PROJEKTPLAN.md](PROJEKTPLAN.md) (Funktionen, Ziele, Technik, Schritte, offene Fragen).
- `rsync_gui_app.py`, `rsync Backup Manager.spec` und `rsync_icon.icns` sind die alte Python/Tkinter-Version. Nur als Vorlage, nicht weiterentwickeln. Die PyInstaller-Bau-Reste im Ordner sind in `.gitignore`.
- Xcode ist installiert und `xcode-select` zeigt darauf (Stand 13.12.2026).

## Projekt-Eckdaten

- **GitHub:** [`luro611/ordnerwerk`](https://github.com/luro611/ordnerwerk) (öffentlich, umbenannt am 05.12.2026). Nicht Codeberg.
- **Lizenz:** GPL-3.0.
- **Versionen:** 0.x (Start 0.1.0) bis zum öffentlichen Release, dann 1.0.0.
- **Sprache der Oberfläche:** Deutsch, Englisch, Französisch, Spanisch, Italienisch (wie MediaDB; folgt der Systemsprache).
- **Kein Apple-Entwicklerkonto:** Die App wird unnotarisiert weitergegeben. Das nicht wieder ansprechen.

## Designsprache

**Ausnahme von der globalen lurohome-Designsprache, Entscheidung von Lutz am 09.12.2026 (gilt nur für Ordnerwerk):** Die App folgt der Apple-Designsprache und sieht aus wie der macOS Finder: native SwiftUI/AppKit-Steuerelemente, Systemschrift (SF), Systemfarben, Systemakzentfarbe, echte Seitenleiste, Listen und Symbolleiste, Hell und Dunkel automatisch. Eigen bleibt nur das Logo (Ordnerwerk-Siegel oben in der Seitenleiste) und die luro-Wortmarke lu*ro* unten (Link zu https://lurohome.de). Keine eigenen Farben, Schriften (OTF) oder Haarlinien-Stile mehr in der Oberfläche. Anleitungsbilder in `docs/bilder` entsprechend neu aufnehmen. Die globale CLAUDE.md bleibt unverändert; die frühere lurohome-Vorgabe gilt für Ordnerwerk nicht mehr.

## Regeln

- Keine Zugangsdaten, SSH-Schlüssel oder privaten Pfade/Daten im Repository. Passwörter nur im macOS-Schlüsselbund.
- Löschende rsync-Läufe (`--delete`) nur mit Probelauf-Angebot und ausdrücklicher Bestätigung.
- **Update-Signatur (Lutz, 10.12.2026, dauerhaft):** Claude startet `Tools/update-vorbereiten.sh <Version> --notizen …` selbst, sobald das Release gebaut ist, **ohne nachzufragen** (mit `ORDNERWERK_UPDATE_JA=<Version>`, Antwort „ja“ auf die Skript-Frage). Schlüsselbund-Fragen beantwortet Lutz mit „Erlauben“ (nie „Immer erlauben“). **Weiter nie durch Claude:** `Tools/updates-schluessel.sh`, `generate_keys`, das Anlegen oder Ändern des Update-Schlüssels, und der Upload auf lurohome.de (macht der lurohome-Chat, Lutz bestätigt dort). Push, Tag und GitHub-Release macht Claude danach ebenfalls ohne Nachfrage (Lutz, 10.12.2026); den Upload-Auftrag schickt Claude an den lurohome-Chat. Siehe `docs/UPDATES.md`.
- Push, Tag und GitHub-Release für ein fertiges Release ohne Nachfrage (siehe Update-Signatur); sonst nichts pushen, ohne Lutz zu fragen.
