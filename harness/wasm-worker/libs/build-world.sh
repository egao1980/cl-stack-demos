#!/usr/bin/env bash
# Inside the toolchain container: build application worlds ON the WebAssembly
# VM (Miser's stock `make wasm` build under Node), with stack libraries loaded
# through ASDF, so read-time features are the target's (:wasm32 :emscripten).
# Then save them at their stripping levels, and report sizes.
#   /libs   this directory (read-only)
#   /hello  the hello-world sources
#   /deps   systems/ (the cl-repo source closure) and miser-asdf/asdf.lisp
# Output in /out/libs/: app-eval-l0.mir (evaluates forms, compiler kept) and
# app-json-l{1,2,3}.mir (JSON requests), all with the ten libraries; sizes.txt.
set -euo pipefail
M=/build/miser
mkdir -p /build/wasm-modules /build/wasm-fasl /out/libs
cd "$M"
wasm() { node build/miser.js --control-stack-size 16 "$@"; }

if [[ ! -s /build/wasm-modules/asdf.tape ]]; then
  t0=$(date +%s)
  wasm build/miser.mir -e '(compile-file "/deps/miser-asdf/asdf.lisp" :output-file "/build/wasm-modules/asdf.tape")' > /build/asdf-compile.log 2>&1 \
    || { tail -30 /build/asdf-compile.log; exit 1; }
  echo "ASDF compiled on the wasm VM in $(( $(date +%s) - t0 )) s: $(stat -c %s /build/wasm-modules/asdf.tape) bytes"
fi

# Load the libraries and both apps; save a base world with the usual command line.
t0=$(date +%s)
wasm build/miser.mir -l /build/wasm-modules/asdf.tape -l /libs/load-libs.lisp \
  -l /hello/app.lisp -l /hello/app-json.lisp \
  -e '(miser-exe:save-the-world "/build/base-libs.mir" :exit t)' \
  > /build/base-libs.log 2>&1 || { tail -60 /build/base-libs.log; exit 1; }
echo "libraries loaded and the base world saved on the wasm VM in $(( $(date +%s) - t0 )) s"
cat /out/libs-report.txt

# derive OUT FUNCTION LEVEL: save a world from the base, stripped but for what FUNCTION,
# which JavaScript calls by name, needs.
derive() {
  wasm /build/base-libs.mir -e "(miser-exe:save-the-world \"/out/libs/$1.mir\" :keep-functions '($2) :level $3 :exit t)" \
    > "/build/$1.log" 2>&1 || { echo "$1: save FAILED"; tail -20 "/build/$1.log"; return 1; }
}
derive app-eval-l0 wasm-hello:serve 0
for level in 1 2 3; do derive "app-json-l$level" wasm-hello-json:serve "$level"; done

echo "OS probes on the wasm VM (libs/probe.lisp):"
wasm /build/base-libs.mir -l /libs/probe.lisp

echo "UI probe on the wasm VM (libs/probe-ui.lisp): a ui-protocol run and ui-wire's two ends, stepped by hand:"
wasm /build/base-libs.mir -l /libs/probe-ui.lisp 2>&1 | grep -v -E '^(STYLE-)?WARNING' 

cd /out/libs
for f in *.mir; do
  printf '%-18s raw %9d  gzip %9d  brotli %9d\n' "$f" "$(stat -c %s "$f")" "$(gzip -9 -c "$f" | wc -c)" "$(brotli -q 11 -c "$f" | wc -c)"
done | tee sizes.txt
