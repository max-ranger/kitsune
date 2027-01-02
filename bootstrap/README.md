# Bootstrap

Sets up a machine from this checkout: packages, the global Claude config, the kitsune plugin, Basic Memory and the brain. One clone of kitsune plus a copy of the `brain/` folder makes a machine complete.

Every step checks first and changes only what differs. A second run prints `nothing to do` for each step. Copy, never symlink: the repo is the record, and a live change is copied back here by hand.

## macOS

```bash
# 1. Homebrew. Its installer also brings the Xcode command line tools, so git is there after it.
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
eval "$(/opt/homebrew/bin/brew shellenv)"
echo 'eval "$(/opt/homebrew/bin/brew shellenv)"' >> ~/.zprofile

# 2. Claude Code
curl -fsSL https://claude.ai/install.sh | bash

# 3. Kitsune, then the brain folder from the old machine or a backup, if there is one
git clone git@github.com:max-ranger/kitsune.git ~/Code/kitsune
cp -R /path/to/old/brain/. ~/Code/kitsune/brain/

# 4. Everything else
bash ~/Code/kitsune/bootstrap/install.sh --dry-run    # read what it would do
bash ~/Code/kitsune/bootstrap/install.sh
```

The steps of `install.sh`, each one runnable alone with `--only <step>`:

| Step | Does |
|---|---|
| `brew` | `brew bundle` from [`Brewfile`](Brewfile) when `brew bundle check` finds something missing |
| `uv` | installs `uv` through Homebrew when it is missing |
| `bm` | `uv tool install basic-memory` when `bm` is missing |
| `marketplace` | adds this checkout as the `ranger` marketplace and installs `kitsune@ranger` |
| `claude-config` | copies `claude/CLAUDE.md`, `claude/rules/` and `claude/docs/` into `~/.claude`, file by file, only where they differ, then prints how many words the live copies load in every session |
| `settings` | merges `claude/settings.json` into `~/.claude/settings.json`: the repo's keys win, the allow lists are joined, and the live `ranger` marketplace entry stays. It prints the diff first |
| `git` | sets `init.defaultBranch` to `main` and says when commit signing is not set up |
| `git-hooks` | copies the plugin's `claude/plugins/kitsune/git-hooks/` to `~/.claude/git-hooks`, executable, where a file differs or is a symlink (the link is replaced, its target left as it was), removes and names each file in `~/.claude/git-hooks` that the plugin's folder does not have (the folder is kitsune's own, so a file put there by hand goes too), and sets the global `core.hooksPath` to `~/.claude/git-hooks`. A `core.hooksPath` that points somewhere else is left alone, the step says kitsune's hooks do not run, and the script exits non-zero. When `~/.claude/git-hooks` itself is a symlink the step names it, changes nothing and exits non-zero. When a hook file cannot be copied, the step names it, leaves the global `core.hooksPath` as it was and exits non-zero. Run it from the main checkout after a merge, never from a build worktree: it installs the hooks of the checkout it runs from. To turn the hooks off: `git config --global --unset core.hooksPath` |
| `brain` | registers `brain/` as the Basic Memory project `brain`, removes the default project `main` and its empty `~/basic-memory` folder, reindexes |

Then the manual steps below: git identity and signing, the .NET SDK.

The bootstrap carries no editor config: the editor is Claude Code.

## Windows

Not run on this machine. The first run on Windows is its test.

```powershell
# 1. Git, which Claude Code needs too. Open a new shell after it, so git is on PATH.
winget install Git.Git
# 2. Claude Code. Open a new shell after it as well.
irm https://claude.ai/install.ps1 | iex
# 3. Kitsune, then the brain folder from the old machine or a backup, if there is one
git clone https://github.com/max-ranger/kitsune.git C:\Code\kitsune
Copy-Item -Recurse -Force \path\to\old\brain\* C:\Code\kitsune\brain\
# 4. Everything else. Windows PowerShell 5.1 is enough, pwsh works too.
powershell -ExecutionPolicy Bypass -File C:\Code\kitsune\bootstrap\install.ps1 -DryRun    # read what it would do
powershell -ExecutionPolicy Bypass -File C:\Code\kitsune\bootstrap\install.ps1
```

[`install.ps1`](install.ps1) has the steps of `install.sh` with `-DryRun` and `-Only <step>`, two of them different:

| Step | Does on Windows |
|---|---|
| `winget` | in place of `brew`: checks every identifier in [`winget/packages.json`](winget/packages.json) with `winget list` and installs the missing ones, one `winget install` each, so a wrong identifier fails alone |
| `profile` | in place of `uv`, which comes from winget: copies [`powershell/Microsoft.PowerShell_profile.ps1`](powershell/Microsoft.PowerShell_profile.ps1) to both profile folders (Windows PowerShell and PowerShell 7) and [`starship.toml`](starship.toml) to `~\.config\starship.toml` |

The other seven do what their macOS twins do. `jq` (for `settings`) and `uv` (for `bm`) come from winget, `claude` and `bm` land in `~\.local\bin`: the script looks in those folders when a tool is not on `PATH` yet, so one run gets through every step. The `git` step adds the `gpg.ssh.program` hint from the manual steps to its signing note. `winget/packages.json` also holds what only Windows needs: PowerShell 7 and Synergy.

What winget does not have:

| Brewfile entry | On Windows |
|---|---|
| `postgres-app` | `PostgreSQL.PostgreSQL.18` |
| `orbstack` | `Docker.DockerDesktop` |
| `supabase` | per project: `pnpm add -D supabase` |
| `sops` | `sops-v*.exe` from the [releases page](https://github.com/getsops/sops/releases) onto `PATH` |
| `font-hack-nerd-font` | download from [nerdfonts.com](https://www.nerdfonts.com/font-downloads) and install |
| `flutter` | the [flutter.dev](https://docs.flutter.dev/get-started/install/windows) installer |
| `npm "@playwright/cli"` | `npm i -g @playwright/cli` after Node through fnm |
| `appcleaner`, `dockdoor`, `boring-notch` | none, skipped |

What macOS ships and Windows does not: `python3` (the brain hooks read Basic Memory's index through it) comes from `Python.Python.3.13` in `winget/packages.json`. That install provides `python.exe` only, and Windows answers `python3` with the Store stub, so the `profile` step also writes a shim `~\.local\bin\python3` for Git Bash, where the hooks run. Without it the hooks fall back to the slower `bm` search.

Basic Memory is a Python tool, and on Windows Python reads a pipe with the console code page unless told otherwise: a note piped into `bm tool write` would land with every umlaut mangled. The hooks and the MCP shim set `PYTHONUTF8=1` themselves. For your own `bm` calls in a terminal, set it for the user once: `[Environment]::SetEnvironmentVariable('PYTHONUTF8', '1', 'User')`, then open a new shell.

When the Brewfile gains or loses a package, change `winget/packages.json` and this table with it.

## Manual steps

**Git identity and signing.** One SSH key, `~/.ssh/ssh-key`, authenticates pushes and signs commits.

```bash
git config --global user.name  "Maximilian Ranger"
git config --global user.email "<a verified GitHub email>"
ssh-keygen -t ed25519 -C "<email>" -f ~/.ssh/ssh-key && ssh-add ~/.ssh/ssh-key
git config --global gpg.format ssh
git config --global user.signingkey ~/.ssh/ssh-key
git config --global commit.gpgsign true
mkdir -p ~/.config/git
echo "$(git config user.email) $(cat ~/.ssh/ssh-key.pub)" >> ~/.config/git/allowed_signers
git config --global gpg.ssh.allowedSignersFile ~/.config/git/allowed_signers
```

Add `~/.ssh/ssh-key.pub` on GitHub twice: once as an authentication key and once as a signing key. On Windows, if signing fails, set `gpg.ssh.program` to `C:/Windows/System32/OpenSSH/ssh-keygen.exe`.

**.NET SDK.** [`scripts/install-dotnet.sh`](scripts/install-dotnet.sh) installs the latest LTS SDK into `~/.dotnet` with Microsoft's `dotnet-install.sh`, puts `~/.dotnet` first on `PATH` and does nothing when that SDK is already there. `bash bootstrap/scripts/install-dotnet.sh STS` or `8.0` installs another line next to the first. It ends by putting the host under a new file: when a `dotnet` process ran during the install, macOS kills every later start of the host that was written over. Stop builds first, a process that runs during the install is not protected. A pkg or Homebrew dotnet elsewhere is left alone and loses to `~/.dotnet` on `PATH`. Not through Homebrew: its cask is community-maintained and holds one SDK line at a time. On Windows: `winget install Microsoft.DotNet.SDK.10`.

**Prompt.** starship runs from `~/.zshrc` with `eval "$(starship init zsh)"` and from the PowerShell profile. Its config is [`starship.toml`](starship.toml), the `nerd-font-symbols` preset as generated, which needs the Hack Nerd Font from the Brewfile: `cp ~/Code/kitsune/bootstrap/starship.toml ~/.config/starship.toml` on the Mac. On Windows the `profile` step of `install.ps1` copies it to `~\.config\starship.toml`. A live change is copied back here by hand.

**A new repo's `.gitignore`.** [`git/gitignore`](git/gitignore) is the template for every project: `cp ~/Code/kitsune/bootstrap/git/gitignore ./.gitignore`. It is not a global ignore file, because its `packages/` and `build/` rules would hide new files in a monorepo.

**Synergy** shares keyboard and mouse between the Mac and the Windows PC. On the Mac it comes from the [download page](https://symless.com/synergy/download), on Windows from winget.

## Files

| File | Where it goes |
|---|---|
| `Brewfile` | `brew bundle` (CLIs, apps, the Terminal font). Keeps only tools in use, and no .NET SDK (see the manual steps) |
| `winget/packages.json` | one `winget install` per missing identifier, by `install.ps1` |
| `powershell/Microsoft.PowerShell_profile.ps1` | both PowerShell profile folders, by `install.ps1` |
| `starship.toml` | `~/.config/starship.toml`, copied by hand on the Mac, by `install.ps1` on Windows |
| `git/gitignore` | each new repo's `.gitignore` |
| `scripts/install-dotnet.sh` | run once per SDK line, on each Mac |

Workspace layout: one folder, `~/Code` (`C:\Code` on Windows), flat by project, with `ranger-ecosystem/` the only group.
