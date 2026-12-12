#!/bin/bash
# Unterschreibt die fertige ZIP und schreibt die Versionsliste (appcast.xml). Lädt NICHTS hoch.
#
#   Tools/update-vorbereiten.sh <Version> [--notizen <Datei.html>] [--erste-veroeffentlichung] [--bisher <appcast.xml>]
#       vorher Tools/release.sh; NUR VON LUTZ in der Terminal-App (benutzt den geheimen Schlüssel)
#   Tools/update-vorbereiten.sh --probe [<Ausgabeordner>]
#       Probelauf mit Wegwerf-Schlüssel und Probe-ZIP, der Schlüsselbund bleibt unberührt
#
# Ergebnis: dist/update/appcast.xml und dist/update/Ordnerwerk-<Version>.zip
# Ältere ZIPs in dist/update/ werden danach gelöscht (nicht beim Probelauf).
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/update-gemeinsam.sh"
hilfe() { awk 'NR>1 && /^#/ {print; next} NR>1 {exit}' "$0"; }

PROBE=0; PROBEAUS=""; VERSION=""; NOTIZEN=""; ERSTE=0; BISHER=""
while [ $# -gt 0 ]; do
  case "$1" in
    --probe) PROBE=1 ;;
    --notizen) NOTIZEN="${2:?Datei fehlt}"; shift ;;
    --erste-veroeffentlichung) ERSTE=1 ;;
    --bisher) BISHER="${2:?Datei fehlt}"; shift ;;
    -h|--help) hilfe; exit 0 ;;
    -*) abbruch "Unbekannte Angabe: $1" ;;
    *) if [ "$PROBE" = 1 ]; then PROBEAUS="$1"; else VERSION="$1"; fi ;;
  esac
  shift
done
sparkle_unveraendert
ARBEIT="$(mktemp -d)"; trap 'rm -rf "$ARBEIT"' EXIT

# Unterschreiben und Liste bauen. SIGNIEREN ist der Aufruf von sign_update samt Schlüsselwahl.
# $1 ZIP, $2 bisherige Liste oder -, $3 öffentlicher Schlüssel, $4 Version, $5 Adresse der Liste, $6 Zielordner,
# $7 kleinste macOS-Version (aus der App)
erzeuge() {
  local zip="$1" alt="$2" oeffentlich="$3" version="$4" feed="$5" ziel="$6" minimum="$7"
  local name="Ordnerwerk-$4.zip" signatur laenge build url
  build="$(build_nummer "$version")" || abbruch "Keine gültige Version: $version"
  url="${feed%/*}/$name"
  mkdir -p "$ziel"
  signatur="$("${SIGNIEREN[@]}" -p "$zip")" || abbruch "Unterschreiben der ZIP hat nicht geklappt."
  "$ARBEIT/werkzeug" pruefe "$oeffentlich" "$signatur" "$zip" \
    || abbruch "Der Schlüssel zum Unterschreiben passt nicht zu dem in der App."
  laenge="$(stat -f %z "$zip")"
  "$ARBEIT/werkzeug" baue "$alt" "$ARBEIT/appcast.xml" "$version" "$build" "$url" "$signatur" "$laenge" "$minimum" ${NOTIZEN:+"$NOTIZEN"}
  # Zuletzt die Liste selbst unterschreiben. Danach darf sie niemand mehr verändern.
  "${SIGNIEREN[@]}" "$ARBEIT/appcast.xml" >/dev/null || abbruch "Unterschreiben der Liste hat nicht geklappt."
  "$ARBEIT/werkzeug" pruefe-feed "$oeffentlich" "$ARBEIT/appcast.xml"
  xmllint --noout "$ARBEIT/appcast.xml"
  cp -f "$zip" "$ziel/$name"
  cp -f "$ARBEIT/appcast.xml" "$ziel/appcast.xml"
  "$PROJ/Tools/update-pruefen.sh" "$version" --appcast "$ziel/appcast.xml" --zip "$ziel/$name" \
    --schluessel "$oeffentlich" --werkzeug "$ARBEIT/werkzeug"
}

if [ "$PROBE" = 1 ]; then
  echo "Probelauf (Wegwerf-Schlüssel) …"
  baue_werkzeug "$ARBEIT/werkzeug"
  OEFFENTLICH="$("$ARBEIT/werkzeug" probeschluessel "$ARBEIT/probe-schluessel")"
  SIGNIEREN=("$SPARKLE/bin/sign_update" --ed-key-file "$ARBEIT/probe-schluessel")
  FEED="https://probe.invalid/ordnerwerk/appcast.xml"
  AUS="${PROBEAUS:-$ARBEIT/aus}"
  mkdir -p "$ARBEIT/inhalt/Probe.app/Contents"
  probe_zip() { echo "Probe $1" > "$ARBEIT/inhalt/Probe.app/Contents/info"; ditto -c -k --keepParent "$ARBEIT/inhalt/Probe.app" "$ARBEIT/$1.zip"; }
  printf '<h2>Was ist neu</h2>\n<ul><li>Probe &amp; Umlaute: äöü</li></ul>\n' > "$ARBEIT/notizen.html"
  NOTIZEN="$ARBEIT/notizen.html"
  probe_zip 0.8.0; erzeuge "$ARBEIT/0.8.0.zip" - "$OEFFENTLICH" 0.8.0 "$FEED" "$ARBEIT/erste" 15.0
  probe_zip 0.9.0; erzeuge "$ARBEIT/0.9.0.zip" "$ARBEIT/erste/appcast.xml" "$OEFFENTLICH" 0.9.0 "$FEED" "$AUS" 15.0

  echo "Gegenproben …"
  muss_scheitern() { local was="$1"; shift; if "$@" >/dev/null 2>&1; then abbruch "Gegenprobe bestanden, obwohl sie scheitern muss: $was"; fi; echo "  abgelehnt: $was"; }
  cp "$AUS/Ordnerwerk-0.9.0.zip" "$ARBEIT/kaputt.zip"; printf 'x' >> "$ARBEIT/kaputt.zip"
  SIG="$("$ARBEIT/werkzeug" oberster "$AUS/appcast.xml" | sed -n 4p)"
  muss_scheitern "veränderte ZIP" "$ARBEIT/werkzeug" pruefe "$OEFFENTLICH" "$SIG" "$ARBEIT/kaputt.zip"
  muss_scheitern "kleinere Nummer als bisher" "$ARBEIT/werkzeug" baue "$AUS/appcast.xml" "$ARBEIT/x.xml" 0.8.5 80500 "https://probe.invalid/x.zip" "$SIG" 1 15.0
  muss_scheitern "gleiche Nummer wie bisher" "$ARBEIT/werkzeug" baue "$AUS/appcast.xml" "$ARBEIT/x.xml" 0.9.0 90000 "https://probe.invalid/x.zip" "$SIG" 1 15.0
  muss_scheitern "Adresse ohne HTTPS" "$ARBEIT/werkzeug" baue - "$ARBEIT/x.xml" 0.9.9 90900 "http://probe.invalid/x.zip" "$SIG" 1 15.0
  sed 's/Version 0.9.0/Version 9.9.9/' "$AUS/appcast.xml" > "$ARBEIT/geaendert.xml"
  muss_scheitern "veränderte Liste" "$ARBEIT/werkzeug" pruefe-feed "$OEFFENTLICH" "$ARBEIT/geaendert.xml"
  { cat "$AUS/appcast.xml"; echo "<!-- angehängt -->"; } > "$ARBEIT/angehaengt.xml"
  muss_scheitern "etwas hinter der Unterschrift" "$ARBEIT/werkzeug" pruefe-feed "$OEFFENTLICH" "$ARBEIT/angehaengt.xml"
  echo '<p><script>alert(1)</script></p>' > "$ARBEIT/boese.html"
  muss_scheitern "Skript in den Release-Notizen" "$ARBEIT/werkzeug" baue - "$ARBEIT/x.xml" 0.9.9 90900 "https://probe.invalid/x.zip" "$SIG" 1 15.0 "$ARBEIT/boese.html"
  echo '<p style="color:red">Text</p><svg><a href="javascript&#58;x">x</a></svg>' > "$ARBEIT/boese2.html"
  muss_scheitern "Angabe oder Element außerhalb der Erlaubnisliste" "$ARBEIT/werkzeug" baue - "$ARBEIT/x.xml" 0.9.9 90900 "https://probe.invalid/x.zip" "$SIG" 1 15.0 "$ARBEIT/boese2.html"
  echo "PROBE OK"
  exit 0
fi

# ---- echter Lauf ----
# Von Hand im Terminal, oder von Claude nach dem ausdrücklichen Ja von Lutz für genau diese Version
# (Lutz, 10.12.2026): ORDNERWERK_UPDATE_JA=<Version> vor dem Aufruf. Gilt nur für diese eine Version.
if [ -z "$VERSION" ] || [ "${ORDNERWERK_UPDATE_JA:-}" != "$VERSION" ]; then nur_von_hand; fi
[ -n "$VERSION" ] || { hilfe; exit 1; }
BUILD="$(build_nummer "$VERSION")" || abbruch "Keine gültige Version: $VERSION"
[ -z "$NOTIZEN" ] || [ -f "$NOTIZEN" ] || abbruch "Notizen nicht gefunden: $NOTIZEN"
ZIP="$PROJ/dist/Ordnerwerk-$VERSION.zip"
[ -f "$ZIP" ] && [ -f "$ZIP.sha256" ] || abbruch "$ZIP fehlt. Erst Tools/release.sh ausführen."
# Ab hier nur noch mit einer eigenen Kopie arbeiten: Was geprüft wird, ist genau das, was unterschrieben wird,
# auch wenn sich dist/ zwischendurch ändert.
mkdir "$ARBEIT/zip"
cp "$ZIP" "$ZIP.sha256" "$ARBEIT/zip/"
ZIP="$ARBEIT/zip/Ordnerwerk-$VERSION.zip"
( cd "$ARBEIT/zip" && shasum -a 256 -c --status "Ordnerwerk-$VERSION.zip.sha256" ) || abbruch "Prüfsumme der ZIP stimmt nicht. Bitte neu mit release.sh bauen."

echo "ZIP ansehen …"
mkdir "$ARBEIT/inhalt"; ditto -x -k "$ZIP" "$ARBEIT/inhalt"
APP="$ARBEIT/inhalt/Ordnerwerk.app"
[ -d "$APP" ] && [ "$(ls -A "$ARBEIT/inhalt")" = "Ordnerwerk.app" ] || abbruch "In der ZIP darf nur Ordnerwerk.app liegen."
plist() { /usr/libexec/PlistBuddy -c "Print :$1" "$APP/Contents/Info.plist"; }
[ "$(plist CFBundleShortVersionString)" = "$VERSION" ] || abbruch "Die App in der ZIP hat eine andere Version."
[ "$(plist CFBundleVersion)" = "$BUILD" ] || abbruch "Die Build-Nummer der App passt nicht zur Version (erwartet $BUILD)."
OEFFENTLICH="$(plist SUPublicEDKey)"; FEED="$(plist SUFeedURL)"; MINIMUM="$(plist LSMinimumSystemVersion)"
schluessel_gueltig "$OEFFENTLICH" || abbruch "In der App steckt kein gültiger Update-Schlüssel."
[ "$OEFFENTLICH" = "$(aus_yml SUPublicEDKey)" ] || abbruch "Schlüssel in der App und in project.yml sind verschieden."
case "$FEED" in https://*) ;; *) abbruch "Die Adresse der Liste ist nicht HTTPS: $FEED" ;; esac
"$PROJ/Tools/pruefe-signatur.sh" "$APP" || abbruch "Die App ist nicht richtig signiert (ad-hoc-Bau wird nie veröffentlicht)."
baue_werkzeug "$ARBEIT/werkzeug"

echo "Bisherige Liste holen …"
ALT="-"
if [ -n "$BISHER" ]; then
  cp "$BISHER" "$ARBEIT/alt.xml"; ALT="$ARBEIT/alt.xml"
else
  CODE="$(curl -sS --proto '=https' --proto-redir '=https' -L -o "$ARBEIT/alt.xml" -w '%{http_code}' "$FEED")" \
    || abbruch "Die Adresse $FEED ist nicht erreichbar."
  case "$CODE" in
    200) ALT="$ARBEIT/alt.xml" ;;
    404) [ "$ERSTE" = 1 ] || abbruch "Noch keine Liste unter $FEED. Nur beim allerersten Mal: --erste-veroeffentlichung" ;;
    *) abbruch "Unerwartete Antwort $CODE von $FEED" ;;
  esac
fi
if [ "$ALT" != "-" ]; then
  [ "$ERSTE" = 0 ] || abbruch "Es gibt schon eine Liste, --erste-veroeffentlichung passt nicht."
  # Nie ungeprüft übernehmen: sonst würden wir fremde Einträge selbst unterschreiben.
  "$ARBEIT/werkzeug" pruefe-feed "$OEFFENTLICH" "$ALT" || abbruch "Die bisherige Liste trägt nicht unsere Unterschrift. NICHT weitermachen, Claude fragen."
fi

cat <<TEXT

Jetzt wird unterschrieben:
  Version  $VERSION (Build $BUILD)
  ZIP      $(basename "$ZIP"), $(stat -f %z "$ZIP") Byte
  SHA-256  $(shasum -a 256 "$ZIP" | cut -d' ' -f1)
Fragt der Schlüsselbund: „Erlauben“, NICHT „Immer erlauben“.

TEXT
ja_gefragt "Unterschreiben?" || exit 0
SIGNIEREN=("$SPARKLE/bin/sign_update" --account "$KONTO")
erzeuge "$ZIP" "$ALT" "$OEFFENTLICH" "$VERSION" "$FEED" "$PROJ/dist/update" "$MINIMUM"
alte_zips_entfernen "$PROJ/dist/update" "$VERSION"

cat <<TEXT

Fertig, nichts wurde hochgeladen. Dateien in dist/update/:
  Ordnerwerk-$VERSION.zip  →  ${FEED%/*}/Ordnerwerk-$VERSION.zip
  appcast.xml              →  $FEED
Reihenfolge beim Hochladen: ERST die ZIP, prüfen, DANN appcast.xml.
Danach: Tools/update-pruefen.sh $VERSION
TEXT
