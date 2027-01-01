#!/usr/bin/env bash
# build.sh -- build.ps1 without Docker, on macOS or Linux: the worlds, the probes and suites
# under Node.js, and two pages in a headless browser.
#
#   MISER=<checkout> [MINUTES=10] ./build.sh
#
# What it takes from the environment is in ../wasm-worker/bundle.sh.
#
# MISER needs `make wasm-worker-threads` too. MINUTES is how long the mixed work runs.
#
# Needs: cl-repo 0.59.0, Node 22, brotli, perl, Chrome. Output: work/out, and the committed
# demo-output.txt, measurements.json and built-measurements.json.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../wasm-worker/bundle.sh
source "$here/../wasm-worker/bundle.sh"
S=harness-demos-wasm-threads
export NODE_NO_WARNINGS=1
for world in work octets two suites; do
  bundle $S/$world "$build/worlds/$world"
done | tee "$out/bundle.txt"
DEMO=$here M=$MISER WORLDS=$build/worlds OUT=$out bash "$here/built/build.sh" | tee "$out/build-site.txt"

: > "$out/browser.txt"
page() { # page TITLE SCRIPT SITE JSON [ARGUMENT]
  { printf '\n== browser: %s (headless %s)\n' "$1" "$(basename "$BROWSER")"
    node --experimental-websocket "$here/$2" "$out/$3" "$out" "$BROWSER" ${5:+"$5"} 2>&1; } | tee -a "$out/browser.txt"
  cp "$out/$4" "$here/$4"
}
page 'threads in one image' built/measure.js built built-measurements.json "${MINUTES:-10}"
page 'two images in two web workers' two/measure.js two measurements.json
{
  built_from
  printf '\n== the worlds, with cl-repo\n'; cat "$out/bundle.txt" "$out/build-site.txt" "$out/browser.txt"
} > "$here/demo-output.txt"
echo "wrote $here/demo-output.txt"
