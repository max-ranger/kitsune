# 0027. Install the .NET SDK with Microsoft's dotnet-install.sh, not through Homebrew

Date: 2026-11-10
Status: accepted

## Context
The bootstrap purge of 2026-11-10 proposed to replace `scripts/install-dotnet.sh` with the Homebrew cask `dotnet-sdk`, since the Mac's .NET 10 came from Microsoft's pkg into `/usr/local/share/dotnet`, where the cask installs too, and one Brewfile line would cover the whole machine. Max turned it down. Microsoft lists the cask as community-maintained and points at its own installer and script. The cask holds one SDK line at a time in a root-owned folder, while a product that pins an older line through `global.json` needs two SDKs side by side. `dotnet-install.sh` puts every SDK into `~/.dotnet` without sudo, next to the global tools in `~/.dotnet/tools` (EF Core among them), and a second channel is one more run of the script.

## Decision
The .NET SDK stays out of the Brewfile and the winget list. On the Mac `bootstrap/scripts/install-dotnet.sh` installs it with Microsoft's `dotnet-install.sh` into `~/.dotnet`. On Windows it is `winget install Microsoft.DotNet.SDK.10` by hand.

## Consequences
- The SDK follows Microsoft's supported path, and several lines can sit side by side in the user's folder.
- `brew bundle check` says nothing about .NET. A missing SDK shows up when `dotnet` is called, and `test.sh` skips the format-on-save suite until then.
- The Mac in use today also has the pkg install in `/usr/local/share/dotnet`. The script leaves it alone and puts `~/.dotnet` first on `PATH`, so the pkg copy is dead weight until it is removed by hand.
- Door: two-way. Cost if wrong: one Brewfile line and deleting the script.

## Alternatives considered
- The `dotnet-sdk` cask. One manifest for everything, but community-maintained, one SDK line at a time, and a root-owned folder.
- Microsoft's pkg by hand. What this Mac has, and still fine, but it is a step the README must spell out and it installs one line at a time too.
