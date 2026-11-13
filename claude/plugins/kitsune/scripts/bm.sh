#!/bin/bash
# Runs Basic Memory's bm without relying on the session's PATH: $KITSUNE_BM, then
# ~/.local/bin/bm (where `uv tool install basic-memory` puts it), then PATH.
# The plugin's MCP server starts through this shim. `bm mcp` refuses to start until the
# `brain` project is registered, so a session never creates Basic Memory's default
# project at ~/basic-memory by accident.
# Basic Memory is Python: on Windows it would read a piped note with the console code page.
export PYTHONUTF8=1
BM=${KITSUNE_BM:-}
[ -z "$BM" ] && [ -x "$HOME/.local/bin/bm" ] && BM="$HOME/.local/bin/bm"
[ -z "$BM" ] && BM=$(command -v bm 2>/dev/null)
if [ -z "$BM" ]; then
  echo "bm not found. Install Basic Memory: uv tool install basic-memory" >&2
  exit 127
fi
if [ "${1:-}" = mcp ]; then
  CONFIG="${BASIC_MEMORY_CONFIG_DIR:-$HOME/.basic-memory}/config.json"
  if ! jq -e '.projects.brain' "$CONFIG" >/dev/null 2>&1; then
    echo "The brain project is not registered in $CONFIG. Run bootstrap/install.sh --only brain." >&2
    exit 1
  fi
fi
exec "$BM" "$@"
