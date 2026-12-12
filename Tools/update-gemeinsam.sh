# Gemeinsame Regeln der Update-Skripte. Wird mit „source“ eingebunden, nicht selbst gestartet.
PROJ="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SPARKLE="$PROJ/Vendor/Sparkle"
YML="$PROJ/Ordnerwerk/project.yml"
# Derselbe Text steht in Sources/Updates/UpdateKonfig.swift und project.yml.
PLATZHALTER="HIER-OEFFENTLICHEN-UPDATE-SCHLUESSEL-EINTRAGEN"
# Name des Update-Schlüssels im Schlüsselbund (getrennt von anderen Sparkle-Apps).
KONTO="ordnerwerk"

abbruch() { echo "FEHLER: $*" >&2; exit 1; }

# Wert „NAME: "…"“ aus project.yml (ein Kommentar dahinter ist erlaubt).
aus_yml() { sed -nE "s/^[[:space:]]*$1:[[:space:]]*\"?([^\"#]*[^\"# ])\"?[[:space:]]*(#.*)?\$/\1/p" "$YML" | head -1; }

# Haupt×1.000.000 + Neben×10.000 + Fehler×100; Neben und Fehler unter 100.
build_nummer() {
  [[ "$1" =~ ^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})$ ]] || return 1
  local a=$((10#${BASH_REMATCH[1]})) b=$((10#${BASH_REMATCH[2]})) c=$((10#${BASH_REMATCH[3]}))
  [ "$b" -lt 100 ] && [ "$c" -lt 100 ] || return 1
  echo $((a * 1000000 + b * 10000 + c * 100))
}

# Löscht in $1 die ZIPs (samt .sha256, auch verwaiste) von Versionen, die älter als $2 sind.
# $3 = adhoc: nur „-adhoc“-Probebauten. Ohne $3: veröffentlichte und ad-hoc-Namen.
# Alles andere (appcast.xml, $2 selbst, neuere Versionen, fremde Namen) bleibt liegen.
alte_zips_entfernen() {
  local ordner="$1" aktuell datei version build
  aktuell="$(build_nummer "$2")" || return 1
  for datei in "$ordner"/Ordnerwerk-*.zip "$ordner"/Ordnerwerk-*.zip.sha256; do
    [ -f "$datei" ] || continue
    version="${datei##*/Ordnerwerk-}"; version="${version%.sha256}"; version="${version%.zip}"
    if [ "${3:-}" = adhoc ]; then
      case "$version" in *-adhoc) ;; *) continue ;; esac
    fi
    build="$(build_nummer "${version%-adhoc}")" || continue
    [ "$build" -lt "$aktuell" ] || continue
    rm -f "$datei"
    echo "Alten Stand entfernt: $datei"
  done
}

# 44 Zeichen Base64 = 32 Byte.
schluessel_gueltig() {
  [[ "${1:-}" =~ ^[A-Za-z0-9+/]{43}=$ ]] || return 1
  [ "$(printf '%s' "$1" | base64 -D 2>/dev/null | wc -c | tr -d ' ')" = 32 ]
}

# Die Prüfsummen decken die Programme ab; deren (ad-hoc-)Signaturen versiegeln alle übrigen Dateien des Frameworks
# (Nibs, Texte, Info.plists). codesign prüft also den Rest, auch in den XPC-Diensten.
sparkle_unveraendert() {
  ( cd "$SPARKLE" && shasum -a 256 -c --status sparkle.sha256 ) \
    || abbruch "Die Sparkle-Programme in Vendor/Sparkle stimmen nicht mit ihren Prüfsummen überein."
  [ "$(readlink "$SPARKLE/Sparkle.framework/Versions/Current")" = "B" ] \
    || abbruch "Vendor/Sparkle/Sparkle.framework/Versions/Current zeigt nicht auf B."
  /usr/bin/codesign --verify --deep --strict "$SPARKLE/Sparkle.framework" 2>/dev/null \
    || abbruch "Dateien in Vendor/Sparkle/Sparkle.framework wurden verändert (codesign --verify schlägt fehl)."
}

# Alles, was den echten Schlüssel benutzt, startet nur ein Mensch im eigenen Terminal (ENTWURF-Updates.md 2.4).
nur_von_hand() {
  if [ -n "${CLAUDECODE:-}" ] || [ ! -t 0 ]; then
    abbruch "Dieses Skript benutzt den geheimen Update-Schlüssel. Bitte selbst in der Terminal-App starten, nicht aus einer Claude-Sitzung."
  fi
}

# Nur „ja“ (oder „j“, groß oder klein) zählt. Alles andere ist ein Nein und wird angesagt, damit nichts still endet.
ja_gefragt() {
  local a=""
  read -r -p "$1 (ja/nein) " a || a=""
  a="$(printf '%s' "$a" | tr -d '[:space:]' | tr '[:upper:]' '[:lower:]')"
  case "$a" in ja|j) return 0 ;; esac
  echo "→ nicht bestätigt (Antwort: „${a:-leer}“)."
  return 1
}

# Pfad aus einer Eingabe im Terminal (Datei ins Fenster gezogen oder getippt): Leerraum, Anführungszeichen und die
# \-Maskierung des Terminals (z. B. „\ “, „\(“, „\'“) weg, ~ auflösen.
pfad_aus_eingabe() {
  local p="$1"
  p="${p%"${p##*[![:space:]]}"}"
  p="${p#"${p%%[![:space:]]*}"}"
  case "$p" in
    \"*\") p="${p#\"}"; p="${p%\"}" ;;
    \'*\') p="${p#\'}"; p="${p%\'}" ;;
    *) p="$(printf '%s' "$p" | sed 's/\\\(.\)/\1/g')" ;;
  esac
  case "$p" in "~"|"~/"*) p="$HOME${p#\~}" ;; esac
  printf '%s\n' "$p"
}

# Baut das Prüfwerkzeug einmal nach $1.
baue_werkzeug() {
  xcrun swiftc -O -o "$1" "$PROJ/Tools/update-werkzeug.swift" || abbruch "Prüfwerkzeug ließ sich nicht bauen."
}
