#!/usr/bin/env bash
# Inside the toolchain container, after build-miser.sh: build the two pages.
#   /proj  this project (read-only): repl/, todo/, vm/, world/, tools/
#   /deps  systems/ (the cl-repo source closure) and miser-asdf/asdf.lisp
#   /out   receives site/repl and site/todo (what a static host serves),
#          site.packed/ (their .br and .gz copies, for the local server) and worlds/
#   /build the container volume with the Miser build
# TODO_LEVEL: the stripping level of the to-do world (default 3).
set -euo pipefail
M=/build/miser
SITE=/out/site
PACKED=/out/site.packed
LEVEL="${TODO_LEVEL:-3}"
rm -rf "$SITE" "$PACKED" /out/worlds
mkdir -p "$SITE/repl" "$SITE/todo" "$PACKED" /out/worlds /build/wasm-modules /build/wasm-fasl
cd "$M"
wasm() { node build/miser.js --control-stack-size 16 "$@"; }

# 1. The VM for a web worker: Miser's sources with vm/worker_main.c in place of main.c.
VM_SRC=$(ls src/vm/*.c | grep -v '/main\.c$')
# shellcheck disable=SC2086
emcc -std=c11 -Wall -Wextra -O2 -DMISER_NO_FFI -DMISER_VERSION='"pages"' -Isrc/vm \
  $VM_SRC /proj/vm/worker_main.c \
  -sENVIRONMENT=worker,node -sMODULARIZE=1 -sEXPORT_NAME=createMiser \
  -sALLOW_MEMORY_GROWTH -sSTACK_SIZE=2MB -sFORCE_FILESYSTEM -sEXIT_RUNTIME=0 \
  -sEXPORTED_FUNCTIONS=_main,_miser_boot,_miser_run \
  -sEXPORTED_RUNTIME_METHODS=ccall,FS,HEAPU8 \
  -o /out/worlds/miser.js
echo "VM linked for a web worker"

# 2. Page one, the REPL world: saved by the native Miser, evaluator kept.
build/miser -l /proj/repl/app.lisp \
  -e "(miser-exe:save-the-world \"/out/worlds/repl.mir\" :toplevel 'wasm-hello:serve-one :exit t)"
echo "repl world saved by the native Miser, not stripped"

# 3. Page two, the to-do world: the libraries are loaded through ASDF on the wasm VM.
if [[ ! -s /build/wasm-modules/asdf.tape ]]; then
  t0=$(date +%s)
  wasm build/miser.mir -e '(compile-file "/deps/miser-asdf/asdf.lisp" :output-file "/build/wasm-modules/asdf.tape")' > /build/asdf-compile.log 2>&1 \
    || { tail -30 /build/asdf-compile.log; exit 1; }
  echo "ASDF compiled on the wasm VM in $(( $(date +%s) - t0 )) s"
fi
t0=$(date +%s)
wasm build/miser.mir -l /build/wasm-modules/asdf.tape -l /proj/world/load-libs.lisp -l /proj/todo/app.lisp \
  -e '(miser-exe:save-the-world "/build/todo-base.mir" :exit t)' \
  > /build/todo-base.log 2>&1 || { tail -60 /build/todo-base.log; exit 1; }
grep -E '^loaded ' /build/todo-base.log
echo "libraries and the app loaded and the base world saved on the wasm VM in $(( $(date +%s) - t0 )) s"
for level in 0 1 2 3; do
  wasm /build/todo-base.mir -e "(miser-exe:save-the-world \"/out/worlds/todo-l$level.mir\" :toplevel 'wasm-todo:serve-one :level $level :exit t)" \
    > "/build/todo-l$level.log" 2>&1 || { echo "to-do world, level $level: save FAILED"; tail -20 "/build/todo-l$level.log"; }
done
echo "to-do world by stripping level (raw, gzip -9, brotli -q 11):"
for f in /out/worlds/todo-l*.mir; do
  printf '  %-12s %9d %9d %9d\n' "$(basename "$f")" "$(stat -c %s "$f")" "$(gzip -9 -c "$f" | wc -c)" "$(brotli -q 11 -c "$f" | wc -c)"
done
echo "the page uses level $LEVEL"

# 4. The two sites. A world travels gzipped and the worker unpacks it: a static host
#    sends a file of a type it does not know as it is.
for app in repl todo; do
  cp /out/worlds/miser.js /out/worlds/miser.wasm /proj/vm/worker.js /proj/vm/sw.js "$SITE/$app/"
  cp "/proj/$app/index.html" "/proj/$app/manifest.webmanifest" "/proj/$app/icon.svg" "$SITE/$app/"
done
gzip -9 -n -c /out/worlds/repl.mir > "$SITE/repl/repl.mir.gz"
gzip -9 -n -c "/out/worlds/todo-l$LEVEL.mir" > "$SITE/todo/todo.mir.gz"
# The view end of the wire comes from the ui-wire package itself.
cp /deps/systems/ui-wire/js/wire-view.js /deps/systems/ui-wire/js/dom-view.js "$SITE/todo/"

for app in repl todo; do
  cd "$SITE/$app"
  # The service worker's cache is named after the build: a new world or VM is a new cache.
  others=$(ls | grep -v '^sw\.js$')
  files=$(echo "$others" | sed "s/.*/'&'/" | paste -sd, -)
  # shellcheck disable=SC2086
  sed -i -e "s/APP_NAME/wasm-pages-$app/" -e "s/BUILD_ID/$(cat $others | sha256sum | cut -c1-12)/" \
         -e "s/APP_FILES/$files/" sw.js
  mkdir -p "$PACKED/$app"
  echo "$app: what the browser downloads (raw, gzip -9, brotli -q 11)"
  total_raw=0; total_gz=0; total_br=0
  for f in *; do
    raw=$(stat -c %s "$f")
    case "$f" in
      # A file that is gzip already gains nothing: it is sent as it is.
      *.gz) gz=$raw; br=$raw ;;
      *) gzip -9 -k -c "$f" > "$PACKED/$app/$f.gz"
         brotli -q 11 -c "$f" > "$PACKED/$app/$f.br"
         gz=$(stat -c %s "$PACKED/$app/$f.gz"); br=$(stat -c %s "$PACKED/$app/$f.br") ;;
    esac
    printf '  %-22s %9d %9d %9d\n' "$f" "$raw" "$gz" "$br"
    total_raw=$((total_raw + raw)); total_gz=$((total_gz + gz)); total_br=$((total_br + br))
  done
  printf '  %-22s %9d %9d %9d\n' "total" "$total_raw" "$total_gz" "$total_br"
done

# 5. Smoke test under Node of the files the browser worker loads.
node /proj/tools/node-smoke.js "$SITE"
