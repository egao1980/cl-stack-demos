# shellcheck shell=bash
# bundle.sh -- What the build.sh of the web worker demos share; they source it. It builds a
# world with `cl-repo bundle --target emscripten/wasm32`, which loads the system on Miser's
# WebAssembly VM under Node.js and saves it with the VM for a web worker.
#
# The demo's build.sh sets `here`, its directory. From the environment:
#   MISER    a checkout of egao1980/miser at the commit that the demo's build.ps1 pins, after
#            make release && make wasm wasm-worker   (Emscripten 4.0.20)
#   ASDF     Miser's port of asdf.lisp, when it is not where sbcl --script tools/libraries.lisp
#            puts it in the checkout (build/libraries/miser-asdf/asdf.lisp)
#   CL_REPO  another cl-repo than the one on PATH (0.59.0 or later)
#   BROWSER  Chrome or Edge, when it is not in its usual place
#   VIDEO=1  make the video again from the frames of the run (ffmpeg)
#
# It gives: repo, commit, out (work/out, kept), build (a temporary directory outside the home
# directory, with a copy of the demo in src/: a world with ASDF keeps the names of directories), TRACES (what must not be in
# a site), BROWSER, and the functions below.
: "${here:?set by the script that sources this}" "${MISER:?a built checkout of egao1980/miser}"
repo=${CL_REPO:-cl-repo}
commit=$(sed -n "s/^ *\(\[string\]\)\{0,1\}\$[cC]ommit = '\([0-9a-f]*\)'.*/\2/p" "$here/build.ps1")
[[ $(git -C "$MISER" rev-parse HEAD) == "$commit" ]] || { echo "$MISER is not at $commit"; exit 1; }
[[ -n "${BROWSER:-}" ]] || BROWSER='/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'
export TRACES="${TRACES:-$(hostname -s)|$(id -un)|cl-workspace}"
out=$here/work/out
mkdir -p "$out"
build=$(mktemp -d "/tmp/$(basename "$here").XXXXXX")
trap 'rm -rf "$build"' EXIT
mkdir "$build/src"
tar -C "$here" --exclude ./work --exclude '*.mp4' -cf - . | tar -C "$build/src" -xf -

# bundle SYSTEM OUTPUT [OPTION...]: prints the command, the time it took and, with SAID=N, the
# last N lines that the VM printed. The compiled files are kept until the end of the build.
bundle() {
  local system=$1 output=$2 t0; shift 2
  local options=(--target emscripten/wasm32 --miser "$MISER" --work "$build/work" --output "$output" "$@")
  [[ -z "${ASDF:-}" ]] || options+=(--asdf "$ASDF")
  echo "\$ cl-repo bundle $system --target emscripten/wasm32 --miser <miser>${*:+ $*}"
  t0=$(date +%s)
  (cd "$build/src" && "$repo" bundle "$system" "${options[@]}") > "$build/bundle.txt" 2>&1 || { tail -40 "$build/bundle.txt"; exit 1; }
  echo "loaded on the wasm VM and saved in $(( $(date +%s) - t0 )) s"
  { grep -v -E '^ *$|WARNING:' "$build/work/log.txt" || true; } | tail -n "${SAID:-0}"
}

# The first line of each committed output.
built_from() { echo "Miser $commit, Emscripten 4.0.20, wasm32; $("$repo" --version | sed 's/ (.*//'); built on $(uname -sm)"; }

# video FILE: from the frames that measure.js took.
video() {
  [[ -n "${VIDEO:-}" ]] || return 0
  ffmpeg -y -loglevel error -framerate 8 -i "$out/${2:-frames}/f%04d.png" -vf 'scale=900:-2' \
    -c:v libx264 -pix_fmt yuv420p -crf 30 -movflags +faststart "$here/$1"
}
