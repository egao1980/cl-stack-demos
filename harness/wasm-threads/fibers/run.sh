#!/usr/bin/env bash
# The fiber kernel of concurrency-protocol on the WebAssembly VM without threads, under
# Node. Writes demo-output.txt next to this file.
#
#   MISER_BUILD=.../build MISER_ASDF=.../asdf.lisp fibers/run.sh
#
# MISER_BUILD   build directory of egao1980/miser with miser-vm, miser.mir, modules/ and
#               miser-worker.js (`make` and `make wasm-worker`)
# MISER_ASDF    the ASDF port (`sbcl --script tools/libraries.lisp` in that checkout)
# NODE          Node 20 or later (default: node)
# SYSTEMS       ":"-separated directories with the systems (default: what cl-repo sync fetches)
set -euo pipefail
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
project=$(dirname "$here")
build=${MISER_BUILD:?the build directory of Miser}
: "${MISER_ASDF:?the asdf.lisp of Miser}"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

if [ -z "${SYSTEMS:-}" ]; then
    store=${XDG_DATA_HOME:-$HOME/.local/share}/cl-repository/systems
    # an old lock makes sync write only what it installs (cl-repository#656)
    rm -f "$project/cl-repo.lock"
    (cd "$project" && cl-repo sync) > "$work/sync.log" 2>&1 || { tail -20 "$work/sync.log"; exit 1; }
    SYSTEMS=$(sed -n 's/.*:system "\([^"]*\)" :version "\([^"]*\)".*/\1 \2/p' "$project/cl-repo.lock" |
        while read -r name version; do printf '%s:' "$store/$name/$version"; done)
    SYSTEMS=${SYSTEMS%:}
fi

FIBER_DEMO_TREES="$SYSTEMS:$build/modules" FIBER_DEMO_WORK=$work MISER_ASDF=$MISER_ASDF \
    "$build/miser-vm" "$build/miser.mir" -l "$here/world.lisp" > "$work/world.log" 2>&1 < /dev/null \
    || { tail -30 "$work/world.log"; exit 1; }

"${NODE:-node}" "$here/host.js" "$build/miser-worker.js" "$work/app.mir" | tee "$here/demo-output.txt"
