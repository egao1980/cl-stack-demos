#!/bin/sh
# Run from harness/wasm. Keep downloaded Python files out of the checkout.
set -eu
cd "$(dirname "$0")"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
archive="$work/cpython.zip"
sha=5c16423350e8ea3fc91d197ba17a3bff79e3ff17e4378c8e47f8f69be277ae09
if [ -n "${CPYTHON_WASI_ZIP:-}" ]; then
    cp "$CPYTHON_WASI_ZIP" "$archive"
else
    curl -fLsS --retry 2 -o "$archive" \
        https://github.com/brettcannon/cpython-wasi-build/releases/download/v3.15.3/python-3.15.3-wasi_sdk-33.zip
fi
actual=$(shasum -a 256 "$archive")
if [ "${actual%% *}" != "$sha" ]; then
    echo "Unexpected CPython archive SHA-256" >&2
    exit 1
fi
unzip -p "$archive" python.wasm > "$work/python.wasm"
unzip -q "$archive" 'lib/python3.15/encodings/*.py' lib/python3.15/codecs.py -d "$work"
# Store without compression so importing encodings needs no zlib extension.
(
    cd "$work/lib/python3.15"
    zip -q -0 -r ../../python315.zip encodings codecs.py
)
export CPYTHON_WASI_DIR="$work"
unset CPYTHON_BENCH_TIER
case "${1:-squares}" in
    squares) script=cpython.lisp ;;
    memory) script=compact-memory.lisp ;;
    interpreter|compiled|compact)
        script=cpython.lisp
        export CPYTHON_BENCH_TIER="$1"
        ;;
    benchmark)
        unset WASM_LIVE_HEAP
        script=compare-python.lisp
        mkdir -p "$work/guest/lib/python3.15/lib-dynload"
        cp "$work/python315.zip" "$work/guest/lib/"
        ;;
    *) echo "Usage: sh cpython.sh [squares|benchmark|memory|interpreter|compiled|compact]" >&2; exit 2 ;;
esac
cl-repo run -- sbcl --dynamic-space-size 4608 --control-stack-size 64 \
    --noinform --no-userinit --no-sysinit --script "$script"
