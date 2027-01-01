#!/usr/bin/env bash
# In the toolchain container after ../wasm-worker/docker/build-miser.sh (build.ps1): what
# `cl-repo bundle --target emscripten/wasm32` does in build.sh. On Windows that command fails
# (cl-repository#672); this file goes when it works there.
# Loads the application on Miser's WebAssembly VM and saves its stripped world with the worker
# VM and the JavaScript of the loaded systems. Then build-site.sh.
# /app is this demo, /deps the exported Lisp sources and Miser's ASDF, both read-only.
# The sources are copied first: cl-unicode writes generated files next to its own.
set -euo pipefail
M=/build/miser
W=/build/web-worker-drawn-ui
rm -rf "$W" && mkdir -p "$W/fasl" "$W/bundle"
cp -R /deps/systems "$W/systems"
wasm() { node "$M/build/miser.js" --control-stack-size 16 "$M/build/miser.mir" "$@"; }
logged() { "$@" > "$W/log.txt" 2>&1 || { tail -40 "$W/log.txt"; exit 1; }; }

t0=$(date +%s)
logged wasm -e "(compile-file \"/deps/miser-asdf/asdf.lisp\" :output-file \"$W/asdf.tape\")"
logged wasm \
  -e "(push #p\"$M/build/modules/\" miser-ext:*module-directories*)" \
  -e "(defvar *bundle-directory* \"$W/bundle/\")" -l "$W/asdf.tape" \
  -e "(asdf:initialize-source-registry '(:source-registry (:tree \"$W/systems/\") (:directory \"/app/\") :ignore-inherited-configuration))" \
  -e "(asdf:initialize-output-translations '(:output-translations (t (\"$W/fasl/\" :**/ :*.*.*)) :ignore-inherited-configuration))" \
  -e '(asdf:load-system "harness-demos-web-worker-drawn-ui")' -l /app/web/js-modules.lisp \
  -e "(miser-exe:save-the-world \"$W/bundle/app.mir\" :keep-functions '(web-worker-drawn-ui:start web-worker-drawn-ui:entry) :level 3 :exit t)"
cp "$M/build/miser-worker.js" "$M/build/miser-worker.wasm" "$W/bundle/"
echo "loaded on the wasm VM and saved in $(( $(date +%s) - t0 )) s; what the VM said last:"
tail -6 "$W/log.txt"
echo
echo "== the site"
APP=/app BUNDLE=$W/bundle OUT=/out bash <(sed 's/\r$//' /app/web/build-site.sh)
