# Entwurf: SSH-Ziele (Block D für 1.0.0, Risiko HOCH)

Stand 11.12.2026, von Claude (Sonnet) geschrieben, Prüfung durch Opus vor dem Bau. Lutz hat SSH-Ziele für 1.0.0 beschlossen; die Einzelheiten unten sind Vorschläge.

## Ziel und Abgrenzung

Ein Auftrag kann als Ziel einen Ordner auf einem anderen Rechner haben (NAS, Server): `benutzer@host:/pfad`. rsync läuft über das mitgelieferte Programm `/usr/bin/ssh` des Macs. **Version 1.0.0 kann bei SSH-Zielen nur:** Vergleichen und Kopieren im Modus „Spiegel“ (Mac → Server), auch geplant. **Nicht** bei SSH-Zielen (Knöpfe gesperrt, mit Hinweis): Exakte Kopie (`--delete`), „Mit Ständen“, Papierkorb-Ansicht, Wiederherstellen, Backup prüfen, Duplikate usw. (die lesen das Ziel als lokalen Ordner). Grund: Alle Löschschutz-Prüfungen der App (Markierungsdatei, Zählen, Hardlink-Test, Ziel-Wächter) arbeiten auf dem lokalen Dateisystem. Auf einem entfernten Rechner wären sie neu zu bauen; das ist 1.1.

## Was nie passiert

- **Kein Passwort** wird von der App gefragt, gespeichert oder an ssh gegeben. ssh läuft mit `BatchMode=yes`: Fragt der Server nach einem Passwort, schlägt die Anmeldung fehl. Anmeldung nur mit Schlüssel.
- **Keine Zugangsdaten im Repository oder in Logs.** Protokolle zeigen die Befehlszeile; sie enthält Benutzer, Host, Port und den **Pfad** der Schlüsseldatei, nie ihren Inhalt.
- **Kein automatisches Vertrauen in Server.** `StrictHostKeyChecking=yes` mit einer **eigenen** Datei `known_hosts` im Datenordner der App (nicht `~/.ssh/known_hosts`). Neue Server werden nur nach ausdrücklicher Bestätigung des Fingerabdrucks durch Lutz aufgenommen.
- Kein `--delete` zu einem SSH-Ziel (Exakte Kopie gesperrt); es wird nur kopiert.

## Auftrag (Daten)

`Auftrag` bekommt `ssh: SSHZiel?` (nil = lokal, bestehende Aufträge unverändert):
`host` (Name oder IP), `benutzer`, `port` (Standard 22), `schluessel` (Pfad der privaten Schlüsseldatei, optional; leer = Standardschlüssel/ssh-agent des Macs). `ziel` bleibt der Pfad auf dem Server und muss mit `/` beginnen.
Prüfung der Eingaben (Whitelist, weil sie in eine Befehlszeile gehen): Host `[A-Za-z0-9.-]` oder IPv6 in `[...]` mit `[0-9a-fA-F:]`, nicht mit `-` beginnend; Benutzer `[A-Za-z0-9._-]`, nicht mit `-` beginnend; Port 1…65535; Zielpfad ohne Zeilenumbruch/NUL; Schlüsselpfad absolut, muss eine lesbare normale Datei sein. Argumente werden **als Liste** an `Process` gegeben (keine Shell). Das Ziel für rsync wird `benutzer@host:/pfad/` (bei IPv6 `benutzer@[::1]:/pfad/`); der Pfad wird mit `--protect-args`/`-s` übergeben, damit der Server-Pfad nicht von einer Shell zerlegt wird (bei rsync 3.5.2 ist das der Standard `--secluded-args`; wir setzen `-s` ausdrücklich).

## rsync-Aufruf

`-e` bekommt eine Liste als **ein** Argument: `ssh -oBatchMode=yes -oStrictHostKeyChecking=yes -oUserKnownHostsFile=<Datenordner>/known_hosts -oIdentitiesOnly=yes (nur wenn Schlüssel gewählt) -i <Schlüssel> -p <Port> -oConnectTimeout=15 -oServerAliveInterval=10 -oServerAliveCountMax=3`. Pfade mit Leerzeichen im Wert von `-e` werden von rsync an Leerzeichen zerlegt: Darum werden Datenordner- und Schlüsselpfad mit Leerzeichen **abgelehnt** (Fehlermeldung) oder die Datei über einen Link ohne Leerzeichen angeboten; kein Maskieren-Raten. Der Datenordner `~/Library/Application Support/Ordnerwerk` enthält ein Leerzeichen, darum liegt eine Kopie von `known_hosts` unter `~/.ordnerwerk-ssh/known_hosts` (ohne Leerzeichen, Rechte 0600, Ordner 0700). Verbindungsabbruch mitten im Lauf: ssh beendet sich nach höchstens 30 s ohne Antwort, rsync endet mit Fehler (Exit 12/30/255); der Lauf zeigt „Verbindung verloren“ und schreibt einen Verlaufseintrag „Ziel fehlt“. Das ist der Ersatz für den lokalen Ziel-Wächter.

## Schlüssel und Server einrichten (Baustein „Aufträge“, Abschnitt SSH)

1. **Schlüssel:** Entweder eigene Datei wählen, oder „Schlüssel anlegen“: `ssh-keygen -t ed25519 -N "" -f ~/.ordnerwerk-ssh/id_ordnerwerk -C ordnerwerk` (ohne Passphrase, Datei 0600; Hinweis in der App: wer den Mac hat, hat den Schlüssel; am besten auf dem Server nur für diesen Zweck zulassen). Die öffentliche Hälfte wird angezeigt und per Knopf kopiert, mit dem Text, wie sie in `~/.ssh/authorized_keys` des Servers kommt. Die App fügt nie selbst etwas auf dem Server ein.
2. **Server vertrauen:** „Verbindung testen“ holt den Host-Schlüssel mit `ssh-keyscan -T 10 -p <Port> -t ed25519,ecdsa,rsa <Host>`, zeigt **Fingerabdruck (SHA256) und Schlüsselart** und fragt: „Stimmt dieser Fingerabdruck mit deinem Server überein?“. Erst auf „Ja“ wird die Zeile in `known_hosts` geschrieben (nur diese eine). Ändert sich der Schlüssel später, schlägt ssh fehl (`StrictHostKeyChecking=yes`); die App zeigt „Der Server hat sich geändert“ und bietet **kein** automatisches Ersetzen an (Lutz muss die Zeile bewusst über „Vertrauen zurücksetzen“ entfernen und neu bestätigen).
3. **Test:** `ssh … benutzer@host true` (BatchMode, 15 s) und danach `ssh … test -d <pfad>`; Ergebnis in einfachen Worten (Anmeldung abgelehnt / Zeit überschritten / Ordner fehlt / OK).

## Sicherheitsregeln im Code

- Mehr als ein Ziel-Typ: `Notbremse.pruefeKopie` und der Markierungsdatei-Zwang gelten für lokale Ziele; für SSH-Ziele gibt es kein `--delete`, also keinen Markierungszwang. Die Prüfung „Quelle leer“, „Quelle nicht lesbar“ bleibt.
- `RsyncArguments.bauen` bekommt `ssh` in der Eingabe; im Modus `.exakteKopie` und mit `staende` wirft es bei SSH einen Fehler (zweite Sperre neben der Oberfläche). `--backup-dir` (Papierkorb) bleibt: er liegt dann auf dem Server unter `<ziel>/.rbm-papierkorb/<Stempel>`.
- Zeitplan: ein geplanter Lauf zu einem SSH-Ziel nutzt dieselben Argumente (keine Schlüsselabfrage, kein Agent nötig, wenn die Schlüsseldatei ohne Passphrase ist). Wenn der Schlüssel eine Passphrase hat, scheitert BatchMode: Ergebnis „Fehler“ mit klarer Meldung.
- `known_hosts` und der Schlüsselordner werden nur von der App geschrieben; Rechte 0700/0600 beim Anlegen und vor jedem Lauf nachgeprüft (sonst Fehler).
- Der Verlaufseintrag und das Protokoll nennen Host und Benutzer (nötig zum Nachvollziehen), nie Schlüsselinhalt.
- Die Datenschutzzeile der App (keine Daten verlassen den Mac außer an das gewählte Ziel) bleibt wahr.

## Tests

Eingabeprüfung (Whitelist, `-oProxyCommand=…` als Host, Host `-x`, Benutzer mit Leerzeichen/Semikolon, Port 0/70000, Pfad mit Zeilenumbruch); Argumentliste (Reihenfolge, `-e`-Argument, `--`, Ziel `benutzer@host:/pfad/`, IPv6); Sperre Exakte Kopie/Stände bei SSH; Ablehnen von Pfaden mit Leerzeichen; `known_hosts`-Zeile aus `ssh-keyscan`-Ausgabe (Parser) und Fingerabdruck-Berechnung (SHA256, Base64 ohne Padding); `known_hosts` nur nach ausdrücklicher Bestätigung geschrieben; Rechte 0600/0700; Auftrag ohne `ssh` lädt unverändert (alte JSON). Ein echter Test gegen `localhost` ist möglich, wenn „Entfernte Anmeldung“ am Mac an ist; sonst von Hand im Block E.

## Fragen an Opus (bitte prüfen)

1. Lücken bei Befehls-Einschleusung (`-e`, Host, Benutzer, Pfad, Schlüsselpfad, `--` vor dem Ziel)?
2. Ist „kein Passwort, nur Schlüssel ohne Passphrase im Home des Benutzers“ als Standard vertretbar, oder soll die App stattdessen nur vorhandene Schlüssel/ssh-agent verwenden?
3. Reicht das Umgehen von Pfaden mit Leerzeichen durch `~/.ordnerwerk-ssh/` oder ist ein anderer Weg (ssh-Konfigurationsdatei mit `-F`) sicherer? (Ein `-F`-File löst das Leerzeichenproblem und erlaubt die Optionen ohne Maskieren.)
4. Ist der Verzicht auf alle schreibenden Sonderfälle (Exakte Kopie, Stände) bei SSH richtig begrenzt, und fehlt eine Sperre (z. B. Duplikate/Commander, die den Auftrag nicht benutzen)?
5. Risiken beim geplanten Lauf (launchd) mit SSH.
