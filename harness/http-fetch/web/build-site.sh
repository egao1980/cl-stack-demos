#!/usr/bin/env bash
# Inside the toolchain container, after ../wasm-worker/docker/build-miser.sh:
#   1. load the application on Miser's WebAssembly VM and save its world, stripped,
#   2. put the site together: page, worker, VM, world, app.toml and the JavaScript files
#      that the loaded systems registered,
#   3. check it for traces of the build machine and compress it,
#   4. measure what the backend adds: a world of the same dependencies without it.
# /app is this demo (read-only), /deps the Lisp sources and Miser's ASDF, /out receives
# site/ and site.packed/. TRACES is a pattern of what must not be in the site.
set -euo pipefail
M=/build/miser
W=/build/http-fetch
SITE=/out/site
PACKED=$SITE.packed
rm -rf "$SITE" "$PACKED" "$W/fasl" && mkdir -p "$SITE/js" "$PACKED/js" "$W/fasl"

wasm() { node "$M/build/miser.js" --control-stack-size 16 "$@"; }
logged() { "$@" > "$W/log.txt" 2>&1 || { tail -40 "$W/log.txt"; exit 1; }; }
sizes() { # LABEL FILE
  printf '%-18s raw %9d  gzip %9d  brotli %9d\n' "$1" "$(stat -c %s "$2")" "$(gzip -9 -c "$2" | wc -c)" "$(brotli -q 11 -c "$2" | wc -c)"
}

if [[ ! -s "$W/asdf.tape" ]]; then
  logged wasm "$M/build/miser.mir" -e "(compile-file \"/deps/miser-asdf/asdf.lisp\" :output-file \"$W/asdf.tape\")"
fi
paths=(-e "(push #p\"$M/build/modules/\" miser-ext:*module-directories*)"
  -e '(defvar *systems* #p"/deps/systems/")' -e '(defvar *app* #p"/app/")'
  -e "(defvar *fasls* #p\"$W/fasl/**/*.*\")" -e "(defvar *js-files* #p\"$W/js-files.txt\")" -l "$W/asdf.tape")
logged wasm "$M/build/miser.mir" "${paths[@]}" -l /app/web/world.lisp -e "(miser-exe:save-the-world \"$W/base.mir\" :exit t)"
tail -3 "$W/log.txt"
logged wasm "$W/base.mir" -e "(miser-exe:save-the-world \"$SITE/app.mir\"
  :keep-functions '(http-fetch-app:start http-fetch-app:entry) :level 3 :exit t)"

cp "$M/build/miser-worker.js" "$M/build/miser-worker.wasm" /app/web/index.html /app/web/worker.js /app/app.toml "$SITE/"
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
  brotli -q 11 -c "$f" > "$PACKED/$f.br"
  sizes "$f" "$f"
done

echo "what is in the world, each stripped the same way:"
for name in without with-protocol with-backend; do
  logged wasm "$M/build/miser.mir" "${paths[@]}" -e "(defvar *world* \"$name\")" -l /app/web/sizes.lisp \
    -e "(miser-exe:save-the-world \"$W/size-base.mir\" :exit t)"
  logged wasm "$W/size-base.mir" -e "(miser-exe:save-the-world \"$W/$name.mir\"
    :keep-functions *roots* :level 3 :exit t)"
  sizes "$name" "$W/$name.mir"
done
