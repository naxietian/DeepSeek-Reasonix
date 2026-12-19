#requires -Version 7.0
<#
.SYNOPSIS
Run Reasonix tests locally against the personal toolchain.

.DESCRIPTION
Default: quick regression checks around the personal changes.
-Full: also runs `go vet`, `go build`, the frontend CI test plan (with a
locale shim for Chinese Windows), Electron typecheck/build, and the packaging
unit tests that do not require symlink privileges.

.EXAMPLE
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\test-personal.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\test-personal.ps1 -Full
#>
[CmdletBinding()]
param(
  [switch]$Full,
  [string]$ToolsRoot = 'D:\develop\reasonix-build'
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'personal-common.ps1')

$repo = Get-PersonalRepoRoot -ScriptRoot $PSScriptRoot
$envInfo = Initialize-PersonalEnvironment -RepoRoot $repo -ToolsRoot $ToolsRoot
$failures = New-Object System.Collections.Generic.List[string]

function Invoke-Check {
  param(
    [Parameter(Mandatory)][string]$Name,
    [Parameter(Mandatory)][scriptblock]$Body,
    [switch]$AllowFailure
  )
  Write-Step $Name
  $global:LASTEXITCODE = 0
  & $Body
  if ($LASTEXITCODE -ne 0) {
    if ($AllowFailure) {
      Write-Warning ("{0} failed with exit {1} (known Windows/environment limitation)" -f $Name, $LASTEXITCODE)
    } else {
      $failures.Add("$Name (exit $LASTEXITCODE)")
    }
  }
}

# Quick regression checks -----------------------------------------------------
Push-Location (Join-Path $repo 'desktop\frontend')
try {
  Invoke-Check 'frontend: app-chrome-tabs.test.ts' { & $envInfo.Node --import tsx src/__tests__/app-chrome-tabs.test.ts }
  Invoke-Check 'frontend: topicbar-region.test.tsx' { & $envInfo.Node --import tsx src/__tests__/topicbar-region.test.tsx }
} finally {
  Pop-Location
}

Push-Location $repo
try {
  Invoke-Check 'go: appidentity shortcut repair' { & $envInfo.Go test ./internal/appidentity -run 'TestRepairOwnedShortcut' -count=1 }
} finally {
  Pop-Location
}

if ($Full) {
  Push-Location $repo
  try {
    Invoke-Check 'go vet ./...' { & $envInfo.Go vet ./... }
    Invoke-Check 'go build ./...' { & $envInfo.Go build ./... }
  } finally {
    Pop-Location
  }

  # Frontend full CI plan (same list as CI, with locale shim for Chinese Windows)
  $shimPath = Join-Path $PSScriptRoot 'locale-shim.mjs'
  $shimUri = ([uri]$shimPath).AbsoluteUri
  $previousNodeOptions = $env:NODE_OPTIONS
  $previousConcurrency = $env:REASONIX_TEST_CONCURRENCY
  Push-Location (Join-Path $repo 'desktop\frontend')
  try {
    Invoke-Check 'frontend: ci-test-plan self test' { & $envInfo.Node --test scripts/ci-test-plan.test.mjs }
    $env:NODE_OPTIONS = if ($previousNodeOptions) { "$previousNodeOptions --import $shimUri" } else { "--import $shimUri" }
    if (-not $previousConcurrency) { $env:REASONIX_TEST_CONCURRENCY = '2' }
    Invoke-Check 'frontend: full CI test plan' { & $envInfo.Node scripts/run-ci-tests.mjs }
  } finally {
    $env:NODE_OPTIONS = $previousNodeOptions
    $env:REASONIX_TEST_CONCURRENCY = $previousConcurrency
    Pop-Location
  }

  Push-Location (Join-Path $repo 'desktop')
  try {
    Invoke-Check 'electron: typecheck' { & $envInfo.Pnpm --dir electron typecheck }
    Invoke-Check 'electron: build' { & $envInfo.Pnpm --dir electron build }
    Invoke-Check 'desktop: go vet ./...' { & $envInfo.Go vet ./... }
    Invoke-Check 'desktop: go build ./...' { & $envInfo.Go build ./... }
    Invoke-Check 'packaging: lib/verify/signing-files' { & $envInfo.Node --test packaging/lib.test.mjs packaging/verify.test.mjs packaging/signing-files.test.mjs } -AllowFailure
  } finally {
    Pop-Location
  }
}

Write-Host ''
if ($failures.Count -eq 0) {
  Write-Host 'Tests finished: all requested checks passed.' -ForegroundColor Green
  if ($Full) {
    Write-Info 'Note: full root/desktop Go suites and Electron renderer tests include Linux/macOS-only'
    Write-Info 'assertions (POSIX paths, symlink/registry privileges); see docs\PERSONAL_BUILD.md.'
  }
  exit 0
}
Write-Host ('Tests finished with failures: ' + ($failures -join '; ')) -ForegroundColor Red
exit 1
