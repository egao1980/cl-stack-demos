#!/usr/bin/env bash
# Inside the toolchain container: native Miser (interpreter only, no libffi) with its
# modules, `make wasm` for Node, and the two VMs for a web worker, without threads and
# with them, each with its tests. /src is the read-only export of the Miser checkout,
# /build a container volume.
set -euo pipefail
rm -rf /build/miser && mkdir -p /build/miser
cp -R /src/. /build/miser/
cd /build/miser
# A Windows export may carry CRLF; the build wants LF.
if grep -qU $'\r' Makefile; then
  find . -type f \( -name '*.c' -o -name '*.h' -o -name '*.js' -o -name '*.lisp' -o -name '*.sh' -o -name Makefile -o -name '*.mk' -o -name '*.def' -o -name '*.asd' \) -exec sed -i 's/\r$//' {} +
  echo "normalised CRLF"
fi
export MISER_VERSION=demo
step() { # step LABEL LOG COMMAND...
  local label=$1 log=/build/$2.log t0; shift 2
  t0=$(date +%s)
  "$@" > "$log" 2>&1 || { tail -40 "$log"; exit 1; }
  echo "$label: $(( $(date +%s) - t0 )) s"
}
step "native release (VM, world, modules)" native make JIT=0 FFI=0 release
step "make wasm, for Node" wasm make wasm
step "make test-wasm-worker" worker make JIT=0 FFI=0 test-wasm-worker
tail -1 /build/worker.log
step "make test-wasm-worker-threads" worker-threads make JIT=0 FFI=0 test-wasm-worker-threads
tail -1 /build/worker-threads.log
node --version
emcc --version | head -1
