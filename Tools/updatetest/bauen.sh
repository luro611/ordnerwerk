#!/bin/bash
# Baut die Test-App „Ordnerwerk Updatetest“ für die Update-Handtests U5 (docs/UPDATES.md).
# Gebaut wird aus einer KOPIE unter ~/Ordnerwerk-Updatetest; nur dort werden geändert: Kennung, Datenordner,
# Adresse der Liste (http auf 127.0.0.1), Probe-Schlüssel als Datei und die http-Ausnahme.
# Im Projekt und damit im Release ändert sich nichts. Der echte Update-Schlüssel wird nie benutzt.
#
#   Tools/updatetest/bauen.sh                 ad-hoc signiert (keine Passwortfragen)
#   Tools/updatetest/bauen.sh --zertifikat    mit „Ordnerwerk Signatur“ (viele Passwortfragen)
set -euo pipefail
source "$(cd "$(dirname "$0")/.." && pwd)/update-gemeinsam.sh"
T="$HOME/Ordnerwerk-Updatetest"
Q="$T/quelle"
ADRESSE="http://127.0.0.1:8322"
ALT=0.5.90; NEU=0.5.99; AELTER=0.5.80

ID="-"
case "${1:-}" in
  "") ;;
  --zertifikat)
    ID="$(security find-identity -v -p codesigning | awk '/"Ordnerwerk Signatur"/ && !g {print $2; g=1}')"
    [ -n "$ID" ] || abbruch "Zertifikat „Ordnerwerk Signatur“ fehlt." ;;
  *) abbruch "Unbekannte Angabe: $1" ;;
esac
sparkle_unveraendert

mkdir -p "$T"
rm -rf "$Q" "$T/app" "$T/server"
mkdir -p "$Q/Ordnerwerk" "$T/app" "$T/server"
ditto "$PROJ/Vendor" "$Q/Vendor"
ditto "$PROJ/docs" "$Q/docs"
for teil in Sources Resources Tests project.yml; do ditto "$PROJ/Ordnerwerk/$teil" "$Q/Ordnerwerk/$teil"; done

baue_werkzeug "$T/werkzeug"
rm -f "$T/probe-schluessel"
OEFFENTLICH="$("$T/werkzeug" probeschluessel "$T/probe-schluessel")"

# Änderungen nur an der Kopie. Passt eine Stelle nicht mehr, bricht der Bau ab.
python3 - "$Q/Ordnerwerk" "$ADRESSE/appcast.xml" "$OEFFENTLICH" <<'PY'
import re, sys, pathlib
wurzel, adresse, schluessel = pathlib.Path(sys.argv[1]), sys.argv[2], sys.argv[3]
def ersetze(datei, muster, neu):
    p = wurzel / datei
    text, n = re.subn(muster, lambda m: neu, p.read_text(), count=1, flags=re.M)
    if n != 1: sys.exit(f"Stelle nicht gefunden in {datei}: {muster}")
    p.write_text(text)
k = "Sources/Updates/UpdateKonfig.swift"
ersetze(k, r'return url\.scheme == "https" && url\.host != nil',
        'return (url.scheme == "https" && url.host != nil) || (url.scheme == "http" && url.host == "127.0.0.1")')
a = "Sources/Rsync/AppOrdner.swift"
ersetze(a, r'static let name = "Ordnerwerk"', 'static let name = "Ordnerwerk-Updatetest"')
ersetze(a, r'static let alteNamen = \[.*\]', 'static let alteNamen: [String] = []')
ersetze(a, r'static let alteBundleID = ".*"', 'static let alteBundleID = "de.lurohome.gibtesnicht"')
y = "project.yml"
ersetze(y, r'PRODUCT_BUNDLE_IDENTIFIER: de\.lurohome\.Ordnerwerk$', 'PRODUCT_BUNDLE_IDENTIFIER: de.lurohome.Ordnerwerk.updatetest')
ersetze(y, r'CFBundleName: Ordnerwerk$', 'CFBundleName: Ordnerwerk Updatetest')
ersetze(y, r'CFBundleDisplayName: Ordnerwerk$', 'CFBundleDisplayName: Ordnerwerk Updatetest')
ersetze(y, r'SUFeedURL: .*$', f'SUFeedURL: {adresse}\n        NSAppTransportSecurity:\n          NSAllowsArbitraryLoads: true')
ersetze(y, r'SUPublicEDKey: ".*"', f'SUPublicEDKey: "{schluessel}"')
PY

( cd "$Q/Ordnerwerk" && xcodegen generate >/dev/null )

baue() {  # $1 = Version
  local version="$1" build ziel app fw
  build="$(build_nummer "$version")"
  echo "Bauen $version …"
  xcodebuild build -project "$Q/Ordnerwerk/Ordnerwerk.xcodeproj" -scheme Ordnerwerk -configuration Release \
    -destination 'generic/platform=macOS' ARCHS=arm64 ONLY_ACTIVE_ARCH=NO -derivedDataPath "$T/dd" \
    MARKETING_VERSION="$version" CURRENT_PROJECT_VERSION="$build" -quiet
  ziel="$T/app/$version"; app="$ziel/Ordnerwerk Updatetest.app"
  mkdir -p "$ziel"
  ditto "$T/dd/Build/Products/Release/Ordnerwerk.app" "$app"
  fw="$app/Contents/Frameworks/Sparkle.framework"
  for teil in "$fw/Versions/B/XPCServices/Downloader.xpc" "$fw/Versions/B/XPCServices/Installer.xpc" \
              "$fw/Versions/B/Autoupdate" "$fw/Versions/B/Updater.app" "$fw"; do
    codesign --force --preserve-metadata=entitlements --sign "$ID" "$teil"
  done
  codesign --force --sign "$ID" --identifier de.lurohome.Ordnerwerk.updatetest.rsync "$app/Contents/Resources/rsync"
  codesign --force --sign "$ID" --identifier de.lurohome.Ordnerwerk.updatetest "$app"
  codesign --verify --deep --strict "$app"
  ditto -c -k --keepParent "$app" "$ziel/Ordnerwerk-Updatetest-$version.zip"
}
baue "$ALT"
baue "$NEU"

# Fälle für den Server: je ein Ordner mit eigener, unterschriebener Liste.
SIGN=("$SPARKLE/bin/sign_update" --ed-key-file "$T/probe-schluessel")
ZIPNAME="Ordnerwerk-Updatetest-$NEU.zip"
fall() {  # $1 = Ordner, $2 = Version in der Liste
  local d="$T/server/$1" signatur
  mkdir -p "$d"
  cp "$T/app/$NEU/$ZIPNAME" "$d/"
  signatur="$("${SIGN[@]}" "$d/$ZIPNAME")"   # edSignature="…" length="…"
  cat > "$d/appcast.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Ordnerwerk Updatetest</title>
    <item>
      <title>Version $2</title>
      <sparkle:version>$(build_nummer "$2")</sparkle:version>
      <sparkle:shortVersionString>$2</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>15.0</sparkle:minimumSystemVersion>
      <description><![CDATA[<h2>Was ist neu</h2><ul><li>Nur ein Test.</li></ul>]]></description>
      <enclosure url="$ADRESSE/$ZIPNAME" $signatur type="application/octet-stream"/>
    </item>
  </channel>
</rss>
XML
  "${SIGN[@]}" "$d/appcast.xml" >/dev/null
}
fall gut "$NEU"
fall alt "$AELTER"
fall zip-kaputt "$NEU"
# Ein Byte in der Mitte ändern, Länge bleibt gleich: nur die Unterschrift kann das merken.
python3 - "$T/server/zip-kaputt/$ZIPNAME" <<'PY'
import sys
with open(sys.argv[1], "r+b") as f:
    f.seek(0, 2); mitte = f.tell() // 2
    f.seek(mitte); b = f.read(1); f.seek(mitte); f.write(bytes([b[0] ^ 0xFF]))
PY
fall liste-kaputt "$NEU"
sed -i '' 's/Nur ein Test\./Nachtraeglich geaendert./' "$T/server/liste-kaputt/appcast.xml"
mkdir -p "$T/server/download"
cp "$T/app/$ALT/Ordnerwerk-Updatetest-$ALT.zip" "$T/server/download/"
echo gut > "$T/server/fall"
echo "Fertig. Server starten: python3 Tools/updatetest/server.py"
