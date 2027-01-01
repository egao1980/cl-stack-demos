#!/usr/bin/env bash
# build.sh -- build.ps1 without Docker, on macOS or Linux: build the two pages, test them under
# Node.js, measure them in a headless browser.
#
#   MISER=<checkout> [VIDEO=1] ./build.sh
#
# What it takes from the environment is in ../wasm-worker/bundle.sh.
#
# Needs: cl-repo 0.59.0, Node 22, brotli, perl, Chrome. Output: work/out, and the committed
# demo-output.txt and measurements/, and with VIDEO=1 repl.mp4 and todo.mp4.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../wasm-worker/bundle.sh
source "$here/../wasm-worker/bundle.sh"
S=harness-demos-wasm-pages
export NODE_NO_WARNINGS=1
{
  bundle $S/repl "$build/repl"
  SAID=2 bundle $S/todo "$build/todo"
} | tee "$out/bundle.txt"
PROJECT=$here REPL=$build/repl TODO=$build/todo OUT=$out bash "$here/tools/build-site.sh" | tee "$out/build-site.txt"

: > "$out/browser.txt"
for app in repl todo; do
  {
    printf '\n== browser: the %s page (headless %s)\n' "$app" "$(basename "$BROWSER")"
    node --experimental-websocket "$here/tools/measure.js" $app "$out/site" "$out" --browser "$BROWSER" 2>&1 | grep -v '^measurements: '
  } | tee -a "$out/browser.txt"
  cp "$out/measurements-$app.json" "$here/measurements/$app.json"
  video $app.mp4 frames-$app
done
{
  built_from
  printf '\n== the two worlds, with cl-repo\n'; cat "$out/bundle.txt"
  printf '\n== the two sites, and the Node smoke test of each\n'; cat "$out/build-site.txt"
  sed 's|http://127\.0\.0\.1:[0-9]*/|http://127.0.0.1:<port>/|' "$out/browser.txt"
} > "$here/demo-output.txt"
echo "wrote $here/demo-output.txt"
