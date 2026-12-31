#!/usr/bin/env bash
# Inside the toolchain container, after ../wasm-worker/docker/build-miser.sh:
#   1. load the application on Miser's WebAssembly VM and save its world, stripped,
#   2. put the site together: page, worker, VM, world, app.toml and the JavaScript files
#      that the loaded systems registered,
#   3. name the service worker's cache after the files,
#   4. check the site for traces of the build machine, compress it.
# /app is this demo (read-only), /deps the Lisp sources and Miser's ASDF, /out receives
# site/ and site.packed/. TRACES is a pattern of what must not be in the site.
set -euo pipefail
M=/build/miser
W=/build/web-worker-pwa
SITE=/out/site
PACKED=$SITE.packed
rm -rf "$SITE" "$PACKED" "$W/fasl" && mkdir -p "$SITE/js" "$PACKED/js" "$W/fasl"

wasm() { node "$M/build/miser.js" --control-stack-size 16 "$@"; }
logged() { "$@" > "$W/log.txt" 2>&1 || { tail -40 "$W/log.txt"; exit 1; }; }

if [[ ! -s "$W/asdf.tape" ]]; then
  logged wasm "$M/build/miser.mir" -e "(compile-file \"/deps/miser-asdf/asdf.lisp\" :output-file \"$W/asdf.tape\")"
fi
t0=$(date +%s)
logged wasm "$M/build/miser.mir" \
  -e "(push #p\"$M/build/modules/\" miser-ext:*module-directories*)" \
  -e '(defvar *systems* #p"/deps/systems/")' -e '(defvar *app* #p"/app/")' \
  -e "(defvar *fasls* #p\"$W/fasl/**/*.*\")" -e "(defvar *js-files* #p\"$W/js-files.txt\")" \
  -l "$W/asdf.tape" -l /app/web/world.lisp \
  -e "(miser-exe:save-the-world \"$W/base.mir\" :exit t)"
echo "loaded on the wasm VM in $(( $(date +%s) - t0 )) s:"
tail -6 "$W/log.txt"
logged wasm "$W/base.mir" -e "(miser-exe:save-the-world \"$SITE/app.mir\"
  :keep-functions '(web-worker-board:start web-worker-board:entry) :level 3 :exit t)"

cp "$M/build/miser-worker.js" "$M/build/miser-worker.wasm" /app/app.toml \
  /app/web/{index.html,worker.js,sw.js,manifest.webmanifest,icon-192.png,icon-512.png} \
  /deps/systems/ui-wire/js/{wire-view.js,dom-view.js} "$SITE/"
names=()
while read -r file; do
  cp "$file" "$SITE/js/"
  names+=("'js/$(basename "$file")'")
done < "$W/js-files.txt"
(IFS=,; echo "importScripts(${names[*]});") > "$SITE/js/modules.js"
cat "$SITE/js/modules.js"

# The service worker keeps every file but itself. LF, so that a checkout with CRLF has the
# same hash.
cd "$SITE"
sed -i 's/\r$//' *.js *.html *.toml *.webmanifest
mapfile -t files < <(find . -type f ! -name sw.js -printf '%P\n' | LC_ALL=C sort)
build=$(cat "${files[@]}" | sha256sum | cut -c1-12)
list=$(printf "'%s'," "${files[@]}")
sed -i -e "s/BUILD_ID\`/$build\`/" -e "s|APP_FILES\]|${list%,}]|" sw.js
grep -E '^const (CACHE|FILES)' sw.js

if grep -r -a -l -i -E "${TRACES:?}" "$SITE"; then
  echo "the site names the build machine"; exit 1
fi
echo "no trace of the build machine in the site"

cd "$SITE"
for f in app.mir *.wasm *.js js/*.js *.html *.webmanifest *.toml; do
  gzip -9 -k -c "$f" > "$PACKED/$f.gz"
  brotli -q 11 -c "$f" > "$PACKED/$f.br"
  printf '%-18s raw %9d  gzip %9d  brotli %9d\n' "$f" "$(stat -c %s "$f")" "$(stat -c %s "$PACKED/$f.gz")" "$(stat -c %s "$PACKED/$f.br")"
done
