#!/usr/bin/env bash
# The fiber kernel of concurrency-protocol on the WebAssembly VM without threads, under
# Node. Writes demo-output.txt next to this file.
#
#   MISER=<checkout> fibers/run.sh
#
# What it takes from the environment is in ../../wasm-worker/bundle.sh.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=../../wasm-worker/bundle.sh
source "$here/../wasm-worker/bundle.sh"
bundle harness-demos-wasm-threads/fibers "$build/fibers"
{ built_from; node "$here/fibers/host.js" "$build/fibers/miser-worker.js" "$build/fibers/fibers.mir"; } | tee "$here/fibers/demo-output.txt"
