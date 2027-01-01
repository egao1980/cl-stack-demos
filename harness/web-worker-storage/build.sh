#!/usr/bin/env bash
# build.sh -- build.ps1 without Docker, on macOS or Linux: build the notes application for
# the browser, test and measure it in a headless browser.
#
#   MISER=<checkout> [VIDEO=1] ./build.sh
#
# What it takes from the environment is in ../wasm-worker/bundle.sh.
#
# Needs: cl-repo 0.59.0, Node 22, brotli, perl, Chrome. Output: work/out/site, and the committed
# demo-output.txt and measurements.json, and with VIDEO=1 notes.mp4.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../wasm-worker/bundle.sh
source "$here/../wasm-worker/bundle.sh"
SAID=4 bundle harness-demos-web-worker-storage "$build/bundle" | tee "$out/bundle.txt"

APP=$here BUNDLE=$build/bundle OUT=$out bash "$here/web/build-site.sh" | tee "$out/build-site.txt"
NODE_NO_WARNINGS=1 node --experimental-websocket "$here/web/measure.js" "$out/site" "$out" "$BROWSER" 2>&1 | tee "$out/browser.txt"
cp "$out/measurements.json" "$here/measurements.json"
{
  built_from
  printf '\n== the world, with cl-repo\n'; cat "$out/bundle.txt"
  printf '\n== the site\n'; cat "$out/build-site.txt"
  printf '\n== the page in a headless browser (%s)\n' "$(basename "$BROWSER")"; cat "$out/browser.txt"
} > "$here/demo-output.txt"
video notes.mp4
echo "wrote $here/demo-output.txt"
