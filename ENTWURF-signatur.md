# Entwurf: Stabile Signatur für Ordnerwerk

Stand: 05.12.2026. Status: **wartet auf Freigabe von Lutz**. Es wurde noch nichts gebaut und nichts am Projekt geändert (außer dieser Datei).

Ziel in einem Satz: macOS soll die Freigabe „Festplattenvollzugriff“ nach einem Update **behalten**, ohne Apple-Entwicklerkonto und ohne Notarisierung.

## 1. Stimmt die Annahme? Messung

Hintergrund: macOS merkt sich eine Freigabe nicht am Dateinamen, sondern an der **Identität** der App. Diese Identität steht in der „designated requirement“ (DR, die Bedingung, die eine App erfüllen muss, um „dieselbe App“ zu sein). Das zeigt `codesign -dr -`.

**Gemessen am 05.12.2026** (zwei Fassungen der App, geringfügig verschieden, beide wie heute ad-hoc signiert):

| Fassung | designated requirement |
|---|---|
| Build A, ad-hoc | `cdhash H"4a6a7de4…19725"` |
| Build B, ad-hoc | `cdhash H"beb9bbce…c1635c"` |

Die Identität hängt also am Fingerabdruck (cdhash) genau dieses einen Builds. Jedes Update ist für macOS eine fremde App, die Freigabe geht verloren. **Die Annahme stimmt für die ad-hoc-Seite.**

**Noch nicht gemessen:** die Seite mit Zertifikat. Ein selbst erstelltes Zertifikat gilt für `codesign` erst als „gültig“, wenn es als vertrauenswürdig für Codesignatur eingetragen ist. Das ändert eine Systemeinstellung und geht nur mit Lutz‘ Passwort, deshalb habe ich es nicht auf eigene Faust gemacht. Erwartet wird (bekanntes Verhalten bei selbst erstellten Zertifikaten):

`identifier "de.lurohome.Ordnerwerk" and certificate leaf = H"<Fingerabdruck des Zertifikats>"`

Das hängt am Zertifikat, nicht am Build. Gemessen wird das als erster Schritt nach der Freigabe, mit zwei Builds, und kommt in dieses Dokument. Zeigt die Messung etwas anderes, melde ich mich, bevor ich weiterbaue.

**Welche Teile im Paket?**
- `Contents/MacOS/Ordnerwerk` (die App selbst): wird mit dem Zertifikat signiert. Die Freigabe hängt an ihr.
- `Contents/Resources/rsync` (mitgeliefertes rsync 3.5.2, Mach-O): wird **vorher** mit demselben Zertifikat signiert und bekommt eine feste Kennung (`de.lurohome.Ordnerwerk.rsync`). Heute heißt sie `rsync-<Zufallshash>` und ändert sich mit jedem rsync-Update.
- Schriften (`.otf`), Sprachdateien, Bilder: sind keine Programme. Sie werden von der App-Signatur mitversiegelt, brauchen keine eigene Signatur.
- Reihenfolge: erst rsync, dann die App, **ohne** `--deep` (sonst überschreibt es die Einzelsignatur).
- Ob rsync als Kindprozess die Freigabe der App erbt: macOS rechnet den Zugriff dem „verantwortlichen Prozess“ zu, und das ist die App. Das wird nicht nur angenommen, sondern geprüft: nach einem Update läuft ein Auftrag auf einen geschützten Ordner (z. B. `~/Documents`) ohne neue Abfrage. Dieser Handtest steht im Plan unten (Schritt 6), weil er nur an Lutz‘ Mac mit echter Freigabe aussagekräftig ist.

## 2. Das Zertifikat

- Name: **Ordnerwerk Signatur**, selbst signiert, Verwendung nur „Codesignatur“, **20 Jahre** gültig.
- Wo: im Anmeldungs-Schlüsselbund auf Lutz‘ Mac. Der private Schlüssel verlässt den Schlüsselbund nie, außer als verschlüsselte Sicherung (unten).
- **Wie anlegen (Vorschlag):** Skript `Tools/signatur-anlegen.sh`. Es macht mit `openssl` Schlüssel und Zertifikat in einem temporären Ordner, importiert beides in den Schlüsselbund, setzt „vertrauen für Codesignatur“, schreibt eine Sicherungsdatei `Ordnerwerk-Signatur.p12` mit zufälligem Passwort **auf den Schreibtisch** (nicht ins Projekt), zeigt das Passwort einmal an und löscht den temporären Ordner. Lutz muss dabei **zweimal sein Mac-Passwort eingeben** (Import und Vertrauen); das kann ich nicht übernehmen.
  - Falls `openssl` auf dem Mac LibreSSL ist: Das Skript probiert die ältere p12-Form, die macOS braucht (`-legacy`) und ohne.
  - Alternative ohne Skript, falls Lutz das lieber klickt: Schlüsselbundverwaltung → Menü **Schlüsselbundverwaltung → Zertifikatsassistent → Zertifikat erstellen…**, Name „Ordnerwerk Signatur“, Identitätstyp „Selbstsigniertes Root-Zertifikat“, Zertifikatstyp **Codesignatur**, Haken bei „Standardwerte überschreiben“, Gültigkeit 7300 Tage. Das trägt auch das Vertrauen gleich ein. Ich schreibe die Schritte mit Bildbeschreibung in `docs/SIGNATUR.md`.
- **Nie ins Repository, nie in ein Release:** weder Schlüssel, `.p12` noch Passwort. `.gitignore` bekommt `*.p12`, `*.pem`, `*.key`, `*.keychain*`. Das Skript und die Doku nennen keine privaten Pfade.
- **Sicherung (wichtig):** Ein verlorenes Zertifikat heißt: neues Zertifikat, neue Identität, Freigabe wieder weg (bei allen Nutzern auch). Deshalb: `Ordnerwerk-Signatur.p12` plus Passwort **in Lutz‘ Passwortmanager** (Datei als Anhang), eine Kopie zusätzlich auf einem Datenträger außerhalb des Macs. Danach die Datei vom Schreibtisch löschen. Wiederherstellen = Doppelklick auf die `.p12`, Passwort eingeben, wieder „vertrauen für Codesignatur“.
- **Vorher:** Die heute ausgelieferten Fassungen (0.4.1) sind ad-hoc signiert. **Einmalig** geht bei der Umstellung auf das Zertifikat die Freigabe verloren, danach nicht mehr.

## 3. Änderung am Bau

Grundsatz: **Der normale Bau bleibt ad-hoc**, damit er für Fremde, CI und Tests nie ohne Zertifikat bricht. Die Zertifikat-Signatur ist ein eigener Schritt für Release-Bauten.

- `Ordnerwerk/project.yml` bleibt bei `CODE_SIGN_IDENTITY: "-"`. Nur ein Kommentar dazu, warum.
- Neu: `Tools/release.sh` (es gibt heute keines unter `Tools/`):
  1. `xcodegen generate`, `xcodebuild` im Release-Modus (ad-hoc wie bisher).
  2. Prüft mit `security find-identity`, ob „Ordnerwerk Signatur“ da ist. **Fehlt es: bricht ab mit klarer Meldung** (ein Release soll nie versehentlich ad-hoc entstehen). Mit `--adhoc` lässt sich bewusst ad-hoc bauen.
  3. Signiert `rsync`, dann die App, mit dem Zertifikat.
  4. Ruft `Tools/pruefe-signatur.sh` auf, bricht ab, wenn es meldet „hängt am cdhash“.
  5. Packt `Ordnerwerk-<Version>.zip` mit `ditto -c -k --keepParent` und schreibt die SHA-256-Prüfsumme wie bisher.
- Die Entwicklungs-Fassungen aus Xcode (Debug) bleiben ad-hoc. Eine Freigabe für Debug-Bauten hält also nicht, das ist für die Entwicklung unwichtig.

## 4. Was passiert bei anderen Nutzern (ehrlich)

- Das Zertifikat ist **nur auf Lutz‘ Mac vertrauenswürdig**. Auf allen anderen Macs zeigt Gatekeeper weiter „unbekannter Entwickler“ bzw. blockiert. Genauso wie heute; es wird **nicht schlechter, aber auch nicht besser**. Der Weg bleibt: Rechtsklick → Öffnen, bzw. Systemeinstellungen → Datenschutz & Sicherheit → „Trotzdem öffnen“ (steht schon in der Anleitung).
- Der Vorteil für Nutzer: Die Identität ist bei jedem Update **dieselbe** (gleiches Zertifikat). Nach einmaliger Freigabe (Festplattenvollzugriff) bleibt sie über Updates erhalten. Das hängt nicht daran, ob das Zertifikat bei ihnen vertraut ist, sondern nur daran, dass die DR gleich bleibt. **Das ist meine begründete Erwartung, aber nicht an einem fremden Mac getestet.** Ich schreibe in die Anleitung „sollte“, nicht „garantiert“, und lasse den alten Hinweis (aus- und einschalten) als Notlösung stehen.
- Gatekeeper prüft bei einem Download beim ersten Start; das ist unabhängig von der TCC-Freigabe.
- Das Zertifikat (öffentlicher Teil) darf ins Repository (`docs/Ordnerwerk-Signatur.cer`), damit man den Fingerabdruck vergleichen kann. Vorschlag; optional.

## 5. Prüfung

- `Tools/pruefe-signatur.sh <App>`: liest `codesign -dr -` für App und rsync, `codesign --verify --strict` und die Kennung. **Fehler**, wenn die DR `cdhash` enthält, wenn `certificate leaf` fehlt oder wenn App und rsync nicht dasselbe Zertifikat tragen. Mit `--adhoc` prüft es das Gegenteil (damit auch der normale Bau einen Test hat).
- Das Skript wird von `release.sh` aufgerufen. Zusätzlich ein kleiner XCTest `SignaturTests`, der das Skript auf die gebaute Test-App (ad-hoc) mit `--adhoc` laufen lässt, damit `xcodebuild test` das Muster abdeckt. Ein XCTest gegen eine Zertifikat-Signatur geht nicht, weil das Zertifikat auf anderen Rechnern fehlt.

## 6. Ablauf nach Freigabe

1. `Tools/signatur-anlegen.sh` schreiben; Lutz führt es aus (Passwort), sichert die `.p12`.
2. Zwei Builds mit Zertifikat messen, Ergebnis hier eintragen.
3. `release.sh`, `pruefe-signatur.sh`, Test, `.gitignore`, Kommentar in `project.yml`.
4. `docs/SIGNATUR.md`, `docs/ANLEITUNG.md` Abschnitt 2 (Hinweis „Freigabe nach Update“) und README anpassen, alle fünf Sprachen betreffen sie nicht (nur Dokumentation).
5. Tests laufen lassen, committen (nichts pushen).
6. **Handtest an Lutz‘ Mac:** Build 1 installieren, Festplattenvollzugriff geben; Build 2 (neue Fassung) drüberkopieren; Auftrag auf geschützten Ordner läuft ohne neue Abfrage? Eigentlicher Beweis.
7. Opus-Prüfung `/code-review high` (Risiko hoch: Schlüsselmaterial, Signatur).

## Offene Fragen an Lutz

1. Skript (`signatur-anlegen.sh`) oder Zertifikatsassistent per Klicks? Ich empfehle das Skript (wiederholbar, dokumentiert); den Klickweg lege ich in `docs/SIGNATUR.md` als Ausweich bei.
2. Öffentliches Zertifikat (`.cer`) ins Repository: ja oder nein?
3. Version: Die Umstellung wird zu 0.4.2 (oder in den nächsten Block aufgenommen)? Ich ändere die Version nicht ohne Ansage.
