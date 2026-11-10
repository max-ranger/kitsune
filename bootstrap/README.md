# Bootstrap

Sets up a machine from this checkout: packages, the global Claude config, the kitsune plugin, Basic Memory and the brain. One clone of kitsune plus a copy of the `brain/` folder makes a machine complete.

Every step checks first and changes only what differs. A second run prints `nothing to do` for each step. Copy, never symlink: the repo is the record, and a live change is copied back here by hand (ADR [0006](../docs/decisions/0006-copy-based-setup-no-symlinks.md)).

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
| `claude-config` | copies `claude/CLAUDE.md`, `claude/rules/` and `claude/docs/` into `~/.claude`, file by file, only where they differ |
| `settings` | merges `claude/settings.json` into `~/.claude/settings.json`: the repo's keys win, the allow lists are joined, and the live `ranger` marketplace entry stays. It prints the diff first |
| `git` | sets `init.defaultBranch` to `main` and says when commit signing is not set up |
| `brain` | registers `brain/` as the Basic Memory project `brain`, removes the default project `main` and its empty `~/basic-memory` folder, reindexes |

Then the manual steps below: git identity and signing, the .NET SDK.

The bootstrap carries no editor config: the editor is Claude Code, and the VS Code and JetBrains setup left with the other tools no longer in use.

## Windows

Not run on this machine. The first run on Windows is its test.

```powershell
winget install Git.Git
irm https://claude.ai/install.ps1 | iex
git clone https://github.com/max-ranger/kitsune.git C:\Code\kitsune
pwsh -File C:\Code\kitsune\bootstrap\install.ps1 -DryRun
pwsh -File C:\Code\kitsune\bootstrap\install.ps1
```

[`install.ps1`](install.ps1) has the same steps, with `winget import` of [`winget/packages.json`](winget/packages.json) in place of Homebrew, plus `profile` (the PowerShell profile, copied to both Windows PowerShell and PowerShell 7). Open a new shell after the `winget` step so the new tools are on `PATH`, then run it again.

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

When the Brewfile gains or loses a package, change `winget/packages.json` and this table with it.

## Manual steps

**Git identity and signing.** One SSH key, `~/.ssh/ssh-key`, authenticates pushes and signs commits (ADR [0007](../docs/decisions/0007-ssh-commit-signing-one-key-for-auth-and-signing.md)).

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

**.NET SDK.** [`scripts/install-dotnet.sh`](scripts/install-dotnet.sh) installs the latest LTS SDK into `~/.dotnet` with Microsoft's `dotnet-install.sh`, puts `~/.dotnet` first on `PATH` and does nothing when that SDK is already there. `bash bootstrap/scripts/install-dotnet.sh STS` or `8.0` installs another line next to the first. A pkg or Homebrew dotnet elsewhere is left alone and loses to `~/.dotnet` on `PATH`. Not through Homebrew (ADR [0027](../docs/decisions/0027-dotnet-sdk-from-microsofts-installer-not-homebrew.md)). On Windows: `winget install Microsoft.DotNet.SDK.10`.

**Prompt.** starship runs from `~/.zshrc` with `eval "$(starship init zsh)"` and from the PowerShell profile. Its config is [`starship.toml`](starship.toml), the `nerd-font-symbols` preset as generated, which needs the Hack Nerd Font from the Brewfile: `cp ~/Code/kitsune/bootstrap/starship.toml ~/.config/starship.toml`, the same path on Windows under the user profile. A live change is copied back here by hand.

**A new repo's `.gitignore`.** [`git/gitignore`](git/gitignore) is the template for every project: `cp ~/Code/kitsune/bootstrap/git/gitignore ./.gitignore`. It is not a global ignore file, because its `packages/` and `build/` rules would hide new files in a monorepo.

**Synergy** shares keyboard and mouse between the Mac and the Windows PC. On the Mac it comes from the [download page](https://symless.com/synergy/download), on Windows from winget.

## Files

| File | Where it goes |
|---|---|
| `Brewfile` | `brew bundle` (CLIs, apps, the Terminal font). Keeps only tools in use (ADR [0004](../docs/decisions/0004-brewfile-keeps-only-tools-in-use.md)), and no .NET SDK (ADR [0027](../docs/decisions/0027-dotnet-sdk-from-microsofts-installer-not-homebrew.md)) |
| `winget/packages.json` | `winget import` on Windows (ADR [0009](../docs/decisions/0009-winget-as-windows-package-manager.md)) |
| `powershell/Microsoft.PowerShell_profile.ps1` | both PowerShell profile folders, by `install.ps1` |
| `starship.toml` | `~/.config/starship.toml`, copied by hand |
| `git/gitignore` | each new repo's `.gitignore` |
| `scripts/install-dotnet.sh` | run once per SDK line, on each Mac |

Workspace layout: one folder, `~/Code` (`C:\Code` on Windows), flat by project, with `ranger-ecosystem/` the only group (ADR [0015](../docs/decisions/0015-flat-code-workspace.md)).
