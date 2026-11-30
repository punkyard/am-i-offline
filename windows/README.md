# am-i-offline for Windows

PowerShell port of the keepalive — same behavior as the bash version:
probes real internet every run; if the captive-portal session expired,
parses the login form and re-submits your credentials.

## Install

1. Copy this folder to `%USERPROFILE%\.config\am-i-offline\`.
2. `cp config.example.ps1 config.ps1` → edit, set `$PORTAL_URL`.
3. Store credentials once (DPAPI-encrypted, current user only):
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File ~\.config\am-i-offline\setup-credentials.ps1
   ```
4. Dry-run to verify the login form is parsed (password masked, nothing sent):
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File ~\.config\am-i-offline\am-i-offline.ps1 -DryRun
   ```
5. Register a scheduled task that runs it every minute:
   ```powershell
   schtasks /create /tn "am-i-offline" /sc minute /mo 1 /ru "$env:USERNAME" /rl limited /f ^
     /tr "powershell.exe -NoProfile -ExecutionPolicy Bypass -File %USERPROFILE%\.config\am-i-offline\am-i-offline.ps1"
   ```

## Everyday commands

```powershell
Get-Content ~\.config\am-i-offline\keepalive.log -Tail 20 -Wait     # watch the log (rotates at 1 MB)
schtasks /delete /tn "am-i-offline" /f                               # stop
schtasks /run /tn "am-i-offline"                                    # run once now
```

## Notes

- Credentials live in `credentials.xml` (DPAPI + user-only ACL) — never commit it
  (add it to `.gitignore` locally if you clone into a repo).
- Requires PowerShell 5.1+ (inbox on Windows 10/11) and curl-free `Invoke-WebRequest`.
- `www.msftconnecttest.com` is included in the default probes — Windows' own
  captive-portal detection endpoint.
