# Entwurf: Updates in Ordnerwerk (Menü Hilfe → „Nach Updates suchen …“)

Stand: 07.12.2026 · Status: **U0 bestanden, U1 bis U4 am 07.12.2026 gebaut (Abweichungen: Abschnitt 9); Opus-Prüfung des Baus, Schlüssel (Lutz), U5 und Veröffentlichung stehen aus**. Auf lurohome.de wurde nichts angefasst. Risiko **hoch**, weil ein Update Programmcode auf fremde Macs bringt.

Ziel in einem Satz: Die App kann neue Versionen selbst finden, laden und die alte ersetzen, **ohne Apple-Entwicklerkonto**, ohne dass jemand heimlich etwas Falsches unterschieben kann und ohne dass die App persönliche Daten verschickt.

## Kurzfassung

- **Empfehlung: Sparkle 2** (fertige, weit verbreitete Update-Bibliothek für Mac-Apps), eingebunden als Swift Package. Ein selbstgebauter Updater ist riskanter (Abschnitt 1.4).
- Absicherung der Updates: **EdDSA-Signatur** (Sparkle-eigener Schlüssel) auf jeder ZIP, zusätzlich HTTPS. Der öffentliche Schlüssel steckt in der App (`Info.plist`).
- Die Liste der Versionen (`appcast.xml`) liegt auf lurohome.de, die ZIP ebenfalls; GitHub-Releases bleiben die Sicherung.
- **Zwei Dinge kann die Sparkle-Doku nicht belegen** und die müssen vor dem Fertigmelden am echten Mac geprüft werden: (a) wie Gatekeeper/Quarantäne bei einem nicht notarisierten Update reagiert, (b) ob die Freigabe „Festplattenvollzugriff“ nach Sparkle-Update bleibt. Beides steht in Abschnitt 1.2 als „zu prüfen“ und im Plan als Handtest.
- **Wichtiger Fund im Projekt:** `CURRENT_PROJECT_VERSION` steht fest auf `"1"`. Sparkle vergleicht aber diese Nummer (`CFBundleVersion`), nicht die schöne Versionsnummer. Sie muss künftig mit jeder Version steigen (Abschnitt 3.1). Ohne das findet Sparkle nie ein Update.

## 1. Ist Sparkle mit Ordnerwerk vereinbar?

Quellen: Sparkle-Dokumentation `sparkle-project.org/documentation/` (Seiten Basic Setup, Publishing, Customization, Sandboxing, Programmatic Setup, System Profiling, EdDSA-Migration), abgerufen am 06.12.2026. Was dort **nicht** steht, ist als „zu prüfen“ markiert; ich habe nichts aus dem Gedächtnis ergänzt.

### 1.1 Technische Voraussetzungen

| Punkt | Ergebnis | Beleg |
|---|---|---|
| App-Sandbox | Ordnerwerk läuft **ohne Sandbox** (`ENABLE_APP_SANDBOX: NO`). Dann braucht Sparkle **keine** XPC-Dienste und keine Entitlements; die Sandbox-Schlüssel (`SUEnableInstallerLauncherService`, `SUEnableDownloaderService`) dürfen in einer App ohne Sandbox **nicht** gesetzt werden. Die XPC-Dienste lassen sich optional aus dem Paket entfernen (Nachbearbeitungsskript, danach neu signieren). | Sandboxing-Seite; Customization, „Sandboxing Settings“ |
| Hardened Runtime / Library Validation | In Ordnerwerk ist `ENABLE_HARDENED_RUNTIME: NO`. Die Doku nennt Probleme „Ad-hoc-Signatur + Library Validation“ nur bei **aktiver** Hardened Runtime. Hier trifft das nicht zu. | Basic Setup, Abschnitt 1 |
| Einbindung | Swift Package Manager: Repository `https://github.com/sparkle-project/Sparkle`. Mit XcodeGen als `packages:` in `project.yml`, **auf eine feste Version pinnen** (nicht „aktuellste“). | Basic Setup, Abschnitt 1 |
| Mindest-macOS | Die Releases-Seite nennt für 2.10.1 „macOS 12.0 oder neuer“; Ordnerwerk braucht 15.0. Kein Konflikt. | GitHub-Releases (teilweise geladen) |
| Aktuelle Version | Stabil: **2.10.1** („Golden Gate Bump“, 25. Okt.), Vorabversion 2.11.0-beta.1 (17. Nov.). Die Release-Seite nennt das Jahr nicht; die Doku trägt „Last updated: 2026-10-25“, also 2026 (Opus-Prüfung 07.12.2026). Vor dem Eintragen Version und Tag direkt auf GitHub ablesen. Empfehlung: die **stabile** 2.10.1 (oder neuer, falls inzwischen erschienen), keine Beta. | GitHub-Releases |
| Menüeintrag in SwiftUI | `SPUStandardUpdaterController(startingUpdater: true, …)`, ein kleines ViewModel mit `canCheckForUpdates`, ein Button im `CommandGroup`. Das Muster steht in der Doku. | Programmatic Setup, „Create an Updater in SwiftUI“ |
| Erste Nachfrage | Ist `SUEnableAutomaticChecks` **nicht** gesetzt, fragt Sparkle den Nutzer **beim zweiten Start**, ob automatisch geprüft werden soll. Mit `SUPromptUserOnFirstLaunch = YES` schon beim ersten Start. Intervall: `SUScheduledCheckInterval` (Standard 86400 Sekunden = 1 Tag, Minimum 1 Stunde). | Customization, „General Settings“ |

### 1.2 Gatekeeper, Quarantäne, Freigaben (das Heikle)

Ordnerwerk ist **unnotarisiert** und mit dem selbst erzeugten Zertifikat „Ordnerwerk Signatur“ signiert (`ENTWURF-signatur.md`). Sparkle empfiehlt in seiner Doku Developer-ID und Notarisierung („if possible“); Lutz hat entschieden, dass es beides nicht gibt. Was wir aus der Doku **wissen** und was nicht:

**Belegt:**
- Sparkle sichert Updates mit **EdDSA (ed25519)** ab; der öffentliche Schlüssel steht als `SUPublicEDKey` in der `Info.plist`. Das funktioniert unabhängig von Apple. (Basic Setup, „Segue for security concerns“)
- Mit `SUVerifyUpdateBeforeExtraction = YES` prüft Sparkle die EdDSA-Signatur **vor dem Entpacken** (seit Sparkle 2.7.3). Das verlangt EdDSA und ist die strengere Einstellung. (Customization, „Security Settings“)
- Bei ZIP-Archiven soll **nur die App** darin liegen, sonst droht „App-Translokation“. Das passt zu unserer `ditto --keepParent`-ZIP, in der nur `Ordnerwerk.app` liegt. (Basic Setup, Abschnitt 4)
- Sparkle meldet dem Nutzer standardmäßig **nicht**, wenn ein Update nicht ausgeführt werden kann (z. B. App liegt in einem schreibgeschützten Bereich oder wird translociert). Das muss unsere Oberfläche abfangen (Abschnitt 5.4). (Basic Setup, Abschnitt 4)

**Nicht in der Doku, daher „zu prüfen“ (jeweils mit einem Test am echten Mac, Abschnitt 7):**
1. **Quarantäne und Gatekeeper bei Sparkle-Download ohne Notarisierung.** Die gelesenen Seiten erwähnen `com.apple.quarantine` nicht. Nachgelesen am 07.12.2026 (Opus, Seiten Documentation, Publishing, Security and Reliability): weiterhin **nichts** zur Quarantäne; die Doku nennt nur einen Gatekeeper-Scan für **signierte** Updates ab macOS 14.4 (Sparkle 2.6.4), damit kein „Wird überprüft …“-Fenster erscheint, und empfiehlt Developer-ID „if possible“. Der Punkt bleibt damit **ein Handtest (U0), die Doku kann ihn nicht klären**. Offen: Setzt Sparkle die Markierung am heruntergeladenen Update, und fragt Gatekeeper dann nach dem Neustart erneut „unbekannter Entwickler“? Bekannt ist aus der Praxis nur die Vermutung, dass Sparkle selbst den Download nicht über den Browser, sondern über seinen eigenen Dienst macht und die Markierung dabei nicht automatisch erscheint; **das ist ungeprüft und wird nicht als Tatsache behandelt**. Test: Update einmal wirklich durchlaufen lassen, danach `xattr -l /Applications/Ordnerwerk.app` und Start ohne Rechtsklick-Öffnen prüfen.
2. **Festplattenvollzugriff (TCC) nach dem Update.** Die Doku sagt nichts dazu (am 07.12.2026 nachgelesen: einzige TCC-Stelle ist ein Sicherheitsfix im Download-Dienst, 2.7.3, ohne Bezug zu Freigaben nach dem Update). Bleibt **Handtest (U0)**. Unsere eigene Messung (`ENTWURF-signatur.md`) zeigt: die Identität hängt am Zertifikat, nicht am Build. Das gilt für jedes Ersetzen der App, egal ob von Hand oder durch Sparkle. Sparkle ersetzt das Paket am selben Ort. **Zu prüfen** am Mac von Lutz: Version A mit Freigabe installieren, per Sparkle auf B aktualisieren, Auftrag auf `~/Documents` läuft ohne neue Abfrage. Das ist derselbe Handtest wie in `ENTWURF-signatur.md` (Schritt 6), nur mit Sparkle als Ersetzer; er sollte mit dem Signatur-Test zusammen gemacht werden.
3. **Verhalten bei Code-Signatur ohne Apple-Zertifikat.** Die Doku beschreibt nur Developer-ID-Apps. Sie sagt bei Schlüsselwechsel, dass die Apple-Signatur das Auffangnetz ist („entweder Zertifikat oder EdDSA-Schlüssel wechseln, nie beides“). **Für selbst erzeugte Zertifikate steht nichts da.** Folge für uns: Beide Identitäten (Zertifikat und EdDSA-Schlüssel) sind bei uns „stark“, aber ohne das Auffangnetz von Apple. Wir dürfen deshalb **nie beides gleichzeitig wechseln** (Abschnitt 2.4). Ob Sparkle ein Update ablehnt, wenn nur die Code-Signatur anders ist, ist ungeprüft; Test: ein absichtlich ad-hoc signiertes Update einspielen und das Ergebnis aufschreiben. Die Doku warnt außerdem (Programmatic Setup), dass macOS Sparkle bei **ad-hoc**-Signatur womöglich nicht lädt; Ordnerwerk ist nicht ad-hoc, sondern mit „Ordnerwerk Signatur“ signiert, und ohne Hardened Runtime gibt es keine Library Validation. Trotzdem gehört in U0: App **und** eingebettetes `Sparkle.framework` (samt `Autoupdate`, `Updater.app`) mit „Ordnerwerk Signatur“ signieren und prüfen, dass die App startet (`codesign --verify --deep --strict`). `release.sh` muss das Framework dann mitsignieren, **von innen nach außen** (erst Hilfsprogramme im Framework, dann Framework, dann App), nicht mit `--deep` signieren.
4. **Update ohne Administratorpasswort.** Die Doku nennt nur, dass bei nötiger Autorisierung nicht automatisch installiert wird. **Zu prüfen**: App in `/Applications` (gehört root oder dem Nutzer), App in `~/Applications`, App auf dem Schreibtisch. Ergebnis kommt in die Anleitung.
5. **Lokalisierung der Sparkle-Fenster.** Die Doku nennt keine Sprachliste; aus den Release-Notizen sind uk, ru, fr, es, pt-PT, da, zh-HK, ja belegt. **Deutsch und Italienisch sind nicht belegt.** Zu prüfen: nach dem Einbinden im Paket `Sparkle.framework/Resources/*.lproj` ansehen. Fehlt eine unserer fünf Sprachen, schreiben wir die Texte selbst (Abschnitt 5.3) oder lassen das englische Fenster stehen.

### 1.3 Ergebnis der Vereinbarkeit

**Vereinbar, mit zwei Handtests als Bedingung.** Technisch spricht nichts gegen Sparkle (keine Sandbox, keine Hardened Runtime, SwiftUI-Muster in der Doku). Die zwei offenen Punkte (Gatekeeper/Quarantäne, TCC nach dem Update) lassen sich nur am echten Mac klären und sind **vor der Veröffentlichung Pflicht**. Fallen sie schlecht aus, ist die Rückfallebene: Sparkle nur zum **Hinweisen** nutzen („Neue Version ist da“) und den Nutzer auf die Download-Seite schicken (Abschnitt 1.4, Variante C).

### 1.4 Alternativen

| Variante | Bewertung |
|---|---|
| **A. Sparkle 2** | Empfehlung. Erprobt, kümmert sich um Download, Prüfung, Ersetzen der laufenden App, Neustart, Zeitplan, Fenster. Ein Fehler in der Sparkle-Prüfung wäre ein Fehler, den tausende andere Apps auch hätten und der dort gemeldet wird. |
| **B. Selbstgebauter Updater** (App prüft eine JSON-Datei, lädt ZIP, prüft Signatur, ersetzt sich selbst, startet neu) | **Nein.** Eine laufende App kann sich nicht sauber selbst ersetzen (Hilfsprozess nötig), und jeder Fehler in der Prüfung wäre eine Sicherheitslücke auf fremden Macs. Wir würden Sparkles Kernarbeit nachbauen, ohne sie so lange getestet zu haben. Risiko hoch, Nutzen gering. |
| **C. Nur Hinweis** (App liest `appcast.xml` oder GitHub-API, zeigt „Neue Version 0.6.0 verfügbar“ und öffnet die Download-Seite im Browser) | Kleinster Aufwand, kein Code kommt automatisch auf den Mac. **Rückfallebene**, falls die Handtests aus 1.2 schlecht ausfallen. Erfüllt aber nicht Lutz‘ Wunsch „lädt die neue Version und ersetzt die alte“. |
| **D. Homebrew-Cask** | Passt nicht zu einer Einzel-App ohne Entwicklerkonto; kein Eintrag in der App. Nicht weiter verfolgt. |

Empfehlung: **A**, mit C als Plan B.

## 2. Der EdDSA-Schlüssel

EdDSA ist **nicht** die Code-Signatur der App (das bleibt „Ordnerwerk Signatur“), sondern ein zweiter Schlüssel nur für Updates: Jede ZIP bekommt eine Unterschrift, die die App mit dem öffentlichen Schlüssel prüft.

### 2.1 Erzeugen

- Mit Sparkles Werkzeug `generate_keys`, auf Lutz‘ Mac, **nur einmal**. Es legt den **privaten Schlüssel im Anmeldungs-Schlüsselbund** ab und gibt den **öffentlichen** Schlüssel als Text (Base64) aus. Erneut ausführen zeigt nur den öffentlichen Schlüssel. (Basic Setup, „EdDSA signatures“)
- Das Werkzeug liegt im Sparkle-Paket-Checkout unter `…/artifacts/sparkle/Sparkle/bin/`. Das Skript `Tools/updates-schluessel.sh` (siehe 3.3) findet es dort oder in einem festen Ordner `~/Ordnerwerk-Werkzeuge/sparkle/` (nicht im Repository), in den Lutz die heruntergeladene Sparkle-ZIP von GitHub entpackt. Entpackt wird in einen **eigenen neuen Ordner**, die Skripte liegen woanders.
- Lutz muss den Schlüsselbund-Dialog bestätigen (Mac-Passwort); das kann ich nicht übernehmen.

### 2.2 Wohin der öffentliche Schlüssel kommt

- In die `Info.plist` als `SUPublicEDKey` (über `project.yml`, Abschnitt `info.properties`). Der öffentliche Schlüssel ist **nicht geheim** und darf ins Repository.

### 2.3 Sicherung des privaten Schlüssels (wie das Signaturzertifikat)

- `generate_keys -x <Datei>` exportiert den privaten Schlüssel in eine Datei (Import später mit `-f`). Das Skript schreibt die Datei in den Ordner `~/Ordnerwerk-Signatur-Sicherung` (derselbe wie bei `signatur-anlegen.sh`, nicht im Projekt, nicht auf dem Schreibtisch).
- Lutz legt die Datei **in Keepass** ab (als Anhang beim Eintrag „Ordnerwerk Signatur“ oder als eigener Eintrag „Ordnerwerk Update-Schlüssel“) und eine Kopie auf einem Datenträger außerhalb des Macs, danach wird die Datei im Sicherungsordner gelöscht.
- **Nie ins Repository, nie in ein Release, nie in einen Chat.** `.gitignore` bekommt zusätzlich `*.eddsa`, `sparkle_private*`, `sparkle-key*`. Skripte und Doku nennen keine privaten Pfade.

### 2.4 Was bei Verlust oder Wechsel passiert

- **Verlust (Schlüsselbund gelöscht, Mac defekt, keine Sicherung):** Es lässt sich **nichts mehr signieren, was alte Installationen annehmen**. Die Doku nennt als Weg nur die „Key Rotation“, und die stützt sich dort auf die Apple-Code-Signatur (Basic Setup, „Rotating signing keys“). **Geklärt am 07.12.2026 (Opus):** Die Doku sagt ausdrücklich, dass mit `SUVerifyUpdateBeforeExtraction` ein Wechsel des EdDSA-Schlüssels **nur über ein Developer-ID-signiertes DMG** geht. Das haben wir nicht. Folge: **Ein Verlust des privaten Schlüssels heißt, alle Nutzer laden einmal von Hand neu** (wie beim Übergang in Abschnitt 6). Darum die doppelte Sicherung, und der Wiederherstellungstest in 2.3.
- **Planmäßiger Wechsel:** Für uns **praktisch nicht vorgesehen** (siehe oben). Wenn er doch nötig wird (z. B. weil der Schlüssel verraten wurde), gilt dasselbe wie bei Verlust: neue Version mit neuem Schlüssel, einmal von Hand laden, Hinweis auf lurohome.de und GitHub. Der alte Appcast bekommt dann **keine** neuen Einträge mehr; die letzte Version mit altem Schlüssel kann als `sparkle:informationalUpdate` (nur Hinweis mit Download-Link, laut Publishing-Seite) auf die neue Download-Seite zeigen, **signiert mit dem alten Schlüssel**, solange er nicht verraten ist.
- **Das Code-Signatur-Zertifikat** hat eine eigene Sicherung (`ENTWURF-signatur.md`). Beide Sicherungen liegen in Keepass, aber als getrennte Einträge.
- **Schutz des Rechners:** Wer auf Lutz‘ Mac den Schlüsselbund öffnen kann, kann Updates signieren. Das ist das eigentliche Risiko für die Lieferkette. Darum: Schlüsselbund mit Passwort, Bildschirmsperre, und das Signieren nur über das Skript `update-vorbereiten.sh` (3.3), das jeden Schritt anzeigt.
- **Signieren nur durch Lutz selbst (Opus-Prüfung 07.12.2026):** Auf demselben Mac laufen Claude-Sitzungen mit Zugriff auf das Terminal. Ein Prozess unter Lutz‘ Benutzer, dem der Schlüsselbund-Eintrag einmal „Immer erlauben“ gegeben wurde, kann danach **ohne Rückfrage** signieren. Regel: `sign_update` bzw. `update-vorbereiten.sh` (ohne `--probe`) startet **nur Lutz im eigenen Terminal**, nie eine Claude-Sitzung; beim Schlüsselbund-Dialog **„Erlauben“, nicht „Immer erlauben“** wählen. Diese Regel kommt in `CLAUDE.md` des Projekts, wenn U2 gebaut wird.
- **Wiederherstellung üben:** Nach dem Sichern einmal mit `generate_keys -f <Sicherung>` auf einem Test-Benutzerkonto (oder mit `--ed-key-file`, siehe 7.1) prüfen, dass die Sicherung denselben öffentlichen Schlüssel ergibt. Eine nie geprüfte Sicherung zählt nicht.

## 3. Veröffentlichungsablauf je Version

### 3.1 Versionsnummern

- `MARKETING_VERSION` (z. B. `0.6.0`) ist die Anzeige-Version und bleibt wie heute.
- `CURRENT_PROJECT_VERSION` steht heute **fest auf `1`**. Sparkle vergleicht dieses Feld (`CFBundleVersion`, im Appcast als `sparkle:version`). **Vorschlag:** Es wird eine ganze Zahl, die mit **jeder Veröffentlichung steigt** (Build-Nummer), und das Skript prüft vor dem Bauen, dass sie größer ist als die im letzten Appcast. Vorschlag: **Haupt×1.000.000 + Neben×10.000 + Fehler×100** (0.5.5 = 50500, 0.6.0 = 60000, 0.10.0 = 100000, 1.0.0 = 1000000), so kollidiert nichts. Das hält die Reihenfolge ohne Sonderfälle. **Wichtig:** 0.5.5 und älter haben `1`, das ist niedriger als alles Neue; das ist gut (jede neue Version ist „neuer“).
- Die Regel gilt auch, wenn ohne Updater veröffentlicht wird, sonst steigt die Nummer nicht lückenlos. Das Skript `release.sh` liest die Nummer aus `project.yml`.

### 3.2 Schritte je Version (alles nach Ansage von Lutz, nichts automatisch)

1. **Version erhöhen** (`MARKETING_VERSION`, `CURRENT_PROJECT_VERSION`) und committen.
2. **Bauen und signieren:** `Tools/release.sh` (gibt es schon: baut, signiert rsync und App mit „Ordnerwerk Signatur“, prüft, packt `dist/Ordnerwerk-<Version>.zip` und die SHA-256-Datei). Es kommt **nichts dazu**, nur der Aufruf des nächsten Skripts.
3. **Update vorbereiten:** `Tools/update-vorbereiten.sh <Version>` (neu, Abschnitt 3.3):
   - `sign_update` über die ZIP → EdDSA-Signatur und Länge.
   - **Schreibt `appcast.xml` neu** in `dist/update/` (nur lokal): ein `<item>` je Version, neueste zuerst, jeweils mit `sparkle:version`, `sparkle:shortVersionString`, `sparkle:minimumSystemVersion` (15.0), `enclosure url=…`, `sparkle:edSignature`, `length`. Die alten Einträge werden aus dem **bisher veröffentlichten** Appcast übernommen (von lurohome.de geladen), damit nichts verloren geht.
   - Prüft die Datei: gültiges XML, Länge stimmt mit der ZIP, Signatur wird mit dem öffentlichen Schlüssel **geprüft** (die Doku kennt **kein** `sign_update --verify`, Stand 07.12.2026; vor dem Bauen `sign_update -h` ansehen. Sonst eigene kleine Prüfung in Swift mit `CryptoKit` `Curve25519.Signing.PublicKey(rawRepresentation:)` und `isValidSignature(_:for:)` über die ganze ZIP, mit dem öffentlichen Schlüssel **aus der gebauten `Info.plist`**, nicht aus einer zweiten Kopie), die `url` zeigt auf `https://`, die Versionsnummer ist größer als im bisherigen Appcast.
   - Gibt eine **Zusammenfassung** aus (Version, Größe, SHA-256, URL), und **nichts wird hochgeladen**.
   - Schreibt auch eine Kopie der Release-Notizen (`<Version>.html` pro Sprache optional, Abschnitt 5.5).
4. **GitHub-Release** (nur auf Lutz‘ Ja): `gh release create v<Version> dist/Ordnerwerk-<Version>.zip dist/…sha256` im Repository `luro611/ordnerwerk`. Konto prüfen (`luro611` ist am Mac das normale). Nichts pushen ohne Ansage.
5. **lurohome.de** (nur auf Lutz‘ ausdrückliches Ja, **ausschließlich durch die lurohome-Sitzung**, nicht aus diesem Projekt): Lutz bekommt von dieser Sitzung die zwei Dateien `Ordnerwerk-<Version>.zip` und `appcast.xml` sowie die genauen Zielpfade (Vorschlag: `https://lurohome.de/ordnerwerk/Ordnerwerk-<Version>.zip` und `https://lurohome.de/ordnerwerk/appcast.xml`; die endgültige Struktur legt die lurohome-Sitzung fest). Die Download-Seite dort bekommt die neue Version und Prüfsumme wie bisher.
6. **Reihenfolge ist wichtig** (Abschnitt 4.5): **erst ZIP hochladen und per `curl -I` prüfen, dann den Appcast**. Und die Sicherung: Der Appcast zeigt auf lurohome.de; die gleiche ZIP liegt auf GitHub und wird nur genutzt, wenn Lutz den Appcast von Hand umstellt (kein automatischer Rückfall, Abschnitt 4.2).
7. **Nachprüfung** (`Tools/update-pruefen.sh`): lädt von den **öffentlichen** URLs den Appcast und die ZIP, prüft Signatur und SHA-256 und dass der Appcast auf die richtige Datei zeigt. Erst danach gilt die Version als veröffentlicht.

### 3.3 Skizze der Skripte unter `Tools/`

Alles Skripte in `bash`, mit `set -euo pipefail`, ohne feste private Pfade, mit Hilfeausgabe. **Nur Skizze**, kein Code:

- `Tools/updates-schluessel.sh`: erzeugt den EdDSA-Schlüssel (`generate_keys`), zeigt den öffentlichen Schlüssel, exportiert die Sicherung (2.3), fragt vor dem Löschen der Sicherung nach. Läuft einmal.
- `Tools/update-vorbereiten.sh <Version>`: Schritt 3 oben. Optionen: `--probe` (Abschnitt 7: arbeitet mit einer Probe-ZIP und einem Probe-Schlüssel in einem temporären Ordner, nichts im echten Schlüsselbund).
- `Tools/update-pruefen.sh <Version>`: Schritt 7 oben, nur Lesen.
- `release.sh` bleibt wie es ist; es bekommt nur eine Zeile am Ende: „Nächster Schritt: Tools/update-vorbereiten.sh <Version>“.
- Kein Skript lädt hoch. Hochladen ist ein bewusster Handgriff von Lutz bzw. der lurohome-Sitzung.

### 3.4 Wohin die Sparkle-Werkzeuge

Heruntergeladen wird die offizielle Sparkle-ZIP von `github.com/sparkle-project/Sparkle/releases` in einen **neuen, eigenen Ordner**, die Prüfsumme gegen die Release-Seite vergleichen, dort die Werkzeuge (`generate_keys`, `sign_update`) benutzen. Version, Quelle und Prüfsumme stehen **fest oben im Skript** (wie in `build-rsync.sh`), ein Wechsel ist eine bewusste Änderung. Nichts davon wird im Projektordner ausgeführt.

## 4. Sicherheit

1. **Nur HTTPS.** Die `SUFeedURL` beginnt mit `https://`; im Appcast stehen nur `https://`-URLs; `update-vorbereiten.sh` bricht sonst ab. Eine Ausnahme für `http://` (App Transport Security) wird **nicht** eingetragen.
2. **Kaputte Signatur oder ZIP:** Sparkle lehnt das Update ab und zeigt eine Fehlermeldung; die installierte App bleibt unverändert. Wir **stellen** `SUVerifyUpdateBeforeExtraction = YES`, damit schon **vor dem Entpacken** geprüft wird (seit 2.7.3). Ein **automatischer Rückfall auf GitHub** gibt es **nicht** (wäre ein zweiter Angriffsweg, und die Prüfung bleibt dieselbe). Fällt lurohome.de aus, bleibt die App ohne Update, was sicher ist. Die Sicherung auf GitHub dient Lutz zum **Umstellen von Hand** (Appcast-URL im Appcast ändern und hochladen).
3. **Signierter Appcast** (Option `SURequireSignedFeed`, ab Sparkle 2.9, verlangt `SUVerifyUpdateBeforeExtraction`): schützt auch die Liste selbst und die **Release-Notizen** (z. B. falls jemand den Webspace übernimmt; ohne Signatur könnte er dort beliebiges HTML in das Update-Fenster bringen). Empfehlung: **ja einschalten**, wenn die Handtests bestehen. **Geklärt am 07.12.2026:** `generate_appcast` signiert Appcast und Release-Notizen selbst, wenn die App den Schalter setzt; für einen selbst geschriebenen Appcast nennt die Doku „`sign_update` auf die Appcast-Datei“. `update-vorbereiten.sh` kann also beim eigenen Appcast bleiben und ihn **als letzten Schritt** mit `sign_update` signieren (danach darf er nicht mehr verändert werden, auch nicht die Zeilenenden). **Grenze, die man kennen muss:** Schlägt die Feed-Prüfung fehl, zeigt Sparkle nach `SUSignedFeedFailureExpirationInterval` (Standard 20 Tage) Updates **trotzdem** an. Das ist kein Loch für die ZIP selbst (die bleibt EdDSA-geprüft), aber der Feed-Schutz ist damit zeitlich begrenzt. Empfehlung: Standard lassen; ein Webspace-Problem muss innerhalb dieser Zeit bemerkt werden (`update-pruefen.sh` gelegentlich laufen lassen). `SUSignedFeedFailureExpirationInterval` bleibt beim Standard (20 Tage). `SURequireFeedBundleIdentifier` gibt es erst ab 2.11 (Beta), wird nicht genutzt.
4. **Keine Downgrades.** Die Doku beschreibt keine eigene Regel gegen Downgrades; nur bei der (veralteten) Delegat-Methode `versionComparatorForUpdater:` steht, dass der Standard-Vergleich „bei der Installation“ ein Downgrade verhindern kann. Sparkle bietet ein Update an, wenn `sparkle:version` im Appcast **größer** ist als die der laufenden App, also biete der Appcast nie eine kleinere Nummer an. **Wichtig:** Kein eigener `versionComparator` im Delegat (sonst entfällt dieser Schutz). Ein Angreifer, der nur den Appcast ändern kann, kann damit keine ältere, signierte ZIP unterschieben. Wir sichern doppelt: (a) `update-vorbereiten.sh` verweigert eine Nummer, die nicht größer ist als die bisher höchste; (b) Test mit Probe-Appcast, der eine ältere Version enthält: Sparkle darf sie nicht anbieten (Abschnitt 7). `sparkle:minimumAutoupdateVersion` wird nicht gebraucht.
5. **Reihenfolge Appcast vor/nach ZIP:** Erst ZIP hochladen und prüfen, **dann** den Appcast. Sonst zeigt der Appcast kurz auf eine Datei, die es noch nicht gibt (Nutzer sehen „Update fehlgeschlagen“). Beim Zurückziehen einer fehlerhaften Version in umgekehrter Reihenfolge: **erst Appcast** auf die letzte gute Version zurück, dann die ZIP löschen oder liegen lassen. Den Appcast mit einem **kurzen Cache** ausliefern (z. B. 5 Minuten, das legt die lurohome-Sitzung fest), damit ein Rückzug schnell wirkt.
6. **Keine Verbindung / Server nicht erreichbar:** Die automatische Prüfung schlägt **still** fehl (kein Fenster, kein Absturz); die manuelle Prüfung zeigt eine kurze Meldung „Keine Verbindung zum Updateserver“ (Sparkles Standardfenster, **zu prüfen** in allen fünf Sprachen). Die App läuft normal weiter, Aufträge sind nicht betroffen.
7. **Datenschutz:** `SUEnableSystemProfiling` ist laut Doku **standardmäßig aus** und bleibt **ausdrücklich auf `NO`** (in der `Info.plist` sichtbar eingetragen). Damit gehen **keine** Mac-Daten (Modell, CPU, RAM, Sprache, macOS-Version) aus dem Profil raus. Es wird nur der Appcast per HTTPS abgerufen. Ungeklärt in der Doku: **welche HTTP-Kopfzeilen** Sparkle mitschickt (z. B. User-Agent mit App-Name und Version). Das wird getestet (Mitschnitt mit einem lokalen Testserver, Abschnitt 7) und in die Anleitung geschrieben. Unvermeidlich ist, dass der Webserver die IP-Adresse sieht; auf lurohome.de gilt die dort veröffentlichte Datenschutzerklärung (**zu prüfen** mit der lurohome-Sitzung, ob der Zugriff auf `appcast.xml` im Server-Log landet und ob der Text dazu passt). In der App steht ein Satz: „Beim Suchen nach Updates wird nur die Liste der Versionen abgerufen. Es werden keine Daten über dich oder deinen Mac gesendet.“ **Der Satz darf erst stehen, wenn der Header-Test das bestätigt.**
8. **Risiko „beschädigter Kopiervorgang“:** Sparkle ersetzt die laufende App im selben Ordner über einen eigenen Installer-Prozess. Ob bei einem Absturz mitten drin die alte App erhalten bleibt, steht **nicht** in der Doku (am 07.12.2026 nachgelesen; nur ein behobener Fehler mit fehlenden Dateien in 2.5.2). Bleibt **Handtest** (7.1 Nr. 7). Vor jedem Update läuft **kein** Auftrag, sonst fragt die App vorher (Abschnitt 5.4).
9. **Lieferkette Sparkle selbst:** Version fest gepinnt, vor dem Wechsel Release-Notizen lesen, Paket-Prüfsumme im `Package.resolved` ablegen (Xcode tut das).
10. **Laufende Aufträge:** Ein Update darf keinen Lauf abbrechen. **Geklärt am 07.12.2026 (API-Referenz `SPUUpdaterDelegate`):** `updater(_:shouldPostponeRelaunchForUpdate:untilInvokingBlock:)` gibt `true` zurück, solange ein Lauf (rsync-Auftrag, Commander-Vorgang, Duplikate-Papierkorb) aktiv ist, und ruft den übergebenen Block erst nach dem Ende auf; die App zeigt dabei „Update wird nach dem laufenden Auftrag installiert“. Achtung laut Doku: Die Methode wird **nicht** aufgerufen, wenn der Nutzer beim vorigen Update nicht neu gestartet hat; mit `SUAutomaticallyUpdate = NO` (5.2) gibt es aber kein „Installieren beim Beenden“, das diesen Fall auslöst. Zusätzlich gilt der normale Schutz der App beim Beenden (`applicationShouldTerminate`), falls Sparkle die App beendet. Test in 7.1 Nr. 7.
11. **Gatekeeper-Fenster beim Update:** Sparkle macht ab macOS 14.4 einen Gatekeeper-Scan für signierte Updates (2.6.4). Ob das bei einem selbst signierten, nicht notarisierten Update zu einer Sperre oder Rückfrage führt, ist Teil von Handtest 7.1 Nr. 4.

## 5. Oberfläche

### 5.1 Menü Hilfe → „Nach Updates suchen …“

- Eintrag im Menü **Hilfe**, an erster Stelle über der Anleitung. Standardnamen: **„Nach Updates suchen …“** (de), **„Check for Updates…“** (en), **„Rechercher les mises à jour…“** (fr), **„Buscar actualizaciones…“** (es), **„Cerca aggiornamenti…“** (it). Grau, solange Sparkle gerade prüft (`canCheckForUpdates`).
- SwiftUI-Muster aus der Sparkle-Doku (kleiner Zwischen-View mit ViewModel), eingesetzt in `.commands { CommandGroup(replacing: .help) { … } }`. **Zu prüfen**, ob das den vorhandenen Hilfe-Eintrag der App ersetzt oder ergänzt; es darf kein vorhandener Menüpunkt verloren gehen (Anleitung öffnen).

### 5.2 Einstellung „automatisch prüfen“

- Neuer Abschnitt in den Einstellungen („Updates“):
  - Schalter **„Täglich automatisch nach Updates suchen“**, gekoppelt an `updater.automaticallyChecksForUpdates` (Sparkle merkt sich das selbst in den Benutzer-Einstellungen).
  - Zeile **„Letzte Suche: <Datum>“** (`updater.lastUpdateCheckDate`) und Knopf **„Jetzt suchen“** (dasselbe wie das Menü).
  - **Kein** Schalter „automatisch installieren“ (`SUAllowsAutomaticUpdates = NO`, `SUAutomaticallyUpdate = NO`). Updates werden **angeboten**, der Nutzer entscheidet („Jetzt installieren / Später“). Ein stilles Einspielen von Programmcode wäre bei einer App mit Zugriff auf Backups nicht gewollt.
- **Erste Nachfrage:** `SUEnableAutomaticChecks` **nicht** setzen und `SUPromptUserOnFirstLaunch = YES`: Sparkle fragt beim ersten Start „Soll Ordnerwerk automatisch nach Updates suchen?“ mit „Ja / Nein“. Laut Doku ist automatisches Suchen **bis zur Antwort aus** („initially disabled but users will be prompted“); zur Vorauswahl im Fenster sagt sie nichts (**Handtest**: welcher Knopf ist Standard bei Eingabetaste? Ist es „Ja“, ersetzen wir die Frage durch ein eigenes Blatt mit Standard „Nein“). Das passt zu Lutz‘ Wunsch („fragen, ob täglich geprüft werden soll“). `SUScheduledCheckInterval = 86400`.
- Bei einer **Erstinstallation** und bei **Updates von der ersten Updater-Version** kommt die Frage genau einmal.

### 5.3 Texte in 5 Sprachen und Design

- Eigene Texte (Menü, Einstellungen, Hinweise) kommen in `Localizable.xcstrings` in **de, en, fr, es, it** wie alle anderen. Die Sparkle-Fenster bringen ihre **eigenen** Übersetzungen mit (nicht jede unserer Sprachen ist belegt, siehe 1.2 Punkt 5); fehlt eine, steht das Fenster in Englisch (wird so in die Anleitung geschrieben) oder wir ergänzen einen Ordner `<Sprache>.lproj` mit eigenen Texten (**zu prüfen**, ob Sparkle das zulässt).
- Die Standardfenster von Sparkle sehen aus wie normale Mac-Fenster und folgen **nicht** unserer Designsprache (Instrument Serif, Terrakotta). Wir lassen sie bewusst **in Standardform**: Sie sind geprüft, kommen mit Barrierefreiheit und Dunkelmodus, und ein eigenes Fenster (`SPUUserDriver`) wäre zusätzlicher Code auf einem sicherheitskritischen Weg. Die eigenen Teile (Einstellungsabschnitt, Hinweisblatt) nutzen die Designsprache aus `CLAUDE.md`: Haarlinien, Radius 2 px, Terrakotta als Akzent, hell und dunkel, Schriften Inter/Archivo/Geist Mono aus OTF.
- Release-Notizen (siehe 5.5) sind kurze Texte; die Sprache folgt der Systemsprache soweit vorhanden, sonst Englisch.

### 5.4 Fehlerfälle für Nutzer

- **App liegt im Download-Ordner oder auf dem Schreibtisch / im Disk-Image:** Sparkle kann dann nicht sauber ersetzen (Translokation). Ordnerwerk erkennt, dass die App nicht in `/Applications` oder `~/Applications` liegt, und zeigt vor der ersten Suche **einmal** einen Hinweis: „Bitte zuerst nach Programme verschieben, dann kann Ordnerwerk sich selbst aktualisieren.“ (Auf Anleitung verlinken.) Die Prüfung läuft trotzdem; der Hinweis ist nur ein Hinweis. **Zu prüfen**, wie Sparkle sich außerhalb von `/Applications` verhält.
- **Kein Schreibrecht / Passwort nötig:** Sparkle fragt selbst nach dem Passwort, falls nötig (**zu prüfen**, 1.2 Punkt 4).
- **Fehlermeldung von Sparkle ist technisch:** Wir fangen `SPUUpdaterDelegate`-Fehler ab und zeigen zusätzlich einen kurzen deutschen Satz mit Link zur Anleitung („Hilfe → Updates“). Details bleiben sichtbar.

### 5.5 Release-Notizen

- Je Version eine kurze HTML-Datei (`Release-Notizen-<Version>.html`) auf lurohome.de bzw. eingebettet im Appcast (`<description>` als CDATA, keine Skripte, keine fremden Ressourcen). Das hält die Anzeige im Update-Fenster ohne Nachladen von fremden Seiten. Inhalt: Erste Zeile „Was ist neu“, Liste mit höchstens zehn Punkten, Hinweis bei Freigabe-Änderungen. **Nur Text, keine Skripte**; wird geprüft.

## 6. Die erste Version mit Updater (Übergang)

Wer **0.5.5 oder älter** hat, hat **keinen** Updater und kann keinen bekommen: die alte App kennt `appcast.xml` nicht. Diese Nutzer müssen **einmal von Hand** die neue Version laden und die alte ersetzen. Danach läuft alles über Sparkle.

Wie man es ihnen sagt:
- **Download-Seite auf lurohome.de** (nur die lurohome-Sitzung, nur nach Lutz‘ Ja): Hinweis bei der ersten Updater-Version: „Ab Version 0.6.0 kann sich Ordnerwerk selbst aktualisieren. Wer eine ältere Version hat, lädt sie einmal von Hand (siehe Anleitung); danach nicht mehr.“
- **GitHub-Release-Text** der ersten Version: derselbe Satz, plus kurze Schritte (alte App in den Papierkorb, neue nach Programme, Rechtsklick → Öffnen).
- **`README.md` und `docs/ANLEITUNG.md`:** neuer Abschnitt „Updates“: wie man sucht, wo man es ausschaltet, was Updates senden (nichts Persönliches, siehe 4.7), und der Hinweis für Nutzer alter Versionen. Die Anleitung gibt es bisher auf Deutsch; **zu klären**, ob wie die anderen Texte die fünf Sprachen gelten (bisher steht in `ENTWURF-signatur.md`: Dokumentation nur Deutsch). Ich folge dem bisherigen Stand (nur Deutsch), solange Lutz nichts anderes sagt.
- **Hinweis zur Freigabe:** Wer von einer **ad-hoc-signierten** Fassung (0.4.x oder älter) einmal von Hand umsteigt, muss den Festplattenvollzugriff **einmal neu geben**; ab dann bleibt er (`ENTWURF-signatur.md`). Bei 0.5.x mit „Ordnerwerk Signatur“ **ist das nicht mehr nötig** (zu prüfen: welche der bisher veröffentlichten Versionen schon mit dem Zertifikat signiert war; das hängt davon ab, wann `release.sh` zum ersten Mal verwendet wurde. Vor der Anleitung das genau nachsehen).
- **Optional:** Die letzte **alte** Version 0.5.5 bekommt **keinen** Nachtrag (Ordnerwerk ändert nichts an fremden Installationen aus der Ferne).
- **Erste Version mit Updater erst veröffentlichen, wenn schon eine zweite Testversion bereitliegt**, mit der der ganze Weg einmal getestet wurde (Abschnitt 7, Test 6): Version X (mit Updater) → Version X+1 (Testfall, nicht veröffentlicht) per Sparkle auf dem Mac von Lutz und, wenn möglich, einem zweiten Mac.

## 7. Tests und Bauschritte

### 7.1 Tests

- **Versionsvergleich** (XCTest `UpdateVersionTests`): Die Regel aus 3.1 (0.5.5 → 50500, 0.6.0 → 60000, 0.10.0 → 100000, 1.0.0 → 1000000) wird für Randfälle geprüft, ebenso, dass die Hilfsfunktion im Skript und die im Test dasselbe liefern; die Reihenfolge muss streng steigen.
- **Appcast-Prüfung** (XCTest `AppcastTests`): Eine Probe-`appcast.xml` im Testordner mit drei Einträgen wird eingelesen (`XMLParser` oder `Foundation`); geprüft wird: neueste zuerst, alle URLs `https://`, `sparkle:version` streng steigend, `length` vorhanden, `edSignature` nicht leer, kein Eintrag mit kleinerer Nummer **oben**. Dieser Test prüft **unsere** Datei, nicht Sparkle selbst.
- **Skript-Probelauf** (`Tools/update-vorbereiten.sh --probe`): erzeugt in einem temporären Ordner einen **Probe-Schlüssel** (nicht im echten Schlüsselbund: eine eigene Option `--account` nennt die Doku nicht; belegt ist `sign_update --ed-key-file <Datei>` bzw. `-` für Standardeingabe. Der Probe-Schlüssel wird daher **als Datei** erzeugt, z. B. mit `CryptoKit` `Curve25519.Signing.PrivateKey()` im Test, und nur über `--ed-key-file` benutzt; `generate_keys` wird im Probelauf **nie** aufgerufen, damit der echte Schlüsselbund unberührt bleibt), eine Probe-ZIP aus einer leeren Test-App, signiert, baut den Appcast und prüft ihn mit dem Probe-Schlüssel gegen die ZIP. Zwei **Negativtests**: (a) ZIP nach der Signierung verändert → Prüfung muss scheitern; (b) kleinere Nummer als bisher → das Skript muss ablehnen. Das Skript wird von einem XCTest `UpdateSkriptTests` mit `Process` aufgerufen (wie `SignaturTests`), damit `xcodebuild test` es abdeckt.
- **Info.plist-Test** (`UpdateKonfigTests`): Die gebaute App enthält `SUFeedURL` (https), `SUPublicEDKey` (nicht leer, 44 Zeichen Base64), `SUEnableSystemProfiling = NO`, `SUVerifyUpdateBeforeExtraction = YES`, `SUAutomaticallyUpdate = NO` und **keine** Sandbox-Schlüssel (`SUEnableInstallerLauncherService`, `SUEnableDownloaderService`).
- **Lokalisierung:** Test, dass alle neuen Schlüssel in `Localizable.xcstrings` in de, en, fr, es, it vorhanden sind (wie bei den bisherigen Texten).
- **Handtests am Mac von Lutz (Pflicht vor Veröffentlichung, Ergebnis in `docs/UPDATES.md`):**
  1. Lokaler Testserver (`python3 -m http.server` im eigenen Ordner, nur 127.0.0.1) mit Probe-Appcast und Probe-ZIP: Sparkle findet das Update, lädt es, ersetzt die App, startet neu. Dazu `SUFeedURL` für diesen Test mit einem Startargument/Debug-Bau überschrieben, **nicht** im Release.
  2. **Negativ:** ZIP mit kaputter Signatur; Appcast mit älterer Nummer; Server aus. Jeweils Ergebnis notieren.
  3. **Mitschnitt der Anfrage** am Testserver (Header, Pfad, Abfrageparameter): Beweis für 4.7.
  4. **Quarantäne und Gatekeeper** nach dem Update (1.2 Punkt 1).
  5. **TCC (Festplattenvollzugriff)** nach dem Update (1.2 Punkt 2) und mit **Admin-Passwort** / ohne (1.2 Punkt 4).
  6. Gesamtlauf mit einer **echten** Probe-Veröffentlichung auf einer **Testadresse** (nicht lurohome.de, z. B. lokaler Server oder pve10 für einen Test, **nicht** pve01), bevor lurohome.de etwas bekommt.
  7. Abgebrochenes Update (Programm beenden mitten im Kopieren) und laufender Auftrag (4.10).
  8. Fenster in allen fünf Sprachen ansehen (1.2 Punkt 5).

### 7.2 Bauschritte in Teilen

Je Teil ein kleiner Auftrag; ein Opus-Durchgang je Block (nicht je Teil), danach `/code-review high`, wegen Risiko „hoch“ zusätzlich Fable bzw. Opus mit `max` vor der ersten Veröffentlichung (Schlüssel, Lieferkette).

| Teil | Inhalt | Ergebnis |
|---|---|---|
| U0 | **Vorarbeit (keine Veröffentlichung):** Handtests 1.2 mit einer Wegwerf-App und Sparkle (Probe, lokaler Server), Ergebnisse in `docs/UPDATES.md`. **Entscheidung nach U0**: Sparkle ja oder Plan B (nur Hinweis). | Belege statt Annahmen |
| U1 | Build-Nummer-Regel (3.1), `project.yml`: Sparkle-Paket gepinnt, `Info.plist`-Schlüssel (ohne Schlüssel noch Platzhalter, der Test schlägt an), `UpdateKonfigTests` | App baut mit Sparkle |
| U2 | `Tools/updates-schluessel.sh`, `.gitignore`; Lutz erzeugt den Schlüssel (Passwort), sichert in Keepass; öffentlicher Schlüssel in `project.yml` | Schlüssel da, gesichert |
| U3 | Menüeintrag, Einstellungsabschnitt, ViewModel, Hinweise, 5 Sprachen, Delegat für „laufender Auftrag“ | Oberfläche |
| U4 | `update-vorbereiten.sh`, `update-pruefen.sh`, Tests (Probelauf, Negativfälle), `docs/UPDATES.md` | Skripte |
| U5 | Handtests 7.1 Nr. 1–8 mit echtem Bau, Ergebnisse eintragen | Freigabe-Bedingung |
| U6 | Version 0.6.0 (Updater drin) bauen und signieren; **Veröffentlichung nach Lutz‘ Ja:** GitHub, lurohome.de durch die lurohome-Sitzung, README/Anleitung (Abschnitt 6) | erste Version mit Updater |
| U7 | Zweite, kleine Version zum Prüfen des ganzen Weges (0.6.1) | Nachweis, dass Updates ankommen |

Reihenfolge: U0 zuerst, wegen der offenen Fragen aus 1.2. Fällt U0 schlecht aus, wird dieser Entwurf angepasst, bevor U1 beginnt.

## 8. Ergebnis der Opus-Prüfung (07.12.2026)

Geprüft: Sicherheit (Schlüssel, Appcast, Downgrade, HTTPS), Vereinbarkeit mit selbst signierter, unnotarisierter App und Festplattenvollzugriff, Veröffentlichungsablauf. Grundlage: Sparkle-Doku (Documentation, Publishing, Customization, Security and Reliability, Sandboxing, Programmatic Setup, API-Referenz `SPUUpdaterDelegate`) und GitHub-Releases, gelesen am 07.12.2026. Die FAQ-Seite war nicht erreichbar (404).

**Urteil:** Der Entwurf ist schlüssig und vorsichtig; Bauen nach U0 ist vertretbar. Eingearbeitet wurden:

1. **Schlüsselwechsel geht bei uns nicht** (2.4): Mit `SUVerifyUpdateBeforeExtraction` braucht ein EdDSA-Wechsel laut Doku ein Developer-ID-DMG. Verlust oder Verrat des Schlüssels heißt also: alle laden einmal von Hand. Daher Wiederherstellungstest der Sicherung (2.3).
2. **Signieren nur durch Lutz** (2.4): keine Claude-Sitzung startet `sign_update`; im Schlüsselbund-Dialog nie „Immer erlauben“.
3. **Kein `sign_update --verify` belegt** (3.2): Prüfung selbst mit CryptoKit, öffentlicher Schlüssel aus der gebauten App.
4. **Signierter Appcast** (4.3): geht auch mit eigenem Appcast über `sign_update`; schützt auch Release-Notizen; Schutz verfällt nach 20 Tagen Fehlschlag.
5. **Downgrade** (4.4): kein eigener Versionsvergleich im Delegat.
6. **Laufende Aufträge** (4.10): Delegat-Methode benannt.
7. **Sparkle.framework mitsignieren** (1.2 Punkt 3): von innen nach außen mit „Ordnerwerk Signatur“, nicht `--deep`.
8. **Probe-Schlüssel nur als Datei** (7.1): `generate_keys` im Probelauf nie aufrufen.

**Die zwei „zu prüfen“-Punkte (Quarantäne/Gatekeeper, Festplattenvollzugriff nach Update) kann die Doku nicht klären.** Sie bleiben Pflicht-Handtests in U0, bevor U1 beginnt. Ebenso offen (nur per Test klärbar): Verhalten bei Abbruch mitten im Ersetzen, mitgeschickte HTTP-Kopfzeilen, deutsche und italienische Sparkle-Fenster, Vorauswahl der Erstfrage.

## 9. Beim Bauen (U1 bis U4, 07.12.2026)

**Von Lutz entschieden („wie empfohlen“):** die Fragen 1 bis 10 unten wie empfohlen, Frage 11 ja.

Abweichungen und Ergänzungen:

1. **Kein Swift Package** (statt 1.1 und 4.9): Sparkle 2.10.1 liegt wie rsync unter `Vendor/Sparkle/` (aus dem in U0 geprüften Archiv), mit Prüfsummen. Der Bau lädt nichts aus dem Internet. Zusätzlich liegt `generate_keys` dort, damit das Schlüsselskript nicht von einem Wegwerf-Ordner abhängt.
2. **Eigener Name im Schlüsselbund** (`--account ordnerwerk`); die Option gibt es in 2.10.1.
3. **`sign_update --verify` gibt es in 2.10.1 doch.** Geprüft wird trotzdem selbst mit CryptoKit (`Tools/update-werkzeug.swift`), weil so nur der öffentliche Schlüssel nötig ist.
4. **Bisheriger Appcast** wird vor der Übernahme der Einträge auf unsere Unterschrift geprüft, sonst Abbruch.
5. **Skripte mit dem echten Schlüssel** verweigern den Start ohne Terminal und aus Claude-Sitzungen (`CLAUDECODE`). Das ist eine Hürde gegen Versehen, kein Schutz gegen Absicht.
6. **`release.sh`** bricht ohne gültigen öffentlichen Schlüssel ab; nur `--adhoc` warnt und baut weiter. Die ad-hoc-ZIP heißt `…-adhoc.zip`, damit sie nie eine veröffentlichte überschreibt.
7. **Laufende Aufträge** (4.10): Die App prüft die app-weite Aktionssperre und hält sie bis zum Neustart (höchstens 60 Sekunden).
8. **Fehlermeldungen** (5.4): kein zweites Fenster neben dem von Sparkle; die Angabe steht in den Einstellungen unter „Updates“. Stille Fehler der Hintergrundsuche bleiben still.
9. Der **Datenschutzsatz in der App** (4.7) fehlt bewusst bis zum Kopfzeilen-Test in U5.

**Opus-Prüfung von U1 bis U4 (07.12.2026), behoben:**

10. **Sperre hing an der Ansicht:** Wechselte man mitten im Lauf die Seitenleiste, wurde die Steuerung samt Sperre freigegeben, der Lauf ging weiter und ein Update hätte neu gestartet. Jetzt hält der laufende Vorgang selbst die Sperre (rsync-Lauf, Duplikate, Zusammenführen); auch das Aufräumen im Papierkorb nimmt sie.
11. **Wache bei Fehlern:** Ließ sich die Sperre nicht prüfen, wurde sofort installiert. Jetzt wartet die Wache.
12. **Beenden:** Sparkle beendet die App auch ohne die Wache zu fragen (Installieren beim Beenden, erneuter Versuch; Korrektur zu 4.10: das gibt es auch mit `SUAutomaticallyUpdate = NO`). `applicationShouldTerminate` fragt darum bei jedem Lauf nach, der die Sperre hält, nicht nur beim Commander.
13. **Erste Frage:** Sparkles eigenes Fenster hat „automatisch suchen“ als Standard. Die App fragt selbst, „Nein“ mit der Eingabetaste (5.2).
14. **Skripte:** Das Schlüsselskript legt nie einen neuen Schlüssel an, wenn in `project.yml` schon einer steht, löscht die Klartext-Sicherung, sobald sie sicher abgelegt ist (ohne Zurückspeicher-Test, zu kompliziert) und versteht hineingezogene Pfade. `update-vorbereiten.sh` unterschreibt eine geprüfte Kopie der ZIP und nimmt die kleinste macOS-Version aus der App. Release-Notizen zusätzlich mit Erlaubnisliste. Die Sparkle-Prüfung umfasst alle Dateien und die Signatur des Frameworks.

## Offene Fragen an Lutz

1. **Sparkle 2 als Weg?** Empfehlung: **ja**, nach den Handtests aus U0; fallen sie schlecht aus (Gatekeeper fragt bei jedem Update, Freigabe weg), gehen wir auf „nur Hinweis“ (Variante C).
2. **Automatisch prüfen: beim ersten Start fragen** oder erst beim zweiten (Sparkle-Standard)? Empfehlung: **beim ersten Start**, Standard „Nein“, damit nichts ohne Wissen im Netz abgefragt wird.
3. **Nummernregel für die Build-Nummer** (`CURRENT_PROJECT_VERSION`): Empfehlung **Haupt×1.000.000 + Neben×10.000 + Fehler×100** (0.6.0 = 60000, 0.10.0 = 100000, 1.0.0 = 1000000), lückenlos aus der Version abgeleitet. Alternative: einfach hochzählen (1, 2, 3 …). Empfehlung wegen Verwechslungen: ableiten.
4. **Updates nur anbieten oder auch stillschweigend einspielen?** Empfehlung: **nur anbieten** (Nutzer klickt „Installieren“).
5. **Signierter Appcast** (`SURequireSignedFeed`) einschalten? Empfehlung: **ja**, wenn U0 zeigt, dass es ohne Developer-ID funktioniert; schützt die Liste auch bei einem Webspace-Problem.
6. **Wo liegt die ZIP?** Empfehlung: **lurohome.de** (Appcast und ZIP gemeinsam, eine Quelle für die App), **GitHub-Release** zur Sicherung und für Nutzer, die sie dort laden. Kein automatischer Wechsel zwischen beiden.
7. **Wer hostet?** Die lurohome-Sitzung legt Ordner und Zugriff auf lurohome.de fest, erst nach Lutz‘ Ja. Empfehlung: Pfad `…/ordnerwerk/` mit `appcast.xml` und den ZIPs, kurzer Cache für den Appcast.
8. **Sparkle-Fenster in Standardform lassen?** Empfehlung: **ja** (weniger eigener Code auf dem Sicherheitsweg); nur eigene Teile in der Designsprache.
9. **Dokumentation nur Deutsch** (wie bisher) oder in fünf Sprachen? Empfehlung: nur Deutsch, die Oberfläche selbst in fünf Sprachen.
10. **Versionsnummer der ersten Version mit Updater:** Empfehlung **0.6.0**.
11. **Signieren nur durch dich im eigenen Terminal** (neu nach der Opus-Prüfung, 2.4): Einverstanden, dass keine Claude-Sitzung Updates signiert? Empfehlung: **ja**. **Entschieden (Lutz, 07.12.2026): ja.**
12. **Zeitpunkt der Umsetzung:** nach der Prüfung dieses Entwurfs durch Opus und nach Lutz‘ Freigabe; ein Teil pro Sitzung.
