#!/bin/bash
# cl-stack-micro replay demo (cl-stack-micro#17): a session with a
# redefinition, an error answered by restart number and a (read-line) answer;
# then the harness and the image are killed with SIGKILL, and the session is
# rebuilt from its log with --replay (full) and --replay --definitions.
# - MICRO_HOME: a cl-stack-micro checkout, 0.7.0 or later (default: the workspace sibling).
# - No model call happens: every line is a ! line (code typed by the user).
#   The model settings below only let the harness start.
# - Any Lisp: MICRO_LISP=ecl or abcl-bin works too (replay needs no saved core).
set -eu

here=$(cd "$(dirname "$0")" && pwd)
MICRO_HOME=${MICRO_HOME:-$here/../../../../cl-stack-micro}
[ -x "$MICRO_HOME/bin/micro" ] || { echo "replay.sh: no bin/micro under $MICRO_HOME" >&2; exit 2; }
export MICRO_BASE_URL=${MICRO_BASE_URL:-http://127.0.0.1:9} MICRO_MODEL=${MICRO_MODEL:-unused} MICRO_THEME=plain
unset MICRO_BACKEND ANTHROPIC_API_KEY

work=$(mktemp -d "${TMPDIR:-/tmp}/micro-replay.XXXXXX")
session=$work/session
cd "$work"

descendants() { local p; for p in $(pgrep -P "$1"); do descendants "$p"; echo "$p"; done; }

echo "### 1. A session: define, redefine, an error, restart 0, a (read-line) answer"
mkfifo "$work/in"
"$MICRO_HOME/bin/micro" --session-dir "$session" < "$work/in" > "$work/first.txt" 2>&1 &
pid=$!
exec 3> "$work/in"
cat >&3 <<'LINES'
!(defun price (qty) (* qty 10))
!(defun price (qty) (if (minusp qty) (error "negative quantity ~a" qty) (* qty 12)))
!(defun order (qty) (restart-case (price qty) (use-zero () :report "Use 0" 0)))
!(order -3)
!0
!(defvar *orders* 0)
!(incf *orders*)
!(defparameter *customer* (read-line))
Ada
!(list (price 5) *orders* *customer*)
LINES
for _ in $(seq 1 600); do
  grep -q '=> (60 1 "Ada")' "$session/session.lisp" 2>/dev/null && break
  sleep 0.5
done
cat "$work/first.txt"

echo
echo "### 2. kill -9 the harness and its image (no --save, no core)"
victims="$(descendants "$pid") $pid"
kill -9 $victims 2>/dev/null || true
exec 3>&-
wait "$pid" 2>/dev/null || true
ls "$session"

echo
echo "### 3. The log it left (session.lisp)"
cat "$session/session.lisp"

echo
echo "### 4. --replay: the session rebuilt in a fresh image"
printf '%s\n' '!(list (price 5) *orders* *customer*)' '!(order -3)' '!(length *history*)' |
  "$MICRO_HOME/bin/micro" --replay "$session" 2>&1

echo
echo "### 5. --replay --definitions: definitions only, side effects not repeated"
printf '%s\n' '!(list (price 5) *orders* *customer*)' |
  "$MICRO_HOME/bin/micro" --replay "$session" --definitions 2>&1

echo
echo "### 6. The notes the two replays left at the end of the log"
grep -A1 '^;;@note' "$session/session.lisp"
rm -rf "$work"
