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
  printf '\n%s== Colab G4 model launcher ==%s\n' "$C$B" "$R"
  printf '%sColab CLI:%s %s   %sBalance:%s %s\n\n' "$D" "$R" "$(resolve_colab && echo "$COLAB_BIN" || echo "not installed")" "$D" "$R" "$(balance)"
}

start_flow() {
  resolve_colab || "$SCRIPT_DIR/setup.sh" || return
  echo "${B}1) Pick a model${R}"
  echo "  1) GLM-5.3-Flash Uncensored (Project Maya, fastest, ~102 tok/s)"
  echo "  2) Qwen3-Next 80B-A3B Instruct   (fast MoE, general/coding)"
  echo "  3) Qwen3-Next 80B-A3B Thinking   (reasoning)"
  echo "  4) DeepSeek-R1 Distill 32B       (reasoning)"
  echo "  5) DeepSeek-R1-0528 Qwen3 8B     (small, quick first test)"
  echo "  6) Custom Hugging Face GGUF (user/repo[:quant])"
  ask "Choice" 1
  MODEL_ID=glm53; HF=""; TIER=2.51; CTX=131072; MODEL_ARGS=()
  case "$REPLY" in
    2) MODEL_ID=qwen3-next-80b ;;
    3) MODEL_ID=qwen3-next-80b-thinking ;;
    4) MODEL_ID=deepseek-r1-32b ;;
    5) MODEL_ID=deepseek-r1-qwen3-8b ;;
    6) ask "Hugging Face repo" "unsloth/Qwen3-8B-GGUF:Q4_K_M"; HF="$REPLY"; MODEL_ID=custom ;;
  esac
  if [ "$MODEL_ID" = glm53 ]; then
    echo "${B}   Quality${R}: 1) 2.51 bpw fastest  2) 3.05 bpw balanced  3) 4.05 bpw best (slow start)"
    ask "Choice" 1
    case "$REPLY" in 2) TIER=3.05 ;; 3) TIER=4.05 ;; esac
    MODEL_ARGS=("$TIER")
    echo "${B}2) Context length${R}: 1) 131K (faster)  2) 262K"
    ask "Choice" 1
    case "$REPLY" in 2) CTX=262144 ;; esac
    MODEL_ARGS+=(--ctx "$CTX"); AGENT_MODEL=(--tier "$TIER")
  elif [ "$MODEL_ID" = custom ]; then
    MODEL_ARGS=(--hf "$HF"); AGENT_MODEL=(--model "$(basename "${HF%%:*}")")
  else
    MODEL_ARGS=(--model "$MODEL_ID"); AGENT_MODEL=(--model "$MODEL_ID")
  fi
  echo "${B}3) Safety limit${R} - the VM stops itself after N hours."
  ask "Hours (0 = no limit)" 2; HOURS="$REPLY"
  case "$HOURS" in ''|*[!0-9.]*) HOURS=2 ;; esac
  COST="$(awk -v h="$HOURS" 'BEGIN{printf "%.0f", h*10.05}')"
  echo "${B}4) Coding agent${R} to configure automatically"
  echo "  1) none  2) Claude Code  3) opencode  4) Codex  5) all"
  ask "Choice" 1
  case "$REPLY" in 2) AGENT=claude-code ;; 3) AGENT=opencode ;; 4) AGENT=codex ;; 5) AGENT=all ;; *) AGENT="" ;; esac
  echo
  printf '%sSummary:%s %s, ctx %s, auto-stop %sh (up to ~%s CU of your %s)\n' "$B" "$R" "$MODEL_ID" "$CTX" "$HOURS" "$COST" "$(balance)"
  ask "Start now? (y/n)" y
  case "$REPLY" in y|Y|yes) ;; *) echo "Cancelled."; return ;; esac
  [ -n "$AGENT" ] && "$SCRIPT_DIR/connect-agent.sh" --agent "$AGENT" "${AGENT_MODEL[@]}"
  echo "${Y}Remember: run ./stop.sh (menu option 4) when done.${R}"
  exec "$SCRIPT_DIR/start.sh" "${MODEL_ARGS[@]}" --max-hours "$HOURS"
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
    3) ask "Model name (e.g. qwen3-next-80b, or GLM tier 2.51)" 2.51
       case "$REPLY" in 2.51|3.05|4.05) "$SCRIPT_DIR/connect-agent.sh" --tier "$REPLY" ;; *) "$SCRIPT_DIR/connect-agent.sh" --model "$REPLY" ;; esac ;;
    4) "$SCRIPT_DIR/stop.sh" ;;
    5) "$SCRIPT_DIR/setup.sh" ;;
    6|q|Q) exit 0 ;;
  esac
done
