#!/usr/bin/env bash
# build.sh -- build.ps1 without Docker, on macOS or Linux: build the chart demo for the
# browser, test and measure it in a headless browser.
#
#   MISER=<checkout> BROWSER=<Chrome or Edge> ./build.sh
#
# MISER    a checkout of egao1980/miser at the commit that build.ps1 pins, after
#          make release && make wasm wasm-worker   (Emscripten 4.0.20)
# ASDF     Miser's port of asdf.lisp, when it is not where sbcl --script tools/libraries.lisp
#          puts it in the checkout (build/libraries/miser-asdf/asdf.lisp)
# BROWSER  without it the browser run is left out, and demo-output.txt stays as it is
# CL_REPO  another cl-repo than the one on PATH
# VIDEO=1  make chart.mp4 again from the frames of the run (ffmpeg)
#
# Needs: cl-repo 0.59.0, Node 22, brotli, perl. Output: work/out/site, and the committed
# demo-output.txt and measurements.json.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
: "${MISER:?a built checkout of egao1980/miser}"
repo=${CL_REPO:-cl-repo}
commit=$(sed -n "s/^\$commit = '\(.*\)'.*/\1/p" "$here/build.ps1")
out=$here/work/out
mkdir -p "$out"
# The world keeps the names of some directories: build where they do not name the user.
build=$(mktemp -d /tmp/web-worker-canvas.XXXXXX)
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
  # What cannot be in this world: a library with natives and no build for the browser.
  mkdir "$build/tls"
  echo '(defsystem "tls-app" :depends-on ("cl-stack-ssl"))' > "$build/tls/tls-app.asd"
  echo '$ cl-repo sync --target emscripten/wasm32      # a project on cl-stack-ssl'
  if (cd "$build/tls" && "$repo" sync "${target[@]}") > "$build/tls.txt" 2>&1; then
    echo "a project on OpenSSL was not refused"; exit 1
  fi
  sed -n '/^Error/,$p' "$build/tls.txt"

  t0=$(date +%s)
  shown "cl-repo bundle --target emscripten/wasm32 --miser <miser> --work <work>/work --output <work>/bundle" \
    "$repo" bundle "${target[@]}" "${options[@]}" --output "$build/bundle"
  echo "in $(( $(date +%s) - t0 )) s; what the VM said last:"
  tail -6 "$build/work/log.txt"
  sed '/:PACKAGES/,$d' "$build/bundle/bundle.sexp"
  # The whole world, for node-test.js: the same tests must pass with nothing stripped.
  t0=$(date +%s)
  shown "cl-repo bundle … --strip-level 0 --output <work>/whole" \
    "$repo" bundle "${target[@]}" "${options[@]}" --strip-level 0 --output "$build/whole"
  echo "in $(( $(date +%s) - t0 )) s, with the compiled files of the first"
} | tee "$out/bundle.txt"

APP=$here BUNDLE=$build/bundle WHOLE=$build/whole OUT=$out \
  TRACES="$(hostname -s)|$(id -un)|cl-workspace" bash "$here/web/build-site.sh" | tee "$out/build-site.txt"

[[ -n "${BROWSER:-}" ]] || exit 0
node --experimental-websocket "$here/web/measure.js" "$out/site" "$out" "$BROWSER" 2>&1 | tee "$out/browser.txt"
cp "$out/measurements.json" "$here/measurements.json"
{
  echo "Miser $commit, Emscripten 4.0.20, wasm32; built on $(uname -sm)"
  printf '\n== the world, with cl-repo\n'; cat "$out/bundle.txt"
  printf '\n== the site, and the site under Node.js\n'; cat "$out/build-site.txt"
  printf '\n== the pages in a headless browser (%s)\n' "$(basename "$BROWSER")"; cat "$out/browser.txt"
} > "$here/demo-output.txt"
echo "wrote $here/demo-output.txt"
if [[ -n "${VIDEO:-}" ]]; then
  ffmpeg -y -loglevel error -framerate 8 -i "$out/frames/f%04d.png" -vf 'scale=900:-2' \
    -c:v libx264 -pix_fmt yuv420p -crf 30 -movflags +faststart "$here/chart.mp4"
fi
