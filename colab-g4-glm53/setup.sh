#!/usr/bin/env bash
# First-time setup: installs the Colab CLI (google-colab-cli) and signs you in.
# Usage: ./setup.sh [--auth-only]
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$SCRIPT_DIR/lib.sh"

say() { printf '[setup] %s\n' "$*"; }

if ! resolve_colab; then
  [ "${1:-}" = "--auth-only" ] && { say "colab CLI missing, installing first."; }
  say "Installing google-colab-cli..."
  if command -v uv >/dev/null 2>&1; then uv tool install google-colab-cli
  elif command -v pipx >/dev/null 2>&1; then pipx install google-colab-cli
  elif command -v pip3 >/dev/null 2>&1; then pip3 install --user google-colab-cli
  else
    say "Need one of: uv (https://docs.astral.sh/uv/), pipx or pip3. Install one and re-run."; exit 1
  fi
  export PATH="$HOME/.local/bin:$PATH"
  resolve_colab || { say "Installed, but 'colab' not on PATH. Add ~/.local/bin to PATH and re-run."; exit 1; }
fi
say "colab CLI: $COLAB_BIN"

if out="$("$COLAB_BIN" usage </dev/null 2>&1)" && printf '%s' "$out" | grep -qi balance; then
  say "Already signed in."
else
  say "Sign in: open the URL below, approve access, paste the code back here."
  "$COLAB_BIN" usage
fi
"$COLAB_BIN" usage </dev/null
say "Done. Next: ./glm53.sh (guided) or ./start.sh"
