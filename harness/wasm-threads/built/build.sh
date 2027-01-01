#!/usr/bin/env bash
# The probes and our libraries' suites under Node.js, and the two sites, from the worlds of
# `cl-repo bundle --target emscripten/wasm32` (../build.sh), or of
# ../../wasm-worker/docker/bundle-in-container.sh (../build.ps1).
# DEMO is this project, M the built Miser checkout, WORLDS the directory with the bundles
# work/, octets/, two/ and suites/; OUT receives two/ (two images) and built/
# (threads in one image). TRACES is a pattern of what must not be in the sites.
set -euo pipefail
DEMO=${DEMO:?} M=${M:?} WORLDS=${WORLDS:?} OUT=${OUT:?}
VM=$M/build/miser-worker-threads.js
bytes() { echo $(( $(wc -c < "$1") )); }
limited() { perl -e 'alarm shift; exec @ARGV or die "cannot run $ARGV[0]\n"' "$@"; }

echo "== fibers on the wasm VM for Node (probes/fibers.lisp)"
(cd "$M" && node build/miser.js build/miser.mir -l "$DEMO/probes/fibers.lisp")
echo
echo "== threads on the wasm VM for Node, which has none (probes/threads.lisp)"
(cd "$M" && node build/miser.js build/miser.mir -l "$DEMO/probes/threads.lisp")
echo
echo "== threads on the VM of make wasm-worker-threads, under Node (probes/threads.lisp)"
limited 300 node "$DEMO/built/probe.js" "$VM" "$WORLDS/work/work.mir" "$DEMO/probes/threads.lisp"
echo
echo "== octets over miser.HEAPU8, under Node (built/octets.lisp)"
limited 300 node "$DEMO/built/octets.js" "$VM" "$WORLDS/octets/octets.mir"
echo
echo "== our libraries' suites on the VM with threads, under Node (built/suites.js)"
limited 600 node "$DEMO/built/suites.js" "$VM" "$WORLDS/suites/suites.mir"

rm -rf "$OUT/two" "$OUT/built" && mkdir -p "$OUT/two" "$OUT/built"
cp "$WORLDS/two/app.mir" "$DEMO"/two/{index.html,worker.js} "$OUT/two/"
cp "$WORLDS"/work/work.mir "$WORLDS"/suites/suites.mir "$DEMO"/built/{index.html,page.js,worker.js} "$OUT/built/"
for site in two built; do cp "$M"/build/miser-worker{,-threads}.{js,wasm} "$OUT/$site/"; done
if grep -r -l -a -i -E "${TRACES:?}" "$OUT/two" "$OUT/built"; then echo "the sites name this machine"; exit 1; fi

echo
echo "== sizes"
cd "$OUT/built"
for f in miser-worker.js miser-worker.wasm miser-worker-threads.js miser-worker-threads.wasm work.mir; do
  printf '%-26s raw %9d  gzip %9d  brotli %9d\n' "$f" "$(bytes "$f")" "$(( $(gzip -9 -c "$f" | wc -c) ))" "$(( $(brotli -q 11 -c "$f" | wc -c) ))"
done
