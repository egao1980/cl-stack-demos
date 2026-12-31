#!/usr/bin/env bash
# Inside the toolchain container: native Miser (interpreter only, no libffi)
# to build the release world, then the VMs for Node (`make wasm`) and for a web worker.
# /src is the read-only export of the Miser checkout, /build a container volume.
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
t1=$(date +%s)
echo "native release: $((t1-t0)) s"
ls -l build/miser build/miser-vm build/miser.mir
build/miser -e '(progn (format t "~a ~a ~a~%" (lisp-implementation-type) (lisp-implementation-version) (machine-type)) (print (+ 20 22)) (terpri))'
make wasm > /build/wasm.log 2>&1 || { tail -40 /build/wasm.log; exit 1; }
t2=$(date +%s)
echo "make wasm: $((t2-t1)) s"
ls -l build/miser.js build/miser.wasm
make wasm-worker > /build/wasm-worker.log 2>&1 || { tail -40 /build/wasm-worker.log; exit 1; }
ls -l build/miser-worker.js build/miser-worker.wasm
node --version
node build/miser.js build/miser.mir -e '(progn (format t "~a ~a ~a ~s~%" (lisp-implementation-type) (lisp-implementation-version) (machine-type) (intersection (quote (:wasm32 :emscripten :unix :miser-jit)) *features*)) (print (+ 20 22)) (terpri))'
