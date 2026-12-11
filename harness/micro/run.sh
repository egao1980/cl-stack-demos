#!/bin/bash
# Start cl-stack-micro in a fresh work directory with a generated jan.csv.
# - MICRO_HOME: a cl-stack-micro checkout (default: the sibling in the workspace).
#   Without one, install the published package: cl-repo install cl-stack-micro.
# - ANTHROPIC_API_KEY: taken from the environment, else from WORKSPACE_ENV
#   (a .env file). It is never printed.
# - Extra arguments go to micro (e.g. -p "…").
set -eu

here=$(cd "$(dirname "$0")" && pwd)
MICRO_HOME=${MICRO_HOME:-$here/../../../../cl-stack-micro}
WORKSPACE_ENV=${WORKSPACE_ENV:-$here/../../../../.env}
[ -x "$MICRO_HOME/bin/micro" ] || { echo "run.sh: no bin/micro under $MICRO_HOME (set MICRO_HOME)" >&2; exit 2; }

if [ -z "${ANTHROPIC_API_KEY:-}" ] && [ -f "$WORKSPACE_ENV" ]; then
  ANTHROPIC_API_KEY=$(grep '^ANTHROPIC_API_KEY=' "$WORKSPACE_ENV" | cut -d= -f2-)
  export ANTHROPIC_API_KEY
fi
[ -n "${ANTHROPIC_API_KEY:-}" ] || { echo "run.sh: ANTHROPIC_API_KEY is not set" >&2; exit 2; }

work=${MICRO_WORK:-$(mktemp -d "${TMPDIR:-/tmp}/micro-demo.XXXXXX")}
mkdir -p "$work"

# 2400 records: id,date,amount. Record 1841 has day and month swapped.
awk 'BEGIN {
  for (i = 1; i <= 2400; i++) {
    m = 1 + (i % 3); d = 1 + (i * 7) % 28; a = 5 + (i * 37) % 9000 / 100
    if (i == 1841) printf "%d,2026-%02d-%02d,%.2f\n", i, 13, 1, a
    else           printf "%d,2026-%02d-%02d,%.2f\n", i, m, d, a
  }
}' > "$work/jan.csv"

cd "$work"
exec "$MICRO_HOME/bin/micro" --session-dir "${MICRO_SESSION:-$work/session}" "$@"
