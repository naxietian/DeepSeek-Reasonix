#requires -Version 7.0
<#
.SYNOPSIS
Back up Reasonix user data before upgrading or rolling back.

.DESCRIPTION
Copies %APPDATA%\reasonix, %LOCALAPPDATA%\reasonix and %USERPROFILE%\.reasonix
into -BackupRoot\data\<timestamp>. By default the disposable caches
(%APPDATA%\reasonix\cache and %LOCALAPPDATA%\reasonix\updates) are skipped to
keep backups small; pass -Full to include them.

.EXAMPLE
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\backup-personal.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\backup-personal.ps1 -Full
#>
[CmdletBinding()]
param(
  [string]$BackupRoot = 'D:\develop\reasonix-backups',
  [string]$InstallDir = 'D:\Reasonix',
  [switch]$Full
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'personal-common.ps1')

$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$dest = Join-Path $BackupRoot "data\$stamp"
$destLogDir = Join-Path $dest '_logs'
New-Item -ItemType Directory -Path $destLogDir -Force | Out-Null

$running = @(Get-Process -Name 'Reasonix', 'reasonix-desktop' -ErrorAction SilentlyContinue)
if ($running.Count -gt 0) {
  Write-Warning 'Reasonix is running; some files may be skipped. Close Reasonix for a fully consistent backup.'
}

function Copy-Tree {
  param(
    [Parameter(Mandatory)][string]$Source,
    [Parameter(Mandatory)][string]$Destination,
    [string[]]$ExcludeDirs = @()
  )
  New-Item -ItemType Directory -Path $Destination -Force | Out-Null
  $logName = ((Split-Path -Leaf $Destination) -replace '[^A-Za-z0-9_.-]', '_') + '-' + [guid]::NewGuid().ToString('N').Substring(0, 6) + '.log'
  $logPath = Join-Path $destLogDir $logName
  $parts = @(
    '"' + $Source + '"',
    '"' + $Destination + '"',
    '/E', '/R:1', '/W:1', '/NFL', '/NDL', '/NJH', '/NJS', '/NP',
    '/LOG:"' + $logPath + '"'
  )
  if ($ExcludeDirs.Count -gt 0) {
    $parts += '/XD'
    foreach ($ex in $ExcludeDirs) { $parts += ('"' + $ex + '"') }
  }
  $robo = Join-Path $env:SystemRoot 'System32\robocopy.exe'
  $p = Start-Process -FilePath $robo -ArgumentList ($parts -join ' ') -Wait -PassThru -WindowStyle Hidden
  if ($p.ExitCode -ge 8) {
    Write-Warning ("robocopy reported errors (exit {0}) for {1}; see {2}" -f $p.ExitCode, $Source, $logPath)
  }
  return $p.ExitCode
}

$copied = New-Object System.Collections.Generic.List[object]

$roaming = Join-Path $env:APPDATA 'reasonix'
if (Test-Path -LiteralPath $roaming) {
  Write-Step "backing up roaming data: $roaming"
  $exclude = @()
  if (-not $Full) { $exclude += (Join-Path $roaming 'cache') }
  $target = Join-Path $dest 'roaming\reasonix'
  $code = Copy-Tree -Source $roaming -Destination $target -ExcludeDirs $exclude
  $copied.Add([ordered]@{ kind = 'roaming'; source = $roaming; target = $target; robocopyExit = $code })
} else {
  Write-Info "no roaming data at $roaming"
}

$local = Join-Path $env:LOCALAPPDATA 'reasonix'
if (Test-Path -LiteralPath $local) {
  Write-Step "backing up local data: $local"
  $exclude = @()
  if (-not $Full) { $exclude += (Join-Path $local 'updates') }
  $target = Join-Path $dest 'local\reasonix'
  $code = Copy-Tree -Source $local -Destination $target -ExcludeDirs $exclude
  $copied.Add([ordered]@{ kind = 'local'; source = $local; target = $target; robocopyExit = $code })
} else {
  Write-Info "no local data at $local"
}

$homeData = Join-Path $env:USERPROFILE '.reasonix'
if (Test-Path -LiteralPath $homeData) {
  Write-Step "backing up home data: $homeData"
  $target = Join-Path $dest 'home\.reasonix'
  $code = Copy-Tree -Source $homeData -Destination $target
  $copied.Add([ordered]@{ kind = 'home'; source = $homeData; target = $target; robocopyExit = $code })
} else {
  Write-Info "no home data at $homeData"
}

# Keep a small record of which build is currently installed (useful for rollback).
$installMeta = $null
$currentJson = Join-Path $InstallDir 'current.json'
if (Test-Path -LiteralPath $currentJson) {
  try {
    $active = Get-Content -Raw -LiteralPath $currentJson | ConvertFrom-Json
    $installMetaDir = Join-Path $dest 'install'
    New-Item -ItemType Directory -Path $installMetaDir -Force | Out-Null
    Copy-Item -LiteralPath $currentJson -Destination (Join-Path $installMetaDir 'current.json') -Force
    $installMeta = [ordered]@{ activeVersion = $active.activeVersion; activeDir = $active.activeDir }
  } catch {
    Write-Warning "could not read ${currentJson}: $($_.Exception.Message)"
  }
}

$totalBytes = 0
try {
  $totalBytes = [int64](Get-ChildItem -LiteralPath $dest -Recurse -File -ErrorAction SilentlyContinue | Measure-Object -Property Length -Sum).Sum
} catch { $totalBytes = 0 }

$manifest = [ordered]@{
  createdAt = (Get-Date).ToUniversalTime().ToString('o')
  full = [bool]$Full
  totalBytes = $totalBytes
  installed = $installMeta
  sources = $copied
}
$manifest | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $dest 'manifest.json') -Encoding UTF8
Set-Content -LiteralPath (Join-Path $BackupRoot 'data\latest.txt') -Value $stamp -Encoding ASCII

Write-Host ''
Write-Host 'Backup finished.' -ForegroundColor Green
Write-Info "path:      $dest"
Write-Info ("size:      {0} MB" -f [math]::Round($totalBytes / 1MB, 1))
Write-Info ("mode:      {0}" -f $(if ($Full) { 'full (includes cache/updates)' } else { 'compact (excludes cache/updates)' }))
if ($installMeta) { Write-Info ("installed: {0}" -f $installMeta.activeVersion) }
Write-Host ''
Write-Host 'To restore data manually: close Reasonix, copy roaming\reasonix back to %APPDATA%\reasonix'
Write-Host 'and local\reasonix back to %LOCALAPPDATA%\reasonix (the home\.reasonix folder, if present,'
Write-Host 'goes back to %USERPROFILE%\.reasonix).'
