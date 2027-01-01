#!/bin/sh
# Test on SBCL, build and package the application, then use the package under Node.js and in
# a browser.
#   MISER_DIR=... BROWSER=... ./run.sh
# MISER_DIR: a checkout of Miser with its modules and its WebAssembly VM built (README.md).
set -eu
cd "$(dirname "$0")"
: "${MISER_DIR:?a checkout of Miser with its modules and its WebAssembly VM built}"
export MISER_DIR
package=work/packages/lisp-repl-0.1.0-pwa
quiet() { "$@" > work/log.txt 2>&1 || { tail -40 work/log.txt; exit 1; }; }
mkdir -p work

echo '== the evaluator and the program on SBCL: cl-repo test'
quiet cl-repo test
sed -n 's/^\(TOTAL .* skipped\).*/\1/p' work/log.txt

echo '== the world, and the package'
(cd packaging && cl-repo run -- sbcl --noinform --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-web-worker-repl-packaging")' \
  --eval '(harness-demos-web-worker-repl-packaging:package-repl)') > work/log.txt 2>&1 || { tail -40 work/log.txt; exit 1; }
(cd "$package" && find . -type f | sort | while read -r file; do printf '%12d  %s\n' "$(wc -c < "$file")" "${file#./}"; done)
echo "the world unpacked: $(gzip -dc "$package/app.mir.gz" | wc -c | tr -d ' ') bytes"
node ../web-worker-pwa/web/check-traces.js "$package"

echo '== the package under Node.js'
node web/node-test.js "$package"
echo '== the package in a headless browser'
node web/check.js "$package" work
ffmpeg -loglevel error -y -framerate 8 -i work/frames/f%04d.png -vf scale=900:-2 \
  -c:v libx264 -pix_fmt yuv420p -crf 30 -movflags +faststart repl.mp4
