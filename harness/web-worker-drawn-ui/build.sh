#!/usr/bin/env bash
# build.sh -- on macOS or Linux: build the drawn UI for the browser, then test and measure it in
# a headless browser. build.ps1 is the same for Windows; the two change together.
#
#   MISER=<checkout> BROWSER=<Chrome or Edge> ./build.sh
#
# MISER    a checkout of egao1980/miser at the commit below, after
#          make release && make wasm wasm-worker   (Emscripten 4.0.20)
# ASDF     Miser's port of asdf.lisp, when it is not where sbcl --script tools/libraries.lisp
#          puts it in the checkout (build/libraries/miser-asdf/asdf.lisp)
# BROWSER  without it the browser run is left out, and demo-output.txt stays as it is
# CL_REPO  another cl-repo than the one on PATH
# VIDEO=1  make drawn-ui.mp4 again from the frames of the run (ffmpeg)
#
# Needs: cl-repo 0.59.0, SBCL, Node 22, brotli, perl. Output: work/out/site, the installable page
# work/packages/drawn-ui-0.1.0-pwa (build.ps1 does not make it), and the committed demo-output.txt
# and measurements.json.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
: "${MISER:?a built checkout of egao1980/miser}"
repo=${CL_REPO:-cl-repo}
commit=ef29d48
out=$here/work/out
mkdir -p "$out"
# The world keeps the names of some directories: build where they do not name the user.
build=$(mktemp -d /tmp/web-worker-drawn-ui.XXXXXX)
trap 'rm -rf "$build"' EXIT

# Run a command as the README shows it, for demo-output.txt: no path of this machine.
shown() { # shown DISPLAYED COMMAND...
  echo "\$ $1"; shift
  (cd "$here" && "$@") 2>&1 | grep -v -E '^(cl-repo: (re)?building|Pulling|Installed|  Recorded|; cl-repo: found|  Dropped|  Symlink)' |
    sed -e "s#$build#<work>#g" -e "s#$here#.#g" -e "s#$MISER#<miser>#g"
}

target=(--target emscripten/wasm32)
options=(--miser "$MISER" --work "$build/work")
[[ -z "${ASDF:-}" ]] || options+=(--asdf "$ASDF")
{
  "$repo" --version | sed 's/ (.*//'
  t0=$(date +%s)
  shown "cl-repo bundle --target emscripten/wasm32 --miser <miser> --work <work>/work --output <work>/bundle" \
    "$repo" bundle "${target[@]}" "${options[@]}" --output "$build/bundle"
  echo "in $(( $(date +%s) - t0 )) s; what the VM said last:"
  tail -6 "$build/work/log.txt"
  sed '/:PACKAGES/,$d' "$build/bundle/bundle.sexp"
} | tee "$out/bundle.txt"

APP=$here BUNDLE=$build/bundle OUT=$out \
  TRACES="$(hostname -s)|$(id -un)|cl-workspace" bash "$here/web/build-site.sh" | tee "$out/build-site.txt"

# The same world as an installable page for any static host (packaging/, web/app/).
package=$here/work/packages/drawn-ui-0.1.0-pwa
(cd "$here/packaging" && BUNDLE=$build/bundle "$repo" run -- sbcl --noinform --non-interactive --no-userinit \
  --eval '(require "asdf")' --eval '(asdf:load-system "harness-demos-web-worker-drawn-ui-packaging")' \
  --eval '(harness-demos-web-worker-drawn-ui-packaging:package-drawn-ui (uiop:getenv "BUNDLE") "../work/packages/")') \
  > "$out/package.log" 2>&1 || { tail -40 "$out/package.log"; exit 1; }
{
  (cd "$package" && find . -type f | sort | while read -r file; do printf '%12d  %s\n' "$(wc -c < "$file")" "${file#./}"; done)
  node "$here/../web-worker-pwa/web/check-traces.js" "$package"
} | tee "$out/package.txt"

[[ -n "${BROWSER:-}" ]] || exit 0
node --experimental-websocket "$here/web/measure.js" "$out/site" "$out" "$BROWSER" 2>&1 | tee "$out/browser.txt"
node --experimental-websocket "$here/web/check-app.js" "$package" "$out" "$BROWSER" 2>&1 | tee "$out/app.txt"
cp "$out/measurements.json" "$here/measurements.json"
{
  echo "Miser $commit, Emscripten 4.0.20, wasm32; built on $(uname -sm)"
  printf '\n== the world, with cl-repo\n'; cat "$out/bundle.txt"
  printf '\n== the site\n'; cat "$out/build-site.txt"
  printf '\n== the page in a headless browser (%s)\n' "$(basename "$BROWSER")"; cat "$out/browser.txt"
  printf '\n== the installable page\n'; cat "$out/package.txt"
  printf '\n== the installable page in the same browser\n'; cat "$out/app.txt"
} > "$here/demo-output.txt"
echo "wrote $here/demo-output.txt"
if [[ -n "${VIDEO:-}" ]]; then
  ffmpeg -y -loglevel error -framerate 8 -i "$out/frames/f%04d.png" -vf 'scale=900:720:force_original_aspect_ratio=decrease,pad=900:720:-1:-1:white' \
    -c:v libx264 -pix_fmt yuv420p -crf 30 -movflags +faststart "$here/drawn-ui.mp4"
fi
