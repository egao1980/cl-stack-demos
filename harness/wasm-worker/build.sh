#!/usr/bin/env bash
# build.sh -- build.ps1 without Docker, on macOS or Linux: build the worlds, test the sites
# under Node.js, measure them in a headless browser.
#
#   MISER=<checkout> [VIDEO=1] ./build.sh
#
# What it takes from the environment is in bundle.sh.
#
# Needs: cl-repo 0.59.0, Node 22, brotli, perl, Chrome. Output: work/out, and the committed
# demo-output.txt and measurements/, and with VIDEO=1 hello.mp4.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=bundle.sh
source "$here/bundle.sh"
S=harness-demos-wasm-worker
export NODE_NO_WARNINGS=1
{
  bundle $S "$build/app"
  for level in 1 2 3; do bundle $S/json "$build/json-$level" --strip-level "$level"; done
  bundle $S/eval-libs "$build/eval-libs"
  echo "the world with the ten libraries, by what it is for and the stripping level:"
  for f in "$build"/eval-libs/app-eval-libs.mir "$build"/json-{1,2,3}/app-json.mir; do
    printf '%-26s raw %9d  gzip %9d  brotli %9d\n' "${f#"$build/"}" "$(( $(wc -c < "$f") ))" "$(( $(gzip -9 -c "$f" | wc -c) ))" "$(( $(brotli -q 11 -c "$f" | wc -c) ))"
  done
} | tee "$out/bundle.txt"
SAID=100000 bundle $S/probes "$build/probes" > "$build/probes.txt"
sed -n '/^OS probes/,/^end of the probes/p' "$build/probes.txt" | tee "$out/probes.txt"
grep -q '^end of the probes' "$out/probes.txt"

export HELLO=$here/hello OUT=$out BUNDLE=$build/app
EXTRA_WORLDS="app-json.mir=$build/json-3/app-json.mir" bash "$HELLO/build.sh" | tee "$out/build-site.txt"
SITE_NAME=site-big EXTRA_WORLDS="app-eval-libs.mir=$build/eval-libs/app-eval-libs.mir" bash "$HELLO/build.sh" | tee "$out/build-site-big.txt"

mkdir -p "$here/measurements"
: > "$out/browser.txt"
for run in site:app site:app-json site-big:app-eval-libs; do
  world=${run#*:}
  {
    printf '\n== browser: %s.mir in a web worker (headless %s)\n' "$world" "$(basename "$BROWSER")"
    node --experimental-websocket "$HELLO/measure.js" "$out/${run%:*}" "$out" "$world.mir" "$BROWSER" 2>&1 | grep -v '^measurements: '
  } | tee -a "$out/browser.txt"
  cp "$out/measurements-$world.json" "$here/measurements/$world.json"
done
{
  built_from
  printf '\n== the worlds, with cl-repo\n'; cat "$out/bundle.txt"
  printf '\n== what works on the WebAssembly VM, under Node.js\n'; cat "$out/probes.txt"
  printf '\n== site: sizes, and the Node smoke test of each world\n'; cat "$out/build-site.txt"
  printf '\n== site-big: the world with the ten libraries, ASDF and the compiler\n'; cat "$out/build-site-big.txt"
  sed 's|http://127\.0\.0\.1:[0-9]*/|http://127.0.0.1:<port>/|' "$out/browser.txt"
} > "$here/demo-output.txt"
video hello.mp4 frames-app
echo "wrote $here/demo-output.txt"
