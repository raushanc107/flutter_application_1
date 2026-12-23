#!/bin/bash
# Creates the Play upload key for Hisab Diary and writes android/key.properties.
# You choose the password; it is not printed. Keep both files backed up.
set -euo pipefail
cd "$(dirname "$0")"

KEYSTORE="$HOME/.hisabdiary/upload-keystore.jks"
if [ -e "$KEYSTORE" ] || [ -e key.properties ]; then
  echo "Key or key.properties already exists; not overwriting." >&2
  exit 1
fi

read -r -s -p "New keystore password (6+ characters, no backslashes): " PASS; echo
read -r -s -p "Repeat password: " PASS2; echo
[ "$PASS" = "$PASS2" ] || { echo "Passwords differ." >&2; exit 1; }
[ "${#PASS}" -ge 6 ] || { echo "Too short." >&2; exit 1; }
case "$PASS" in *\\*) echo "No backslashes, please." >&2; exit 1;; esac

mkdir -p "$(dirname "$KEYSTORE")"
export PASS
keytool -genkeypair -keystore "$KEYSTORE" -alias upload -keyalg RSA -keysize 2048 \
  -validity 10000 -dname "CN=Aarambha Foundation, C=NP" \
  -storepass:env PASS -keypass:env PASS

umask 077
printf 'storePassword=%s\nkeyPassword=%s\nkeyAlias=upload\nstoreFile=%s\n' \
  "$PASS" "$PASS" "$KEYSTORE" > key.properties

echo "Done. Upload key SHA-1 (needed for Google sign-in):"
keytool -list -v -keystore "$KEYSTORE" -alias upload -storepass:env PASS | grep SHA1
