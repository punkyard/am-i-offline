# am-i-offline for Windows

PowerShell port of the bash keepalive — identical behavior: every run it
probes whether you're really online (a captive portal cannot fake the probe
endpoints); if the portal session expired, it fetches the login page, parses
the `<form>` (action, hidden tokens, username/password, submit button) and
re-submits your credentials. Refuses to submit forms without a password
field, so it can never log you *out* by accident.

Requires Windows PowerShell 5.1+ (inbox on Windows 10/11). No other
dependencies — `Invoke-WebRequest` replaces curl.

## Install

Run from a PowerShell prompt (not necessarily admin):

```powershell
# 1. copy the folder to the install location
New-Item -ItemType Directory -Force "$HOME\.config\am-i-offline" | Out-Null
Copy-Item "$PWD\am-i-offline.ps1", "$PWD\setup-credentials.ps1", "$PWD\config.example.ps1" "$HOME\.config\am-i-offline\"

# 2. configure the portal URL
Copy-Item "$HOME\.config\am-i-offline\config.example.ps1" "$HOME\.config\am-i-offline\config.ps1"
notepad "$HOME\.config\am-i-offline\config.ps1"        # set $PORTAL_URL

# 3. store credentials once — DPAPI-encrypted, ACL'd to your user only
powershell -NoProfile -ExecutionPolicy Bypass -File "$HOME\.config\am-i-offline\setup-credentials.ps1"

# 4. dry-run: shows the parsed login form (password masked), sends nothing
powershell -NoProfile -ExecutionPolicy Bypass -File "$HOME\.config\am-i-offline\am-i-offline.ps1" -DryRun

# 5. schedule every minute
schtasks /create /tn "am-i-offline" /sc minute /mo 1 /ru "$env:USERNAME" /f /tr "powershell.exe -NoProfile -ExecutionPolicy Bypass -File %USERPROFILE%\.config\am-i-offline\am-i-offline.ps1"
```

## Everyday commands

```powershell
Get-Content "$HOME\.config\am-i-offline\keepalive.log" -Tail 20 -Wait   # watch (rotates at 1 MB, keeps .1-.3)
schtasks /run /tn "am-i-offline"                                        # run once now
schtasks /delete /tn "am-i-offline" /f                                   # uninstall
schtasks /change /tn "am-i-offline" /mo 5                               # change interval to 5 min
```

## Config (`config.ps1`, template: `config.example.ps1`)

| Variable | Meaning |
|---|---|
| `$PORTAL_URL` | **Required.** Portal login-page URL. |
| `$USER_FIELD` / `$PASS_FIELD` / `$LOGIN_ACTION` / `$METHOD` | Overrides if auto-parsing picks wrong fields. |
| `$EXTRA_DATA` | Extra form fields, e.g. `'domain=campus token=abc'`. |
| `$CHECK_SPECS` | Probe list (`'url\|expected body'`, `'HTTP204'` for status-only). Default includes `www.msftconnecttest.com`. |
| `-DryRun` | Print the parsed form (password masked), submit nothing. |

Environment variables (`PORTAL_URL`, …) take precedence over `config.ps1`.

## Troubleshooting

- `no credentials found` → re-run `setup-credentials.ps1`.
- `login NOT accepted` → password changed (re-run setup) or the portal form
  changed (run with `-DryRun`, then set `$USER_FIELD`/`$PASS_FIELD`/`$LOGIN_ACTION`).
- Task doesn't run → `schtasks /query /tn "am-i-offline" /v /fo list` and check
  "Last Run Result"; ExecutionPolicy must allow scripts for the task's `-File` call
  (the `/tr` above passes `-ExecutionPolicy Bypass`).

## Files

- `am-i-offline.ps1` — the keepalive
- `setup-credentials.ps1` — one-time DPAPI-encrypted credential storage
- `config.example.ps1` — configuration template

Never commit `config.ps1`, `credentials.xml` or `keepalive.log*` (gitignored
at the repo root).
