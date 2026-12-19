#requires -Version 7.0
<#
.SYNOPSIS
Build a personal Windows installer from the Reasonix fork in this repository.

.DESCRIPTION
Uses your own toolchain (Go, Node, pnpm, Git Bash, NSIS) and persistent caches
under -ToolsRoot. The source tree is never reset; current git HEAD is stamped
into the build. Output goes to dist\ and is archived under -BackupRoot.

.EXAMPLE
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\build-personal.ps1 1.39.13

.EXAMPLE
# Self-signed build (unsigned local build is the default; Windows may still show
# an "unknown publisher" prompt for either because there is no public CA chain).
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\build-personal.ps1 1.39.14 -SelfSign
#>
[CmdletBinding()]
param(
  [Parameter(Position = 0)]
  [string]$Version,
  [string]$Channel = 'stable',
  [string]$ToolsRoot = 'D:\develop\reasonix-build',
  [string]$BackupRoot = 'D:\develop\reasonix-backups',
  [switch]$NoDeps,
  [switch]$SkipTests,
  [switch]$SkipBackup,
  [switch]$SelfSign
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'personal-common.ps1')

if (-not $Version) {
  Write-Host 'Usage: scripts\personal.cmd build <version> [-Channel stable] [-SelfSign] [-SkipTests] [-NoDeps] [-SkipBackup]'
  Write-Host '  Builds the Windows installer from the current git HEAD.'
  Write-Host '  Example: scripts\personal.cmd build 1.39.13'
  exit 2
}
if ($Version -notmatch '^v') { $Version = "v$Version" }
if ($Version -notmatch '^v\d+\.\d+\.\d+(-[0-9A-Za-z][0-9A-Za-z.-]*)?$') {
  Fail "invalid version '$Version' (expected vX.Y.Z or vX.Y.Z-suffix)"
}
if ($Channel -notin @('stable', 'preview', 'canary')) {
  Fail "invalid channel '$Channel' (expected stable, preview or canary)"
}

$repo = Get-PersonalRepoRoot -ScriptRoot $PSScriptRoot
$envInfo = Initialize-PersonalEnvironment -RepoRoot $repo -ToolsRoot $ToolsRoot
$logRoot = $envInfo.LogRoot
$stateRoot = $envInfo.StateRoot

Write-Step "repository: $repo"
Write-Step "version: $Version ($Channel); tools: $ToolsRoot"
Write-Info ("go:     {0}" -f $envInfo.Go)
Write-Info ("node:   {0}" -f $envInfo.Node)
Write-Info ("pnpm:   {0}" -f $envInfo.Pnpm)
Write-Info ("bash:   {0}" -f $envInfo.Bash)
Write-Info ("nsis:   {0}" -f $envInfo.Nsis)

$gitStatus = & $envInfo.Git -C $repo status --porcelain
if ($gitStatus) {
  Write-Warning 'working tree has uncommitted changes; the build revision will carry a +dirty suffix.'
}
$headSha = (& $envInfo.Git -C $repo rev-parse HEAD).Trim()
Write-Info "HEAD:   $headSha"

# ---------------------------------------------------------------------------
# Dependencies (hoisted layout avoids pnpm symlink/junction issues on Windows)
# ---------------------------------------------------------------------------
$desktopNm = Join-Path $repo 'desktop\node_modules'
$frontendNm = Join-Path $repo 'desktop\frontend\node_modules'
$electronNm = Join-Path $repo 'desktop\electron\node_modules'
$modulesYaml = Join-Path $desktopNm '.modules.yaml'
$hoisted = (Test-Path -LiteralPath $modulesYaml) -and [bool](Select-String -LiteralPath $modulesYaml -Pattern 'nodeLinker.*hoisted' -Quiet)
$markers = @(
  (Join-Path $desktopNm '@electron\packager\package.json'),
  (Join-Path $electronNm 'electron\package.json'),
  (Join-Path $desktopNm 'tsx\package.json')
)
$missingMarkers = @($markers | Where-Object { -not (Test-Path -LiteralPath $_) })
$electronExe = Join-Path $electronNm 'electron\dist\electron.exe'

if (-not $NoDeps) {
  if (-not $hoisted -or $missingMarkers.Count -gt 0) {
    Write-Step 'installing desktop workspace dependencies (hoisted layout; first run downloads packages)'
    foreach ($nm in @($desktopNm, $frontendNm, $electronNm)) {
      if (Test-Path -LiteralPath $nm) { Remove-Item -LiteralPath $nm -Recurse -Force }
    }
    & $envInfo.Pnpm --dir (Join-Path $repo 'desktop') install --frozen-lockfile --ignore-scripts --config.node-linker=hoisted --config.package-import-method=copy --store-dir (Join-Path $envInfo.CacheRoot 'pnpm-store')
    if ($LASTEXITCODE -ne 0) { Fail "pnpm install failed (exit $LASTEXITCODE)" }
  } else {
    Write-Step 'dependencies already installed (hoisted layout)'
  }
  if (-not (Test-Path -LiteralPath $electronExe)) {
    $installJs = Join-Path $electronNm 'electron\install.js'
    if (-not (Test-Path -LiteralPath $installJs)) { Fail "electron install script missing: $installJs" }
    Write-Step 'downloading Electron runtime'
    Push-Location (Split-Path -Parent $installJs)
    try {
      & $envInfo.Node $installJs
      if ($LASTEXITCODE -ne 0) { Fail "Electron download failed (exit $LASTEXITCODE)" }
    } finally {
      Pop-Location
    }
  }
} else {
  Write-Step 'skipping dependency install (-NoDeps)'
}

$stillMissing = @($markers | Where-Object { -not (Test-Path -LiteralPath $_) })
if ($stillMissing.Count -gt 0) {
  Fail ("dependencies incomplete; missing: {0}" -f ($stillMissing -join ', '))
}
if (-not (Test-Path -LiteralPath $electronExe)) {
  Fail "Electron runtime missing: $electronExe. Re-run without -NoDeps."
}

# ---------------------------------------------------------------------------
# Root cause regression checks (fast subset; full suite guidance in docs)
# ---------------------------------------------------------------------------
if (-not $SkipTests) {
  Write-Step 'running quick regression checks'
  Push-Location (Join-Path $repo 'desktop\frontend')
  try {
    & $envInfo.Node --import tsx src/__tests__/app-chrome-tabs.test.ts
    if ($LASTEXITCODE -ne 0) { Fail "frontend static test failed (exit $LASTEXITCODE)" }
    & $envInfo.Node --import tsx src/__tests__/topicbar-region.test.tsx
    if ($LASTEXITCODE -ne 0) { Fail "topicbar component test failed (exit $LASTEXITCODE)" }
  } finally {
    Pop-Location
  }
  Write-Step 'running Go shortcut regression test'
  Push-Location $repo
  try {
    & $envInfo.Go test ./internal/appidentity -run 'TestRepairOwnedShortcut' -count=1
    if ($LASTEXITCODE -ne 0) { Fail "Go appidentity test failed (exit $LASTEXITCODE)" }
  } finally {
    Pop-Location
  }
} else {
  Write-Step 'skipping quick regression checks (-SkipTests)'
}

# ---------------------------------------------------------------------------
# Archive the previous dist output before overwriting it
# ---------------------------------------------------------------------------
$distDir = Join-Path $repo 'dist'
$installer = Join-Path $distDir 'Reasonix-windows-amd64-installer.exe'
$zip = Join-Path $distDir 'Reasonix-windows-amd64.zip'
$statePath = Join-Path $stateRoot 'last-build.json'

if (-not $SkipBackup) {
  $previous = $null
  if (Test-Path -LiteralPath $statePath) {
    try { $previous = Get-Content -Raw -LiteralPath $statePath | ConvertFrom-Json } catch { $previous = $null }
  }
  if (Test-Path -LiteralPath $installer) {
    $previousVersion = if ($previous -and $previous.version) { [string]$previous.version } else { '_previous-' + (Get-Date -Format 'yyyyMMdd-HHmmss') }
    $previousDir = Join-Path $BackupRoot "installers\$previousVersion"
    if (-not (Test-Path -LiteralPath (Join-Path $previousDir 'Reasonix-windows-amd64-installer.exe'))) {
      Write-Step "archiving previous dist artifacts to $previousDir"
      New-Item -ItemType Directory -Path $previousDir -Force | Out-Null
      Copy-Item -LiteralPath $installer -Destination $previousDir -Force
      if (Test-Path -LiteralPath $zip) { Copy-Item -LiteralPath $zip -Destination $previousDir -Force }
      $resultFile = Join-Path $distDir 'TEST-REPORT.md'
      if (Test-Path -LiteralPath $resultFile) { Copy-Item -LiteralPath $resultFile -Destination $previousDir -Force }
    }
  }
}

# ---------------------------------------------------------------------------
# Build helpers
# ---------------------------------------------------------------------------
function Get-PersonalSigningCertificate {
  $subject = 'CN=Reasonix Personal'
  $codeSigningOid = '1.3.6.1.5.5.7.3.3'
  $certs = @(Get-ChildItem 'Cert:\CurrentUser\My' -ErrorAction SilentlyContinue | Where-Object {
      $_.HasPrivateKey -and $_.Subject -eq $subject -and ($_.EnhancedKeyUsageList | Where-Object { $_.ObjectId -eq $codeSigningOid })
    })
  $cert = $certs | Sort-Object NotAfter -Descending | Select-Object -First 1
  if (-not $cert) {
    Write-Step "creating self-signed code-signing certificate ($subject)"
    $cert = New-SelfSignedCertificate -Type CodeSigningCert -Subject $subject -FriendlyName 'Reasonix Personal Code Signing' -CertStoreLocation 'Cert:\CurrentUser\My' -KeyExportPolicy Exportable -NotAfter (Get-Date).AddYears(5)
  }
  $cerDir = Join-Path $envInfo.CacheRoot 'certs'
  New-Item -ItemType Directory -Path $cerDir -Force | Out-Null
  $cerPath = Join-Path $cerDir 'reasonix-personal.cer'
  Export-Certificate -Cert $cert -FilePath $cerPath -Force | Out-Null
  foreach ($store in @('TrustedPublisher', 'Root')) {
    $already = Get-ChildItem "Cert:\CurrentUser\$store" -ErrorAction SilentlyContinue | Where-Object { $_.Thumbprint -eq $cert.Thumbprint }
    if (-not $already) {
      try {
        Import-Certificate -FilePath $cerPath -CertStoreLocation "Cert:\CurrentUser\$store" -ErrorAction Stop | Out-Null
        Write-Info "trusted certificate in CurrentUser\$store"
      } catch {
        Write-Warning ("could not add certificate to CurrentUser\{0}: {1}. Windows may still show an unknown-publisher prompt." -f $store, $_.Exception.Message)
      }
    }
  }
  return $cert
}

function Invoke-DesktopBuildScript {
  param(
    [Parameter(Mandatory)][string]$BashScript,
    [Parameter(Mandatory)][string]$LogFile
  )
  $tempDir = $envInfo.TempRoot
  $scriptPath = Join-Path $tempDir ("reasonix-build-" + [guid]::NewGuid().ToString('N') + ".sh")
  [System.IO.File]::WriteAllText($scriptPath, $BashScript + "`n", [System.Text.UTF8Encoding]::new($false))
  $bashScriptPath = ConvertTo-BashPath $scriptPath
  try {
    & $envInfo.Bash --noprofile --norc $bashScriptPath 2>&1 | Tee-Object -FilePath $LogFile | Out-Host
    return $LASTEXITCODE
  } finally {
    Remove-Item -LiteralPath $scriptPath -Force -ErrorAction SilentlyContinue
  }
}

function Get-BashEnvironmentPreamble {
  $cache = ConvertTo-BashPath $envInfo.CacheRoot
  $temp = ConvertTo-BashPath $envInfo.TempRoot
  $lines = @(
    "set -e",
    "export PATH='$($envInfo.BashGoDir):$($envInfo.BashPnpmDir):$($envInfo.BashNodeDir):$($envInfo.BashGitCmdDir):$($envInfo.BashNsisDir)':`"`$PATH`"",
    "export GOTOOLCHAIN='go1.26.10'",
    "export GOPROXY='https://goproxy.cn,direct'",
    "export GOPATH='$cache/go'",
    "export GOMODCACHE='$cache/go/pkg/mod'",
    "export GOCACHE='$cache/go-build'",
    "export GOENV='off'",
    "export ELECTRON_MIRROR='https://npmmirror.com/mirrors/electron/'",
    "export ELECTRON_CUSTOM_DIR='{{ version }}'",
    "export ELECTRON_CACHE='$cache/electron'",
    "export npm_config_registry='https://registry.npmmirror.com'",
    "export npm_config_cache='$cache/npm-cache'",
    "export npm_config_store_dir='$cache/pnpm-store'",
    "export TEMP='$temp'; export TMP='$temp'; export TMPDIR='$temp'"
  )
  return ($lines -join "`n")
}

# ---------------------------------------------------------------------------
# Build
# ---------------------------------------------------------------------------
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$buildLog = Join-Path $logRoot ("build-" + $Version.TrimStart('v') + "-$stamp.log")
Write-Step "building Windows amd64 $Version ($Channel); log: $buildLog"

$preamble = Get-BashEnvironmentPreamble
if ($SelfSign) {
  $buildCommand = @(
    $preamble,
    "cd '$($envInfo.BashRepo)'",
    "export REASONIX_WINDOWS_PAYLOAD_ONLY=1",
    "./scripts/desktop-build.sh windows/amd64 '$Version' '$Channel'"
  ) -join "`n"
} else {
  $buildCommand = @(
    $preamble,
    "cd '$($envInfo.BashRepo)'",
    "./scripts/desktop-build.sh windows/amd64 '$Version' '$Channel'"
  ) -join "`n"
}
$buildExit = Invoke-DesktopBuildScript -BashScript $buildCommand -LogFile $buildLog
if ($buildExit -ne 0) {
  Fail "desktop-build.sh failed (exit $buildExit); inspect $buildLog"
}

# ---------------------------------------------------------------------------
# Optional self-sign (payload -> package -> installer)
# ---------------------------------------------------------------------------
$signed = $false
if ($SelfSign) {
  $payload = Join-Path $repo 'desktop\build\windows\signing-payload'
  $signingList = Join-Path $payload 'signing-files.txt'
  if (-not (Test-Path -LiteralPath $signingList)) { Fail "payload signing list not found: $signingList" }
  Write-Step 'signing payload files with personal self-signed certificate'
  $cert = Get-PersonalSigningCertificate
  $payloadFiles = @(Get-Content -LiteralPath $signingList | Where-Object { $_.Trim() })
  if ($payloadFiles.Count -eq 0) { Fail 'payload signing list is empty' }
  $untrusted = 0
  foreach ($rel in $payloadFiles) {
    $file = Join-Path $payload ($rel.Trim() -replace '/', '\')
    if (-not (Test-Path -LiteralPath $file)) { Fail "payload file missing: $file" }
    $sig = Set-AuthenticodeSignature -FilePath $file -Certificate $cert -HashAlgorithm SHA256 -ErrorAction Stop
    if ($sig.Status -ne 'Valid') { $untrusted++ }
  }
  Write-Info ("signed {0} payload file(s); status not 'Valid' for {1} (self-signed trust may not apply yet)" -f $payloadFiles.Count, $untrusted)

  Write-Step 'packaging signed payload into installer and portable zip'
  $packageCommand = @(
    $preamble,
    "cd '$($envInfo.BashRepo)'",
    "./scripts/package-windows-desktop.sh amd64 '$($envInfo.BashRepo)/desktop/build/windows/signing-payload'",
    "node desktop/packaging/verify.mjs '$($envInfo.BashRepo)/dist/Reasonix-windows-amd64.zip' --kind windows-portable-zip"
  ) -join "`n"
  $packageLog = Join-Path $logRoot ("package-" + $Version.TrimStart('v') + "-$stamp.log")
  $packageExit = Invoke-DesktopBuildScript -BashScript $packageCommand -LogFile $packageLog
  if ($packageExit -ne 0) { Fail "packaging signed payload failed (exit $packageExit); inspect $packageLog" }

  Write-Step 'signing installer executable'
  $installerSig = Set-AuthenticodeSignature -FilePath $installer -Certificate $cert -HashAlgorithm SHA256 -ErrorAction Stop
  if ($installerSig.Status -ne 'Valid') {
    Write-Warning ("installer signature status is '{0}' (self-signed certificate chain is not trusted by this Windows account yet)." -f $installerSig.Status)
  }
  $signed = $true
}

# ---------------------------------------------------------------------------
# Verify artifacts and archive them
# ---------------------------------------------------------------------------
if (-not (Test-Path -LiteralPath $installer)) { Fail "installer missing after build: $installer" }
if (-not (Test-Path -LiteralPath $zip)) { Fail "portable zip missing after build: $zip" }

Write-Step 'verifying portable zip'
Push-Location $repo
try {
  & $envInfo.Node (Join-Path $repo 'desktop\packaging\verify.mjs') $zip --kind windows-portable-zip
  if ($LASTEXITCODE -ne 0) { Fail "portable zip verification failed (exit $LASTEXITCODE)" }
} finally {
  Pop-Location
}

$installerHash = (Get-FileHash -LiteralPath $installer -Algorithm SHA256).Hash
$zipHash = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash
$installerSize = (Get-Item -LiteralPath $installer).Length
$zipSize = (Get-Item -LiteralPath $zip).Length

$archiveDir = Join-Path $BackupRoot "installers\$Version"
New-Item -ItemType Directory -Path $archiveDir -Force | Out-Null
Copy-Item -LiteralPath $installer -Destination $archiveDir -Force
Copy-Item -LiteralPath $zip -Destination $archiveDir -Force
$lines = @(
  ("{0}  Reasonix-windows-amd64-installer.exe" -f $installerHash.ToLowerInvariant()),
  ("{0}  Reasonix-windows-amd64.zip" -f $zipHash.ToLowerInvariant())
)
[System.IO.File]::WriteAllLines((Join-Path $archiveDir 'SHA256SUMS.txt'), $lines, [System.Text.UTF8Encoding]::new($false))

$state = [ordered]@{
  version = $Version
  channel = $Channel
  commit = $headSha
  builtAt = (Get-Date).ToUniversalTime().ToString('o')
  signed = $signed
  installerSha256 = $installerHash.ToLowerInvariant()
  zipSha256 = $zipHash.ToLowerInvariant()
  installerBytes = $installerSize
  zipBytes = $zipSize
  log = $buildLog
}
$state | ConvertTo-Json | Set-Content -LiteralPath $statePath -Encoding UTF8

Write-Host ''
Write-Host 'Build finished.' -ForegroundColor Green
Write-Info "installer: $installer ($([math]::Round($installerSize / 1MB, 1)) MB)"
Write-Info "sha256:    $($installerHash.ToLowerInvariant())"
Write-Info "zip:       $zip ($([math]::Round($zipSize / 1MB, 1)) MB)"
Write-Info "sha256:    $($zipHash.ToLowerInvariant())"
Write-Info "archived:  $archiveDir"
Write-Info "build log: $buildLog"
Write-Host ''
Write-Host 'Next steps:'
Write-Host '  - Back up data before upgrading:  scripts\personal.cmd backup'
Write-Host '  - Install/upgrade: run the installer above (in-place upgrade keeps data).'
Write-Host '  - Roll back to an archived installer: scripts\personal.cmd rollback <version>'
