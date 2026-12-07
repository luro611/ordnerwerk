#!/bin/bash
# Prüft die Signatur einer gebauten Ordnerwerk.app ab 0.6.0 (mit Sparkle; ältere Bauten ohne Sparkle.framework fallen durch).
# Aufruf: Tools/pruefe-signatur.sh <Pfad/zu/Ordnerwerk.app> [--adhoc]
#   ohne --adhoc: erwartet die Zertifikat-Signatur (Release). Fehler, wenn die Identität („designated
#                 requirement“) am cdhash hängt, wenn App und rsync verschiedene Zertifikate tragen
#                 oder die Kennungen nicht stimmen.
#   mit --adhoc:  erwartet die normale ad-hoc-Signatur des Entwicklungsbaus.
# Exit 0 = in Ordnung, 1 = Fehler.
set -uo pipefail

APP="${1:-}"; MODUS="${2:-zertifikat}"
[ -d "$APP" ] || { echo "FEHLER: App nicht gefunden: $APP"; exit 1; }
RSYNC="$APP/Contents/Resources/rsync"
[ -x "$RSYNC" ] || { echo "FEHLER: rsync fehlt im Paket: $RSYNC"; exit 1; }
FEHLER=0
fehler() { echo "FEHLER: $*"; FEHLER=1; }

dr()   { codesign -dr - "$1" 2>&1 | sed -n 's/^# designated => //p; s/^designated => //p'; }
kennung() { codesign -dv "$1" 2>&1 | sed -n 's/^Identifier=//p'; }

codesign --verify --strict "$APP" 2>/dev/null   || fehler "App-Signatur ungültig"
codesign --verify --strict "$RSYNC" 2>/dev/null || fehler "rsync-Signatur ungültig"

FW="$APP/Contents/Frameworks/Sparkle.framework"
[ -d "$FW" ] || fehler "Sparkle.framework fehlt im Paket"
SPARKLE_TEILE=("$FW/Versions/B/XPCServices/Downloader.xpc" "$FW/Versions/B/XPCServices/Installer.xpc"
               "$FW/Versions/B/Autoupdate" "$FW/Versions/B/Updater.app" "$FW")
for teil in "${SPARKLE_TEILE[@]}"; do
  codesign --verify --strict "$teil" 2>/dev/null || fehler "Signatur ungültig: ${teil#"$APP/"}"
done
codesign --verify --deep --strict "$APP" 2>/dev/null || fehler "Gesamtprüfung der App (mit allen Teilen) schlägt fehl"

DR_APP="$(dr "$APP")"; DR_RSYNC="$(dr "$RSYNC")"
echo "App:   $DR_APP"
echo "rsync: $DR_RSYNC"

if [ "$MODUS" = "--adhoc" ]; then
  # Ausgabe erst einfangen: "codesign | grep -q" bricht mit pipefail durch SIGPIPE zufällig ab.
  INFO_APP="$(codesign -dv "$APP" 2>&1)"
  case "$INFO_APP" in *Signature=adhoc*) ;; *) fehler "App ist nicht ad-hoc signiert";; esac
else
  INFO_APP="$(codesign -dv "$APP" 2>&1)"
  case "$INFO_APP" in *Signature=adhoc*) fehler "App ist ad-hoc signiert";; esac
  case "$DR_APP"   in *cdhash*) fehler "Identität der App hängt am cdhash (ad-hoc?). Freigaben überleben kein Update.";; esac
  case "$DR_RSYNC" in *cdhash*) fehler "Identität von rsync hängt am cdhash.";; esac
  FP_APP="$(printf '%s' "$DR_APP"   | sed -n 's/.*certificate leaf = \(H"[0-9a-f]*"\).*/\1/p')"
  FP_RS="$(printf '%s' "$DR_RSYNC"  | sed -n 's/.*certificate leaf = \(H"[0-9a-f]*"\).*/\1/p')"
  [ -n "$FP_APP" ] || fehler "App: kein „certificate leaf“ in der Identität"
  [ -n "$FP_RS" ]  || fehler "rsync: kein „certificate leaf“ in der Identität"
  [ "$FP_APP" = "$FP_RS" ] || fehler "App und rsync tragen verschiedene Zertifikate"
  for teil in "${SPARKLE_TEILE[@]}"; do
    FP_T="$(dr "$teil" | sed -n 's/.*certificate leaf = \(H"[0-9a-f]*"\).*/\1/p')"
    [ -n "$FP_T" ] && [ "$FP_T" = "$FP_APP" ] || fehler "Nicht mit demselben Zertifikat signiert: ${teil#"$APP/"}"
  done
  [ "$(kennung "$APP")"   = "de.lurohome.Ordnerwerk" ]       || fehler "App-Kennung stimmt nicht"
  [ "$(kennung "$RSYNC")" = "de.lurohome.Ordnerwerk.rsync" ] || fehler "rsync-Kennung stimmt nicht"
fi

[ "$FEHLER" = 0 ] && echo "OK: Signatur entspricht dem Modus „${MODUS#--}“." || exit 1
