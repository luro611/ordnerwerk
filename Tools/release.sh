#!/bin/bash
# Baut Ordnerwerk im Release-Modus, signiert mit „Ordnerwerk Signatur“ (auch Sparkle), prüft und packt die ZIP.
# Aufruf: Tools/release.sh            (Zertifikat nötig, sonst Abbruch)
#         Tools/release.sh --adhoc    (bewusst ohne Zertifikat, z. B. für Tests; nicht veröffentlichen)
# Ergebnis: dist/Ordnerwerk-<Version>.zip und .sha256 (ad-hoc: dist/Ordnerwerk-<Version>-adhoc.zip,
#           damit eine veröffentlichte ZIP nie überschrieben wird)
# Danach werden ZIPs und .sha256 älterer Versionen in dist/ gelöscht (ad-hoc: nur ältere ad-hoc-Bauten).
# Nichts wird hochgeladen oder gepusht.
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/update-gemeinsam.sh"
NAME="Ordnerwerk Signatur"
MODUS="${1:-zertifikat}"
VERSION="$(aus_yml MARKETING_VERSION)"
DD="${TMPDIR:-/tmp}/ordnerwerk-release-dd"
OUT="$PROJ/dist"

case "$MODUS" in zertifikat|--adhoc) ;; *) abbruch "Unbekannte Angabe: $MODUS" ;; esac

# Vor allem anderen (auch vor dem Schlüsselbund): passen Versionsnummern und Update-Schlüssel?
BUILD="$(build_nummer "$VERSION")" || abbruch "MARKETING_VERSION „${VERSION}“ ist nicht von der Form a.b.c."
[ "$(aus_yml CURRENT_PROJECT_VERSION)" = "$BUILD" ] || abbruch "CURRENT_PROJECT_VERSION muss $BUILD sein (passend zu $VERSION)."
sparkle_unveraendert
if ! schluessel_gueltig "$(aus_yml SUPublicEDKey)"; then
  if [ "$MODUS" = "--adhoc" ]; then
    echo "ACHTUNG: kein Update-Schlüssel eingetragen, diese App sucht keine Updates."
  else
    echo "FEHLER: In project.yml steht noch kein öffentlicher Update-Schlüssel."
    echo "Erst in der Terminal-App ausführen: Tools/updates-schluessel.sh"
    exit 1
  fi
fi

ID="-"
if [ "$MODUS" != "--adhoc" ]; then
  ID="$(security find-identity -v -p codesigning | awk -v n="\"$NAME\"" 'index($0, n) && !g {print $2; g=1}')"
  if [ -z "$ID" ]; then
    echo "FEHLER: Zertifikat „${NAME}“ fehlt oder ist nicht vertrauenswürdig."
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

# Von innen nach außen, ohne --deep: erst die Teile von Sparkle, dann das Framework, rsync, zuletzt die App.
signiere() { codesign --force --preserve-metadata=entitlements --sign "$ID" "$1"; }
[ "$MODUS" = "--adhoc" ] && echo "Signieren (ad-hoc) …" || echo "Signieren mit „${NAME}“ …"
FW="$APP/Contents/Frameworks/Sparkle.framework"
signiere "$FW/Versions/B/XPCServices/Downloader.xpc"
signiere "$FW/Versions/B/XPCServices/Installer.xpc"
signiere "$FW/Versions/B/Autoupdate"
signiere "$FW/Versions/B/Updater.app"
signiere "$FW"
codesign --force --sign "$ID" --identifier de.lurohome.Ordnerwerk.rsync "$APP/Contents/Resources/rsync"
[ -x "$APP/Contents/Resources/7zz" ] && codesign --force --sign "$ID" --identifier de.lurohome.Ordnerwerk.7zip "$APP/Contents/Resources/7zz"
codesign --force --sign "$ID" --identifier de.lurohome.Ordnerwerk "$APP"
if [ "$MODUS" = "--adhoc" ]; then
  echo "ACHTUNG: ad-hoc signiert. Diese ZIP nicht veröffentlichen."
  "$PROJ/Tools/pruefe-signatur.sh" "$APP" --adhoc
else
  "$PROJ/Tools/pruefe-signatur.sh" "$APP"
fi

mkdir -p "$OUT"
NAMEZIP="Ordnerwerk-$VERSION.zip"
[ "$MODUS" = "--adhoc" ] && NAMEZIP="Ordnerwerk-$VERSION-adhoc.zip"
ZIP="$OUT/$NAMEZIP"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
( cd "$OUT" && shasum -a 256 "$NAMEZIP" | tee "$NAMEZIP.sha256" )
# Erst jetzt, nach erfolgreichem Bau. Ein ad-hoc-Lauf rührt keine veröffentlichte ZIP an.
if [ "$MODUS" = "--adhoc" ]; then alte_zips_entfernen "$OUT" "$VERSION" adhoc; else alte_zips_entfernen "$OUT" "$VERSION"; fi
echo "Fertig: $ZIP"
[ "$MODUS" = "--adhoc" ] || echo "Nächster Schritt (nur du, in der Terminal-App): Tools/update-vorbereiten.sh $VERSION"
