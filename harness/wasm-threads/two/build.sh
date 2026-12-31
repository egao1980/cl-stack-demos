#!/usr/bin/env bash
# Inside the toolchain container, after docker/build-miser.sh:
#   1. run the fiber and thread probes under Node, on the stock VM and on the
#      VM linked with pthreads;
#   2. save the two-image world with the native Miser;
#   3. link the VM for a web worker twice (stock, and with pthreads), with
#      worker_main.c in place of main.c, and copy the page.
# /two and /probes hold these sources (read-only), /out receives site/.
set -euo pipefail
M=/build/miser
SITE=/out/site
rm -rf "$SITE" && mkdir -p "$SITE"
cd "$M"
lf() { sed 's/\r$//' "$1" > "/tmp/$(basename "$1")"; echo "/tmp/$(basename "$1")"; }

echo "== fibers on the stock wasm VM under Node (probes/fibers.lisp)"
node /build/vm-stock/miser.js build/miser.mir -l "$(lf /probes/fibers.lisp)"
echo
echo "== threads on the stock wasm VM under Node (probes/threads.lisp)"
node /build/vm-stock/miser.js build/miser.mir -l "$(lf /probes/threads.lisp)"
echo
echo "== threads on the wasm VM linked with -pthread, under Node (probes/threads.lisp)"
if [[ -s /build/vm-pthread/miser.js ]]; then
  timeout 300 node /build/vm-pthread/miser.js build/miser.mir -l "$(lf /probes/threads.lisp)"
else
  echo "no pthreads VM: the link failed (see the build section)"
fi

build/miser -e '(require "miser-thread")' -e '(require "miser-fiber")' -l "$(lf /two/app.lisp)" \
  -e "(miser-exe:save-the-world \"$SITE/app.mir\" :toplevel 'wasm-two:serve-one :exit t)"

VM_SRC=$(ls src/vm/*.c | grep -v '/main\.c$')
link() { # link OUTPUT EXTRA-FLAGS...
  local out=$1; shift
  # shellcheck disable=SC2086
  emcc -std=c11 -Wall -Wextra -O2 -DMISER_NO_FFI -DMISER_VERSION='"spike"' -Isrc/vm \
    $VM_SRC /two/worker_main.c "$@" \
    -sENVIRONMENT=worker,node -sMODULARIZE=1 -sEXPORT_NAME=createMiser \
    -sALLOW_MEMORY_GROWTH -sSTACK_SIZE=2MB -sFORCE_FILESYSTEM -sEXIT_RUNTIME=0 \
    -sEXPORTED_FUNCTIONS=_main,_miser_boot,_miser_run \
    -sEXPORTED_RUNTIME_METHODS=ccall,FS,HEAPU8 \
    -o "$SITE/$out"
}
link miser.js
link miser-pthread.js -pthread -Wno-pthreads-mem-growth -sPTHREAD_POOL_SIZE=4
cp /two/index.html /two/worker.js "$SITE/"

echo
echo "== site: sizes"
cd "$SITE"
for f in miser.js miser.wasm miser-pthread.js miser-pthread.wasm app.mir; do
  printf '%-20s raw %9d  gzip %9d  brotli %9d\n' "$f" "$(stat -c %s "$f")" "$(gzip -9 -c "$f" | wc -c)" "$(brotli -q 11 -c "$f" | wc -c)"
done
