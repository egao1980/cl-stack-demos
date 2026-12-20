# WebAssembly assets in a Lisp image

This demo runs one function three ways. The [system definition](harness-demos-wasm-assets.asd) names a bundled binary, WAT source and a digest-pinned blob. The [application](demo.lisp) supplies the two hooks.

* `minutes` reads the 44-byte [module](minutes.wasm) built with `wat2wasm minutes.wat -o minutes.wasm`.
* `compiled` reads [minutes.wat](minutes.wat) through `wasm-protocol`, validates it and writes the binary. With no compiler ID, a forced reload calls the hook again.
* `mirrored` uses the bundled module as a one-entry mirror. On a cold cache, the fetch hook compares its SHA-256 digest with the requested reference using `crypto-protocol`. A warm cache skips the hook. The example.org name is a local key. The demo sends no requests to it.

The second load disables fetching. The Lisp engine runs each module from its resident bytes and checks that 7 minutes gives 420 seconds. Only the application needs the engine and protocols. [asdf-wasm](https://github.com/egao1980/asdf-wasm) itself uses ASDF and UIOP.

## Run

From this directory with SBCL and `cl-repo` installed, run

```sh
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require :asdf)' \
  --eval '(asdf:load-system "harness-demos-wasm-assets")' \
  --eval '(harness-demos-wasm-assets:run-demos)'
```

The initial dependency installation needs access to GHCR. The module demo needs no external compiler, ORAS or remote Wasm registry. See [captured output](demo-output.txt).
