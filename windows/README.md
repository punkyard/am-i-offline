# am-i-offline for Windows

PowerShell port of the bash keepalive — identical behavior: every run it
probes whether you're really online (a captive portal cannot fake the probe
endpoints); if the portal session expired, it fetches the login page, parses
the `<form>` (action, hidden tokens, username/password, submit button) and
re-submits your credentials. Refuses to submit forms without a password
field, so it can never log you *out* by accident.

Requires Windows PowerShell 5.1+ (inbox on Windows 10/11). No other
dependencies — `Invoke-WebRequest` replaces curl.

## Install (one command)

From the cloned repo root, in any PowerShell prompt:

```powershell
powershell -ExecutionPolicy Bypass -File windows\install.ps1 -PortalUrl "https://portal.example.edu:8003/"
```

`install.ps1` then: copies `am-i-offline.ps1` to `%USERPROFILE%\.config\am-i-offline\`,
writes `config.ps1` with your `-PortalUrl`, prompts once for credentials
(DPAPI-encrypted `credentials.xml`, your user only), registers the
`am-i-offline` scheduled task (every minute by default; `-IntervalMinutes 5`
to change), and finishes with a `-DryRun` so you can see the parsed login
form (password masked) before it ever submits.

Manual equivalent (if you prefer step by step): copy `am-i-offline.ps1` +
`config.example.ps1`→`config.ps1` into `%USERPROFILE%\.config\am-i-offline\`,
run `setup-credentials.ps1`, then
`schtasks /create /tn "am-i-offline" /sc minute /mo 1 /f /tr "powershell.exe -NoProfile -ExecutionPolicy Bypass -File %USERPROFILE%\.config\am-i-offline\am-i-offline.ps1"`.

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

- `install.ps1` — one-command installer (run from the cloned repo)
- `am-i-offline.ps1` — the keepalive
- `setup-credentials.ps1` — one-time DPAPI-encrypted credential storage
- `config.example.ps1` — configuration template

Never commit `config.ps1`, `credentials.xml` or `keepalive.log*` (gitignored
at the repo root).
