# Gemeinsame Regeln der Update-Skripte. Wird mit „source“ eingebunden, nicht selbst gestartet.
PROJ="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SPARKLE="$PROJ/Vendor/Sparkle"
YML="$PROJ/Ordnerwerk/project.yml"
# Derselbe Text steht in Sources/Updates/UpdateKonfig.swift und project.yml.
PLATZHALTER="HIER-OEFFENTLICHEN-UPDATE-SCHLUESSEL-EINTRAGEN"
# Name des Update-Schlüssels im Schlüsselbund (getrennt von anderen Sparkle-Apps).
KONTO="ordnerwerk"

abbruch() { echo "FEHLER: $*" >&2; exit 1; }

# Wert „NAME: "…"“ aus project.yml.
aus_yml() { sed -nE "s/^[[:space:]]*$1:[[:space:]]*\"?([^\"#]*[^\"# ])\"?[[:space:]]*\$/\1/p" "$YML" | head -1; }

# Haupt×1.000.000 + Neben×10.000 + Fehler×100; Neben und Fehler unter 100.
build_nummer() {
  [[ "$1" =~ ^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})$ ]] || return 1
  local a=$((10#${BASH_REMATCH[1]})) b=$((10#${BASH_REMATCH[2]})) c=$((10#${BASH_REMATCH[3]}))
  [ "$b" -lt 100 ] && [ "$c" -lt 100 ] || return 1
  echo $((a * 1000000 + b * 10000 + c * 100))
}

# 44 Zeichen Base64 = 32 Byte.
schluessel_gueltig() {
  [[ "${1:-}" =~ ^[A-Za-z0-9+/]{43}=$ ]] || return 1
  [ "$(printf '%s' "$1" | base64 -D 2>/dev/null | wc -c | tr -d ' ')" = 32 ]
}

sparkle_unveraendert() {
  ( cd "$SPARKLE" && shasum -a 256 -c --status sparkle.sha256 ) \
    || abbruch "Die Sparkle-Programme in Vendor/Sparkle stimmen nicht mit ihren Prüfsummen überein."
}

# Alles, was den echten Schlüssel benutzt, startet nur ein Mensch im eigenen Terminal (ENTWURF-Updates.md 2.4).
nur_von_hand() {
  if [ -n "${CLAUDECODE:-}" ] || [ ! -t 0 ]; then
    abbruch "Dieses Skript benutzt den geheimen Update-Schlüssel. Bitte selbst in der Terminal-App starten, nicht aus einer Claude-Sitzung."
  fi
}

ja_gefragt() { local a; read -r -p "$1 (ja/nein) " a; [ "$a" = "ja" ]; }

# Baut das Prüfwerkzeug einmal nach $1.
baue_werkzeug() {
  xcrun swiftc -O -o "$1" "$PROJ/Tools/update-werkzeug.swift" || abbruch "Prüfwerkzeug ließ sich nicht bauen."
}
