#!/usr/bin/env bash
# am-i-offline installer — macOS (launchd) or Linux (systemd user timer).
set -eu
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INSTALL_DIR="$HOME/.config/am-i-offline"

mkdir -p "$INSTALL_DIR"
cp "$DIR/linux-macos/am-i-offline.sh" "$DIR/linux-macos/setup-credentials.sh" "$INSTALL_DIR/"
[ -f "$INSTALL_DIR/config" ] || cp "$DIR/config/config.example" "$INSTALL_DIR/config"
chmod 600 "$INSTALL_DIR/config"
chmod +x "$INSTALL_DIR"/*.sh

echo "==> 1. Edit $INSTALL_DIR/config and set PORTAL_URL (the portal login page address)"
echo "==> 2. Store your credentials (writes $INSTALL_DIR/credentials, chmod 600):"
"$INSTALL_DIR/setup-credentials.sh"

if command -v launchctl >/dev/null 2>&1; then
  mkdir -p ~/Library/LaunchAgents
  sed "s|@INSTALL_DIR@|$INSTALL_DIR|g" "$DIR/launchd/com.am-i-offline.plist" > ~/Library/LaunchAgents/com.am-i-offline.plist
  launchctl bootout gui/$(id -u)/com.am-i-offline 2>/dev/null || true
  launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/com.am-i-offline.plist
  echo "==> launchd agent 'com.am-i-offline' installed (runs every 60 s)."
  echo "    Log: $INSTALL_DIR/keepalive.log   Stop: launchctl bootout gui/\$(id -u)/com.am-i-offline"
elif command -v systemctl >/dev/null 2>&1; then
  mkdir -p ~/.config/systemd/user
  cp "$DIR/systemd/am-i-offline.service" "$DIR/systemd/am-i-offline.timer" ~/.config/systemd/user/
  systemctl --user daemon-reload
  systemctl --user enable --now am-i-offline.timer
  echo "==> systemd user timer 'am-i-offline.timer' installed (runs every 60 s)."
  echo "    Log: $INSTALL_DIR/keepalive.log   Stop: systemctl --user stop am-i-offline.timer"
else
  echo "==> No launchd/systemd found — use cron:" >&2
  echo "    * * * * * $INSTALL_DIR/am-i-offline.sh >> $INSTALL_DIR/keepalive.log 2>&1" >&2
fi

echo "==> Dry-run once to check the login form is parsed (password masked, nothing sent):"
DRY_RUN=1 "$INSTALL_DIR/am-i-offline.sh" || true
