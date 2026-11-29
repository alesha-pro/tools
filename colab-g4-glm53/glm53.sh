#!/usr/bin/env bash
# Guided menu for new users: setup, start, reconnect, connect a coding agent, stop.
# Usage: ./glm53.sh
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$SCRIPT_DIR/lib.sh"

B=$'\033[1m'; D=$'\033[2m'; C=$'\033[36m'; Y=$'\033[33m'; R=$'\033[0m'
[ -t 1 ] || { B=""; D=""; C=""; Y=""; R=""; }

ask() { # ask "prompt" default -> REPLY
  local p="$1" d="$2"; read -r -p "$p [$d]: " REPLY || REPLY=""; REPLY="${REPLY:-$d}"
}

balance() {
  resolve_colab || { echo "not installed"; return; }
  "$COLAB_BIN" usage </dev/null 2>&1 | sed -nE 's/.*[Bb]alance:[[:space:]]*([0-9.]+).*/\1 CU/p' | head -n1
}

header() {
  printf '\n%s== GLM-5.3-Flash on Colab G4 ==%s\n' "$C$B" "$R"
  printf '%sColab CLI:%s %s   %sBalance:%s %s\n\n' "$D" "$R" "$(resolve_colab && echo "$COLAB_BIN" || echo "not installed")" "$D" "$R" "$(balance)"
}

start_flow() {
  resolve_colab || "$SCRIPT_DIR/setup.sh" || return
  echo "${B}1) Pick a model quality${R}"
  echo "  1) Fastest      2.51 bpw  ~102 tok/s  (recommended)"
  echo "  2) Balanced     3.05 bpw  ~90 tok/s"
  echo "  3) Best quality 4.05 bpw  ~72 tok/s  (slow start, ~20 min)"
  ask "Choice" 1
  case "$REPLY" in 2) TIER=3.05 ;; 3) TIER=4.05 ;; *) TIER=2.51 ;; esac
  echo "${B}2) Context length${R}"
  echo "  1) 131K (faster)   2) 262K (long documents)"
  ask "Choice" 1
  case "$REPLY" in 2) CTX=262144 ;; *) CTX=131072 ;; esac
  echo "${B}3) Safety limit${R} - the VM stops itself after N hours."
  ask "Hours (0 = no limit)" 2; HOURS="$REPLY"
  case "$HOURS" in ''|*[!0-9.]*) HOURS=2 ;; esac
  COST="$(awk -v h="$HOURS" 'BEGIN{printf "%.0f", h*10.05}')"
  echo "${B}4) Coding agent${R} to configure automatically"
  echo "  1) none  2) Claude Code  3) opencode  4) Codex  5) all"
  ask "Choice" 1
  case "$REPLY" in 2) AGENT=claude-code ;; 3) AGENT=opencode ;; 4) AGENT=codex ;; 5) AGENT=all ;; *) AGENT="" ;; esac
  echo
  printf '%sSummary:%s %s bpw, ctx %s, auto-stop %sh (up to ~%s CU of your %s)\n' "$B" "$R" "$TIER" "$CTX" "$HOURS" "$COST" "$(balance)"
  ask "Start now? (y/n)" y
  case "$REPLY" in y|Y|yes) ;; *) echo "Cancelled."; return ;; esac
  [ -n "$AGENT" ] && "$SCRIPT_DIR/connect-agent.sh" --agent "$AGENT" --tier "$TIER"
  echo "${Y}Remember: run ./stop.sh (menu option 4) when done.${R}"
  exec "$SCRIPT_DIR/start.sh" "$TIER" --ctx "$CTX" --max-hours "$HOURS"
}

while true; do
  header
  echo "  1) Start the server (guided)"
  echo "  2) Reconnect the tunnel"
  echo "  3) Connect a coding agent"
  echo "  4) Stop everything (stop billing)"
  echo "  5) First-time setup / sign in"
  echo "  6) Quit"
  ask "Choice" 1
  case "$REPLY" in
    1) start_flow ;;
    2) "$SCRIPT_DIR/tunnel.sh" glm53 18100 ;;
    3) ask "Quant tier" 2.51; "$SCRIPT_DIR/connect-agent.sh" --tier "$REPLY" ;;
    4) "$SCRIPT_DIR/stop.sh" ;;
    5) "$SCRIPT_DIR/setup.sh" ;;
    6|q|Q) exit 0 ;;
  esac
done
