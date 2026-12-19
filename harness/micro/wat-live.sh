#!/bin/bash
# WAT mode with a live model: one headless prompt, the reply is annotated WAT.
# - MICRO_HOME: a cl-stack-micro checkout (default: the sibling in the workspace).
# - Model: MICRO_BASE_URL / MICRO_API_KEY / MICRO_MODEL (an OpenAI-compatible
#   server), else the Unsloth endpoint from WORKSPACE_ENV (UNSLOTH_STUDIO_URL,
#   UNSLOTH_API_KEY), model unsloth/Qwen4-35B-A3B-GGUF. Keys are never printed.
# - Output: wat-live-output.txt (stdout: what the model printed for the user;
#   stderr: code, values, debugger, meter) and the session log.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
MICRO_HOME=${MICRO_HOME:-$here/../../../../cl-stack-micro}
WORKSPACE_ENV=${WORKSPACE_ENV:-$here/../../../../.env}
[ -x "$MICRO_HOME/bin/micro" ] || { echo "wat-live.sh: no bin/micro under $MICRO_HOME" >&2; exit 2; }

envval() { [ -f "$WORKSPACE_ENV" ] && grep "^$1=" "$WORKSPACE_ENV" | cut -d= -f2- || true; }
if [ -z "${MICRO_BASE_URL:-}" ]; then
  MICRO_BASE_URL="$(envval UNSLOTH_STUDIO_URL)"; MICRO_BASE_URL=${MICRO_BASE_URL:-http://192.168.86.21:8888}/v1
  MICRO_API_KEY="$(envval UNSLOTH_API_KEY)"
  MICRO_MODEL=${MICRO_MODEL:-unsloth/Qwen4-35B-A3B-GGUF}
fi
export MICRO_BASE_URL MICRO_API_KEY MICRO_MODEL
curl -s -m 10 -o /dev/null -H "Authorization: Bearer ${MICRO_API_KEY:-}" "$MICRO_BASE_URL/models" \
  || { echo "wat-live.sh: $MICRO_BASE_URL does not answer" >&2; exit 3; }

work=$(mktemp -d "${TMPDIR:-/tmp}/micro-wat.XXXXXX")
prompt="Store the scores 5, 7 and 12 in memory, define a function that returns their mean, and print the mean to me. Then print the mean of an empty list of scores too: if it traps, fix the function in place and run the frame again."
cd "$work"
{ echo "model: $MICRO_MODEL"; echo "> $prompt"; echo; } > "$here/wat-live-output.txt"
"$MICRO_HOME/bin/micro" --wat --session-dir "$work/session" -p "$prompt" >> "$here/wat-live-output.txt" 2>&1 || true
{ echo; echo "==== session.wat ===="; cat "$work/session/session.wat"; } >> "$here/wat-live-output.txt"
echo "wrote $here/wat-live-output.txt"
