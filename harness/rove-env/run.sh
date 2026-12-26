#!/usr/bin/env bash
# The demo on SBCL and ABCL; the compiler's lines are cut.
set -uo pipefail
cd "$(dirname "$0")"
status=0
for lisp in sbcl-bin abcl-bin; do
  out="$(cl-repo run -- ros -L "$lisp" +Q run -- --eval '(require :asdf)' \
    --eval '(asdf:load-system :harness-demos-rove-env)' \
    --eval '(uiop:quit (if (harness-demos-rove-env:run-demos) 0 1))' 2>&1 </dev/null)" || status=1
  sed -n '/^rove 0/,$p' <<<"$out" | grep -vE '^; |^WARNING' | sed -E 's/  log: .*//'
  echo
done
exit $status
