#!/usr/bin/env bash
# Inside the toolchain container: native Miser (interpreter only, no libffi)
# with its modules, the stock `make wasm` VM for Node, and the same VM linked
# with Emscripten pthreads. /src is the read-only export of the Miser checkout,
# /build a container volume.
set -euo pipefail
rm -rf /build/miser && mkdir -p /build/miser
cp -R /src/. /build/miser/
cd /build/miser
# A Windows export may carry CRLF; the build wants LF.
if grep -qU $'\r' Makefile; then
  find . -type f \( -name '*.c' -o -name '*.h' -o -name '*.lisp' -o -name '*.sh' -o -name Makefile -o -name '*.mk' -o -name '*.def' -o -name '*.asd' \) -exec sed -i 's/\r$//' {} +
  echo "normalised CRLF"
fi
export MISER_VERSION=spike
t0=$(date +%s)
make JIT=0 FFI=0 release > /build/native.log 2>&1 || { tail -40 /build/native.log; exit 1; }
echo "native release (VM, world, modules): $(( $(date +%s) - t0 )) s"
ls build/modules/*.tape | xargs -n1 basename | paste -sd' ' -

t0=$(date +%s)
make wasm > /build/wasm.log 2>&1 || { tail -40 /build/wasm.log; exit 1; }
echo "make wasm (stock, single-threaded): $(( $(date +%s) - t0 )) s, $(stat -c %s build/miser.wasm) bytes wasm, $(stat -c %s build/miser.js) bytes js"
mkdir -p /build/vm-stock && cp build/miser.js build/miser.wasm /build/vm-stock/

# The same sources with pthreads. PROXY_TO_PTHREAD runs main() in a worker, so
# a blocking join is allowed; the pool makes pthread_create synchronous.
PTHREAD_LD="-pthread -sPROXY_TO_PTHREAD -sPTHREAD_POOL_SIZE=8 -sEXIT_RUNTIME=1"
if make wasm CFLAGS="-O2 -pthread" LDFLAGS="$PTHREAD_LD" > /build/wasm-pthread.log 2>&1; then
  echo "make wasm with -pthread: links as is"
else
  echo "make wasm with -pthread, as is: fails, first error:"
  grep -m1 -E '^emcc: error|: error:' /build/wasm-pthread.log | sed 's/^/  /'
fi
rm -rf /build/vm-pthread
t0=$(date +%s)
if make wasm CFLAGS="-O2 -pthread -Wno-pthreads-mem-growth" LDFLAGS="$PTHREAD_LD" > /build/wasm-pthread.log 2>&1; then
  echo "make wasm with -pthread -Wno-pthreads-mem-growth: links, $(( $(date +%s) - t0 )) s, $(stat -c %s build/miser.wasm) bytes wasm, $(stat -c %s build/miser.js) bytes js"
  mkdir -p /build/vm-pthread && cp build/miser.js build/miser.wasm /build/vm-pthread/
else
  echo "make wasm with -pthread -Wno-pthreads-mem-growth: FAILED"
  grep -E 'error|undefined' /build/wasm-pthread.log | head -20
fi
cp /build/vm-stock/miser.js /build/vm-stock/miser.wasm build/
node --version
emcc --version | head -1
