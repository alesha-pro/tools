# Runs on the Colab VM (sent over SSH by start.sh). Args: SPEC ALIAS CTX IS_TTY [EXTRA llama-server args]
set -euo pipefail
SPEC="$1"; ALIAS="$2"; CTX="$3"; IS_TTY="${4:-0}"; EXTRA="${5:-}"
export PATH="/usr/local/cuda/bin:/usr/local/bin:/usr/bin:/bin:$PATH"
step() { printf '\n[%s/4] %s\n' "$1" "$2"; }

step 1 "Installing build tools"
if ! command -v ninja >/dev/null 2>&1 || ! command -v cmake >/dev/null 2>&1 || ! dpkg -s libcurl4-openssl-dev >/dev/null 2>&1; then
  apt-get -qq update >/content/llama-deps.log 2>&1
  apt-get -qq install -y ninja-build cmake build-essential libcurl4-openssl-dev git >>/content/llama-deps.log 2>&1 \
    || { tail -n 40 /content/llama-deps.log >&2; exit 42; }
fi

step 2 "Building llama.cpp (CUDA, sm_120)"
if [ ! -x /content/llama.cpp/build/bin/llama-server ]; then
  [ -d /content/llama.cpp ] || git clone --depth 1 https://github.com/ggml-org/llama.cpp /content/llama.cpp >/content/llama-build.log 2>&1
  cd /content/llama.cpp
  { cmake -G Ninja -B build -DCMAKE_BUILD_TYPE=Release -DGGML_CUDA=ON -DCMAKE_CUDA_ARCHITECTURES=120 \
      -DLLAMA_CURL=ON -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF \
      -DCMAKE_CUDA_COMPILER=/usr/local/cuda/bin/nvcc \
    && cmake --build build --target llama-server -j 24; } >>/content/llama-build.log 2>&1 \
    || { tail -n 50 /content/llama-build.log >&2; exit 42; }
fi

step 3 "Starting llama-server for ${SPEC} (downloads on first run)"
pkill -f llama-server 2>/dev/null || true
sleep 1
HF_XET_HIGH_PERFORMANCE=1 nohup /content/llama.cpp/build/bin/llama-server \
  -hf "$SPEC" --alias "$ALIAS" -c "$CTX" -ngl 99 --jinja \
  $EXTRA --host 127.0.0.1 --port 8090 </dev/null >/content/llama-server.log 2>&1 &
pid=$!

step 4 "Waiting for the model to load (download can take several minutes)"
t0=$SECONDS
while true; do
  kill -0 "$pid" 2>/dev/null || { tail -n 40 /content/llama-server.log >&2; exit 42; }
  if curl -sf http://127.0.0.1:8090/health >/dev/null 2>&1; then break; fi
  [ $((SECONDS - t0)) -ge 1800 ] && { tail -n 40 /content/llama-server.log >&2; exit 42; }
  [ "$IS_TTY" = 0 ] && [ $(( (SECONDS - t0) % 30 )) -lt 2 ] && echo "  still loading... $((SECONDS - t0))s"
  sleep 2
done
echo "  ready in $((SECONDS - t0))s"
