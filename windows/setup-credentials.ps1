# setup-credentials.ps1 — one-time credential storage for am-i-offline on Windows.
# The password is stored DPAPI-encrypted (this user + this machine only) in
# credentials.xml next to this script, with an ACL restricted to the current user.
#Requires -Version 5.1
$ErrorActionPreference = 'Stop'
$u = Read-Host 'Enter portal username'
$s = Read-Host 'Enter portal password' -AsSecureString
$file = Join-Path $PSScriptRoot 'credentials.xml'
@{ User = $u; Pass = (ConvertFrom-SecureString $s) } | Export-Clixml $file

# restrict the file to the current user only
$acl = Get-Acl $file
$rule = New-Object System.Security.AccessControl.FileSystemAccessRule(
  [Environment]::UserName, 'FullControl', 'Allow')
$acl.SetAccessRuleProtection($true, $false)
$acl.AddAccessRule($rule)
Set-Acl $file $acl

Write-Output "Stored in $file (DPAPI-encrypted, ACL: current user only)."
