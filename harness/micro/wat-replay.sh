#!/bin/bash
# cl-stack-micro WAT replay demo (cl-stack-micro#34): a --wat session with a
# GC struct, a trap fixed in the debugger and a read_line answer; then the
# harness is killed with SIGKILL, and the session is rebuilt from session.wat
# with --wat --replay (full) and --wat --replay --definitions.
# - MICRO_HOME: a cl-stack-micro checkout, 0.11.0 or later (default: the workspace sibling).
# - No model call happens: every line is a ! line (WAT typed by the user).
#   The model settings below only let the harness start.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
MICRO_HOME=${MICRO_HOME:-$here/../../../../cl-stack-micro}
[ -x "$MICRO_HOME/bin/micro" ] || { echo "wat-replay.sh: no bin/micro under $MICRO_HOME" >&2; exit 2; }
export MICRO_BASE_URL=${MICRO_BASE_URL:-http://127.0.0.1:9} MICRO_MODEL=${MICRO_MODEL:-unused} MICRO_THEME=plain
unset MICRO_BACKEND ANTHROPIC_API_KEY

work=$(mktemp -d "${TMPDIR:-/tmp}/micro-wat-replay.XXXXXX")
session=$work/session
cd "$work"

descendants() { local p; for p in $(pgrep -P "$1"); do descendants "$p"; echo "$p"; done; }

echo "### 1. A WAT session: a struct type, a global, a trap fixed in place, a read_line answer"
mkfifo "$work/in"
"$MICRO_HOME/bin/micro" --wat --session-dir "$session" < "$work/in" > "$work/first.txt" 2>&1 &
pid=$!
exec 3> "$work/in"
cat >&3 <<'LINES'
!(type $point (struct (field $x i32) (field $y i32)))
!(global $orders (mut i32) (i32.const 0))
!(func $origin (result (ref $point)) (struct.new $point (i32.const 0) (i32.const 0)))
!(call $origin)
!(func $avg (param $sum i32) (param $n i32) (result i32) (i32.div_s (local.get $sum) (local.get $n)))
!(call $avg (i32.const 10) (i32.const 0))
!(func $avg (param $sum i32) (param $n i32) (result i32) (if (result i32) (i32.eqz (local.get $n)) (then (i32.const 0)) (else (i32.div_s (local.get $sum) (local.get $n)))))
!(restart-frame 0)
!(global.set $orders (i32.add (global.get $orders) (i32.const 1)))
!(global $len (mut i32) (i32.const 0))
!(global.set $len (call $read_line (i32.const 100) (i32.const 50)))
Ada
!(struct.new $point (global.get $orders) (global.get $len))
LINES
for _ in $(seq 1 600); do
  grep -q 'struct.new \$point (i32.const 1) (i32.const 3)' "$session/session.wat" 2>/dev/null && break
  sleep 0.5
done
cat "$work/first.txt"

echo
echo "### 2. kill -9 the harness (no --save)"
victims="$(descendants "$pid") $pid"
kill -9 $victims 2>/dev/null || true
exec 3>&-
wait "$pid" 2>/dev/null || true
ls "$session"

echo
echo "### 3. The log it left (session.wat)"
cat "$session/session.wat"

echo
echo "### 4. --wat --replay: the session rebuilt from a fresh start module"
printf '%s\n' '!(struct.new $point (global.get $orders) (global.get $len))' \
              '!(call $avg (i32.const 10) (i32.const 0))' |
  "$MICRO_HOME/bin/micro" --wat --replay "$session" 2>&1

echo
echo "### 5. --wat --replay --definitions: fields and modules only, instructions not run again"
printf '%s\n' '!(struct.new $point (global.get $orders) (global.get $len))' \
              '!(call $avg (i32.const 10) (i32.const 0))' |
  "$MICRO_HOME/bin/micro" --wat --replay "$session" --definitions 2>&1

echo
echo "### 6. The notes the two replays left at the end of the log"
grep -A1 '^;;@note' "$session/session.wat"
rm -rf "$work"
