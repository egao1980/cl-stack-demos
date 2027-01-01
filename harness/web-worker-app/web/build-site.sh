#!/usr/bin/env bash
# After ../wasm-worker/docker/build-miser.sh in the toolchain container (build.ps1), or
# called by build.sh without one:
#   1. load the application on Miser's WebAssembly VM and save its world, stripped,
#   2. put the site together: page, worker, VM, world, app.toml and the JavaScript files
#      that the loaded systems registered,
#   3. check it for traces of the build machine, compress it, run node-test.js on it.
# APP is this demo (read-only), DEPS the Lisp sources and Miser's ASDF, M the built Miser, W
# for intermediate files, OUT receives site/ and site.packed/. TRACES is a pattern of what must not be in the site.
set -euo pipefail
APP=${APP:-/app}
DEPS=${DEPS:-/deps}
M=${M:-/build/miser}
W=${W:-/build/web-worker-app}
SITE=${OUT:-/out}/site
PACKED=$SITE.packed
rm -rf "$SITE" "$PACKED" "$W/fasl" && mkdir -p "$SITE/js" "$PACKED/js" "$W/fasl"

wasm() { node "$M/build/miser.js" --control-stack-size 16 "$@"; }
logged() { "$@" > "$W/log.txt" 2>&1 || { tail -40 "$W/log.txt"; exit 1; }; }

if [[ ! -s "$W/asdf.tape" ]]; then
  logged wasm "$M/build/miser.mir" -e "(compile-file \"$DEPS/miser-asdf/asdf.lisp\" :output-file \"$W/asdf.tape\")"
fi
t0=$(date +%s)
logged wasm "$M/build/miser.mir" \
  -e "(push #p\"$M/build/modules/\" miser-ext:*module-directories*)" \
  -e "(defvar *systems* #p\"$DEPS/systems/\")" -e "(defvar *app* #p\"$APP/\")" \
  -e "(defvar *fasls* #p\"$W/fasl/**/*.*\")" -e "(defvar *js-files* #p\"$W/js-files.txt\")" \
  -l "$W/asdf.tape" -l "$APP/web/world.lisp" \
  -e "(miser-exe:save-the-world \"$W/base.mir\" :exit t)"
echo "loaded on the wasm VM in $(( $(date +%s) - t0 )) s:"
tail -3 "$W/log.txt"
logged wasm "$W/base.mir" -e "(miser-exe:save-the-world \"$SITE/app.mir\"
  :keep-functions '(web-worker-app:start web-worker-app:entry) :level 3 :exit t)"
logged wasm "$W/base.mir" -l "$APP/web/probes.lisp" -e "(miser-exe:save-the-world \"$W/probes.mir\" :exit t)"

cp "$M/build/miser-worker.js" "$M/build/miser-worker.wasm" "$APP/web/index.html" "$APP/web/worker.js" "$APP/app.toml" "$SITE/"
names=()
while read -r file; do
  cp "$file" "$SITE/js/"
  names+=("'js/$(basename "$file")'")
done < "$W/js-files.txt"
(IFS=,; echo "importScripts(${names[*]});") > "$SITE/js/modules.js"
cat "$SITE/js/modules.js"

if grep -r -a -l -i -E "${TRACES:?}" "$SITE"; then
  echo "the site names the build machine"; exit 1
fi
echo "no trace of the build machine in the site"

cd "$SITE"
for f in app.mir miser-worker.wasm miser-worker.js js/*.js worker.js index.html app.toml; do
  gzip -9 -k -c "$f" > "$PACKED/$f.gz"
  brotli -q 11 -c "$f" > "$PACKED/$f.br"
  printf '%-18s raw %9d  gzip %9d  brotli %9d\n' "$f" "$(($(wc -c < "$f")))" "$(($(wc -c < "$PACKED/$f.gz")))" "$(($(wc -c < "$PACKED/$f.br")))"
done
node "$APP/web/node-test.js" "$SITE" "$W/probes.mir"
