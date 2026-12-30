#!/bin/sh
# Run from a disposable environment. Micro evaluates model replies as Lisp.
set -eu
cd "$(dirname "$0")"
: "${OPENAI_API_KEY:?Export OPENAI_API_KEY for the live OpenAI run}"
export MICRO_MISER=$(command -v miser)
test -x "$MICRO_MISER"
umask 077
MICRO_CAPTURE=$(mktemp -d "${TMPDIR:-/tmp}/micro-live.XXXXXXXX")
export MICRO_CAPTURE
echo "Captures and private log in $MICRO_CAPTURE"
cl-repo run -- ros -L miser/system +Q run -- \
  --eval '(asdf:load-system "harness-demos-micro-live")' \
  --eval '(micro-live:record (uiop:getenv "MICRO_CAPTURE") (uiop:getenv "MICRO_MISER"))' \
  --eval '(uiop:quit)' > "$MICRO_CAPTURE/driver.log" 2>&1
unset OPENAI_API_KEY
sh encode.sh "$MICRO_CAPTURE"
head -n 9 demo-output.txt
