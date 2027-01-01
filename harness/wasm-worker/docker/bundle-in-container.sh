#!/usr/bin/env bash
# In the toolchain container after build-miser.sh (build.ps1 of the web worker demos): what
# `cl-repo bundle --target emscripten/wasm32` does in their build.sh. On Windows that command
# fails (cl-repository#672); this file goes when it works there.
#
# Loads SYSTEM on Miser's WebAssembly VM and saves its world, with the VM for a web worker and
# what the file AFTER_LOAD of the demo writes. From the environment:
#   SYSTEM      the system to load
#   ROOTS       what JavaScript calls by name: "my-app:start my-app:entry"; needed when the
#               world is stripped
#   AFTER_LOAD  a file of the demo that is loaded before the world is saved, or nothing
#   LEVEL       the stripping level, 3 by default
#   NAME        the world is NAME.mir, app.mir by default
#   BUNDLE      the directory to write, $W/bundle by default
#   LOG         a file for what the VM said
# /app is the demo and /deps the exported Lisp sources and Miser's ASDF, both read-only. The
# sources are copied first: cl-unicode writes generated files next to its own.
set -euo pipefail
M=${M:-/build/miser}
W=${W:-/build/bundle}
APP=${APP:-/app}
DEPS=${DEPS:-/deps}
NAME=${NAME:-app}
BUNDLE=${BUNDLE:-$W/bundle}
mkdir -p "$W/fasl"
wasm() { node "$M/build/miser.js" --control-stack-size 16 "$M/build/miser.mir" "$@"; }
logged() { "$@" > "$W/log.txt" 2>&1 || { tail -40 "$W/log.txt"; exit 1; }; }

rm -rf "$W/systems" "$BUNDLE" && cp -Rp "$DEPS/systems" "$W/systems" && mkdir -p "$BUNDLE"
[[ -s "$W/asdf.tape" ]] || logged wasm -e "(compile-file \"$DEPS/miser-asdf/asdf.lisp\" :output-file \"$W/asdf.tape\")"
after=()
[[ -z "${AFTER_LOAD:-}" ]] || after=(-l "$APP/$AFTER_LOAD")
t0=$(date +%s)
logged wasm \
  -e "(push #p\"$M/build/modules/\" miser-ext:*module-directories*)" \
  -e "(defvar *bundle-directory* \"$BUNDLE/\")" -l "$W/asdf.tape" \
  -e "(asdf:initialize-source-registry '(:source-registry (:tree \"$W/systems/\") (:directory \"$APP/\") :ignore-inherited-configuration))" \
  -e "(asdf:initialize-output-translations '(:output-translations (t (\"$W/fasl/\" :**/ :*.*.*)) :ignore-inherited-configuration))" \
  -e "(asdf:load-system \"${SYSTEM:?}\")" ${after[@]+"${after[@]}"} \
  -e "(miser-exe:save-the-world \"$BUNDLE/$NAME.mir\" :keep-functions '(${ROOTS:-}) :level ${LEVEL:-3} :exit t)"
cp "$M/build/miser-worker.js" "$M/build/miser-worker.wasm" "$BUNDLE/"
echo "$SYSTEM: loaded on the wasm VM and saved in $(( $(date +%s) - t0 )) s"
[[ -z "${AFTER_LOAD:-}" ]] || { grep -v -E '^ *$|WARNING:' "$W/log.txt" || true; } | tail -n 4
[[ -z "${LOG:-}" ]] || cp "$W/log.txt" "$LOG"
