#!/usr/bin/env bash
# Offline tests (no Colab, no GPU, no credits): uses a mock `colab` and a temp HOME.
set -u
D="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
ln -s "$D" "$T/repo"; D="$T/repo"   # avoid spaces in paths inside eval'd checks
export HOME="$T/home"; mkdir -p "$HOME" "$T/bin"
cat > "$T/bin/colab" <<'M'
#!/usr/bin/env bash
case "$1" in
  usage) echo "Current balance: ${MOCK_BAL:-100} compute units"; echo "Usage rate: 0.00/hr" ;;
  new) echo "$*" > "${MOCK_LOG:-/dev/null}"; echo "503 Service Unavailable"; exit 1 ;;
  status) echo "no active sessions"; exit 1 ;;
  *) echo "mock colab: $*" >&2; exit 1 ;;
esac
M
chmod +x "$T/bin/colab"
export PATH="$T/bin:/usr/bin:/bin:/usr/local/bin:/opt/homebrew/bin"
pass=0; fail=0
ok() { if eval "$2"; then pass=$((pass+1)); echo "ok   - $1"; else fail=$((fail+1)); echo "FAIL - $1"; fi; }

for f in start stop tunnel setup connect-agent glm53; do ok "syntax $f.sh" "bash -n $D/$f.sh"; done

# resolver
ok "resolve_colab finds mock" ". $D/lib.sh; resolve_colab && [ \"\$COLAB_BIN\" = \"$T/bin/colab\" ]"

# connect-agent
cd "$T"
"$D/connect-agent.sh" --agent all --tier 3.05 --port 19000 >/dev/null
ok "opencode json valid + model" "python3 -c \"import json;c=json.load(open('$HOME/.config/opencode/opencode.json'));assert c['model']=='colab-g4/glm-5.3-flash-uncensored-3.05bpw';assert c['provider']['colab-g4']['options']['baseURL']=='http://127.0.0.1:19000/v1'\""
ok "claude launcher" "grep -q 'ANTHROPIC_BASE_URL=\"http://127.0.0.1:19000\"' $HOME/.local/bin/claude-colab && [ -x $HOME/.local/bin/claude-colab ]"
ok "codex profile" "grep -q 'profiles.colab-g4' $HOME/.codex/config.toml"
ok "env file" "grep -q OPENAI_MODEL $T/colab.env"
"$D/connect-agent.sh" --agent codex --tier 2.51 >/dev/null
ok "codex idempotent (1 block, new model)" "[ \$(grep -c 'model_providers.colab-g4' $HOME/.codex/config.toml) -eq 1 ] && grep -q '2.51bpw' $HOME/.codex/config.toml"
echo '{"theme":"x"}' > "$HOME/.config/opencode/opencode.json"
"$D/connect-agent.sh" --agent opencode >/dev/null
ok "opencode merge keeps keys + backup" "python3 -c \"import json;assert json.load(open('$HOME/.config/opencode/opencode.json'))['theme']=='x'\" && [ -f $HOME/.config/opencode/opencode.json.bak ]"
ok "dry-run writes nothing" "rm -f $T/colab.env; $D/connect-agent.sh --agent env --dry-run >/dev/null; [ ! -f $T/colab.env ]"
ok "bad tier rejected" "! $D/connect-agent.sh --agent env --tier 9 >/dev/null 2>&1"

# setup (already signed in)
ok "setup detects sign-in" "$D/setup.sh 2>&1 | grep -q 'Already signed in'"

# quota guard blocks low balance before any allocation
ok "start refuses low balance" "MOCK_BAL=3 $D/start.sh 2>&1 | grep -q 'below the 15 CU minimum'"

# multi-model
ok "list-models shows registry" "$D/start.sh --list-models | grep -q qwen3.8-flash-next"
ok "unknown model rejected" "$D/start.sh --model nope 2>&1 | grep -q 'Unknown model'"
ok "agent --model name" "cd $T && $D/connect-agent.sh --agent env --model qwen3.8-flash-next >/dev/null && grep -q 'OPENAI_MODEL=\"qwen3.8-flash-next\"' $T/colab.env"
ok "low balance blocks other model too" "MOCK_BAL=3 $D/start.sh --model qwen3.8-flash-next 2>&1 | grep -q 'below the 15 CU minimum'"
for f in "$D"/models/*.conf; do ok "preset $(basename "$f") has SPEC" "( . $f; [ -n \"\$SPEC\" ] && [ -n \"\$DESC\" ] )"; done
ok "remote script syntax" "bash -n $D/remote-llamacpp.sh"

ok "deepseek preset blocked by disk guard before billing" "MOCK_BAL=100 $D/start.sh --model deepseek-v4.1-flash 2>&1 | grep -q 'needs about 335 GB'"
ok "qwen preset passes disk guard (stops at balance)" "MOCK_BAL=3 $D/start.sh --model qwen3.8-flash-next 2>&1 | grep -q 'below the 15 CU minimum'"
ok "qwen preset passes -fit off" "( . $D/models/qwen3.8-flash-next.conf; [ \"\$EXTRA\" = '-fit off' ] )"

# menu
ok "--gpu is passed to colab new" "MOCK_LOG=$T/new.log COLAB_MAX_ATTEMPTS=1 $D/start.sh --gpu t4 --max-hours 0 >/dev/null 2>&1; grep -q -- '--gpu T4' $T/new.log"
ok "busy GPU prints alternative GPUs" "COLAB_MAX_ATTEMPTS=1 $D/start.sh --max-hours 0 2>&1 | grep -q 'Try another GPU'"
ok "menu quit" "echo 6 | $D/glm53.sh 2>&1 | grep -q 'Start the server'"
ok "menu cancel start (no spend)" "printf '1\n1\n1\n1\n1\nn\n6\n' | $D/glm53.sh 2>&1 | grep -q 'Cancelled'"

echo "passed=$pass failed=$fail"; [ "$fail" -eq 0 ]
