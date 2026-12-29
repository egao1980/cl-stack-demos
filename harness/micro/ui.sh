#!/bin/sh
# Offline exercise of the shared Micro UI on the calling thread.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
cd "${MICRO_HOME:-$here/../../../../cl-stack-micro}"
export MICRO_UI_RESULT="$here/ui-output.txt"
cl-repo run -- sbcl --noinform --non-interactive \
  --eval '(asdf:load-system "cl-stack-micro/tui")' \
  --eval '(asdf:load-system "cl-stack-micro/web")' \
  --load "$here/src/ui.lisp" \
  --eval '(micro-ui-demo:demo (uiop:getenv "MICRO_UI_RESULT")
                             :iup (equal "1" (uiop:getenv "MICRO_UI_IUP")))'
tail -n 3 "$MICRO_UI_RESULT"
