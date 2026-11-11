# PowerShell profile, the Windows counterpart of ~/.zshrc on the Mac.
# Tracked in kitsune (bootstrap/powershell/); install.ps1 copies it to BOTH profile locations
# so Windows PowerShell 5.1 and PowerShell 7 behave the same.
# Every hook is guarded: a missing tool degrades silently instead of breaking every new shell.

# ~\.local\bin: uv puts its tools there (bm), Claude Code's installer puts claude there.
# Neither adds the folder to PATH for this shell.
$localBin = Join-Path $env:USERPROFILE '.local\bin'
if ((Test-Path $localBin) -and (($env:Path -split ';') -notcontains $localBin)) {
  $env:Path = "$localBin;$env:Path"
}

# fnm: Node version manager; auto-switches versions on cd (.nvmrc / .node-version)
if (Get-Command fnm -ErrorAction SilentlyContinue) {
  fnm env --use-on-cd --shell powershell | Out-String | Invoke-Expression
}

# starship: cross-shell prompt, config in ~\.config\starship.toml (copied by install.ps1).
# Keep last so it owns the prompt function.
if (Get-Command starship -ErrorAction SilentlyContinue) {
  starship init powershell | Out-String | Invoke-Expression
}
