#!/bin/bash
# Baut rsync für die App: universell (arm64 + x86_64), nur Systembibliotheken.
# Aufruf: Tools/build-rsync.sh
# Ergebnis: Vendor/rsync/rsync (ad-hoc signiert). Gebaut wird in einem eigenen
# neuen Temp-Ordner, nie im Projektordner.
set -euo pipefail

VERSION="3.5.2"
SHA256="a10d591825251e070f74c98df3daad195def4ed81b4a2de16169026aea33f6c8"
FINGERPRINT="8EDF88F4731A1E8B45D67FBE6909546B2C52EC2D"   # Unterschlüssel von C0E1 0545 0570 4F75 7D92 5AB2 6A64 E8AA 2EFB CF5D (Zen Dodd, laut rsync.samba.org)
URL="https://download.samba.org/pub/rsync/rsync-${VERSION}.tar.gz"
MINOS="15.0"

PROJ="$(cd "$(dirname "$0")/.." && pwd)"
VENDOR="$PROJ/Vendor/rsync"
TAR="rsync-${VERSION}.tar.gz"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/rbm-rsync.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

echo "→ Quellarchiv prüfen"
if [ ! -f "$VENDOR/$TAR" ]; then
  curl -fsSL "$URL" -o "$VENDOR/$TAR"
  curl -fsSL "$URL.asc" -o "$VENDOR/$TAR.asc"
fi
GOT="$(shasum -a 256 "$VENDOR/$TAR" | awk '{print $1}')"
[ "$GOT" = "$SHA256" ] || { echo "FEHLER: Prüfsumme stimmt nicht ($GOT)"; exit 1; }
if command -v gpg >/dev/null; then
  GNUPGHOME_TMP="$WORK/gnupg"; mkdir -m 700 "$GNUPGHOME_TMP"
  gpg --homedir "$GNUPGHOME_TMP" --batch --keyserver hkps://keys.openpgp.org --recv-keys "$FINGERPRINT" 2>/dev/null || \
    gpg --homedir "$GNUPGHOME_TMP" --batch --keyserver hkps://keys.openpgp.org --recv-keys C0E1054505704F757D925AB26A64E8AA2EFBCF5D
  STATUS="$(gpg --homedir "$GNUPGHOME_TMP" --batch --status-fd 1 --verify "$VENDOR/$TAR.asc" "$VENDOR/$TAR" 2>/dev/null || true)"
  grep -q "VALIDSIG $FINGERPRINT" <<<"$STATUS" || { echo "FEHLER: Signatur ungültig"; exit 1; }
  echo "  Signatur ok"
else
  echo "  WARNUNG: gpg fehlt, nur Prüfsumme geprüft"
fi

build_arch() {
  local arch="$1" host="$2"
  local src="$WORK/src-$arch"
  mkdir -p "$src"
  tar -xzf "$VENDOR/$TAR" -C "$src" --strip-components=1
  ( cd "$src"
    CC="clang -arch $arch -mmacosx-version-min=$MINOS" \
    CFLAGS="-O2" \
    ./configure --host="$host" --disable-openssl --disable-xxhash --disable-zstd --disable-lz4 --disable-idn \
                --disable-md2man --with-included-popt --with-included-zlib >"$WORK/conf-$arch.log" 2>&1 || { tail -30 "$WORK/conf-$arch.log"; exit 1; }
    make -j"$(sysctl -n hw.ncpu)" rsync >"$WORK/make-$arch.log" 2>&1 || { tail -30 "$WORK/make-$arch.log"; exit 1; }
  )
  cp "$src/rsync" "$WORK/rsync-$arch"
}

echo "→ arm64 bauen";  build_arch arm64  aarch64-apple-darwin
echo "→ x86_64 bauen"; build_arch x86_64 x86_64-apple-darwin

echo "→ zusammenfügen und signieren"
lipo -create "$WORK/rsync-arm64" "$WORK/rsync-x86_64" -output "$VENDOR/rsync"
strip -x "$VENDOR/rsync"
codesign --force --sign - "$VENDOR/rsync"

echo "→ prüfen"
if otool -L "$VENDOR/rsync" | grep -E '^[[:space:]]' | grep -vE '^\s+(/usr/lib/|/System/Library/)'; then
  echo "FEHLER: Fremde Bibliothek eingebunden"; exit 1
fi
lipo -archs "$VENDOR/rsync" | grep -q arm64 && lipo -archs "$VENDOR/rsync" | grep -q x86_64 || { echo "FEHLER: nicht universell"; exit 1; }
"$VENDOR/rsync" --version | head -1
( cd "$VENDOR" && shasum -a 256 rsync ) | tee "$VENDOR/rsync.sha256"
echo "fertig: $VENDOR/rsync"
