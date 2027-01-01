#!/usr/bin/env bash
# build.sh -- build.ps1 without Docker, on macOS or Linux: build the application for the
# browser, test and measure it in a headless browser.
#
#   MISER=<checkout> ASDF=<asdf.lisp> BROWSER=<Chrome or Edge> ./build.sh
#
# MISER    a checkout of egao1980/miser, branch cl-stack, after
#          make JIT=0 FFI=0 release && make wasm wasm-worker   (Emscripten 4.0.20)
# ASDF     Miser's port of asdf.lisp: build/libraries/miser-asdf/asdf.lisp there after
#          sbcl --script tools/libraries.lisp (the default)
# BROWSER  without it the browser run is left out, and demo-output.txt stays as it is
# VIDEO=1  make departures.mp4 again from the frames of the run (ffmpeg)
#
# Needs: bash 4, cl-repo, Node 22, brotli. Output: work/out/site, and the committed
# demo-output.txt and measurements.json.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
: "${MISER:?a built checkout of egao1980/miser}"
asdf=${ASDF:-$MISER/build/libraries/miser-asdf/asdf.lisp}
store=${STORE:-$HOME/.local/share/cl-repository/systems}
out=$here/work/out
mkdir -p "$out"
# The world keeps the names of some directories: build where they do not name the user.
build=$(mktemp -d /tmp/web-worker-pwa.XXXXXX)
trap 'rm -rf "$build"' EXIT
mkdir -p "$build/deps/systems" "$build/deps/miser-asdf" "$build/work"
cp "$asdf" "$build/deps/miser-asdf/asdf.lisp"
mkdir "$build/app" && cp -R "$here"/{src,web,app.toml,harness-demos-web-worker-pwa.asd} "$build/app/"

# The Lisp sources. Start without a lock, so that it is the closure (cl-repository#656).
rm -f "$here/cl-repo.lock"
(cd "$here" && cl-repo sync) > "$build/sync.txt" 2>&1 || { tail -40 "$build/sync.txt"; exit 1; }
while read -r name version; do
  cp -R "$store/$name/$version" "$build/deps/systems/$name"
done < <(tr '\n' ' ' < "$here/cl-repo.lock" | grep -oE ':system "[^"]+" +:version "[^"]+"' | awk -F'"' '{print $2, $4}')

MISER=$MISER WORK=$build/work APP=$build/app DEPS=$build/deps OUT=$out \
  TRACES="$(hostname -s)|$(id -un)|cl-workspace" bash "$here/web/build-site.sh" | tee "$out/build-site.txt"

[[ -n "${BROWSER:-}" ]] || exit 0
node --experimental-websocket "$here/web/measure.js" "$out/site" "$out" "$BROWSER" 2>&1 | tee "$out/browser.txt"
cp "$out/measurements.json" "$here/measurements.json"
{
  echo "Miser $(git -C "$MISER" rev-parse HEAD), Emscripten 4.0.20, wasm32; built on $(uname -sm)"
  printf '\n== the world and the site\n'; cat "$out/build-site.txt"
  printf '\n== the page in a headless browser (%s)\n' "$(basename "$BROWSER")"; cat "$out/browser.txt"
} > "$here/demo-output.txt"
echo "wrote $here/demo-output.txt"
if [[ -n "${VIDEO:-}" ]]; then
  ffmpeg -y -loglevel error -framerate 8 -i "$out/frames/f%04d.png" -vf 'scale=900:-2' \
    -c:v libx264 -pix_fmt yuv420p -crf 30 -movflags +faststart "$here/departures.mp4"
fi
