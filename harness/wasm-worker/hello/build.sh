#!/usr/bin/env bash
# Inside the toolchain container, after docker/build-miser.sh:
#   1. save the hello world with the native Miser (app.lisp),
#   2. take the Miser VM for a web worker (`make wasm-worker`),
#   3. copy the page, compress, and smoke-test under Node the files the browser gets.
# /hello holds these sources (read-only), /out receives SITE (default site/).
# EXTRA_WORLDS="name.mir=/path ..." adds worlds built elsewhere (libs/build-world.sh).
set -euo pipefail
M=/build/miser
SITE="/out/${SITE_NAME:-site}"
PACKED="$SITE.packed"   # the .br and .gz of each file, served by serve.js
rm -rf "$SITE" "$PACKED" && mkdir -p "$SITE" "$PACKED"

cd "$M"
build/miser -l /hello/app.lisp \
  -e "(miser-exe:save-the-world \"$SITE/app.mir\" :exit t)"
for pair in ${EXTRA_WORLDS:-}; do cp "${pair#*=}" "$SITE/${pair%%=*}"; done

cp build/miser-worker.js build/miser-worker.wasm "$SITE/"
cp /hello/index.html /hello/worker.js /hello/sw.js /hello/manifest.webmanifest /hello/icon.svg "$SITE/"

cd "$SITE"
# The service worker's cache is named after the build: a new world or VM is a new cache.
worlds=$(ls *.mir | sed "s/.*/'&'/" | paste -sd, -)
sed -i -e "s/BUILD_ID/$(cat *.mir miser-worker.wasm miser-worker.js worker.js index.html | sha256sum | cut -c1-12)/" \
       -e "s/WORLD_FILES/$worlds/" sw.js
for f in miser-worker.js miser-worker.wasm *.mir; do
  gzip -9 -k -c "$f" > "$PACKED/$f.gz"
  brotli -q 11 -c "$f" > "$PACKED/$f.br"
  printf '%-18s raw %9d  gzip %9d  brotli %9d\n' "$f" "$(stat -c %s "$f")" "$(stat -c %s "$PACKED/$f.gz")" "$(stat -c %s "$PACKED/$f.br")"
done | tee "$SITE.sizes.txt"
node /hello/node-smoke.js "$SITE"
