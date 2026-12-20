#!/bin/bash
# Packt ExifTool für die App aus: prüft das Quellarchiv gegen die eingetragene Prüfsumme und kopiert
# das Skript `exiftool` und den ganzen Ordner `lib/` unverändert in den Zielordner.
# Aufruf: Tools/build-exiftool.sh <Zielordner>   (die App ruft es beim Bau mit Contents/Resources/exiftool auf)
# Es wird nichts übersetzt: ExifTool ist reines Perl (keine Mach-O-Dateien), die App-Signatur versiegelt die Dateien mit.
set -euo pipefail

VERSION="13.69"
SHA256="6426f72d4c1e4f5893f0d00da7b4131512c31722bed07fc15f189f50b2c9af36"   # exiftool.org/checksums-13.69.txt, gleiche Dateien wie GitHub-Tag 13.69

PROJ="$(cd "$(dirname "$0")/.." && pwd)"
TAR="$PROJ/Vendor/exiftool/Image-ExifTool-${VERSION}.tar.gz"
ZIEL="${1:?Aufruf: build-exiftool.sh <Zielordner>}"

[ -f "$TAR" ] || { echo "FEHLER: $TAR fehlt (Download: https://sourceforge.net/projects/exiftool/files/Image-ExifTool-${VERSION}.tar.gz/download)"; exit 1; }
GOT="$(shasum -a 256 "$TAR" | awk '{print $1}')"
[ "$GOT" = "$SHA256" ] || { echo "FEHLER: Prüfsumme des ExifTool-Archivs stimmt nicht ($GOT)"; exit 1; }

# Schon ausgepackt und gleiche Version? Dann nichts tun (schneller Bau).
if [ -f "$ZIEL/.version" ] && [ "$(cat "$ZIEL/.version")" = "$VERSION $SHA256" ] && [ -f "$ZIEL/exiftool" ] && [ -d "$ZIEL/lib" ]; then exit 0; fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/ordnerwerk-exiftool.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
tar -xzf "$TAR" -C "$WORK"
SRC="$WORK/Image-ExifTool-${VERSION}"
[ -f "$SRC/exiftool" ] && [ -d "$SRC/lib/Image/ExifTool" ] && [ -f "$SRC/lib/File/RandomAccess.pm" ] || { echo "FEHLER: Archiv hat nicht den erwarteten Aufbau"; exit 1; }

rm -rf "$ZIEL"
mkdir -p "$ZIEL"
cp -R "$SRC/lib" "$ZIEL/lib"
cp "$SRC/exiftool" "$ZIEL/exiftool"
chmod -R u+rwX,go+rX "$ZIEL"
echo "$VERSION $SHA256" > "$ZIEL/.version"
echo "ExifTool $VERSION ausgepackt nach $ZIEL"
