# WebAssembly text: read, print, recover

`harness-demos-wasm` shows **wasm-protocol 0.1.0** ([egao1980/wasm-protocol#1](https://github.com/egao1980/wasm-protocol/issues/1)): WebAssembly 2.0 text (WAT) read into Lisp objects and printed back, comments kept. Binary format, validator and engine come in later releases.

Code: [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is the output of the last run, on the published package.

## Run

```bash
cd harness/wasm
cl-repo run -- sbcl --noinform --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-wasm")' \
  --eval '(harness-demos-wasm:run-demos)' > demo-output.txt 2>&1
```

## What it shows

1. **A module.** `;;@think` and `(; … ;)` comments, `$add` and a recursive `$fac`, a memory with an inline export, a data segment with `\u{…}` and `\hh` escapes, and `f64` / `f32 nan:0x…` constants. `read-wat` gives the model: inline exports expanded in place, `$names` beside their indices, data as octets, floats as exact bit patterns, comments on the node they precede. Printed `:folded` and `:flat`, and both read back `wasm-equal`.
2. **REPL input.** `read-wat-input` against that module: a bare `func` field (`:fields`) and bare instructions, flat and folded (`:instructions`), with `$add` and `$fac` resolved from the module.
3. **A `.wast` script.** `read-wast` on a module, two `assert_return`s, an `assert_malformed` quote module and a `register`.
4. **Errors and restarts.** Malformed text gives `wat-syntax-error` with line and column. A module with one bad field is read with `skip-field`. An unknown `$ad` is fixed with `use-value 0`. The recovered module keeps the name `$ad`, so its printed text does not read back: [wasm-protocol#8](https://github.com/egao1980/wasm-protocol/issues/8).

Every expected value is checked; the last line counts mismatches.
