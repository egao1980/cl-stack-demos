#!/usr/bin/env bash
# In the toolchain container after ../wasm-worker/docker/build-miser.sh (build.ps1), where
# there is no cl-repo: what `cl-repo bundle --target emscripten/wasm32` does in build.sh.
# Loads the application on Miser's WebAssembly VM and saves its world, stripped ($W/bundle)
# and whole ($W/whole), each with the worker VM and the JavaScript of the loaded systems.
# Then build-site.sh.
# /app is this demo (read-only), /deps the exported Lisp sources and Miser's ASDF (read-only).
# The sources are copied first: cl-unicode writes generated files next to its own.
set -euo pipefail
M=/build/miser
W=/build/web-worker-canvas
mkdir -p "$W/fasl"
wasm() { node "$M/build/miser.js" --control-stack-size 16 "$@"; }
logged() { "$@" > "$W/log.txt" 2>&1 || { tail -40 "$W/log.txt"; exit 1; }; }

if [[ ! -s "$W/asdf.tape" ]]; then
  logged wasm "$M/build/miser.mir" -e "(compile-file \"/deps/miser-asdf/asdf.lisp\" :output-file \"$W/asdf.tape\")"
fi
rm -rf "$W/systems" && cp -Rp /deps/systems "$W/systems"
t0=$(date +%s)
for level in 3 0; do
  out=$W/bundle
  [[ $level == 3 ]] || out=$W/whole
  rm -rf "$out" && mkdir -p "$out"
  logged wasm "$M/build/miser.mir" \
    -e "(push #p\"$M/build/modules/\" miser-ext:*module-directories*)" \
    -e "(defvar *bundle-directory* \"$out/\")" -l "$W/asdf.tape" \
    -e "(asdf:initialize-source-registry '(:source-registry (:tree \"$W/systems/\") (:directory \"/app/\") :ignore-inherited-configuration))" \
    -e "(asdf:initialize-output-translations '(:output-translations (t (\"$W/fasl/\" :**/ :*.*.*)) :ignore-inherited-configuration))" \
    -e '(asdf:load-system "harness-demos-web-worker-canvas")' -l /app/web/js-modules.lisp \
    -e "(miser-exe:save-the-world \"$out/app.mir\" :keep-functions '(web-worker-canvas:start web-worker-canvas:entry) :level $level :exit t)"
  cp "$M/build/miser-worker.js" "$M/build/miser-worker.wasm" "$out/"
done
echo "loaded on the wasm VM and saved twice in $(( $(date +%s) - t0 )) s:"
tail -6 "$W/log.txt"
APP=/app BUNDLE=$W/bundle WHOLE=$W/whole OUT=/out bash <(sed 's/\r$//' /app/web/build-site.sh)
