#!/usr/bin/env bash
# In the toolchain container after ../wasm-worker/docker/build-miser.sh (build.ps1), or on
# the machine itself (build.sh, which sets the directories):
#   1. load the application on Miser's WebAssembly VM and save its world, whole and stripped,
#   2. put the site together: page, worker, VM, world, app.toml and the JavaScript files
#      that the loaded systems registered,
#   3. check it for traces of the build machine, compress it, run node-test.js on it.
# /app is this demo (read-only), /deps the Lisp sources and Miser's ASDF, /out receives
# site/ and site.packed/. TRACES is a pattern of what must not be in the site.
set -euo pipefail
M=${MISER:-/build/miser}
W=${WORK:-/build/web-worker-canvas}
APP=${APP:-/app}
DEPS=${DEPS:-/deps}
SITE=${OUT:-/out}/site
PACKED=$SITE.packed
rm -rf "$SITE" "$PACKED" && mkdir -p "$SITE/js" "$PACKED/js" "$W/fasl"

wasm() { node "$M/build/miser.js" --control-stack-size 16 "$@"; }
bytes() { echo $(( $(wc -c < "$1") )); }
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
tail -6 "$W/log.txt"
# The whole world, for node-test.js: the same tests must pass with nothing stripped.
logged wasm "$W/base.mir" -e "(miser-exe:save-the-world \"$W/whole.mir\"
  :keep-functions '(web-worker-canvas:start web-worker-canvas:entry) :level 0 :exit t)"
logged wasm "$W/base.mir" -e "(miser-exe:save-the-world \"$SITE/app.mir\"
  :keep-functions '(web-worker-canvas:start web-worker-canvas:entry) :level 3 :exit t)"

cp "$M/build/miser-worker.js" "$M/build/miser-worker.wasm" "$APP/app.toml" \
  "$APP"/web/{index.html,worker.js,page.js,tests.html} "$SITE/"
names=()
while read -r file; do
  cp "$file" "$SITE/js/"
  names+=("'js/$(basename "$file")'")
done < "$W/js-files.txt"
(IFS=,; echo "importScripts(${names[*]});") > "$SITE/js/modules.js"
cat "$SITE/js/modules.js"

cd "$SITE"
perl -pi -e 's/\r$//' *.js js/*.js *.html *.toml
if grep -r -a -l -i -E "${TRACES:?}" "$SITE"; then
  echo "the site names the build machine"; exit 1
fi
echo "no trace of the build machine in the site"

total_raw=0; total_br=0
for f in app.mir miser-worker.wasm miser-worker.js js/*.js worker.js page.js index.html tests.html app.toml; do
  gzip -9 -k -c "$f" > "$PACKED/$f.gz"
  brotli -q 11 -c "$f" > "$PACKED/$f.br"
  raw=$(bytes "$f"); br=$(bytes "$PACKED/$f.br")
  total_raw=$((total_raw + raw)); total_br=$((total_br + br))
  printf '%-22s raw %9d  gzip %9d  brotli %9d\n' "$f" "$raw" "$(bytes "$PACKED/$f.gz")" "$br"
done
printf '%-22s raw %9d                  brotli %9d\n' total "$total_raw" "$total_br"
echo "the world with nothing stripped: $(bytes "$W/whole.mir") bytes"
node "$APP/web/node-test.js" "$SITE" "$W/whole.mir"
