# am-i-offline

A tiny keepalive daemon that keeps you logged in to a **captive portal**
(campus / hotel / conference Wi-Fi) so you never have to re-enter your
credentials every few hours.

Every 60 seconds it asks: *am I offline?* — by requiring known probe
endpoints (`captive.apple.com` → "Success", `gstatic` → HTTP 204, …) to
answer with their exact expected body, which a captive portal cannot fake.
When the session has expired, it fetches the portal's login page, parses the
`<form>` (action, hidden fields, username/password inputs, submit button),
and re-submits it with your stored credentials.

Works with any portal that uses a plain HTML login form (pfSense/OPNsense,
MikroTik hotspot, FortiGate, Aruba ClearPass, Cisco WLC, …). Not for
JS-only login apps, SSO redirects, CAPTCHA or 2FA.

Pure bash 3.2 + curl. No dependencies.

## Install — macOS (launchd, every 60 s)

```sh
INSTALL_DIR="$HOME/.config/am-i-offline"
mkdir -p "$INSTALL_DIR" ~/Library/LaunchAgents
cp am-i-offline.sh setup-credentials.sh config.example "$INSTALL_DIR/"
cp "$INSTALL_DIR/config.example" "$INSTALL_DIR/config"   # then edit config: set PORTAL_URL
chmod 600 "$INSTALL_DIR/config"
chmod +x "$INSTALL_DIR"/*.sh

"$INSTALL_DIR/setup-credentials.sh"     # stores username/password in the Keychain

# dry-run once to verify the login form is parsed (password masked, nothing sent):
DRY_RUN=1 "$INSTALL_DIR/am-i-offline.sh"

# install the launchd agent (paths inside the plist use @INSTALL_DIR@):
sed "s|@INSTALL_DIR@|$INSTALL_DIR|g" com.portal-keepalive.plist > ~/Library/LaunchAgents/com.am-i-offline.plist
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/com.am-i-offline.plist
```

Watch the log: `tail -f "$INSTALL_DIR/keepalive.log"` (rotates at 1 MB, keeps `.1`–`.3`).
Stop: `launchctl bootout gui/$(id -u)/com.am-i-offline`

## Install — Linux (systemd user timer, every 60 s)

```sh
INSTALL_DIR="$HOME/.config/am-i-offline"
mkdir -p "$INSTALL_DIR" ~/.config/systemd/user
cp am-i-offline.sh setup-credentials.sh config.example "$INSTALL_DIR/"
cp "$INSTALL_DIR/config.example" "$INSTALL_DIR/config"   # edit: set PORTAL_URL
chmod 600 "$INSTALL_DIR/config"
chmod +x "$INSTALL_DIR"/*.sh
"$INSTALL_DIR/setup-credentials.sh"     # writes ./credentials (chmod 600) instead of Keychain
cp systemd/am-i-offline.service systemd/am-i-offline.timer ~/.config/systemd/user/
systemctl --user daemon-reload
systemctl --user enable --now am-i-offline.timer
```

Or cron: `* * * * * /home/YOU/.config/am-i-offline/am-i-offline.sh >> /home/YOU/.config/am-i-offline/keepalive.log 2>&1`

## Configuration (`config`)

| Variable | Meaning |
|---|---|
| `PORTAL_URL` | **Required.** Login-page address (from the browser when the portal pops up). |
| `KEYCHAIN_SERVICE` | Keychain service name (macOS). Default `am-i-offline`. |
| `LOGIN_ACTION` / `METHOD` | Override form action / GET instead of POST. |
| `USER_FIELD` / `PASS_FIELD` | Override detected username/password input names. |
| `EXTRA_DATA` | Extra form fields, e.g. `"domain=campus token=abc"`. |
| `CHECK_SPECS` | Probe endpoints, `url\|expected body` pairs (`HTTP204` for status-only). |
| `DRY_RUN=1` | Print the parsed form (password masked) without submitting. |

## Safety properties

- Only submits a form that actually contains a password field — while your
  session is alive (portal shows a "Disconnect" page) it refuses to submit,
  so it can never log you out by accident.
- Credentials live in the macOS Keychain (or `credentials`, chmod 600, on
  Linux) — never in the repo, never in the logs.
- Single-instance lock; logs rotate at 1 MB.

## Files

- `am-i-offline.sh` — the keepalive script (rename of the original `portal-keepalive.sh`)
- `setup-credentials.sh` — one-time credential storage
- `config.example` — configuration template
- `com.portal-keepalive.plist` — launchd agent template (`@INSTALL_DIR@` placeholder)
- `systemd/` — systemd user service + timer for Linux
