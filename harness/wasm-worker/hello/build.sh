#!/usr/bin/env bash
# Inside the toolchain container, after docker/build-miser.sh:
#   1. save the hello world with the native Miser (app.lisp, SERVE-ONE as toplevel),
#   2. link the Miser VM for a web worker with worker_main.c in place of main.c,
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
  -e "(miser-exe:save-the-world \"$SITE/app.mir\" :toplevel 'wasm-hello:serve-one :exit t)"
for pair in ${EXTRA_WORLDS:-}; do cp "${pair#*=}" "$SITE/${pair%%=*}"; done

VM_SRC=$(ls src/vm/*.c | grep -v '/main\.c$')
# shellcheck disable=SC2086
emcc -std=c11 -Wall -Wextra -O2 -DMISER_NO_FFI -DMISER_VERSION='"spike"' -Isrc/vm \
  $VM_SRC /hello/worker_main.c \
  -sENVIRONMENT=worker,node -sMODULARIZE=1 -sEXPORT_NAME=createMiser \
  -sALLOW_MEMORY_GROWTH -sSTACK_SIZE=2MB -sFORCE_FILESYSTEM -sEXIT_RUNTIME=0 \
  -sEXPORTED_FUNCTIONS=_main,_miser_boot,_miser_run \
  -sEXPORTED_RUNTIME_METHODS=ccall,FS,HEAPU8 \
  -o "$SITE/miser.js"

cp /hello/index.html /hello/worker.js /hello/sw.js /hello/manifest.webmanifest /hello/icon.svg "$SITE/"

cd "$SITE"
# The service worker's cache is named after the build: a new world or VM is a new cache.
worlds=$(ls *.mir | sed "s/.*/'&'/" | paste -sd, -)
sed -i -e "s/BUILD_ID/$(cat *.mir miser.wasm miser.js worker.js index.html | sha256sum | cut -c1-12)/" \
       -e "s/WORLD_FILES/$worlds/" sw.js
for f in miser.js miser.wasm *.mir; do
  gzip -9 -k -c "$f" > "$PACKED/$f.gz"
  brotli -q 11 -c "$f" > "$PACKED/$f.br"
  printf '%-18s raw %9d  gzip %9d  brotli %9d\n' "$f" "$(stat -c %s "$f")" "$(stat -c %s "$PACKED/$f.gz")" "$(stat -c %s "$PACKED/$f.br")"
done | tee "$SITE.sizes.txt"
node /hello/node-smoke.js "$SITE"
