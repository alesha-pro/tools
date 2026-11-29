#!/usr/bin/env bash
# Wire a coding agent to the local GLM-5.3 endpoint (tunnel must be up for it to answer).
# Usage: ./connect-agent.sh [--agent claude-code|opencode|codex|env|all] [--tier 2.51|3.05|4.05 | --model NAME]
#                           [--port 18100] [--scope user|project] [--dry-run]
# Existing config is backed up (*.bak) and edited idempotently. Without --agent you get a menu.
set -euo pipefail

AGENT=""; MODEL_OVERRIDE=""; TIER="2.51"; PORT="18100"; SCOPE="user"; DRY=0
while [ $# -gt 0 ]; do
  case "$1" in
    --agent) AGENT="$2"; shift 2 ;;
    --tier) TIER="$2"; shift 2 ;;
    --model) MODEL_OVERRIDE="$2"; shift 2 ;;
    --port) PORT="$2"; shift 2 ;;
    --scope) SCOPE="$2"; shift 2 ;;
    --dry-run) DRY=1; shift ;;
    -h|--help) sed -n '2,6p' "$0"; exit 0 ;;
    *) echo "Unknown arg: $1" >&2; exit 1 ;;
  esac
done

case "$TIER" in 2.51|3.05|4.05) ;; *) echo "Bad tier: $TIER" >&2; exit 1 ;; esac
MODEL="glm-5.3-flash-uncensored-${TIER}bpw"
[ -n "$MODEL_OVERRIDE" ] && MODEL="$MODEL_OVERRIDE"   # e.g. qwen3-next-80b, deepseek-r1-32b
BASE="http://127.0.0.1:${PORT}"
KEY="sk-local"

if [ -z "$AGENT" ]; then
  echo "Which coding agent should use GLM-5.3?"
  select a in claude-code opencode codex env all; do AGENT="$a"; break; done
  [ -n "$AGENT" ] || exit 1
fi

backup() { [ -f "$1" ] && [ "$DRY" -eq 0 ] && cp "$1" "$1.bak" || true; }
note() { printf '[connect] %s\n' "$*"; }

do_claude() {
  local bindir="$HOME/.local/bin" f="$HOME/.local/bin/claude-colab"
  note "claude-code: launcher $f"
  [ "$DRY" -eq 1 ] && return
  mkdir -p "$bindir"
  cat > "$f" <<EOT
#!/usr/bin/env bash
# Launch Claude Code against the local GLM-5.3 endpoint.
ANTHROPIC_BASE_URL="$BASE" ANTHROPIC_AUTH_TOKEN="$KEY" ANTHROPIC_MODEL="$MODEL" \\
ANTHROPIC_SMALL_FAST_MODEL="$MODEL" exec claude "\$@"
EOT
  chmod +x "$f"
}

do_opencode() {
  local f
  if [ "$SCOPE" = project ]; then f="$PWD/opencode.json"; else f="$HOME/.config/opencode/opencode.json"; fi
  note "opencode: $f (provider colab-g4, model colab-g4/$MODEL)"
  [ "$DRY" -eq 1 ] && return
  mkdir -p "$(dirname "$f")"; backup "$f"
  python3 - "$f" "$BASE" "$MODEL" "$KEY" <<'PY'
import json, os, sys
f, base, model, key = sys.argv[1:5]
cfg = {}
if os.path.exists(f):
    try: cfg = json.load(open(f))
    except Exception: sys.exit(f"{f} is not plain JSON; edit it manually")
cfg.setdefault("$schema", "https://opencode.ai/config.json")
cfg.setdefault("provider", {})["colab-g4"] = {
    "npm": "@ai-sdk/openai-compatible", "name": "Colab G4 model",
    "options": {"baseURL": base + "/v1", "apiKey": key},
    "models": {model: {"name": model}},
}
cfg["model"] = "colab-g4/" + model
json.dump(cfg, open(f, "w"), indent=2)
PY
}

do_codex() {
  local f="$HOME/.codex/config.toml"
  note "codex: $f (profile colab-g4 -> run: codex --profile colab-g4)"
  [ "$DRY" -eq 1 ] && return
  mkdir -p "$(dirname "$f")"; touch "$f"; backup "$f"
  python3 - "$f" "$BASE" "$MODEL" <<'PY'
import re, sys
f, base, model = sys.argv[1:4]
s = open(f).read()
s = re.sub(r"\n?# >>> colab-g4 >>>.*?# <<< colab-g4 <<<\n?", "\n", s, flags=re.S)
s = s.rstrip("\n") + f'''

# >>> colab-g4 >>>
[model_providers.colab-g4]
name = "Colab G4 model"
base_url = "{base}/v1"
wire_api = "chat"
env_key = "COLAB_API_KEY"

[profiles.colab-g4]
model = "{model}"
model_provider = "colab-g4"
# <<< colab-g4 <<<
'''
open(f, "w").write(s.lstrip("\n"))
PY
  note "codex: also run  export COLAB_API_KEY=$KEY"
}

do_env() {
  local f="$PWD/colab.env"
  note "env: $f (source it for OpenAI-compatible tools)"
  [ "$DRY" -eq 1 ] && return
  cat > "$f" <<EOT
export OPENAI_BASE_URL="$BASE/v1"
export OPENAI_API_KEY="$KEY"
export OPENAI_MODEL="$MODEL"
export ANTHROPIC_BASE_URL="$BASE"
export ANTHROPIC_AUTH_TOKEN="$KEY"
export ANTHROPIC_MODEL="$MODEL"
EOT
}

case "$AGENT" in
  claude-code) do_claude ;;
  opencode) do_opencode ;;
  codex) do_codex ;;
  env) do_env ;;
  all) do_claude; do_opencode; do_codex; do_env ;;
  *) echo "Unknown agent: $AGENT" >&2; exit 1 ;;
esac
[ "$DRY" -eq 1 ] && note "dry-run: nothing written"
exit 0
