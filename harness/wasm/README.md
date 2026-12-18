# WebAssembly: read, print, recover, run

`harness-demos-wasm` shows **wasm-protocol 0.4** ([#1](https://github.com/egao1980/wasm-protocol/issues/1), [#2](https://github.com/egao1980/wasm-protocol/issues/2), [#3](https://github.com/egao1980/wasm-protocol/issues/3), [#13](https://github.com/egao1980/wasm-protocol/issues/13)) and **wasm-backend-lisp 0.1.0** ([#1](https://github.com/egao1980/wasm-backend-lisp/issues/1)): WebAssembly 2.0 text (WAT) read into Lisp objects and printed back, comments kept, and the same module saved as a standard `.wasm` that Node runs and that loads back with its `$names` and comments, the 2.0 validator, and modules run on the Lisp interpreter behind the engine protocol.

Code: [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is the output of the last run, on the published package.

## Run

```bash
cd harness/wasm
cl-repo run -- sbcl --noinform --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-wasm")' \
  --eval '(harness-demos-wasm:run-demos)' > demo-output.txt 2>&1
node node-check.mjs >> demo-output.txt   # the saved demo.wasm under Node
```

## What it shows

1. **A module.** `;;@think` and `(; … ;)` comments, `$add` and a recursive `$fac`, a memory with an inline export, a data segment with `\u{…}` and `\hh` escapes, and `f64` / `f32 nan:0x…` constants. `read-wat` gives the model: inline exports expanded in place, `$names` beside their indices, data as octets, floats as exact bit patterns, comments on the node they precede. Printed `:folded` and `:flat`, and both read back `wasm-equal`.
2. **REPL input.** `read-wat-input` against that module: a bare `func` field (`:fields`) and bare instructions, flat and folded (`:instructions`), with `$add` and `$fac` resolved from the module.
3. **A `.wast` script.** `read-wast` on a module, two `assert_return`s, an `assert_malformed` quote module and a `register`.
4. **Errors and restarts.** Malformed text gives `wat-syntax-error` with line and column. A module with one bad field is read with `skip-field`. An unknown `$ad` is fixed with `use-value 0`; the call takes the target's name `$add` (wasm-protocol#8, fixed in 0.3.2), so the printed module reads back.

5. **Save as `.wasm` and load back.** `write-wasm` to octets and to `demo.wasm`: a standard binary with the `name` section and a `cl-stack.comments` custom section (other runtimes ignore it). `read-wasm` of the file equals `module-binary-form` of the module: `$demo`, `$add`, `$a` / `$b`, the `;;@think` and `;; adds two numbers` comments and `call $fac` come back; the implicit types the binary needs are now explicit fields. A truncated file gives `wasm-binary-error` with the octet offset; a damaged comments section gives `wasm-custom-section-error`, taken with `skip-section` (the section stays opaque, names still load). [`node-check.mjs`](node-check.mjs) loads `demo.wasm` in Node: `add`, `fac` (i64 as BigInt) and the greeting in memory.
6. **Validate.** `validate-module` on the module from 1. `type-instructions` types bare expressions as a REPL would: `i64.eqz i32.add` gives results `(i32)` and params `(i32 i64)`, `call $fac` takes its `i64` as a param, after `unreachable` the stack is polymorphic; a sequence that does not fit gives `instructions: i32.add (instructions 2): type mismatch: expected [i32 i32], got [i32 i64]`. `validate-fields` accepts a new `$square` with an inline export and refuses a `$half` whose body leaves an `f64`. Redefining `$add` as `i64`: `read-wat-input` against the session module with `:redefine t` gives the new field and, as a third value, the `(new . old)` pairs; `validate-fields` with those as `:replaces` re-checks the caller: `func 1 $double: call (body 2): type mismatch: expected [i64 i64], got [i32 i32]` ([wasm-protocol#12](https://github.com/egao1980/wasm-protocol/issues/12), 0.4.1). With the same type, a body that calls the module's `$double` is read the same way and only the new body is checked. A module with four errors gives `wasm-validation-error` with `skip-field`; a handler that records each and skips collects all four, in the reference interpreter's order.
7. **Run it.** A `wasm-backend-lisp:lisp-engine` instantiates a module whose `$add` calls a Lisp host function (`make-host-function`). `invoke` with Lisp values: `add(2, 3)` = 10 (the host doubles), `#xFFFFFFFF` goes in unsigned and comes out signed, `fac(20)` as i64, an `f64` result as a `wasm-float` bit pattern. A mutable global and the memory read and written from Lisp. `div(7, 0)` traps: `wasm-integer-divide-by-zero` (`integer divide by zero: func 2 $div, i32.div_s (body 2)`), seen by a `handler-bind` handler at the trap site, before the call unwinds; `i32.div_s` overflow gives `wasm-integer-overflow`. The host function fails: `wasm-host-error` with the Lisp error as cause, taken with `use-value '(99)`, and the call finishes with 99. Instantiating without the import: `wasm-link-error` (`unknown import`), fixed with `use-value` and a host function. `down(50000)` runs 50 001 wasm frames on the interpreter's own frame stack; with `:max-depth 1000` it ends in `wasm-call-stack-exhausted`, with `:fuel 10` `fac(20)` ends in `wasm-fuel-exhausted`. Trap restarts (retry, return from a frame) come with the debugger, [wasm-backend-lisp#2](https://github.com/egao1980/wasm-backend-lisp/issues/2).
8. **The spec suite.** `wasm-protocol/conformance:run-wast` over the 90 frozen wg-2.0 files on the interpreter: per-file reports (i32, f64, call_indirect, traps shown), about 1 s on SBCL, no failures.

Every expected value is checked; the last line counts mismatches.
