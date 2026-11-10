# 0027. Install the .NET SDK through the Homebrew cask dotnet-sdk

Date: 2026-11-10
Status: accepted

## Context
The bootstrap carried `scripts/install-dotnet.sh`, a wrapper around Microsoft's `dotnet-install.sh` that put the SDK into `~/.dotnet` and appended `DOTNET_ROOT` to `~/.zshrc`. Its header said .NET is not managed by Homebrew. The Mac it was written on never ran it: its .NET 10 SDK sits in `/usr/local/share/dotnet`, installed from Microsoft's pkg, with nothing in `~/.dotnet` but the tools folder and no `DOTNET_ROOT` in the shell. The Homebrew cask `dotnet-sdk` installs that same pkg to that same path, so one Brewfile line covers what the script did in forty, and `brew bundle check` then reports .NET like every other tool. The format-on-save hook and `test.sh` need `dotnet` on `PATH`, nothing more.

## Decision
The Brewfile installs the .NET SDK with `cask "dotnet-sdk"`. The script is gone. Windows gets `Microsoft.DotNet.SDK.10` from winget.

## Consequences
- One manifest describes the whole machine, and `install.sh --only brew` installs or reports .NET with the rest.
- The cask tracks the latest SDK. A product pinned to an older line through `global.json` needs that SDK installed by hand next to it, as before.
- On this Mac the cask is not registered, so `brew bundle check` lists it as missing until `brew install --cask dotnet-sdk` runs once, which reinstalls the same pkg in place.
- Door: two-way. Cost if wrong: restore the script from git history and remove one Brewfile line.

## Alternatives considered
- Keep `install-dotnet.sh`. A second install path into `~/.dotnet` that this machine never used, with its own shell wiring to maintain.
- Microsoft's pkg by hand. What happened in practice, but invisible to `brew bundle check` and one more step the README has to spell out.
