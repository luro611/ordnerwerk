#!/bin/bash
# Prüft eine veröffentlichte Version: Liste und ZIP von den öffentlichen Adressen laden, Unterschriften prüfen.
# Liest nur, ändert nichts und braucht keinen geheimen Schlüssel.
#
#   Tools/update-pruefen.sh <Version>
#   Tools/update-pruefen.sh <Version> --appcast <Datei> --zip <Datei> [--schluessel <öffentlich>]   (Dateien auf dem Mac)
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/update-gemeinsam.sh"
hilfe() { awk 'NR>1 && /^#/ {print; next} NR>1 {exit}' "$0"; }

VERSION=""; APPCAST=""; ZIP=""; OEFFENTLICH=""; WERKZEUG=""
while [ $# -gt 0 ]; do
  case "$1" in
    --appcast) APPCAST="${2:?}"; shift ;;
    --zip) ZIP="${2:?}"; shift ;;
    --schluessel) OEFFENTLICH="${2:?}"; shift ;;
    --werkzeug) WERKZEUG="${2:?}"; shift ;;
    -h|--help) hilfe; exit 0 ;;
    -*) abbruch "Unbekannte Angabe: $1" ;;
    *) VERSION="$1" ;;
  esac
  shift
done
[ -n "$VERSION" ] || { hilfe; exit 1; }
BUILD="$(build_nummer "$VERSION")" || abbruch "Keine gültige Version: $VERSION"
ARBEIT="$(mktemp -d)"; trap 'rm -rf "$ARBEIT"' EXIT
# Der Schlüssel kommt aus dem Projekt, nie aus dem Heruntergeladenen.
[ -n "$OEFFENTLICH" ] || OEFFENTLICH="$(aus_yml SUPublicEDKey)"
schluessel_gueltig "$OEFFENTLICH" || abbruch "Kein gültiger öffentlicher Schlüssel (project.yml)."
[ -n "$WERKZEUG" ] || { WERKZEUG="$ARBEIT/werkzeug"; baue_werkzeug "$WERKZEUG"; }

lade() { curl -fsS --proto '=https' --proto-redir '=https' -L -o "$2" "$1" || abbruch "Nicht erreichbar: $1"; }
OEFFENTLICHE_ADRESSEN=0
if [ -z "$APPCAST" ]; then
  OEFFENTLICHE_ADRESSEN=1
  APPCAST="$ARBEIT/appcast.xml"; lade "$(aus_yml SUFeedURL)" "$APPCAST"
fi
"$WERKZEUG" pruefe-feed "$OEFFENTLICH" "$APPCAST"
OBEN="$("$WERKZEUG" oberster "$APPCAST")"
zeile() { printf '%s\n' "$OBEN" | sed -n "${1}p"; }
[ "$(zeile 1)" = "$VERSION" ] && [ "$(zeile 2)" = "$BUILD" ] || abbruch "Oben in der Liste steht $(zeile 1) ($(zeile 2)), erwartet $VERSION ($BUILD)."
URL="$(zeile 3)"
[ "${URL##*/}" = "Ordnerwerk-$VERSION.zip" ] || abbruch "Die Liste zeigt auf die falsche Datei: $URL"
[ -n "$ZIP" ] || { ZIP="$ARBEIT/Ordnerwerk-$VERSION.zip"; lade "$URL" "$ZIP"; }
[ "$(stat -f %z "$ZIP")" = "$(zeile 5)" ] || abbruch "Die Länge der ZIP stimmt nicht mit der Liste überein."
"$WERKZEUG" pruefe "$OEFFENTLICH" "$(zeile 4)" "$ZIP"
SUMME="$(shasum -a 256 "$ZIP" | cut -d' ' -f1)"
DATEI="$PROJ/dist/Ordnerwerk-$VERSION.zip.sha256"
if [ "$OEFFENTLICHE_ADRESSEN" = 1 ] && [ -f "$DATEI" ]; then
  [ "$SUMME" = "$(cut -d' ' -f1 "$DATEI")" ] || abbruch "SHA-256 weicht von $DATEI ab."
fi
echo "OK: Version $VERSION, Liste und ZIP richtig unterschrieben. SHA-256 $SUMME"
