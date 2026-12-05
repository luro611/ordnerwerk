#!/bin/bash
# Baut Ordnerwerk im Release-Modus, signiert mit „Ordnerwerk Signatur“, prüft und packt die ZIP.
# Aufruf: Tools/release.sh            (Zertifikat nötig, sonst Abbruch)
#         Tools/release.sh --adhoc    (bewusst ohne Zertifikat, z. B. für Tests; nicht veröffentlichen)
# Ergebnis: dist/Ordnerwerk-<Version>.zip und dist/Ordnerwerk-<Version>.zip.sha256
# Nichts wird hochgeladen oder gepusht.
set -euo pipefail
PROJ="$(cd "$(dirname "$0")/.." && pwd)"
NAME="Ordnerwerk Signatur"
MODUS="${1:-zertifikat}"
VERSION="$(grep -E '^\s*MARKETING_VERSION:' "$PROJ/Ordnerwerk/project.yml" | head -1 | sed -E 's/.*"([^"]+)".*/\1/')"
DD="${TMPDIR:-/tmp}/ordnerwerk-release-dd"
OUT="$PROJ/dist"

ID=""
if [ "$MODUS" != "--adhoc" ]; then
  ID="$(security find-identity -v -p codesigning | awk -v n="\"$NAME\"" 'index($0, n) && !g {print $2; g=1}')"
  if [ -z "$ID" ]; then
    echo "FEHLER: Zertifikat „$NAME“ fehlt oder ist nicht vertrauenswürdig."
    echo "Erst Tools/signatur-anlegen.sh ausführen (oder das Zertifikat aus der Sicherung einspielen)."
    echo "Ohne Zertifikat bewusst bauen: Tools/release.sh --adhoc"
    exit 1
  fi
fi

echo "Bauen (Release, Version $VERSION) …"
( cd "$PROJ/Ordnerwerk" && xcodegen generate >/dev/null \
  && xcodebuild build -project Ordnerwerk.xcodeproj -scheme Ordnerwerk -configuration Release \
       -destination 'generic/platform=macOS' ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO -derivedDataPath "$DD" -quiet )
APP="$DD/Build/Products/Release/Ordnerwerk.app"
[ -d "$APP" ] || { echo "FEHLER: Build ist nicht entstanden"; exit 1; }

if [ -n "$ID" ]; then
  echo "Signieren mit „$NAME“ …"
  # Von innen nach außen, ohne --deep: erst rsync, dann die App.
  codesign --force --sign "$ID" --identifier de.lurohome.Ordnerwerk.rsync "$APP/Contents/Resources/rsync"
  codesign --force --sign "$ID" --identifier de.lurohome.Ordnerwerk "$APP"
  "$PROJ/Tools/pruefe-signatur.sh" "$APP"
else
  echo "ACHTUNG: ad-hoc signiert. Diese ZIP nicht veröffentlichen."
  "$PROJ/Tools/pruefe-signatur.sh" "$APP" --adhoc
fi

mkdir -p "$OUT"
ZIP="$OUT/Ordnerwerk-$VERSION.zip"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
( cd "$OUT" && shasum -a 256 "Ordnerwerk-$VERSION.zip" | tee "Ordnerwerk-$VERSION.zip.sha256" )
echo "Fertig: $ZIP"
