#!/usr/bin/env bash
# The site from the bundle of `cl-repo bundle --target emscripten/wasm32` (build.sh), or of
# bundle-in-container.sh (build.ps1):
#   1. put it together: page, worker, app.toml, and the bundle's VM, world and JavaScript,
#   2. check it for traces of the build machine, compress it, run node-test.js on it.
# APP is this demo, BUNDLE the bundle, WHOLE one with nothing stripped; OUT receives site/
# and site.packed/. TRACES is a pattern of what must not be in the site.
set -euo pipefail
SITE=${OUT:?}/site
PACKED=$SITE.packed
rm -rf "$SITE" "$PACKED" && mkdir -p "$SITE" "$PACKED/js"
bytes() { echo $(( $(wc -c < "$1") )); }

cp -R "${BUNDLE:?}"/{app.mir,miser-worker.js,miser-worker.wasm,js} "$SITE/"
cp "${APP:?}"/app.toml "$APP"/web/{index.html,worker.js,page.js,tests.html} "$SITE/"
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
echo "the world with nothing stripped: $(bytes "${WHOLE:?}/app.mir") bytes"
node "$APP/web/node-test.js" "$SITE" "$WHOLE/app.mir"
