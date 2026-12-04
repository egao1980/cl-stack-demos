#!/bin/bash
# The terminal demo: cl-stack-code's interactive mode on cl-stack-sample.
# The key comes from the workspace .env (ANTHROPIC_API_KEY) unless it is
# already exported; it never appears on screen or in this file.
#   CL_DEMO_SAMPLE: the clone (default /Users/Shared/cl-demo/cl-stack-sample)
#   CL_STACK_CODE_LAUNCHER: the launcher (default: the workspace's lisp-workspace one;
#     CL_STACK_CODE_VERSION picks its cl-stack-code version)
#   CL_DEMO_ENV: the .env file (default ~/Projects/cl-workspace/.env)
#   CL_DEMO_MODEL: the --model (default anthropic:claude-opus-5-5)
export PATH="$HOME/.local/bin:$HOME/.roswell/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
sample="${CL_DEMO_SAMPLE:-/Users/Shared/cl-demo/cl-stack-sample}"
launcher="${CL_STACK_CODE_LAUNCHER:-$HOME/Projects/cl-workspace/.lisp-workspace/scripts/cl-stack-code.sh}"
envfile="${CL_DEMO_ENV:-$HOME/Projects/cl-workspace/.env}"
if [[ -z "${ANTHROPIC_API_KEY:-}" ]]; then
  ANTHROPIC_API_KEY="$(grep '^ANTHROPIC_API_KEY=' "$envfile" 2>/dev/null | head -1 | cut -d= -f2-)"
fi
[[ -n "$ANTHROPIC_API_KEY" ]] || { echo "run-agent.sh: no ANTHROPIC_API_KEY in the environment or $envfile" >&2; exit 1; }
export ANTHROPIC_API_KEY
cd "$sample" || exit 1
clear
exec "$launcher" --model "${CL_DEMO_MODEL:-anthropic:claude-opus-5-5}"
