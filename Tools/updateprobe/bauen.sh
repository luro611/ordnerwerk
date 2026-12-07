#!/bin/bash
# Baut die Wegwerf-App „Updateprobe“ für den Update-Handtest U0: Version 1.0 (zum Installieren) und
# Version 2.0 (als Update auf einem Server, der nur auf diesem Mac läuft). Eigener Probe-Schlüssel als Datei,
# der echte Update-Schlüssel und der Schlüsselbund-Eintrag von Sparkle werden nie angefasst.
# Voraussetzung: Sparkle-Release entpackt unter ~/Updateprobe-Test/sparkle, Zertifikat „Ordnerwerk Signatur“.
set -euo pipefail
HIER="$(cd "$(dirname "$0")" && pwd)"
D="$HOME/Updateprobe-Test"
SP="$D/sparkle"
ADRESSE="http://127.0.0.1:8321"
ID="$(security find-identity -v -p codesigning | awk '/"Ordnerwerk Signatur"/ && !g {print $2; g=1}')"
[ -n "$ID" ] || { echo "Zertifikat „Ordnerwerk Signatur“ fehlt."; exit 1; }
rm -rf "$D/bau" "$D/server"; mkdir -p "$D/bau" "$D/server"

# Probe-Schlüssel (ed25519), nur für diesen Test.
cat > "$D/bau/schluessel.swift" <<'SWIFT'
import CryptoKit
import Foundation
let k = Curve25519.Signing.PrivateKey()
try k.rawRepresentation.base64EncodedString().write(toFile: CommandLine.arguments[1], atomically: true, encoding: .utf8)
print(k.publicKey.rawRepresentation.base64EncodedString())
SWIFT
OEFFENTLICH="$(xcrun swift "$D/bau/schluessel.swift" "$D/bau/probe-schluessel")"
chmod 600 "$D/bau/probe-schluessel"

baue() {  # $1 = Version, $2 = Build-Nummer
  local APP="$D/bau/$1/Updateprobe.app"
  mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Frameworks"
  xcrun swiftc -parse-as-library -O -target arm64-apple-macos15.0 -F "$SP" -framework Sparkle \
    -Xlinker -rpath -Xlinker @executable_path/../Frameworks "$HIER/Probe.swift" -o "$APP/Contents/MacOS/Updateprobe"
  ditto "$SP/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
  cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>de.lurohome.Updateprobe</string>
<key>CFBundleName</key><string>Updateprobe</string>
<key>CFBundleExecutable</key><string>Updateprobe</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$1</string>
<key>CFBundleVersion</key><string>$2</string>
<key>CFBundleDevelopmentRegion</key><string>de</string>
<key>CFBundleLocalizations</key><array><string>de</string></array>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>SUFeedURL</key><string>$ADRESSE/appcast.xml</string>
<key>SUPublicEDKey</key><string>$OEFFENTLICH</string>
<key>SUEnableAutomaticChecks</key><false/>
<key>SUEnableSystemProfiling</key><false/>
<key>SUVerifyUpdateBeforeExtraction</key><true/>
<key>SURequireSignedFeed</key><true/>
<!-- Nur für den Test: der Server auf diesem Mac spricht kein HTTPS. -->
<key>NSAppTransportSecurity</key><dict><key>NSAllowsArbitraryLoads</key><true/></dict>
</dict></plist>
PLIST
  # Von innen nach außen, ohne --deep.
  local F="$APP/Contents/Frameworks/Sparkle.framework/Versions/B"
  for teil in "$F/XPCServices/Downloader.xpc" "$F/XPCServices/Installer.xpc" "$F/Autoupdate" "$F/Updater.app" \
              "$APP/Contents/Frameworks/Sparkle.framework" "$APP"; do
    codesign --force --preserve-metadata=entitlements --sign "$ID" "$teil"
  done
  codesign --verify --deep --strict "$APP"
}

baue 1.0 1
baue 2.0 2

ZIP="$D/server/Updateprobe-2.0.zip"
ditto -c -k --keepParent "$D/bau/2.0/Updateprobe.app" "$ZIP"
SIGNATUR="$("$SP/bin/sign_update" --ed-key-file "$D/bau/probe-schluessel" "$ZIP")"   # edSignature="…" length="…"
cat > "$D/server/appcast.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Updateprobe</title>
    <item>
      <title>Version 2.0</title>
      <sparkle:version>2</sparkle:version>
      <sparkle:shortVersionString>2.0</sparkle:shortVersionString>
      <enclosure url="$ADRESSE/Updateprobe-2.0.zip" $SIGNATUR type="application/octet-stream"/>
    </item>
  </channel>
</rss>
XML
"$SP/bin/sign_update" --ed-key-file "$D/bau/probe-schluessel" "$D/server/appcast.xml" >/dev/null
echo "Fertig. App 1.0: $D/bau/1.0/Updateprobe.app, Server-Ordner: $D/server"
