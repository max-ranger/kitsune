# Sets up a Windows machine from this kitsune checkout: the winget packages, the VS Code
# settings and extensions, the PowerShell profile, Basic Memory, the kitsune plugin from the
# checkout, the global Claude config, the git defaults and the brain project. Every step
# checks first and changes only what differs. The same steps as install.sh.
#
#   pwsh -File bootstrap\install.ps1               run every step
#   pwsh -File bootstrap\install.ps1 -DryRun       print what each step would do, change nothing
#   pwsh -File bootstrap\install.ps1 -Only brain   run one step
#
# Steps: winget vscode profile bm marketplace claude-config settings git brain
# Not run on the Mac this was written on. The first run on Windows is its test.
param(
  [switch]$DryRun,
  [ValidateSet('winget', 'vscode', 'profile', 'bm', 'marketplace', 'claude-config', 'settings', 'git', 'brain')]
  [string]$Only = ''
)
$ErrorActionPreference = 'Stop'
$Here = $PSScriptRoot
$Kitsune = (Resolve-Path (Join-Path $Here '..')).Path
$ClaudeHome = Join-Path $env:USERPROFILE '.claude'
$BmConfigDir = if ($env:BASIC_MEMORY_CONFIG_DIR) { $env:BASIC_MEMORY_CONFIG_DIR } else { Join-Path $env:USERPROFILE '.basic-memory' }
$script:Failed = $false

function Say($Step, $Text) { Write-Output "== ${Step}: $Text" }
# Act <step> <what it does> <scriptblock>: runs the block, or prints it in a dry run.
function Act($Step, $What, [scriptblock]$Do) {
  if ($DryRun) { Say $Step "would $What"; return }
  try { & $Do | Out-Null; Say $Step $What } catch { Say $Step "FAILED to ${What}: $_"; $script:Failed = $true }
}
function Has($Name) { [bool](Get-Command $Name -ErrorAction SilentlyContinue) }
function Find-Bm {
  $local = Join-Path $env:USERPROFILE '.local\bin\bm.exe'
  if (Test-Path $local) { return $local }
  $cmd = Get-Command bm -ErrorAction SilentlyContinue
  if ($cmd) { return $cmd.Source }
  return $null
}
function Same($A, $B) {
  (Test-Path $B) -and ((Get-FileHash $A).Hash -eq (Get-FileHash $B).Hash)
}

function Step-Winget {
  if (-not (Has winget)) { Say winget 'winget is missing (install App Installer from the Store)'; $script:Failed = $true; return }
  $file = Join-Path $Here 'winget\packages.json'
  Act winget 'import winget\packages.json (installed packages are skipped)' {
    winget import --import-file $file --accept-package-agreements --accept-source-agreements --ignore-unavailable
  }
}

function Step-Vscode {
  $user = Join-Path $env:APPDATA 'Code\User'
  $n = 0
  foreach ($f in 'settings.json', 'keybindings.json') {
    $src = Join-Path $Here "vscode\$f"; $dst = Join-Path $user $f
    if (Same $src $dst) { continue }
    Act vscode "copy $f" { New-Item -ItemType Directory -Force $user | Out-Null; Copy-Item $src $dst -Force }
    $n++
  }
  if (Has code) {
    $have = @(code --list-extensions)
    Select-String -Path (Join-Path $Here 'Brewfile') -Pattern '^vscode "(.+)"' | ForEach-Object {
      $ext = $_.Matches[0].Groups[1].Value
      if ($have -notcontains $ext) { Act vscode "install the extension $ext" { code --install-extension $ext }; $n++ }
    }
  } else { Say vscode 'code is not on PATH yet, open a new shell and run -Only vscode' }
  if ($n -eq 0) { Say vscode 'nothing to do' }
}

function Step-Profile {
  $docs = [Environment]::GetFolderPath('MyDocuments')
  $src = Join-Path $Here 'powershell\Microsoft.PowerShell_profile.ps1'
  $n = 0
  foreach ($d in 'WindowsPowerShell', 'PowerShell') {
    $dst = Join-Path $docs "$d\Microsoft.PowerShell_profile.ps1"
    if (Same $src $dst) { continue }
    Act profile "copy the profile to $d" { New-Item -ItemType Directory -Force (Split-Path $dst) | Out-Null; Copy-Item $src $dst -Force }
    $n++
  }
  if ($n -eq 0) { Say profile 'nothing to do' }
}

function Step-Bm {
  if (Find-Bm) { Say bm 'nothing to do'; return }
  if (-not (Has uv)) { Say bm 'uv is missing, run the winget step and open a new shell'; $script:Failed = $true; return }
  Act bm 'install Basic Memory' { uv tool install basic-memory }
}

function Step-Marketplace {
  if (-not (Has claude)) { Say marketplace 'claude is missing (irm https://claude.ai/install.ps1 | iex)'; $script:Failed = $true; return }
  $did = $false
  $markets = claude plugin marketplace list --json | ConvertFrom-Json
  if (-not ($markets | Where-Object { $_.name -eq 'ranger' })) {
    Act marketplace 'add this checkout as the ranger marketplace' { claude plugin marketplace add $Kitsune }; $did = $true
  }
  $plugins = claude plugin list --json | ConvertFrom-Json
  if (-not ($plugins | Where-Object { $_.id -eq 'kitsune@ranger' -and $_.scope -eq 'user' })) {
    Act marketplace 'install kitsune@ranger' { claude plugin install kitsune@ranger }; $did = $true
  }
  if (-not $did) { Say marketplace 'nothing to do' }
}

function Step-ClaudeConfig {
  $root = Join-Path $Kitsune 'claude'
  $files = @(Get-Item (Join-Path $root 'CLAUDE.md')) +
    @(Get-ChildItem -Recurse -File -Filter *.md (Join-Path $root 'rules'), (Join-Path $root 'docs'))
  $n = 0
  foreach ($f in $files) {
    $rel = $f.FullName.Substring($root.Length + 1)
    $dst = Join-Path $ClaudeHome $rel
    if (Same $f.FullName $dst) { continue }
    Act claude-config "copy $rel to ~\.claude" { New-Item -ItemType Directory -Force (Split-Path $dst) | Out-Null; Copy-Item $f.FullName $dst -Force }
    $n++
  }
  if ($n -eq 0) { Say claude-config 'nothing to do' }
}

# The same jq filter as install.sh: the repo's keys win, permissions.allow is the union, a live
# ranger marketplace entry is kept, and without one ranger points at this checkout.
function Step-Settings {
  if (-not (Has jq)) { Say settings 'jq is missing, run the winget step and open a new shell'; $script:Failed = $true; return }
  $live = Join-Path $ClaudeHome 'settings.json'
  $repo = Join-Path $Kitsune 'claude\settings.json'
  # Files, not arguments: Windows PowerShell 5.1 strips the quotes inside native arguments.
  $liveFile = $live
  if (-not (Test-Path $live)) { $liveFile = New-TemporaryFile; Set-Content $liveFile '{}' }
  $filterFile = New-TemporaryFile
  Set-Content $filterFile '($live[0]) as $l | ($repo[0]) as $r | ($l * $r) | .permissions.allow = ((($l.permissions.allow // []) + ($r.permissions.allow // [])) | unique) | .extraKnownMarketplaces.ranger = ($l.extraKnownMarketplaces.ranger // {source: {source: "directory", path: $k}})'
  $merged = (jq -n --slurpfile live $liveFile --slurpfile repo $repo --arg k $Kitsune -f $filterFile) -join "`n"
  Remove-Item $filterFile
  $liveJson = Get-Content -Raw $liveFile
  $before = ($liveJson | jq -S .) -join "`n"
  $after = ($merged | jq -S .) -join "`n"
  if ((Test-Path $live) -and $before -eq $after) { Say settings 'nothing to do'; return }
  Compare-Object ($before -split "`n") ($after -split "`n") | ForEach-Object { Write-Output "   $($_.SideIndicator) $($_.InputObject)" }
  Act settings 'merge claude\settings.json into ~\.claude\settings.json' {
    New-Item -ItemType Directory -Force $ClaudeHome | Out-Null; [IO.File]::WriteAllText($live, $merged + "`n")  # UTF-8 without a BOM
  }
}

function Step-Git {
  if (git config --global --get init.defaultBranch) { Say git 'nothing to do' }
  else { Act git 'set init.defaultBranch to main' { git config --global init.defaultBranch main } }
  if ((git config --global --get commit.gpgsign) -ne 'true') { Say git 'commit signing is not set up, see bootstrap\README.md' }
}

function Step-Brain {
  $bm = Find-Bm
  if (-not $bm) { if ($DryRun) { $bm = 'bm' } else { Say brain 'bm is missing, run the bm step first'; $script:Failed = $true; return } }
  $cfgFile = Join-Path $BmConfigDir 'config.json'
  $cfg = if (Test-Path $cfgFile) { Get-Content -Raw $cfgFile | ConvertFrom-Json } else { $null }
  $brain = Join-Path $Kitsune 'brain'
  $did = $false
  if (-not ($cfg -and $cfg.projects.brain)) {
    Act brain "register $brain as the brain project" { & $bm project add brain $brain --default --local }; $did = $true
  }
  if ($cfg -and $cfg.projects.main) {
    Act brain 'remove the default project main' { & $bm project remove main --local }; $did = $true
  }
  $default = Join-Path $env:USERPROFILE 'basic-memory'
  if ((Test-Path $default) -and -not (Get-ChildItem -Force $default)) {
    Act brain 'remove the empty ~\basic-memory' { Remove-Item $default }; $did = $true
  }
  if ($did) { Act brain 'reindex the brain' { & $bm reindex --project brain } } else { Say brain 'nothing to do' }
}

if ($DryRun) { Write-Output "Dry run: nothing is changed. Checkout: $Kitsune" }
$steps = [ordered]@{
  'winget' = { Step-Winget }; 'vscode' = { Step-Vscode }; 'profile' = { Step-Profile }; 'bm' = { Step-Bm }
  'marketplace' = { Step-Marketplace }; 'claude-config' = { Step-ClaudeConfig }; 'settings' = { Step-Settings }
  'git' = { Step-Git }; 'brain' = { Step-Brain }
}
foreach ($s in $steps.Keys) {
  if ($Only -and $s -ne $Only) { continue }
  & $steps[$s]
}
if ($script:Failed) { exit 1 }
