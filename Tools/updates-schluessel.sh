#!/bin/bash
# Legt den Update-Schlüssel an (einmal) und prüft seine Sicherung. NUR VON LUTZ in der Terminal-App starten.
#
#   Tools/updates-schluessel.sh                     Schlüssel anlegen und sichern
#   Tools/updates-schluessel.sh --pruefen <Datei>   (freiwillig) prüfen, ob eine Sicherung zum Schlüssel passt
#
# Der geheime Teil bleibt im Anmeldungs-Schlüsselbund. Die Sicherungsdatei landet kurz in
# ~/Ordnerwerk-Signatur-Sicherung, nie im Projekt, und wird gelöscht, sobald sie sicher abgelegt ist.
# Der öffentliche Teil ist nicht geheim. Steht schon ein Schlüssel in project.yml, wird NIE ein neuer angelegt.
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/update-gemeinsam.sh"
ORDNER="$HOME/Ordnerwerk-Signatur-Sicherung"
SICHERUNG="$ORDNER/ordnerwerk-update.eddsa"
hilfe() { awk 'NR>1 && /^#/ {print; next} NR>1 {exit}' "$0"; }

case "${1:-}" in
  ""|--pruefen) ;;
  -h|--help) hilfe; exit 0 ;;
  *) abbruch "Unbekannte Angabe: $1 (Hilfe: --help)" ;;
esac
nur_von_hand
sparkle_unveraendert
umask 077
ARBEIT="$(mktemp -d)"
# Beim Ende: Arbeitsordner weg, und laut sagen, wenn die geheime Sicherungsdatei noch auf dem Mac liegt.
ende() {
  rm -rf "$ARBEIT"
  if [ -e "$SICHERUNG" ]; then
    echo
    echo "ACHTUNG: Die geheime Sicherungsdatei liegt noch auf dem Mac:"
    echo "  $SICHERUNG"
    echo "Erst sicher ablegen (KeePass oder USB-Stick), dann das Skript noch einmal starten; es löscht sie dann."
    echo "Nicht weitergeben und nicht in andere Ordner auf dem Mac kopieren."
  fi
}
trap ende EXIT
echo "Einen Moment, das Prüfwerkzeug wird gebaut …"
baue_werkzeug "$ARBEIT/werkzeug"

# Prüft, ob die Datei $1 zum öffentlichen Schlüssel $2 gehört: Probetext damit unterschreiben, öffentlich prüfen.
sicherung_passt() {
  local signatur
  echo "Ordnerwerk Wiederherstellungstest" > "$ARBEIT/probe.txt"
  signatur="$("$SPARKLE/bin/sign_update" --ed-key-file "$1" -p "$ARBEIT/probe.txt")" || return 1
  "$ARBEIT/werkzeug" pruefe "$2" "$signatur" "$ARBEIT/probe.txt"
}

# Liegt $1 in unserem Sicherungsordner? Nur dort wird gelöscht (nie z. B. die Kopie auf einem USB-Stick).
im_sicherungsordner() {
  local d
  d="$(cd "$(dirname "$1")" 2>/dev/null && pwd -P)" || return 1
  [ "$d" = "$(cd "$ORDNER" 2>/dev/null && pwd -P)" ]
}

# Nach einer erfolgreichen Prüfung der Kopie $1: die Dateien auf dem Mac löschen (nur im Sicherungsordner).
aufraeumen_nach_test() {
  local probe="$1" weg=("$SICHERUNG")
  if [ "$probe" != "$SICHERUNG" ] && im_sicherungsordner "$probe"; then weg+=("$probe"); fi
  [ -e "$SICHERUNG" ] || [ "${#weg[@]}" -gt 1 ] || return 0
  echo "Auf dem Mac gelöscht werden (KeePass behält den Anhang):"
  printf '  %s\n' "${weg[@]}"
  if ja_gefragt "Jetzt löschen?"; then
    rm -f "${weg[@]}"
    echo "Gelöscht."
  fi
  if ! im_sicherungsordner "$probe"; then
    echo "Die geprüfte Datei $probe liegt woanders und bleibt. Liegt sie nicht auf deinem Sicherungs-Datenträger, bitte selbst löschen."
  fi
}

if [ "${1:-}" = "--pruefen" ]; then
  [ -f "${2:-}" ] || abbruch "Datei nicht gefunden. Aufruf: Tools/updates-schluessel.sh --pruefen <Datei>"
  OEFFENTLICH="$(aus_yml SUPublicEDKey)"
  schluessel_gueltig "$OEFFENTLICH" || abbruch "In project.yml steht noch kein öffentlicher Schlüssel."
  sicherung_passt "$2" "$OEFFENTLICH" || abbruch "Diese Datei passt NICHT zum Schlüssel der App."
  echo "OK: Die Sicherung passt zum Schlüssel der App."
  aufraeumen_nach_test "$2"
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
ALT="$(aus_yml SUPublicEDKey)"
if schluessel_gueltig "$ALT"; then
  # Die App hat schon einen Schlüssel. Ein neuer wäre wertlos (alte Installationen nehmen ihn nicht an), also nur
  # nachsehen, ob genau dieser im Schlüsselbund steckt.
  echo "1/4 In project.yml steht schon ein Schlüssel. Es wird KEIN neuer angelegt, nur nachgesehen …"
  IM_BUND="$("$SPARKLE/bin/generate_keys" --account "$KONTO" -p 2>/dev/null)" || IM_BUND=""
  if ! schluessel_gueltig "$IM_BUND"; then
    cat <<TEXT
Im Schlüsselbund dieses Macs ist kein Update-Schlüssel (z. B. neuer Mac).
NICHT neu anlegen. Stattdessen die Sicherung aus KeePass einspielen:
  1. Anhang aus KeePass speichern und prüfen:  Tools/updates-schluessel.sh --pruefen <Datei>
  2. Einspielen:  Vendor/Sparkle/bin/generate_keys --account $KONTO -f <Datei>
  3. Die gespeicherte Datei danach löschen.
TEXT
    exit 1
  fi
  [ "$IM_BUND" = "$ALT" ] || abbruch "Im Schlüsselbund steckt ein ANDERER Schlüssel als in project.yml. Nichts ändern, bitte Claude fragen."
  OEFFENTLICH="$ALT"
  echo "Der Schlüssel im Schlüsselbund passt zu project.yml."
else
  echo "1/4 Schlüssel anlegen (gibt es schon einen, bleibt er unverändert) …"
  "$SPARKLE/bin/generate_keys" --account "$KONTO"
  OEFFENTLICH="$("$SPARKLE/bin/generate_keys" --account "$KONTO" -p)"
  schluessel_gueltig "$OEFFENTLICH" || abbruch "Der öffentliche Schlüssel ließ sich nicht lesen."
fi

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

3/4 Die Datei sicher ablegen
  Der Ordner mit der Datei „ordnerwerk-update.eddsa“ öffnet sich gleich im Finder.
  Leg sie an einen sicheren Ort außerhalb des Macs, z. B. als Anhang in KeePass
  oder auf einen USB-Stick, den du gut aufhebst. Danach wird sie vom Mac gelöscht.

TEXT
open "$ORDNER" || true
if ja_gefragt "Liegt die Datei jetzt sicher (KeePass oder USB-Stick)?"; then
  rm -f "$SICHERUNG"
  echo "Gelöscht. Der Schlüssel ist jetzt nur noch im Schlüsselbund und in deiner Sicherung."
else
  echo "Die Datei bleibt vorerst liegen. Einfach das Skript später noch einmal starten."
fi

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
