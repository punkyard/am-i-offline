#!/usr/bin/env bash
# Store the portal credentials once, securely.
#
# Primary store: ./credentials next to this script, chmod 600. The launchd /
# systemd agent reads this file — it is reliable even after sleep/wake, when
# Keychain lookups from a daemon context can silently fail.
# On macOS the credentials are ALSO copied to the Keychain for convenience.
set -eu
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

read -r -p "Enter portal username: " u
read -r -s -p "Enter portal password: " p
echo

printf 'PORTAL_USER=%q\nPORTAL_PASS=%q\n' "$u" "$p" > "$DIR/credentials"
chmod 600 "$DIR/credentials"
echo "Stored in $DIR/credentials (permissions 600) — this is what the agent uses."

if command -v security >/dev/null 2>&1; then
  security add-generic-password -U -s am-i-offline -a username -w "$u" 2>/dev/null || true
  security add-generic-password -U -s am-i-offline -a password -w "$p" 2>/dev/null || true
  echo "Also copied to the macOS Keychain (service 'am-i-offline')."
fi
