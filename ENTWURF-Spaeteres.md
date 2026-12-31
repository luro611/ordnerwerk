# Entwurf: die vier späteren Ideen

Stand 31.12.2026. **Noch nicht freigegeben, nichts davon ist gebaut.** Jeder Punkt ist einzeln wählbar. Vor dem Bau bekommt ein gewählter Punkt einen Detailentwurf, bei Risiko „hoch“ prüft Opus ihn zuerst.

| Nr. | Punkt | Nutzen | Aufwand | Risiko | Empfehlung |
|---|---|---|---|---|---|
| 1 | Netzlaufwerke vor dem Lauf verbinden | hoch: geplante Läufe scheitern nicht, nur weil das NAS nicht eingehängt ist | klein bis mittel | mittel | **bauen** |
| 2 | Alte Stände automatisch aufräumen | mittel: das Ziel läuft nicht voll | mittel | **hoch** (löscht Sicherungen) | bauen, nach Nr. 1 |
| 3 | Mail bei Fehlern | klein, solange der Mac in Sichtweite ist | mittel | mittel (Zugangsdaten) | zurückstellen |
| 4 | SSH für Stände, Wiederherstellen, „Backup prüfen“ | nur mit SSH-Zielen | groß | hoch | zurückstellen |

## 1. Netzlaufwerke verbinden

- Je Auftrag ein Schalter „Laufwerk vorher verbinden“. Die App merkt sich die Adresse der Freigabe (`smb://…`), nie ein Passwort.
- Verbunden wird über das System mit der Anmeldung aus dem Schlüsselbund. Fehlt sie, fragt ein geplanter Lauf nicht nach, sondern meldet „Ziel fehlt“.
- Vor dem Lauf wird geprüft, dass unter dem Einhängepunkt wirklich diese Freigabe liegt, damit nie in einen leeren Ordner auf der Mac-Platte gesichert wird.
- Nach dem Lauf bleibt das Laufwerk verbunden.

## 2. Alte Stände aufräumen

- Regel je Auftrag, ab Werk **aus**: zum Beispiel alle der letzten 7 Tage, je Woche einer für 4 Wochen, je Monat einer für 12 Monate.
- Der jüngste vollständige Stand bleibt immer. Gelöscht wird nur, was nach Name und Kennung sicher ein Stand dieses Auftrags ist.
- Erst eine Vorschau mit Liste. Unbeaufsichtigt löscht die App erst, wenn die Regel einmal bestätigt wurde.
- Offen: Auf Netzlaufwerken gibt es keinen Papierkorb, das Löschen ist dort endgültig.

## 3. Mail bei Fehlern

- Braucht einen Mailserver, Benutzer und Passwort (Schlüsselbund). Heute gibt es die Mitteilung am Mac.

## 4. SSH-Ausbau

- Heute: nur Vergleichen und Kopieren. Stände brauchen Hardlinks und Umbenennen auf dem Server, Prüfen braucht Prüfsummen dort.

## Fragen an Lutz

1. Welche Punkte sollen gebaut werden? (Empfehlung: 1, dann 2)
2. Bei Nr. 2: Ist endgültiges Löschen auf dem NAS nach bestätigter Regel in Ordnung?
