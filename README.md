# am-i-offline

Keepalive daemon for **captive portals** (campus/hotel Wi-Fi): every 60 s it
checks you're really online; if the portal session expired, it re-submits the
login form with your stored credentials. No more manual logins every 4–6 h.

Pure bash + curl, no dependencies. Works on macOS, Linux **and Windows**
(PowerShell port in `windows/`). Any plain-HTML-form portal works
(pfSense/OPNsense, MikroTik, FortiGate, ClearPass, Cisco WLC…). Not for
JS-only logins, SSO, CAPTCHA or 2FA.

## Quick install — one file, four questions

**macOS / Linux** (needs `curl` and `bash`; on a fresh Ubuntu: `sudo apt install curl`):

```sh
cd ~ && mkdir -p .config/am-i-offline && cd .config/am-i-offline
curl -LO https://raw.githubusercontent.com/punkyard/am-i-offline/main/linux-macos/am-i-offline.sh
chmod +x am-i-offline.sh
./am-i-offline.sh
```

It asks for **portal URL → username → password → minutes between checks**,
saves them right here in `~/.config/am-i-offline` (`config` + `credentials`,
chmod 600), installs itself as a launchd agent (macOS) or systemd user timer
(Linux), and exits. Done — don't move/rename the file afterwards, the
scheduler points at its path.

**Windows:**

```powershell
New-Item -ItemType Directory -Force "$HOME\.config\am-i-offline" | Out-Null; cd "$HOME\.config\am-i-offline"
Invoke-WebRequest -UseBasicParsing https://raw.githubusercontent.com/punkyard/am-i-offline/main/windows/am-i-offline.ps1 -OutFile am-i-offline.ps1
powershell -ExecutionPolicy Bypass -File am-i-offline.ps1
```

Same four questions → saves `config.ps1` + DPAPI-encrypted `credentials.xml`
right there in `%USERPROFILE%\.config\am-i-offline`, registers the Task
Scheduler job, exits. Done.

## Install from source (the full repo)

```sh
cd ~ && mkdir -p .config/am-i-offline && cd .config/am-i-offline
git clone https://github.com/punkyard/am-i-offline.git && cd am-i-offline
./install.sh                                       # copies to ~/.config/am-i-offline, registers launchd/systemd
cd ~/.config/am-i-offline && nano config           # set PORTAL_URL if you didn't use the quick start
DRY_RUN=1 ./am-i-offline.sh                         # verify form parsing (password masked)
```

Manual steps for macOS/Linux are in `launchd/` and `systemd/`; Windows details
in [`windows/`](windows/README.md).

## How it works

1. Probes `captive.apple.com` → "Success", `gstatic` → HTTP 204, … — a captive
   portal cannot fake these, so "offline" is detected reliably.
2. Fetches the portal page and parses the `<form>`: action, hidden tokens,
   username/password inputs, submit button.
3. POSTs it with your credentials; retries once; verifies you're back online.
4. Refuses to submit any form without a password field — it can never log you
   *out* by accident (e.g. pfSense's "Disconnect" page).

## Windows

See the single-file quick start above (`windows/am-i-offline.ps1` asks the four
questions and installs itself). From the cloned repo, the equivalent one-liner is:

```powershell
powershell -ExecutionPolicy Bypass -File windows\install.ps1 -PortalUrl "https://portal.example.edu:8003/"
```

## Change the check interval (default: every 60 s)

- **macOS**: edit `StartInterval` (seconds) in `launchd/com.am-i-offline.plist`,
  then re-register:
  `launchctl bootout gui/$(id -u)/com.am-i-offline; launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/com.am-i-offline.plist`
  (after `install.sh`, the installed copy is `~/Library/LaunchAgents/com.am-i-offline.plist`).
- **Linux**: edit `OnUnitActiveSec` / `OnBootSec` in `systemd/am-i-offline.timer`, then
  `systemctl --user daemon-reload && systemctl --user restart am-i-offline.timer`
- **Windows**: re-create the task with a different `/mo` (minutes), e.g.
  `schtasks /create /tn "am-i-offline" /sc minute /mo 5 /f /tr "..."`

## Everyday commands

```sh
tail -f ~/.config/am-i-offline/keepalive.log                 # watch (rotates at 1 MB)
~/.config/am-i-offline/am-i-offline.sh                       # run once manually
launchctl bootout gui/$(id -u)/com.am-i-offline              # stop (macOS)
systemctl --user stop am-i-offline.timer                     # stop (Linux)
```

## Config (`~/.config/am-i-offline/config`, see `config/config.example`)

| Variable | Meaning |
|---|---|
| `PORTAL_URL` | **Required.** Portal login-page URL. |
| `USER_FIELD` / `PASS_FIELD` / `LOGIN_ACTION` / `METHOD` | Overrides if auto-parsing picks wrong fields. |
| `EXTRA_DATA` | Extra form fields, e.g. `"domain=campus token=abc"`. |
| `CHECK_SPECS` | Custom probe list (`url\|expected body`, `HTTP204` for status-only). |
| `DRY_RUN=1` | Print the parsed form (password masked), submit nothing. |

Troubleshooting: `no credentials found` → re-run `setup-credentials.sh`;
`Invalid login` → password changed, re-run it, or portal form changed →
`DRY_RUN` + field overrides above.

## Layout

```
├── install.sh                  one-command installer (macOS/Linux)
├── linux-macos/                bash version: am-i-offline.sh + setup-credentials.sh
│                               (single-file quick start downloads linux-macos/am-i-offline.sh)
├── config/config.example       configuration template
├── launchd/com.am-i-offline.plist   macOS agent template (@INSTALL_DIR@ placeholder)
├── systemd/am-i-offline.*      Linux user service + timer
└── windows/                    PowerShell port + Task Scheduler install (windows/README.md)
```

MIT licensed. Never commit `config`, `credentials` or `keepalive.log*`
(all gitignored) — rotate any secret that ever lands in a commit.
