#!/usr/bin/env bash
# Inside the toolchain container, after docker/build-miser.sh: the probes under Node, the
# worlds, our libraries' suites under Node, and the two sites.
#   /demo   this project (read-only)
#   /deps   systems/ (the cl-repo source closure) and miser-asdf/asdf.lisp
#   /out    receives two/ (two images) and built/ (threads in one image)
set -euo pipefail
cd /build/miser
export XDG_CACHE_HOME=/build/cache
VM=build/miser-worker-threads.js
mkdir -p /build/worlds
lf() { sed 's/\r$//' "$1" > "/tmp/$(basename "$1")"; echo "/tmp/$(basename "$1")"; }
world() { # world NAME ARGUMENTS...: save a world with threads, fibers and what ARGUMENTS load
  local name=$1; shift
  build/miser-vm --control-stack-size 16 build/miser.mir \
    -e '(push #p"/build/miser/build/modules/" miser-ext:*module-directories*)' \
    -e '(require "miser-thread")' -e '(require "miser-fiber")' "$@" \
    -e "(miser-exe:save-the-world \"/build/worlds/$name.mir\" :exit t)" > "/build/$name.log" 2>&1 \
    || { tail -40 "/build/$name.log"; exit 1; }
}
world work -l "$(lf /demo/built/work.lisp)"
world octets -e '(require "miser-ffi")' -l "$(lf /demo/built/octets.lisp)"
world app -l "$(lf /demo/two/app.lisp)"
build/miser-vm build/miser.mir \
  -e '(compile-file "/deps/miser-asdf/asdf.lisp" :output-file "/build/asdf.tape")' > /build/asdf.log 2>&1 \
  || { tail -20 /build/asdf.log; exit 1; }
world suites -l /build/asdf.tape -l "$(lf /demo/built/suites.lisp)"

echo "== fibers on the wasm VM for Node (probes/fibers.lisp)"
node build/miser.js build/miser.mir -l "$(lf /demo/probes/fibers.lisp)"
echo
echo "== threads on the wasm VM for Node, which has none (probes/threads.lisp)"
node build/miser.js build/miser.mir -l "$(lf /demo/probes/threads.lisp)"
echo
echo "== threads on the VM of make wasm-worker-threads, under Node (probes/threads.lisp)"
timeout 300 node "$(lf /demo/built/probe.js)" $VM /build/worlds/work.mir /tmp/threads.lisp
echo
echo "== octets over miser.HEAPU8, under Node (built/octets.lisp)"
timeout 300 node "$(lf /demo/built/octets.js)" $VM /build/worlds/octets.mir
echo
echo "== our libraries' suites on the VM with threads, under Node (built/suites.js)"
timeout 600 node "$(lf /demo/built/suites.js)" $VM /build/worlds/suites.mir

rm -rf /out/two /out/built && mkdir -p /out/two /out/built
cp /build/worlds/app.mir /demo/two/index.html /demo/two/worker.js /out/two/
cp /build/worlds/work.mir /build/worlds/suites.mir /demo/built/index.html /demo/built/page.js /demo/built/worker.js /out/built/
for site in two built; do cp build/miser-worker{,-threads}.{js,wasm} "/out/$site/"; done
if grep -rlaE "$TRACES" /out/two /out/built; then echo "the sites name this machine"; exit 1; fi

echo
echo "== sizes"
cd /out/built
for f in miser-worker.js miser-worker.wasm miser-worker-threads.js miser-worker-threads.wasm work.mir; do
  printf '%-26s raw %9d  gzip %9d  brotli %9d\n' "$f" "$(stat -c %s "$f")" "$(gzip -9 -c "$f" | wc -c)" "$(brotli -q 11 -c "$f" | wc -c)"
done
