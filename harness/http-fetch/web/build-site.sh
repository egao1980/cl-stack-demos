#!/usr/bin/env bash
# The site from the bundle of `cl-repo bundle --target emscripten/wasm32` (build.sh), or of
# ../wasm-worker/docker/bundle-in-container.sh (build.ps1):
#   1. put it together: page, worker, app.toml, and the bundle's VM, world and JavaScript,
#   2. check it for traces of the build machine, compress it.
# APP is this demo, BUNDLE the bundle; OUT receives site/ and site.packed/. TRACES is a
# pattern of what must not be in the site.
set -euo pipefail
APP=${APP:?}
SITE=${OUT:?}/site
PACKED=$SITE.packed
rm -rf "$SITE" "$PACKED" && mkdir -p "$SITE" "$PACKED/js"
bytes() { echo $(( $(wc -c < "$1") )); }

cp -R "${BUNDLE:?}"/{app.mir,miser-worker.js,miser-worker.wasm,js} "$SITE/"
cp "$APP/web/index.html" "$APP/web/worker.js" "$APP/app.toml" "$SITE/"
cat "$SITE/js/modules.js"

if grep -r -a -l -i -E "${TRACES:?}" "$SITE"; then
  echo "the site names the build machine"; exit 1
fi
echo "no trace of the build machine in the site"

cd "$SITE"
for f in app.mir miser-worker.wasm miser-worker.js js/*.js worker.js index.html app.toml; do
  gzip -9 -k -c "$f" > "$PACKED/$f.gz"
  brotli -q 11 -c "$f" > "$PACKED/$f.br"
  printf '%-18s raw %9d  gzip %9d  brotli %9d\n' "$f" "$(bytes "$f")" "$(bytes "$PACKED/$f.gz")" "$(bytes "$PACKED/$f.br")"
done

# What the backend adds: worlds of the same dependencies without it (their systems are in the .asd), when they are there.
if [[ -n "${SIZES:-}" ]]; then
  echo "what is in the world, each stripped the same way:"
  for name in without with-protocol with-backend; do
    f=$SIZES/$name/$name.mir
    printf '%-18s raw %9d  gzip %9d  brotli %9d\n' "$name" "$(bytes "$f")" "$(( $(gzip -9 -c "$f" | wc -c) ))" "$(( $(brotli -q 11 -c "$f" | wc -c) ))"
  done
fi
