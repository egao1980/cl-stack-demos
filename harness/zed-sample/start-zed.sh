#!/bin/bash
# Start Zed on the demo clone with ANTHROPIC_API_KEY in its environment only,
# for the "cl-stack-code (Claude)" agent server (no key in settings.json).
# The key comes from the workspace .env unless it is already exported; it is
# never printed. Quit Zed first: a running Zed keeps its old environment.
#   CL_DEMO_SAMPLE: the clone (default /Users/Shared/cl-demo/cl-stack-sample)
#   CL_DEMO_ENV: the .env file (default ~/Projects/cl-workspace/.env)
#   ZED_BIN: Zed's CLI binary (default /Applications/Zed.app/Contents/MacOS/zed)
set -euo pipefail
sample="${CL_DEMO_SAMPLE:-/Users/Shared/cl-demo/cl-stack-sample}"
envfile="${CL_DEMO_ENV:-$HOME/Projects/cl-workspace/.env}"
zed="${ZED_BIN:-/Applications/Zed.app/Contents/MacOS/zed}"
if [[ -z "${ANTHROPIC_API_KEY:-}" ]]; then
  ANTHROPIC_API_KEY="$(grep '^ANTHROPIC_API_KEY=' "$envfile" 2>/dev/null | head -1 | cut -d= -f2-)" || true
fi
[[ -n "${ANTHROPIC_API_KEY:-}" ]] || { echo "start-zed.sh: no ANTHROPIC_API_KEY in the environment or $envfile" >&2; exit 1; }
export ANTHROPIC_API_KEY
[[ -d "$sample/.git" ]] || { echo "start-zed.sh: no clone at $sample" >&2; exit 1; }
if pgrep -xq zed || pgrep -fq 'Zed.app/Contents/MacOS/zed'; then
  echo "start-zed.sh: Zed is running; quit it first (it would keep its old environment)" >&2; exit 1
fi
exec "$zed" --foreground "$sample"
