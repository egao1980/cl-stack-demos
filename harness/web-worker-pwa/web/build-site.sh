#!/usr/bin/env bash
# The site from the bundle of `cl-repo bundle --target emscripten/wasm32` (build.sh), or of
# ../wasm-worker/docker/bundle-in-container.sh (build.ps1):
#   1. put it together: page, worker, app.toml, and the bundle's VM, world and JavaScript,
#   2. name the service worker's cache after the files,
#   3. check the site for traces of the build machine, compress it.
# APP is this demo, BUNDLE the bundle; OUT receives site/ and site.packed/. TRACES is a
# pattern of what must not be in the site.
set -euo pipefail
APP=${APP:?}
SITE=${OUT:?}/site
PACKED=$SITE.packed
rm -rf "$SITE" "$PACKED" && mkdir -p "$SITE" "$PACKED/js"
bytes() { echo $(( $(wc -c < "$1") )); }

cp -R "${BUNDLE:?}"/{app.mir,miser-worker.js,miser-worker.wasm,js} "$SITE/"
cp "$APP/app.toml" "$APP"/web/{index.html,worker.js,sw.js,manifest.webmanifest,icon-192.png,icon-512.png} "$SITE/"
mv "$SITE"/js/{wire-view.js,dom-view.js} "$SITE/" # the page's half of ui-wire
cat "$SITE/js/modules.js"

# The service worker keeps every file but itself. LF, so that a checkout with CRLF has the
# same hash.
cd "$SITE"
perl -pi -e 's/\r$//' *.js *.html *.toml *.webmanifest
hash='process.stdout.write(require("crypto").createHash("sha256").update(require("fs").readFileSync(0)).digest("hex").slice(0, 12))'
files=()
while read -r file; do files+=("$file"); done < <(find . -type f ! -name sw.js | sed 's|^\./||' | LC_ALL=C sort)
build=$(cat "${files[@]}" | node -e "$hash")
list=$(printf "'%s'," "${files[@]}")
sed -e "s/BUILD_ID\`/$build\`/" -e "s|APP_FILES\]|${list%,}]|" sw.js > sw.new && mv sw.new sw.js
grep -E '^const (CACHE|FILES)' sw.js

if grep -r -a -l -i -E "${TRACES:?}" "$SITE"; then
  echo "the site names the build machine"; exit 1
fi
echo "no trace of the build machine in the site"

cd "$SITE"
for f in app.mir *.wasm *.js js/*.js *.html *.webmanifest *.toml; do
  gzip -9 -k -c "$f" > "$PACKED/$f.gz"
  brotli -q 11 -c "$f" > "$PACKED/$f.br"
  printf '%-18s raw %9d  gzip %9d  brotli %9d\n' "$f" "$(bytes "$f")" "$(bytes "$PACKED/$f.gz")" "$(bytes "$PACKED/$f.br")"
done
