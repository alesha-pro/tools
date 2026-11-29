# Shared helpers (sourced by the other scripts).
# Resolve the colab CLI: $COLAB_BIN, then PATH, then common install dirs.
resolve_colab() {
  if [ -n "${COLAB_BIN:-}" ] && [ -x "$COLAB_BIN" ]; then return 0; fi
  local c
  for c in "$(command -v colab 2>/dev/null || true)" "$HOME/.local/bin/colab" "$HOME/.local/pipx/venvs/google-colab-cli/bin/colab"; do
    if [ -n "$c" ] && [ -x "$c" ]; then COLAB_BIN="$c"; return 0; fi
  done
  COLAB_BIN="${COLAB_BIN:-$HOME/.local/bin/colab}"
  return 1
}
