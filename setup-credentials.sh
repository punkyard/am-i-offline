#!/usr/bin/env bash
# Store the portal username/password once, securely.
# macOS: saved in the Keychain (service "campus-portal").
# Linux: saved in ./credentials next to portal-keepalive.sh (chmod 600).
set -eu
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

read -r -p "Enter portal username: " u
read -r -s -p "Enter portal password: " p
echo

if command -v security >/dev/null 2>&1; then
  security add-generic-password -U -s campus-portal -a username -w "$u"
  security add-generic-password -U -s campus-portal -a password -w "$p"
  echo "Stored in the macOS Keychain (service 'campus-portal')."
  echo "If macOS ever asks 'allow access to this item', click 'Always Allow'."
else
  printf 'PORTAL_USER=%q\nPORTAL_PASS=%q\n' "$u" "$p" > "$DIR/credentials"
  chmod 600 "$DIR/credentials"
  echo "Stored in $DIR/credentials (permissions 600)."
fi
