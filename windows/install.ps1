# install.ps1 — one-command installer for am-i-offline on Windows.
# Run from the cloned repo's windows/ folder (or give the full path):
#   powershell -ExecutionPolicy Bypass -File windows\install.ps1 -PortalUrl "https://portal.example.edu:8003/"
# What it does: copies the script to %USERPROFILE%\.config\am-i-offline\,
# writes config.ps1 with your -PortalUrl, prompts for credentials once
# (DPAPI-encrypted credentials.xml), registers the every-minute task, dry-runs.
#Requires -Version 5.1
[CmdletBinding()] param(
  [Parameter(Mandatory = $true)][string]$PortalUrl,
  [string]$InstallDir = (Join-Path $HOME '.config\am-i-offline'),
  [int]$IntervalMinutes = 1
)
$ErrorActionPreference = 'Stop'
$Src = $PSScriptRoot

New-Item -ItemType Directory -Force $InstallDir | Out-Null
Copy-Item (Join-Path $Src 'am-i-offline.ps1') $InstallDir -Force

# config.ps1: keep the example, then pin $PORTAL_URL (later assignment wins)
if (-not (Test-Path (Join-Path $InstallDir 'config.ps1'))) {
  Copy-Item (Join-Path $Src 'config.example.ps1') (Join-Path $InstallDir 'config.ps1') -Force
}
Add-Content (Join-Path $InstallDir 'config.ps1') "`n`$PORTAL_URL = '$PortalUrl'   # set by install.ps1"

# credentials (prompts; stored DPAPI-encrypted, user-only ACL)
& (Join-Path $InstallDir 'setup-credentials.ps1')

# scheduled task, every $IntervalMinutes minute(s)
$tr = "powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$InstallDir\am-i-offline.ps1`""
schtasks /create /tn 'am-i-offline' /sc minute /mo $IntervalMinutes /ru "$env:USERNAME" /f /tr $tr | Out-Null
Write-Output "Task 'am-i-offline' registered (every ${IntervalMinutes} min)."

# dry-run to verify the login form is parsed (password masked, nothing sent)
Write-Output '--- dry run:'
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $InstallDir 'am-i-offline.ps1') -DryRun

Write-Output "Installed to $InstallDir — log: $InstallDir\keepalive.log"
