#!/bin/bash
# Legt das selbst erstellte Signatur-Zertifikat „Ordnerwerk Signatur“ an (einmalig, auf Lutz' Mac).
# Aufruf: Tools/signatur-anlegen.sh
#
# Was passiert:
#  1. Schlüssel und Zertifikat (selbst signiert, nur Codesignatur, 20 Jahre) entstehen in einem
#     temporären Ordner, der am Ende gelöscht wird.
#  2. Beides kommt in den Anmeldungs-Schlüsselbund; das Zertifikat wird als vertrauenswürdig für
#     Codesignatur eingetragen (macOS fragt dafür nach dem Mac-Passwort).
#  3. Eine Sicherungsdatei (.p12, Passwort zufällig) landet in ~/Ordnerwerk-Signatur-Sicherung (nur für dich lesbar, nicht auf dem Schreibtisch, nicht im Projekt).
#     Datei und Passwort gehören in den Passwortmanager, danach den Ordner löschen.
# Der private Schlüssel gehört nie ins Repository und nie in ein Release.
set -euo pipefail

NAME="Ordnerwerk Signatur"
TAGE=7300
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"
SICHERUNGSORDNER="$HOME/Ordnerwerk-Signatur-Sicherung"
SICHERUNG="$SICHERUNGSORDNER/Ordnerwerk-Signatur.p12"

VORHANDEN="$(security find-identity -p codesigning "$KEYCHAIN" 2>/dev/null || true)"
if [[ "$VORHANDEN" == *"\"$NAME\""* ]]; then
  echo "Das Zertifikat „${NAME}“ gibt es schon im Schlüsselbund. Es wird nichts neu angelegt."
  echo "(Ein zweites Zertifikat würde die Freigabe der Nutzer wieder zurücksetzen.)"
  exit 0
fi
if [ -e "$SICHERUNG" ]; then
  echo "FEHLER: $SICHERUNG liegt schon da. Bitte erst wegräumen (nicht überschreiben)."
  exit 1
fi

umask 077   # Sicherung und Zwischendateien nie für andere lesbar, auch nicht kurz
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
cd "$TMP"

cat > cs.cnf <<EOF
[req]
distinguished_name=dn
x509_extensions=ext
prompt=no
[dn]
CN=$NAME
[ext]
basicConstraints=critical,CA:false
keyUsage=critical,digitalSignature
extendedKeyUsage=critical,codeSigning
EOF

echo "1/3 Schlüssel und Zertifikat erzeugen …"
openssl req -x509 -newkey rsa:3072 -nodes -keyout k.pem -out c.pem -days "$TAGE" -config cs.cnf 2>/dev/null
PW="$(openssl rand -base64 18)"
export PW
# macOS versteht nur die ältere p12-Form; neueres OpenSSL braucht dafür -legacy, LibreSSL kennt das Flag nicht.
if ! openssl pkcs12 -export -legacy -inkey k.pem -in c.pem -name "$NAME" -out t.p12 -passout env:PW 2>/dev/null; then
  openssl pkcs12 -export -inkey k.pem -in c.pem -name "$NAME" -out t.p12 -passout env:PW
fi

echo "2/3 In den Schlüsselbund legen (macOS fragt nach deinem Mac-Passwort) …"
security import t.p12 -k "$KEYCHAIN" -P "$PW" -T /usr/bin/codesign >/dev/null
security add-trusted-cert -r trustRoot -p codeSign -k "$KEYCHAIN" c.pem

echo "3/3 Sicherung schreiben …"
mkdir -p "$SICHERUNGSORDNER"; chmod 700 "$SICHERUNGSORDNER"
cp t.p12 "$SICHERUNG"
chmod 600 "$SICHERUNG"
FP="$(openssl x509 -in c.pem -noout -fingerprint -sha1 | cut -d= -f2)"

echo
echo "Fertig. Zertifikat „${NAME}“ ist angelegt. SHA-1-Fingerabdruck: $FP"
echo
echo "WICHTIG – jetzt sichern:"
echo "  Datei:    $SICHERUNG"
echo "  Passwort: $PW"
echo "Beides in den Passwortmanager (Datei als Anhang) und eine Kopie auf einen Datenträger außerhalb des Macs."
echo "Danach den Ordner $SICHERUNGSORDNER löschen. Das Passwort wird nicht noch einmal angezeigt."
echo "Beim ersten Signieren fragt macOS eventuell nach dem Schlüsselbund-Zugriff: „Immer erlauben“ wählen."
