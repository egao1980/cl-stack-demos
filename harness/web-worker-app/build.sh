#!/usr/bin/env bash
# build.sh -- build.ps1 without Docker, on macOS or Linux: build the application for the
# browser, test it under Node.js and in a headless browser, and make the video.
#
#   MISER=<checkout> ./build.sh
#
# MISER    a checkout of egao1980/miser at the commit that build.ps1 pins, after
#          make release && make wasm wasm-worker   (Emscripten 4.0.20)
# ASDF     Miser's port of asdf.lisp, when it is not where sbcl --script tools/libraries.lisp
#          puts it in the checkout (build/libraries/miser-asdf/asdf.lisp)
# BROWSER  Chrome or Edge, when it is not in its usual place
# STORE    where cl-repo keeps the systems (default: ~/.local/share/cl-repository/systems)
#
# Needs: cl-repo, Node 22, brotli, ffmpeg. Output: work/out/site, and the committed
# browser-output.txt, measurements.json and web-worker-app.mp4.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
: "${MISER:?a built checkout of egao1980/miser}"
asdf=${ASDF:-$MISER/build/libraries/miser-asdf/asdf.lisp}
store=${STORE:-$HOME/.local/share/cl-repository/systems}
commit=$(sed -n "s/^\$commit = '\(.*\)'.*/\1/p" "$here/build.ps1")
[[ $(git -C "$MISER" rev-parse HEAD) == "$commit" ]] || { echo "$MISER is not at $commit"; exit 1; }
out=$here/work/out
mkdir -p "$out"
# The world keeps the names of some directories: build outside the home directory.
build=$(mktemp -d "${TMPDIR:-/tmp}/web-worker-app.XXXXXX")
trap 'rm -rf "$build"' EXIT

# The Lisp sources: cl-repo resolves the closure, they are copied from its store.
rm -f "$here/cl-repo.lock"
(cd "$here" && cl-repo sync)
mkdir -p "$build/deps/systems" "$build/deps/miser-asdf" "$build/work"
cp "$asdf" "$build/deps/miser-asdf/asdf.lisp"
sed -n 's/.*:system "\([^"]*\)" :version "\([^"]*\)".*/\1 \2/p' "$here/cl-repo.lock" |
  while read -r name version; do cp -R "$store/$name/$version" "$build/deps/systems/$name"; done
mkdir "$build/app" && cp -R "$here"/{src,web,app.toml,*.asd} "$build/app/"
ln -s "$MISER" "$build/miser"

APP=$build/app DEPS=$build/deps M=$build/miser W=$build/work OUT=$out \
  TRACES="$(hostname -s)|$(id -un)|cl-workspace" bash "$here/web/build-site.sh" | tee "$out/build-site.txt"
node --experimental-websocket "$here/web/measure.js" "$out/site" "$out" ${BROWSER:+"$BROWSER"} 2>&1 | tee "$out/browser.txt"
cp "$out/measurements.json" "$here/measurements.json"
{
  echo "Miser $commit, Emscripten 4.0.20, wasm32; built on $(uname -sm)"
  printf '\n== the world and the site, and the site under Node.js\n'; cat "$out/build-site.txt"
  printf '\n== the page in a headless browser\n'; cat "$out/browser.txt"
} > "$here/browser-output.txt"
ffmpeg -y -loglevel error -framerate 8 -i "$out/frames/f%04d.png" -vf 'scale=900:-2' \
  -c:v libx264 -pix_fmt yuv420p -crf 30 -movflags +faststart "$here/web-worker-app.mp4"
echo "wrote browser-output.txt, measurements.json and web-worker-app.mp4"
