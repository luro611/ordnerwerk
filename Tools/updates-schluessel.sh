#!/bin/bash
# Legt den Update-Schlüssel an (einmal) und prüft seine Sicherung. NUR VON LUTZ in der Terminal-App starten.
#
#   Tools/updates-schluessel.sh                     Schlüssel anlegen, sichern, Sicherung prüfen
#   Tools/updates-schluessel.sh --pruefen <Datei>   eine Sicherung (z. B. aus KeePass) prüfen
#
# Der geheime Teil bleibt im Anmeldungs-Schlüsselbund. Die Sicherungsdatei landet in
# ~/Ordnerwerk-Signatur-Sicherung, nie im Projekt. Der öffentliche Teil ist nicht geheim.
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/update-gemeinsam.sh"
ORDNER="$HOME/Ordnerwerk-Signatur-Sicherung"
SICHERUNG="$ORDNER/ordnerwerk-update.eddsa"

case "${1:-}" in
  ""|--pruefen) ;;
  -h|--help) sed -n '2,9p' "$0"; exit 0 ;;
  *) abbruch "Unbekannte Angabe: $1 (Hilfe: --help)" ;;
esac
nur_von_hand
sparkle_unveraendert
umask 077
ARBEIT="$(mktemp -d)"; trap 'rm -rf "$ARBEIT"' EXIT
echo "Einen Moment, das Prüfwerkzeug wird gebaut …"
baue_werkzeug "$ARBEIT/werkzeug"

# Prüft, ob die Datei $1 zum öffentlichen Schlüssel $2 gehört: Probetext damit unterschreiben, öffentlich prüfen.
sicherung_passt() {
  local signatur
  echo "Ordnerwerk Wiederherstellungstest" > "$ARBEIT/probe.txt"
  signatur="$("$SPARKLE/bin/sign_update" --ed-key-file "$1" -p "$ARBEIT/probe.txt")" || return 1
  "$ARBEIT/werkzeug" pruefe "$2" "$signatur" "$ARBEIT/probe.txt"
}

if [ "${1:-}" = "--pruefen" ]; then
  [ -f "${2:-}" ] || abbruch "Datei nicht gefunden. Aufruf: Tools/updates-schluessel.sh --pruefen <Datei>"
  OEFFENTLICH="$(aus_yml SUPublicEDKey)"
  schluessel_gueltig "$OEFFENTLICH" || abbruch "In project.yml steht noch kein öffentlicher Schlüssel."
  sicherung_passt "$2" "$OEFFENTLICH" || abbruch "Diese Datei passt NICHT zum Schlüssel der App."
  echo "OK: Die Sicherung passt zum Schlüssel der App."
  exit 0
fi

cat <<TEXT

Update-Schlüssel für Ordnerwerk
===============================
Mit diesem Schlüssel werden Updates unterschrieben. Geht er verloren, müssen alle
Nutzer die App einmal von Hand neu laden. Darum wird er gleich gesichert.

Wenn der Mac fragt, ob auf den Schlüsselbund zugegriffen werden darf:
Passwort eingeben und „Erlauben“ wählen, NICHT „Immer erlauben“.

TEXT
ja_gefragt "Weiter?" || exit 0

echo
echo "1/4 Schlüssel anlegen (gibt es schon einen, bleibt er unverändert) …"
"$SPARKLE/bin/generate_keys" --account "$KONTO"
OEFFENTLICH="$("$SPARKLE/bin/generate_keys" --account "$KONTO" -p)"
schluessel_gueltig "$OEFFENTLICH" || abbruch "Der öffentliche Schlüssel ließ sich nicht lesen."

echo
echo "2/4 Sicherung schreiben …"
mkdir -p "$ORDNER"; chmod 700 "$ORDNER"
if [ -e "$SICHERUNG" ]; then
  echo "Es gibt schon eine Datei $SICHERUNG, sie wird nur geprüft."
else
  "$SPARKLE/bin/generate_keys" --account "$KONTO" -x "$SICHERUNG"
  chmod 600 "$SICHERUNG"
fi
sicherung_passt "$SICHERUNG" "$OEFFENTLICH" || abbruch "Die Sicherung passt nicht zum Schlüssel. Nichts löschen, bitte Claude Bescheid geben."
echo "Die Datei passt zum Schlüssel."

cat <<TEXT

3/4 Jetzt in KeePass sichern
  a) In KeePass einen neuen Eintrag „Ordnerwerk Update-Schlüssel“ anlegen.
  b) Diese Datei als Anhang hineinlegen:
       $SICHERUNG
     (Im Finder: Gehe zu → Gehe zum Ordner …, dann ~/Ordnerwerk-Signatur-Sicherung)
  c) KeePass speichern. Gut ist eine zweite Kopie auf einem Datenträger außerhalb des Macs.
  d) Wiederherstellungstest: Den Anhang aus KeePass unter einem ANDEREN Namen speichern,
     z. B. in denselben Ordner als „test.eddsa“.

TEXT
while true; do
  read -r -p "Pfad zur Datei aus KeePass (Datei ins Fenster ziehen, Eingabetaste; leer = später): " PROBE
  PROBE="${PROBE%% }"; PROBE="${PROBE//\\ / }"; PROBE="${PROBE#\'}"; PROBE="${PROBE%\'}"; PROBE="${PROBE/#\~/$HOME}"
  if [ -z "$PROBE" ]; then
    echo "Später prüfen mit: Tools/updates-schluessel.sh --pruefen <Datei>"
    echo "Die Sicherungsdatei bleibt liegen, bis du geprüft hast."
    break
  fi
  if [ "$PROBE" -ef "$SICHERUNG" ]; then echo "Das ist dieselbe Datei. Bitte die aus KeePass nehmen."; continue; fi
  if [ -f "$PROBE" ] && sicherung_passt "$PROBE" "$OEFFENTLICH"; then
    echo "OK: Die Sicherung aus KeePass funktioniert."
    if ja_gefragt "Beide Dateien auf dem Mac jetzt löschen (KeePass behält den Anhang)?"; then
      rm -f "$PROBE" "$SICHERUNG"
      echo "Gelöscht."
    fi
    break
  fi
  echo "Diese Datei passt nicht. Bitte noch einmal."
done

echo
echo "4/4 Öffentlichen Schlüssel eintragen (nicht geheim)"
echo "    $OEFFENTLICH"
ALT="$(aus_yml SUPublicEDKey)"
if [ "$ALT" = "$OEFFENTLICH" ]; then
  echo "Er steht schon in project.yml."
elif [ "$ALT" != "$PLATZHALTER" ]; then
  echo "ACHTUNG: In project.yml steht ein ANDERER Schlüssel. Ich ändere nichts."
  echo "Ein Wechsel hieße, dass alle Nutzer von Hand neu laden müssen. Bitte erst Claude fragen."
  exit 1
elif ja_gefragt "In Ordnerwerk/project.yml eintragen?"; then
  sed -i '' "s|$PLATZHALTER\"|$OEFFENTLICH\"|" "$YML"
  [ "$(aus_yml SUPublicEDKey)" = "$OEFFENTLICH" ] || abbruch "Eintragen hat nicht geklappt."
  echo "Eingetragen. Sag Claude Bescheid, damit die Änderung geprüft und gespeichert (committet) wird."
else
  echo "Nicht eingetragen. Das Skript kann jederzeit noch einmal laufen."
fi
