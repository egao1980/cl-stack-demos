#!/usr/bin/env bash
# The two sites from the bundles of `cl-repo bundle --target emscripten/wasm32` (../build.sh),
# or of ../../wasm-worker/docker/bundle-in-container.sh (../build.ps1). A world travels gzipped
# and the worker unpacks it: a static host sends a file of a type it does not know as it is.
# PROJECT is this demo, REPL and TODO the bundles; OUT receives site/repl, site/todo (what a
# static host serves) and site.packed/ (their .br and .gz, for the local server). TRACES is a
# pattern of what must not be in the sites or the worlds.
set -euo pipefail
PROJECT=${PROJECT:?}
SITE=${OUT:?}/site
PACKED=$SITE.packed
rm -rf "$SITE" "$PACKED" && mkdir -p "$SITE/repl" "$SITE/todo"
bytes() { echo $(( $(wc -c < "$1") )); }
hash='process.stdout.write(require("crypto").createHash("sha256").update(require("fs").readFileSync(0)).digest("hex").slice(0, 12))'

for app in repl todo; do
  bundle=${REPL:?}; [[ $app == repl ]] || bundle=${TODO:?}
  cp "$bundle"/miser-worker.{js,wasm} "$PROJECT"/vm/{worker,sw}.js "$SITE/$app/"
  cp "$PROJECT/$app"/{index.html,manifest.webmanifest,icon.svg} "$SITE/$app/"
  [[ $app == repl ]] || cp "$bundle"/{wire-view,dom-view}.js "$SITE/$app/"
  if grep -r -a -l -i -E "${TRACES:?}" "$bundle/$app.mir" "$SITE/$app"; then echo "$app names the build machine"; exit 1; fi
  gzip -9 -n -c "$bundle/$app.mir" > "$SITE/$app/$app.mir.gz"
done
echo "no trace of the build machine in the sites and the worlds"

for app in repl todo; do
  cd "$SITE/$app"
  # The service worker's cache is named after the build: a new world or VM is a new cache.
  files=()
  while read -r file; do files+=("$file"); done < <(find . -type f ! -name sw.js | sed 's|^\./||' | LC_ALL=C sort)
  build=$(cat "${files[@]}" | node -e "$hash")
  list=$(printf "'%s'," "${files[@]}")
  sed -e "s/APP_NAME/wasm-pages-$app/" -e "s/BUILD_ID/$build/" -e "s/APP_FILES/${list%,}/" sw.js > "$OUT/sw.new" && mv "$OUT/sw.new" sw.js
  mkdir -p "$PACKED/$app"
  echo "$app: what the browser downloads (raw, gzip -9, brotli -q 11)"
  total_raw=0; total_gz=0; total_br=0
  for f in *; do
    raw=$(bytes "$f")
    case "$f" in
      # A file that is gzip already gains nothing: it is sent as it is.
      *.gz) gz=$raw; br=$raw ;;
      *) gzip -9 -k -c "$f" > "$PACKED/$app/$f.gz"
         brotli -q 11 -c "$f" > "$PACKED/$app/$f.br"
         gz=$(bytes "$PACKED/$app/$f.gz"); br=$(bytes "$PACKED/$app/$f.br") ;;
    esac
    printf '  %-22s %9d %9d %9d\n' "$f" "$raw" "$gz" "$br"
    total_raw=$((total_raw + raw)); total_gz=$((total_gz + gz)); total_br=$((total_br + br))
  done
  printf '  %-22s %9d %9d %9d\n' "total" "$total_raw" "$total_gz" "$total_br"
done

node "$PROJECT/tools/node-smoke.js" "$SITE"
