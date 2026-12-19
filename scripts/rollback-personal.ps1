#requires -Version 7.0
<#
.SYNOPSIS
Roll back Reasonix to an archived installer.

.DESCRIPTION
Lists archived installers when no version is given. Otherwise closes Reasonix
and runs the archived installer for that version. Data is not touched by the
installer; see scripts\backup-personal.ps1 for keeping a data copy first.

.EXAMPLE
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\rollback-personal.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\rollback-personal.ps1 v1.39.12
#>
[CmdletBinding()]
param(
  [Parameter(Position = 0)]
  [string]$Version,
  [string]$BackupRoot = 'D:\develop\reasonix-backups',
  [string]$InstallDir = 'D:\Reasonix',
  [switch]$Silent
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'personal-common.ps1')

$installerRoot = Join-Path $BackupRoot 'installers'
$currentJson = Join-Path $InstallDir 'current.json'

function Get-InstalledVersion {
  if (-not (Test-Path -LiteralPath $currentJson)) { return $null }
  try {
    $data = Get-Content -Raw -LiteralPath $currentJson | ConvertFrom-Json
    return [string]$data.activeVersion
  } catch {
    return $null
  }
}

function Get-ArchivedVersions {
  if (-not (Test-Path -LiteralPath $installerRoot)) { return @() }
  return @(Get-ChildItem -LiteralPath $installerRoot -Directory | Where-Object {
      $_.Name -notlike '_*' -and
      (Test-Path -LiteralPath (Join-Path $_.FullName 'Reasonix-windows-amd64-installer.exe'))
    } | Sort-Object Name -Descending | ForEach-Object { $_.Name })
}

$installed = Get-InstalledVersion
$available = @(Get-ArchivedVersions)

if (-not $Version) {
  Write-Host ("Currently installed: {0}" -f $(if ($installed) { $installed } else { 'unknown' }))
  Write-Host 'Archived installers:'
  if ($available.Count -eq 0) {
    Write-Host "  (none under $installerRoot)"
  } else {
    foreach ($v in $available) { Write-Host "  $v" }
  }
  Write-Host ''
  Write-Host 'Usage: scripts\personal.cmd rollback <version> [-Silent]'
  exit 0
}

if ($Version -notmatch '^v') { $Version = "v$Version" }
$versionDir = Join-Path $installerRoot $Version
$installer = Join-Path $versionDir 'Reasonix-windows-amd64-installer.exe'
if (-not (Test-Path -LiteralPath $installer)) {
  Write-Host ("No archived installer for {0}. Available: {1}" -f $Version, $(if ($available.Count -gt 0) { $available -join ', ' } else { '(none)' }))
  exit 1
}

if ($installed -eq $Version) {
  Write-Host "Note: $Version is already the active version."
}

Write-Step ("current: {0}; target: {1}" -f $(if ($installed) { $installed } else { 'unknown' }), $Version)
Write-Info "installer: $installer"

$procs = @(Get-Process -Name 'Reasonix', 'reasonix-desktop' -ErrorAction SilentlyContinue)
if ($procs.Count -gt 0) {
  Write-Step 'closing Reasonix'
  foreach ($p in $procs) {
    try { [void]$p.CloseMainWindow() } catch { }
  }
  Start-Sleep -Seconds 2
  $remaining = @(Get-Process -Name 'Reasonix', 'reasonix-desktop' -ErrorAction SilentlyContinue)
  foreach ($p in $remaining) {
    try { $p.Kill() } catch { }
  }
  Start-Sleep -Seconds 1
}

Write-Step 'running archived installer'
if ($Silent) {
  # NSIS requires /D= as the last argument and unquoted; keep InstallDir space-free.
  $p = Start-Process -FilePath $installer -ArgumentList @('/S', "/D=$InstallDir") -Wait -PassThru
} else {
  $p = Start-Process -FilePath $installer -Wait -PassThru
}
Write-Step ("installer exited with code {0}" -f $p.ExitCode)
if ($p.ExitCode -ne 0) {
  Write-Warning ("installer exit code is {0}; check whether the install completed." -f $p.ExitCode)
}

Start-Sleep -Seconds 1
$now = Get-InstalledVersion
if ($now -eq $Version) {
  Write-Host ''
  Write-Host ("Rollback complete: active version is {0}." -f $now) -ForegroundColor Green
  Write-Info "If you need to restore data too, copy the latest backup from $BackupRoot\data."
  exit 0
}
Write-Warning ("active version after installer is '{0}', expected '{1}'." -f $now, $Version)
exit 1
