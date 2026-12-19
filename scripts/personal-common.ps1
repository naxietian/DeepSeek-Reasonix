# Shared helpers for the personal Reasonix build/test scripts.
# The scripts target PowerShell 7+ but stay ASCII-only so Windows PowerShell 5.1
# can still parse them.
Set-StrictMode -Version Latest

function Write-Step {
  param([Parameter(Mandatory)][string]$Message)
  Write-Host "==> $Message" -ForegroundColor Cyan
}

function Write-Info {
  param([string]$Message)
  Write-Host "    $Message"
}

function Fail {
  param([Parameter(Mandatory)][string]$Message)
  Write-Host "ERROR: $Message" -ForegroundColor Red
  exit 1
}

function Resolve-PersonalExe {
  param(
    [Parameter(Mandatory)][string]$Name,
    [string[]]$Candidates = @()
  )
  foreach ($candidate in $Candidates) {
    if (-not $candidate) { continue }
    if (Test-Path -LiteralPath $candidate -PathType Leaf) {
      return (Resolve-Path -LiteralPath $candidate).Path
    }
  }
  $cmd = Get-Command $Name -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($cmd) { return $cmd.Source }
  return $null
}

function ConvertTo-BashPath {
  param([Parameter(Mandatory)][string]$WindowsPath)
  $p = $WindowsPath -replace '\\', '/'
  if ($p -match '^([A-Za-z]):/(.*)$') {
    return '/' + $Matches[1].ToLower() + '/' + $Matches[2]
  }
  return $p
}

function Get-PersonalRepoRoot {
  param([Parameter(Mandatory)][string]$ScriptRoot)
  return (Resolve-Path (Join-Path $ScriptRoot '..')).Path
}

function Initialize-PersonalEnvironment {
  param(
    [Parameter(Mandatory)][string]$RepoRoot,
    [Parameter(Mandatory)][string]$ToolsRoot
  )

  $cacheRoot = Join-Path $ToolsRoot 'cache'
  $tempRoot = Join-Path $ToolsRoot 'temp'
  $logRoot = Join-Path $ToolsRoot 'logs'
  $stateRoot = Join-Path $ToolsRoot 'state'
  foreach ($d in @($ToolsRoot, $cacheRoot, $tempRoot, $logRoot, $stateRoot)) {
    New-Item -ItemType Directory -Path $d -Force | Out-Null
  }

  $gitCandidates = @()
  if ($env:REASONIX_GIT) { $gitCandidates += $env:REASONIX_GIT }
  $gitCandidates += @(
    'D:\develop\Git\cmd\git.exe',
    (Join-Path $env:ProgramFiles 'Git\cmd\git.exe')
  )
  $goCandidates = @()
  if ($env:REASONIX_GO) { $goCandidates += $env:REASONIX_GO }
  $goCandidates += @('D:\develop\go\bin\go.exe')
  $nodeCandidates = @()
  if ($env:REASONIX_NODE) { $nodeCandidates += $env:REASONIX_NODE }
  $nodeCandidates += @(
    'C:\nvm4w\nodejs\node.exe',
    (Join-Path $env:ProgramFiles 'nodejs\node.exe')
  )
  $pnpmCandidates = @()
  if ($env:REASONIX_PNPM) { $pnpmCandidates += $env:REASONIX_PNPM }
  $pnpmCandidates += @(
    'D:\develop\pnpm\pnpm.exe',
    (Join-Path $env:APPDATA 'npm\pnpm.cmd')
  )

  $git = Resolve-PersonalExe -Name 'git' -Candidates $gitCandidates
  $go = Resolve-PersonalExe -Name 'go' -Candidates $goCandidates
  $node = Resolve-PersonalExe -Name 'node' -Candidates $nodeCandidates
  $pnpm = Resolve-PersonalExe -Name 'pnpm' -Candidates $pnpmCandidates

  $bash = $null
  $bashCandidates = @()
  if ($env:REASONIX_GIT_BASH) { $bashCandidates += $env:REASONIX_GIT_BASH }
  $bashCandidates += @(
    'D:\develop\Git\bin\bash.exe',
    'C:\Program Files\Git\bin\bash.exe',
    'C:\Program Files\Git\usr\bin\bash.exe'
  )
  foreach ($c in $bashCandidates) {
    if ($c -and (Test-Path -LiteralPath $c -PathType Leaf)) {
      $bash = (Resolve-Path -LiteralPath $c).Path
      break
    }
  }

  $nsis = $null
  $nsisCandidates = @()
  if ($env:REASONIX_NSIS_BIN) {
    if (Test-Path -LiteralPath $env:REASONIX_NSIS_BIN -PathType Container) {
      $nsisCandidates += (Join-Path $env:REASONIX_NSIS_BIN 'makensis.exe')
    } else {
      $nsisCandidates += $env:REASONIX_NSIS_BIN
    }
  }
  $nsisCandidates += @(
    (Join-Path $ToolsRoot 'tools\nsis-msys\clang64\bin\makensis.exe'),
    'D:\develop\DeepSeek-Reasonix-main-v2\build-work\tools\nsis-msys\clang64\bin\makensis.exe',
    'C:\Program Files (x86)\NSIS\makensis.exe',
    'C:\Program Files\NSIS\makensis.exe'
  )
  foreach ($c in $nsisCandidates) {
    if ($c -and (Test-Path -LiteralPath $c -PathType Leaf)) {
      $nsis = (Resolve-Path -LiteralPath $c).Path
      break
    }
  }
  if (-not $nsis) {
    $cmd = Get-Command 'makensis' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd) { $nsis = $cmd.Source }
  }

  $toolChecks = @(
    @('git', $git),
    @('go', $go),
    @('node', $node),
    @('pnpm', $pnpm),
    @('Git Bash', $bash),
    @('makensis (NSIS)', $nsis)
  )
  foreach ($pair in $toolChecks) {
    if (-not $pair[1]) {
      Fail ("required tool not found: {0}. Install it, or set REASONIX_GIT / REASONIX_GO / REASONIX_NODE / REASONIX_PNPM / REASONIX_GIT_BASH / REASONIX_NSIS_BIN." -f $pair[0])
    }
  }

  $prepend = @()
  foreach ($exe in @($go, $pnpm, $node, $git, $nsis)) {
    $dir = Split-Path -Parent $exe
    if ($dir -and ($prepend -notcontains $dir)) { $prepend += $dir }
  }
  $env:PATH = (($prepend + @($env:PATH)) -join ';')

  $env:GOTOOLCHAIN = if ($env:REASONIX_GO_TOOLCHAIN) { $env:REASONIX_GO_TOOLCHAIN } else { 'go1.26.10' }
  if (-not $env:GOPROXY) { $env:GOPROXY = 'https://goproxy.cn,direct' }
  $env:GOPATH = Join-Path $cacheRoot 'go'
  $env:GOMODCACHE = Join-Path $env:GOPATH 'pkg\mod'
  $env:GOCACHE = Join-Path $cacheRoot 'go-build'
  $env:GOENV = 'off'

  if (-not $env:ELECTRON_MIRROR) { $env:ELECTRON_MIRROR = 'https://npmmirror.com/mirrors/electron/' }
  if (-not $env:ELECTRON_CUSTOM_DIR) { $env:ELECTRON_CUSTOM_DIR = '{{ version }}' }
  $env:ELECTRON_CACHE = Join-Path $cacheRoot 'electron'

  if (-not $env:npm_config_registry) { $env:npm_config_registry = 'https://registry.npmmirror.com' }
  $env:npm_config_cache = Join-Path $cacheRoot 'npm-cache'
  $env:npm_config_store_dir = Join-Path $cacheRoot 'pnpm-store'
  $env:PNPM_HOME = Join-Path $ToolsRoot 'pnpm-home'
  $env:XDG_CACHE_HOME = Join-Path $cacheRoot 'xdg-cache'
  $env:XDG_DATA_HOME = Join-Path $cacheRoot 'xdg-data'
  $env:XDG_STATE_HOME = Join-Path $cacheRoot 'xdg-state'

  $env:TEMP = $tempRoot
  $env:TMP = $tempRoot
  $env:TMPDIR = $tempRoot

  return [pscustomobject]@{
    RepoRoot = $RepoRoot
    ToolsRoot = $ToolsRoot
    CacheRoot = $cacheRoot
    TempRoot = $tempRoot
    LogRoot = $logRoot
    StateRoot = $stateRoot
    Git = $git
    Go = $go
    Node = $node
    Pnpm = $pnpm
    Bash = $bash
    Nsis = $nsis
    BashRepo = (ConvertTo-BashPath $RepoRoot)
    BashBash = (ConvertTo-BashPath $bash)
    BashGoDir = (ConvertTo-BashPath (Split-Path -Parent $go))
    BashPnpmDir = (ConvertTo-BashPath (Split-Path -Parent $pnpm))
    BashNodeDir = (ConvertTo-BashPath (Split-Path -Parent $node))
    BashGitCmdDir = (ConvertTo-BashPath (Split-Path -Parent $git))
    BashNsisDir = (ConvertTo-BashPath (Split-Path -Parent $nsis))
  }
}

function Invoke-PersonalBash {
  param(
    [Parameter(Mandatory)][string]$BashPath,
    [Parameter(Mandatory)][string]$Command
  )
  # Run a script file instead of -c so quoting/escaping stays predictable.
  $tempDir = if ($env:TEMP) { $env:TEMP } else { [System.IO.Path]::GetTempPath() }
  $tmp = Join-Path $tempDir ("reasonix-personal-" + [guid]::NewGuid().ToString('N') + ".sh")
  [System.IO.File]::WriteAllText($tmp, $Command + "`n", [System.Text.UTF8Encoding]::new($false))
  $bashTmp = ConvertTo-BashPath $tmp
  try {
    & $BashPath --noprofile --norc $bashTmp
    return $LASTEXITCODE
  } finally {
    Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
  }
}
