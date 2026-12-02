# am-i-offline.ps1 — captive-portal keepalive for Windows (PowerShell 5.1+).
# Same logic as linux-macos/am-i-offline.sh: probe real internet; if the portal session
# expired, fetch the login page, parse the <form>, re-submit credentials.
#
# Usage:
#   powershell -NoProfile -ExecutionPolicy Bypass -File am-i-offline.ps1           # normal run
#   powershell -NoProfile -ExecutionPolicy Bypass -File am-i-offline.ps1 -DryRun   # show parsed form, send nothing
#
# Config:  config.ps1 next to this script (see config.example.ps1)
# Creds:   credentials.xml (DPAPI-encrypted, this user/machine only) — create once with setup-credentials.ps1
# Log:     keepalive.log next to this script (rotates at 1 MB, keeps .1-.3)

#Requires -Version 5.1
[CmdletBinding()] param([switch]$DryRun)
$ErrorActionPreference = 'Stop'

$InstallDir = $PSScriptRoot
if (Test-Path "$HOME\.config\am-i-offline") { Set-Location "$HOME\.config\am-i-offline" }

# ---- config (env vars win, then config.ps1) ----
$PORTAL_URL   = [Environment]::GetEnvironmentVariable('PORTAL_URL', 'Process')
$LOGIN_ACTION = [Environment]::GetEnvironmentVariable('LOGIN_ACTION', 'Process')
$METHOD       = [Environment]::GetEnvironmentVariable('METHOD', 'Process'); if (-not $METHOD) { $METHOD = 'POST' }
$USER_FIELD   = [Environment]::GetEnvironmentVariable('USER_FIELD', 'Process')
$PASS_FIELD   = [Environment]::GetEnvironmentVariable('PASS_FIELD', 'Process')
$EXTRA_DATA   = [Environment]::GetEnvironmentVariable('EXTRA_DATA', 'Process')
$CHECK_SPECS  = [Environment]::GetEnvironmentVariable('CHECK_SPECS', 'Process')
if (-not $CHECK_SPECS) {
  $CHECK_SPECS = @(
    'http://captive.apple.com/hotspot-detect.txt|Success',
    'http://detectportal.firefox.com/success.txt|success',
    'http://www.gstatic.com/generate_204|HTTP204',
    'http://www.msftconnecttest.com/connecttest.txt|Microsoft Connect Test'
  )
}
if (Test-Path "$InstallDir\config.ps1") { . "$InstallDir\config.ps1" }

# ---- logging with rotation ----
$LogFile = Join-Path $InstallDir 'keepalive.log'
function Write-Log([string]$msg) {
  $line = "{0:yyyy-MM-dd HH:mm:ss} $msg" -f (Get-Date)
  Write-Output $line
  Add-Content -Path $LogFile -Value $line -ErrorAction SilentlyContinue
}
function Initialize-LogRotation {
  if (-not (Test-Path $LogFile)) { return }
  if ((Get-Item $LogFile).Length -lt 1MB) { return }
  Remove-Item "$LogFile.4" -ErrorAction SilentlyContinue
  for ($i = 3; $i -ge 1; $i--) { if (Test-Path "$LogFile.$i") { Move-Item "$LogFile.$i" "$LogFile.$($i+1)" -Force } }
  Move-Item $LogFile "$LogFile.1" -Force
  Write-Log 'log rotated'
}

# ---- single instance ----
$mutex = New-Object System.Threading.Mutex($false, 'Global\am-i-offline')
if (-not $mutex.WaitOne(0)) { exit 0 }
try { Main } finally { $mutex.ReleaseMutex() | Out-Null }

function Get-Attr([string]$tag, [string]$name) {
  $m = [regex]::Match($tag, ('(?i)\s' + [regex]::Escape($name) + '\s*=\s*(["''])(.*?)\1'))
  if ($m.Success) { return $m.Groups[2].Value }
  return ''
}

function Test-Online {
  foreach ($spec in $CHECK_SPECS) {
    $parts = $spec -split '\|', 2
    $url, $expect = $parts[0], $parts[1]
    try {
      $r = Invoke-WebRequest -Uri $url -TimeoutSec 5 -UseBasicParsing -MaximumRedirection 0 -ErrorAction Stop
      if ($expect -eq 'HTTP204') { if ($r.StatusCode -eq 204) { return $true } }
      elseif ($r.Content -like "*$expect*") { return $true }
    } catch { }
  }
  return $false
}

function Resolve-Credentials {
  $credFile = Join-Path $InstallDir 'credentials.xml'
  if (-not (Test-Path $credFile)) { return $null }
  $c = Import-Clixml $credFile
  $ss = ConvertTo-SecureString $c.Pass
  $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($ss)
  try { $passPlain = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr) }
  finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
  return @{ User = $c.User; Pass = $passPlain }
}

function Get-Form([string]$html) {
  $form = [regex]::Match($html, '<form[^>]*>', 'IgnoreCase')
  $action = if ($form.Success) { Get-Attr $form.Value 'action' } else { '' }
  $fields = [ordered]@{}; $hasPassword = $false; $usedUser = $false; $usedSubmit = $false
  foreach ($m in [regex]::Matches($html, '<input[^>]*>', 'IgnoreCase')) {
    $tag = $m.Value
    $name = Get-Attr $tag 'name'; if (-not $name) { continue }
    $type = Get-Attr $tag 'type'; if (-not $type) { $type = 'text' }
    $value = Get-Attr $tag 'value'
    switch ($type.ToLower()) {
      'password' { $fields[$name] = $script:Creds.Pass; $hasPassword = $true }
      'hidden'   { $fields[$name] = $value }
      { $_ -in 'submit','image' } { if (-not $usedSubmit) { $fields[$name] = $value; $usedSubmit = $true } }
      { $_ -in 'button','reset','file' } { }
      default {
        if ($PASS_FIELD -and $name -eq $PASS_FIELD) { $fields[$name] = $script:Creds.Pass; $hasPassword = $true }
        elseif ($USER_FIELD -and $name -eq $USER_FIELD) { $fields[$name] = $script:Creds.User }
        elseif (-not $value -and -not $usedUser -and -not $USER_FIELD) { $fields[$name] = $script:Creds.User; $usedUser = $true }
        else { $fields[$name] = $value }
      }
    }
  }
  return @{ Action = $action; Fields = $fields; HasPassword = $hasPassword }
}

function Invoke-Login {
  $sess = New-Object Microsoft.PowerShell.Commands.WebRequestSession
  $page = Invoke-WebRequest -Uri $PORTAL_URL -WebSession $sess -TimeoutSec 10 -UseBasicParsing -ErrorAction Stop
  $form = Get-Form $page.Content
  if (-not $form.HasPassword -and -not $LOGIN_ACTION) {
    Write-Log 'portal page has no login form (session still active or unexpected page) — skipping submit.'
    return $false
  }
  $action = if ($LOGIN_ACTION) { $LOGIN_ACTION } elseif ($form.Action) { $form.Action } else { $PORTAL_URL }
  try { $actionUri = [uri]::new([uri]$PORTAL_URL, $action) } catch { $actionUri = [uri]$PORTAL_URL }
  foreach ($kv in ($EXTRA_DATA -split ' ')) { if ($kv) { $p = $kv -split '=', 2; $form.Fields[$p[0]] = $p[1] } }

  if ($DryRun) {
    Write-Log "DRY RUN — would submit ($METHOD) to: $actionUri"
    foreach ($k in $form.Fields.Keys) {
      $v = $form.Fields[$k]
      if ($k -match '(?i)pass|token|secret|csrf') { $v = '****' }
      Write-Log "  field: $k=$v"
    }
    return $true
  }

  $body = ($form.Fields.GetEnumerator() | ForEach-Object {
    [uri]::EscapeDataString($_.Key) + '=' + [uri]::EscapeDataString([string]$_.Value) }) -join '&'
  $resp = Invoke-WebRequest -Uri $actionUri -Method $METHOD -Body $body -WebSession $sess -TimeoutSec 15 -UseBasicParsing -MaximumRedirection 0 -ErrorAction Stop
  if ($resp.Content -match '(?i)<input[^>]*type\s*=\s*(["''])password') {
    Write-Log 'portal answered with the login form again — login NOT accepted (wrong credentials or form changed).'
  }
  return $true
}

function Save-Credentials {
  $u = Read-Host 'Portal username'
  $s = Read-Host 'Portal password' -AsSecureString
  $file = Join-Path $InstallDir 'credentials.xml'
  @{ User = $u; Pass = (ConvertFrom-SecureString $s) } | Export-Clixml $file
  $acl = Get-Acl $file
  $rule = New-Object System.Security.AccessControl.FileSystemAccessRule([Environment]::UserName, 'FullControl', 'Allow')
  $acl.SetAccessRuleProtection($true, $false); $acl.AddAccessRule($rule); Set-Acl $file $acl
  Write-Log "credentials saved to $file (DPAPI-encrypted, current user only)."
}

function Initialize-Setup {
  # first interactive run of the single file: ask 4 questions, then install
  $url = Read-Host 'Portal login page URL'
  $m   = Read-Host 'Check every how many minutes? [1]'
  if (-not $m) { $m = '1' }
  Set-Content (Join-Path $InstallDir 'config.ps1') "`$PORTAL_URL = '$url'"
  Save-Credentials
  $tr = "powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$InstallDir\am-i-offline.ps1`""
  schtasks /create /tn 'am-i-offline' /sc minute /mo $m /ru "$env:USERNAME" /f /tr $tr | Out-Null
  Write-Log "setup complete — task 'am-i-offline' runs every $m min. Log: $LogFile"
}

function Main {
  Initialize-LogRotation
  if (-not $PORTAL_URL) {
    if ([Environment]::UserInteractive) { Initialize-Setup; return }
    Write-Log 'PORTAL_URL not configured yet — idling (run this script once in a console to set up).'
    return
  }
  if (Test-Online) { Write-Log 'online — nothing to do.'; return }
  Write-Log "no internet detected (captive portal) — logging in at $PORTAL_URL ..."
  $script:Creds = Resolve-Credentials
  if (-not $script:Creds) {
    if ([Environment]::UserInteractive) { Save-Credentials; $script:Creds = Resolve-Credentials }
    if (-not $script:Creds) {
      Write-Log 'ERROR: no credentials found — run this script once in a console to enter them.'
      return
    }
  }
  if (Invoke-Login) {
    Start-Sleep 2
    if (Test-Online) { Write-Log 'login successful — back online.' }
    else { Write-Log 'still offline 2s after submit — retrying once.'; if (Invoke-Login) { Start-Sleep 3; if (Test-Online) { Write-Log 'login successful — back online.' } else { Write-Log 'still offline after retry.' } } }
  } else { Write-Log 'login request failed.' }
}
