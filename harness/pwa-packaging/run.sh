#!/bin/sh
# Build, describe and package the application, then use the packages in a browser.
#   MISER_DIR=... BROWSER=... ./run.sh
# MISER_DIR: a checkout of Miser with its WebAssembly VM built (make wasm wasm-worker).
set -eu
cd "$(dirname "$0")"
: "${MISER_DIR:?a checkout of Miser with its WebAssembly VM built}"
export MISER_DIR
cl-repo run -- sbcl --noinform --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-pwa-packaging")' \
  --eval '(uiop:quit (if (harness-demos-pwa-packaging:run-demos) 0 1))'
node ../web-worker-pwa/web/check-traces.js work/packages
node web/check.js work/packages/departures-1.0.0-pwa work/packages/departures-1.1.0-pwa work
ffmpeg -loglevel error -y -framerate 8 -i work/frames/f%04d.png -vf scale=900:-2 \
  -c:v libx264 -pix_fmt yuv420p -crf 30 -movflags +faststart departures-pwa.mp4
