#!/usr/bin/env bash
# The site from the bundle of `cl-repo bundle --target emscripten/wasm32` (../build.sh), or of
# ../docker/bundle-in-container.sh (../build.ps1): the page, the VM, the worlds; compress them,
# and smoke-test under Node.js the files that the browser gets.
# HELLO is this directory, BUNDLE the bundle with the VM and app.mir; OUT receives SITE_NAME
# (site by default). EXTRA_WORLDS="name.mir=/path ..." adds worlds. TRACES is a pattern of
# what must not be in the site.
set -euo pipefail
HELLO=${HELLO:?}
SITE="${OUT:?}/${SITE_NAME:-site}"
PACKED="$SITE.packed"   # the .br and .gz of each file, served by serve.js
rm -rf "$SITE" "$PACKED" && mkdir -p "$SITE" "$PACKED"
bytes() { echo $(( $(wc -c < "$1") )); }

cp "${BUNDLE:?}"/{app.mir,miser-worker.js,miser-worker.wasm} "$SITE/"
for pair in ${EXTRA_WORLDS:-}; do cp "${pair#*=}" "$SITE/${pair%%=*}"; done
cp "$HELLO"/{index.html,worker.js,sw.js,manifest.webmanifest,icon.svg} "$SITE/"

cd "$SITE"
# The service worker's cache is named after the build: a new world or VM is a new cache.
worlds=$(printf "'%s'," *.mir)
hash='process.stdout.write(require("crypto").createHash("sha256").update(require("fs").readFileSync(0)).digest("hex").slice(0, 12))'
build=$(cat ./*.mir miser-worker.wasm miser-worker.js worker.js index.html | node -e "$hash")
sed -e "s/BUILD_ID/$build/" -e "s/WORLD_FILES/${worlds%,}/" sw.js > sw.new && mv sw.new sw.js
if grep -r -a -l -i -E "${TRACES:?}" .; then echo "the site names the build machine"; exit 1; fi
echo "no trace of the build machine in the site"
for f in miser-worker.js miser-worker.wasm *.mir; do
  gzip -9 -k -c "$f" > "$PACKED/$f.gz"
  brotli -q 11 -c "$f" > "$PACKED/$f.br"
  printf '%-18s raw %9d  gzip %9d  brotli %9d\n' "$f" "$(bytes "$f")" "$(bytes "$PACKED/$f.gz")" "$(bytes "$PACKED/$f.br")"
done
node "$HELLO/node-smoke.js" "$SITE"
