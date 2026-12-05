#!/bin/bash
# Prüft, ob es ein neueres rsync-Release gibt als das mitgelieferte.
# Aufruf: Tools/pruefe-rsync-update.sh        (Exit 0 = aktuell, 10 = neue Version, 1 = Fehler)
set -euo pipefail
PROJ="$(cd "$(dirname "$0")/.." && pwd)"
AKTUELL="$(grep -E '^VERSION=' "$PROJ/Tools/build-rsync.sh" | head -1 | cut -d'"' -f2)"
NEUESTE="$(curl -fsSL -m 30 https://download.samba.org/pub/rsync/ \
  | grep -oE 'rsync-[0-9]+\.[0-9]+\.[0-9]+\.tar\.gz"' | sed -E 's/rsync-(.*)\.tar\.gz"/\1/' | sort -uV | tail -1)"
[ -n "$NEUESTE" ] || { echo "FEHLER: Keine Version auf download.samba.org gefunden"; exit 1; }
if [ "$NEUESTE" = "$AKTUELL" ] || [ "$(printf '%s\n%s\n' "$AKTUELL" "$NEUESTE" | sort -V | tail -1)" = "$AKTUELL" ]; then
  echo "rsync $AKTUELL ist aktuell (neueste: $NEUESTE)."
  exit 0
fi
echo "NEU: rsync $NEUESTE ist erschienen (mitgeliefert: $AKTUELL)."
echo "Neuigkeiten: https://download.samba.org/pub/rsync/NEWS.md"
echo "So wird aktualisiert: In Tools/build-rsync.sh VERSION und SHA256 ändern, Skript laufen lassen, Tests, Opus-Prüfung, Patch-Version der App."
exit 10
