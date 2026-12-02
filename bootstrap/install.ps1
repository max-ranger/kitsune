# Sets up a Windows machine from this kitsune checkout: the winget packages, the PowerShell
# profile and the starship config, Basic Memory, the kitsune plugin from the checkout, the global
# Claude config, the git defaults, the kitsune git hooks and the brain project. Every step checks first and changes only
# what differs, so a second run prints "nothing to do" for each step. The same steps as
# install.sh, with winget in place of brew and profile in place of uv (uv comes from winget).
#
#   powershell -ExecutionPolicy Bypass -File bootstrap\install.ps1               run every step
#   powershell -ExecutionPolicy Bypass -File bootstrap\install.ps1 -DryRun       print what each step would do, change nothing
#   powershell -ExecutionPolicy Bypass -File bootstrap\install.ps1 -Only brain   run one step
#
# Steps: winget profile bm marketplace claude-config settings git git-hooks brain
# Runs on Windows PowerShell 5.1 and on PowerShell 7 (pwsh). The checkout is this script's own
# parent folder, never a fixed path. Not run on the Mac this was written on: the first run on
# Windows is its test.
param(
  [switch]$DryRun,
  [ValidateSet('winget', 'profile', 'bm', 'marketplace', 'claude-config', 'settings', 'git', 'git-hooks', 'brain')]
  [string]$Only = ''
)
$ErrorActionPreference = 'Stop'
$Here = $PSScriptRoot
$Kitsune = (Resolve-Path (Join-Path $Here '..')).Path
$ClaudeHome = Join-Path $env:USERPROFILE '.claude'
$BmConfigDir = if ($env:BASIC_MEMORY_CONFIG_DIR) { $env:BASIC_MEMORY_CONFIG_DIR } else { Join-Path $env:USERPROFILE '.basic-memory' }
# Where tools land before a new shell sees them on PATH: uv's tools and Claude Code's installer
# use ~\.local\bin, winget links its portable packages (jq, uv) here.
$LocalBin = Join-Path $env:USERPROFILE '.local\bin'
$WingetLinks = Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Links'
$script:Failed = $false
$script:Ok = $true

function Say($Step, $Text) { Write-Output "== ${Step}: $Text" }
# Act <step> <what it does> <scriptblock> [-Quiet]: runs the block, or prints it in a dry run.
# A thrown error or a native command's nonzero exit code is a failure, reported with its reason.
# -Quiet drops the block's own output. $script:Ok tells the caller how it went.
function Act($Step, $What, [scriptblock]$Do, [switch]$Quiet) {
  $script:Ok = $true
  if ($DryRun) { Say $Step "would $What"; return }
  $global:LASTEXITCODE = 0
  try {
    if ($Quiet) { & $Do | Out-Null } else { & $Do }
    if ($LASTEXITCODE -ne 0) { throw "exit code $LASTEXITCODE" }
    Say $Step $What
  } catch {
    Say $Step "FAILED to ${What}: $_"
    $script:Failed = $true
    $script:Ok = $false
  }
}
# Find-Tool <name>: the tool's path from PATH, ~\.local\bin or winget's Links folder, else $null.
function Find-Tool($Name) {
  $cmd = Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($cmd) { return $cmd.Source }
  foreach ($dir in $LocalBin, $WingetLinks) {
    $exe = Join-Path $dir "$Name.exe"
    if (Test-Path $exe) { return $exe }
  }
  return $null
}
function Find-Bm {
  $local = Join-Path $LocalBin 'bm.exe'
  if (Test-Path $local) { return $local }
  return (Find-Tool bm)
}
function Same($A, $B) {
  (Test-Path $B) -and ((Get-FileHash $A).Hash -eq (Get-FileHash $B).Hash)
}
# Test-Link <path>: the path is a symlink or another reparse point, a dangling one too.
function Test-Link($Path) {
  $i = Get-Item -Force -LiteralPath $Path -ErrorAction SilentlyContinue
  [bool]($i -and ($i.Attributes -band [IO.FileAttributes]::ReparsePoint))
}
# Copy-Into <file> <target>: copies one file, making the target's folder first.
function Copy-Into($Src, $Dst) {
  New-Item -ItemType Directory -Force (Split-Path $Dst) | Out-Null
  Copy-Item $Src $Dst -Force
}
# Get-ClaudeJson <claude> <args...>: the parsed output of claude <args> --json, nothing when the
# command fails or prints no JSON.
function Get-ClaudeJson($Claude) {
  $rest = $args
  try {
    $out = & $Claude @rest --json
    if ($LASTEXITCODE -eq 0 -and $out) { return (($out -join "`n") | ConvertFrom-Json) }
  } catch { }
}

# One winget list per identifier: winget import would skip installed packages too, but says
# nothing useful first, and a wrong identifier would fail the whole import.
function Step-Winget {
  if (-not (Find-Tool winget)) { Say winget 'winget is missing (install App Installer from the Microsoft Store)'; $script:Failed = $true; return }
  $file = Join-Path $Here 'winget\packages.json'
  $manifest = Get-Content -Raw $file | ConvertFrom-Json
  $missing = @()
  foreach ($source in $manifest.Sources) {
    foreach ($package in $source.Packages) {
      $id = $package.PackageIdentifier
      winget list --id $id --exact --accept-source-agreements | Out-Null
      if ($LASTEXITCODE -ne 0) { $missing += $id }
    }
  }
  if ($missing.Count -eq 0) { Say winget 'nothing to do'; return }
  foreach ($id in $missing) {
    Act winget "install $id" { winget install --id $id --exact --accept-package-agreements --accept-source-agreements }
  }
}

# The profile goes to both profile folders, so Windows PowerShell 5.1 and PowerShell 7 behave
# the same. starship reads ~\.config\starship.toml on Windows as on the Mac.
function Step-Profile {
  $docs = [Environment]::GetFolderPath('MyDocuments')
  $src = Join-Path $Here 'powershell\Microsoft.PowerShell_profile.ps1'
  $n = 0
  foreach ($d in 'WindowsPowerShell', 'PowerShell') {
    $dst = Join-Path (Join-Path $docs $d) 'Microsoft.PowerShell_profile.ps1'
    if (Same $src $dst) { continue }
    Act profile "copy the profile to Documents\$d" { Copy-Into $src $dst }
    $n++
  }
  $toml = Join-Path $Here 'starship.toml'
  $tomlDst = Join-Path (Join-Path $env:USERPROFILE '.config') 'starship.toml'
  if (-not (Same $toml $tomlDst)) {
    Act profile 'copy starship.toml to ~\.config\starship.toml' { Copy-Into $toml $tomlDst }
    $n++
  }
  # python3 for Git Bash, where the brain hooks run: the python.org install (winget) provides
  # python.exe only, and Windows answers python3 with the Store stub. A shim in ~\.local\bin
  # (first on Git Bash's PATH) points python3 at the newest python.org install.
  $py = Get-ChildItem (Join-Path $env:LOCALAPPDATA 'Programs\Python') -Directory -Filter 'Python3*' -ErrorAction SilentlyContinue |
    Sort-Object Name -Descending | ForEach-Object { Join-Path $_.FullName 'python.exe' } | Where-Object { Test-Path $_ } | Select-Object -First 1
  if ($py) {
    $shim = "#!/bin/sh`nexec `"$($py -replace '\\', '/')`" `"`$@`"`n"
    $shimDst = Join-Path $LocalBin 'python3'
    if (-not ((Test-Path $shimDst) -and ([IO.File]::ReadAllText($shimDst) -eq $shim))) {
      Act profile 'write the python3 shim to ~\.local\bin\python3' {
        New-Item -ItemType Directory -Force $LocalBin | Out-Null
        [IO.File]::WriteAllText($shimDst, $shim, (New-Object Text.UTF8Encoding $false))
      }
      $n++
    }
  } else { Say profile 'no python.org install found, no python3 shim (run the winget step: Python.Python.3.13)' }
  if ($n -eq 0) { Say profile 'nothing to do' }
}

function Step-Bm {
  if (Find-Bm) { Say bm 'nothing to do'; return }
  $uv = Find-Tool uv
  if (-not $uv) {
    if ($DryRun) { $uv = 'uv' } else { Say bm 'uv is missing: run the winget step (astral-sh.uv), then open a new shell'; $script:Failed = $true; return }
  }
  Act bm 'install Basic Memory' { & $uv tool install basic-memory }
}

function Step-Marketplace {
  $claude = Find-Tool claude
  if (-not $claude) { Say marketplace 'claude is missing (irm https://claude.ai/install.ps1 | iex)'; $script:Failed = $true; return }
  $did = $false
  $markets = Get-ClaudeJson $claude plugin marketplace list
  if (-not ($markets | Where-Object { $_.name -eq 'ranger' })) {
    Act marketplace 'add this checkout as the ranger marketplace' { & $claude plugin marketplace add $Kitsune }; $did = $true
  }
  $plugins = Get-ClaudeJson $claude plugin list
  if (-not ($plugins | Where-Object { $_.id -eq 'kitsune@ranger' -and $_.scope -eq 'user' })) {
    Act marketplace 'install kitsune@ranger' { & $claude plugin install kitsune@ranger }; $did = $true
  }
  if (-not $did) { Say marketplace 'nothing to do' }
}

function Step-ClaudeConfig {
  $root = Join-Path $Kitsune 'claude'
  $files = @(Get-Item (Join-Path $root 'CLAUDE.md')) +
    @(Get-ChildItem -Recurse -File -Filter *.md -Path (Join-Path $root 'rules'), (Join-Path $root 'docs') | Sort-Object FullName)
  $n = 0
  foreach ($f in $files) {
    $rel = $f.FullName.Substring($root.Length + 1)
    $dst = Join-Path $ClaudeHome $rel
    if (Same $f.FullName $dst) { continue }
    Act claude-config "copy $rel to ~\.claude" { Copy-Into $f.FullName $dst }
    $n++
  }
  if ($n -eq 0) { Say claude-config 'nothing to do' }
}

# The same jq filter as install.sh: the repo's keys win, permissions.allow is the union, a live
# ranger marketplace entry is kept, and without one ranger points at this checkout. jq reads and
# writes files only: Windows PowerShell 5.1 strips the quotes inside native arguments and pipes
# text to native commands as ASCII.
function Step-Settings {
  $jq = Find-Tool jq
  if (-not $jq) {
    if ($DryRun) { Say settings 'would need jq, which the winget step installs (jqlang.jq): skipped' }
    else { Say settings 'jq is missing: run the winget step (jqlang.jq), then open a new shell'; $script:Failed = $true }
    return
  }
  $live = Join-Path $ClaudeHome 'settings.json'
  $repo = Join-Path $Kitsune 'claude\settings.json'
  if (Test-Path $live) {
    & $jq -e . $live | Out-Null
    if ($LASTEXITCODE -ne 0) { Say settings "$live is not valid JSON, left alone"; $script:Failed = $true; return }
  }
  $tmp = Join-Path $env:TEMP ('kitsune-settings-' + [IO.Path]::GetRandomFileName())
  New-Item -ItemType Directory $tmp | Out-Null
  try {
    $liveFile = Join-Path $tmp 'live.json'
    if (Test-Path $live) { Copy-Item $live $liveFile } else { [IO.File]::WriteAllText($liveFile, '{}') }
    $filterFile = Join-Path $tmp 'merge.jq'
    [IO.File]::WriteAllText($filterFile, '($live[0]) as $l | ($repo[0]) as $r | ($l * $r) | .permissions.allow = ((($l.permissions.allow // []) + ($r.permissions.allow // [])) | unique) | .extraKnownMarketplaces.ranger = ($l.extraKnownMarketplaces.ranger // {source: {source: "directory", path: $k}})')
    $merged = @(& $jq -n --slurpfile live $liveFile --slurpfile repo $repo --arg k $Kitsune -f $filterFile)
    if ($LASTEXITCODE -ne 0) { Say settings 'FAILED to merge: jq reported an error'; $script:Failed = $true; return }
    $mergedFile = Join-Path $tmp 'merged.json'
    [IO.File]::WriteAllText($mergedFile, ($merged -join "`n") + "`n")  # UTF-8 without a BOM
    $before = @(& $jq -S . $liveFile)
    $after = @(& $jq -S . $mergedFile)
    if ((Test-Path $live) -and (($before -join "`n") -eq ($after -join "`n"))) { Say settings 'nothing to do'; return }
    Compare-Object $before $after | ForEach-Object {
      $sign = '-'; if ($_.SideIndicator -eq '=>') { $sign = '+' }
      Write-Output "   $sign $($_.InputObject)"
    }
    Act settings 'merge claude\settings.json into ~\.claude\settings.json' { Copy-Into $mergedFile $live }
  } finally {
    Remove-Item -Recurse -Force $tmp
  }
}

# The default branch for new repos. Identity and SSH signing need the machine's own key and stay
# manual (bootstrap\README.md).
function Step-Git {
  if (-not (Find-Tool git)) { Say git 'git is missing (winget install Git.Git), then open a new shell'; $script:Failed = $true; return }
  if (git config --global --get init.defaultBranch) { Say git 'nothing to do' }
  else { Act git 'set init.defaultBranch to main' { git config --global init.defaultBranch main } }
  if ((git config --global --get commit.gpgsign) -ne 'true') {
    Say git 'commit signing is not set up, see bootstrap\README.md (if signing fails on Windows, set gpg.ssh.program to C:/Windows/System32/OpenSSH/ssh-keygen.exe)'
  }
}

# The kitsune git hooks, the secret scan and the push check, for every repo on the machine: the
# plugin's git-hooks folder is copied to ~\.claude\git-hooks and the global core.hooksPath points
# there. The value is the literal ~/.claude/git-hooks, which git expands. A core.hooksPath that
# points somewhere else is left alone, and kitsune's hooks do not run. ~\.claude\git-hooks is
# kitsune's own folder: a file in it that the plugin's folder does not have is removed and named.
# Git Bash runs the hook
# files, so they keep their bytes: Copy-Item, never a text rewrite.
# Run it from the main checkout after a merge: it installs the hooks of the checkout it runs from.
function Step-GitHooks {
  if (-not (Find-Tool git)) { Say git-hooks 'git is missing (winget install Git.Git), then open a new shell'; $script:Failed = $true; return }
  $src = Join-Path $Kitsune 'claude\plugins\kitsune\git-hooks'
  $dst = Join-Path $ClaudeHome 'git-hooks'
  # A link would send the copy and the removal below into another folder.
  if (Test-Link $dst) {
    Say git-hooks "$dst is a symlink, left alone, so nothing was installed. Replace it with a plain folder and run this step again."
    $script:Failed = $true; return
  }
  $n = 0
  $failed = @()
  foreach ($f in Get-ChildItem -File $src | Sort-Object Name) {
    $target = Join-Path $dst $f.Name
    # A folder in the place of a hook file is never Same (Get-FileHash cannot read it) and fails
    # the copy below, as cp does in install.sh: Copy-Item would copy into it.
    $isDir = -not (Test-Link $target) -and (Test-Path -LiteralPath $target -PathType Container)
    if (-not $isDir -and -not (Test-Link $target) -and (Same $f.FullName $target)) { continue }
    # The target is removed first, so a symlink there is replaced and its target left as it was.
    Act git-hooks "copy $($f.Name) to ~\.claude\git-hooks" {
      if ($isDir) { throw "$target is a folder" }
      if (Test-Link $target) { Remove-Item -Force $target }
      Copy-Into $f.FullName $target
    }
    # A dry run throws nothing, so a folder there is counted as the failed copy the real run makes.
    if (-not $script:Ok -or ($DryRun -and $isDir)) { $failed += $f.Name }
    $n++
  }
  # The folder is kitsune's own: a hook file the plugin no longer has would keep running.
  if (Test-Path $dst) {
    foreach ($f in Get-ChildItem -File $dst | Sort-Object Name) {
      if (Test-Path (Join-Path $src $f.Name)) { continue }
      Act git-hooks "remove $($f.Name) from ~\.claude\git-hooks, the plugin does not have it" { Remove-Item -Force $f.FullName }
      $n++
    }
  }
  $cur = git config --global --get core.hooksPath
  # A folder with a hook file missing would fail every commit, so it is not put in effect.
  if ($failed.Count -gt 0) {
    if (-not $cur) {
      Say git-hooks "could not copy $($failed -join ' '), so the global core.hooksPath was not set. Fix the file in ~\.claude\git-hooks and run this step again."
    } elseif ($cur.TrimEnd('/', '\') -eq '~/.claude/git-hooks' -or ($cur -replace '/', '\').TrimEnd('\') -eq $dst.TrimEnd('\')) {
      Say git-hooks "could not copy $($failed -join ' '), so the global core.hooksPath was left as it was ($cur). Fix the file in ~\.claude\git-hooks and run this step again."
    } else {
      Say git-hooks "could not copy $($failed -join ' '), and the global core.hooksPath is $cur, left alone, so kitsune's git hooks do not run. Fix the file in ~\.claude\git-hooks, unset the value (git config --global --unset core.hooksPath) and run this step again."
    }
    $script:Failed = $true; return
  }
  if (-not $cur) {
    Act git-hooks 'set the global core.hooksPath to ~/.claude/git-hooks' { git config --global core.hooksPath '~/.claude/git-hooks' }
    $n++
  } elseif ($cur.TrimEnd('/', '\') -ne '~/.claude/git-hooks' -and ($cur -replace '/', '\').TrimEnd('\') -ne $dst.TrimEnd('\')) {
    Say git-hooks "the global core.hooksPath is $cur, left alone, so kitsune's git hooks do not run. Unset it (git config --global --unset core.hooksPath) and run this step again."
    $script:Failed = $true
    $n++
  }
  if ($n -eq 0) { Say git-hooks 'nothing to do' }
}

function Step-Brain {
  $bm = Find-Bm
  if (-not $bm) {
    if ($DryRun) { $bm = 'bm' } else { Say brain 'bm is missing, run the bm step first'; $script:Failed = $true; return }
  }
  $cfgFile = Join-Path $BmConfigDir 'config.json'
  $cfg = $null
  if (Test-Path $cfgFile) { try { $cfg = Get-Content -Raw $cfgFile | ConvertFrom-Json } catch { $cfg = $null } }
  $brain = Join-Path $Kitsune 'brain'
  $did = $false
  $path = $null
  if ($cfg -and $cfg.projects -and $cfg.projects.brain) { $path = $cfg.projects.brain.path }
  if (-not $path) {
    Act brain "register $brain as the brain project" { & $bm project add brain $brain --default --local } -Quiet
    if (-not $script:Ok) { return }
    $did = $true
  } elseif ([IO.Path]::GetFullPath($path).TrimEnd('\') -ne $brain.TrimEnd('\')) {
    Say brain "the brain project points at $path, not at ${brain}: fix it by hand"; $script:Failed = $true; return
  }
  if ($cfg -and $cfg.projects -and $cfg.projects.main) {
    Act brain 'remove the default project main' { & $bm project remove main --local } -Quiet; $did = $true
  }
  $default = Join-Path $env:USERPROFILE 'basic-memory'
  if ((Test-Path $default) -and -not (Get-ChildItem -Force $default)) {
    Act brain 'remove the empty ~\basic-memory' { Remove-Item $default }; $did = $true
  }
  if ($did) { Act brain 'reindex the brain' { & $bm reindex --project brain } -Quiet } else { Say brain 'nothing to do' }
}

if ($DryRun) { Write-Output "Dry run: nothing is changed. Checkout: $Kitsune" }
$steps = [ordered]@{
  'winget' = { Step-Winget }; 'profile' = { Step-Profile }; 'bm' = { Step-Bm }
  'marketplace' = { Step-Marketplace }; 'claude-config' = { Step-ClaudeConfig }; 'settings' = { Step-Settings }
  'git' = { Step-Git }; 'git-hooks' = { Step-GitHooks }; 'brain' = { Step-Brain }
}
# jq and claude print UTF-8. PowerShell decodes a native command's output with the console's code
# page unless told otherwise, which would garble non-ASCII text on its way into settings.json.
$prevEncoding = [Console]::OutputEncoding
try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding $false } catch { }
try {
  foreach ($s in $steps.Keys) {
    if ($Only -and $s -ne $Only) { continue }
    & $steps[$s]
  }
} finally {
  try { [Console]::OutputEncoding = $prevEncoding } catch { }
}
if ($script:Failed) { exit 1 }
