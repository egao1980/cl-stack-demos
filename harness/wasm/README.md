# WebAssembly: read, print, recover, run, save

## Adaptive compilation

Run from this directory with SBCL and wasm-backend-lisp 0.14.0. The first two scripts also run on 0.13.0 in a project pinned to that version. The Brotli script takes the [original 944-function Rust Wasm module](https://github.com/egao1980/wasm-executable-memory/blob/8b361af4edda762741272795338c40a13a82b717/studies/fixtures/heldout/original.wasm) from the research fixtures. Its SHA-256 is `9ef0a025046bf7d87b7cdb8eac3f73a5c8fea2f1adb848cc9768345573fcd8a9`.

```bash
cl-repo run -- sbcl --noinform --no-userinit --no-sysinit --script adaptive.lisp
export BROTLI_WASM=../../../wasm-executable-memory/studies/fixtures/heldout/original.wasm
cl-repo run -- sbcl --noinform --no-userinit --no-sysinit --script adaptive-brotli.lisp
cl-repo run -- sbcl --noinform --no-userinit --no-sysinit --script redefine-call.lisp
```

[adaptive.lisp](adaptive.lisp) builds one 520-function Wasm module per tier and scenario. Eight filters each adjust 65,536 bytes in place. Every output byte must match the independently computed result. Only the work preceding those filters changes.

| Scenario | Work before the first filter batch |
|---|---|
| Control | None |
| Scan | Visit each of 512 distinct functions once |
| Capacity | Execute each of 74 distinct functions 512 times to stress compiled code residency |
| Phases | Pass through three disjoint sets of 160, 160 and 192 functions, 16 calls each |

[adaptive-brotli.lisp](adaptive-brotli.lisp) decompresses a fixed 25-byte input to 65,536 bytes and checks every byte. Only successful decompression is supported by this host. Unexpected JavaScript imports signal an error. The second measurement keeps the warmed decoder and adds a module on the same engine. Each timed call includes decoding, copying the output to the second memory and summing the bytes in Wasm. The setup column measures just the newly instantiated module in each row.

[redefine-call.lisp](redefine-call.lisp) forces plan eviction through another module on the same engine while a caller is stopped. It then inspects the active frame, replaces the leaf and resumes. It also checks that newly edited code can still execute inline after 80 replacements.

The [raw measurements](demo-output.txt) show CPU milliseconds. First includes compilation and median covers the next five batches. Validation of the output buffer is outside the timer. Counters are cumulative per engine except for current resident plans and generated units. A dash means the release lacks that counter.

### Measured results on SBCL 2.6.11, macOS arm64

The 520-function workload used the compiled tier on both registry releases. Startup is the sum of measured module setup, preparatory work and the first filter batch. Warm time is for the filter batch alone. Each scenario ran in one fresh engine per version.

| Scenario | 0.13 startup | 0.14 startup | Startup speedup | 0.13 warm | 0.14 warm | Warm speedup |
|---|---:|---:|---:|---:|---:|---:|
| CONTROL | 49.55 | 48.89 | 1.01× | 2.307 | 2.371 | 0.97× |
| SCAN | 159.94 | 46.76 | 3.42× | 156.034 | 2.304 | 67.72× |
| CAPACITY | 257.81 | 113.83 | 2.26× | 201.989 | 2.367 | 85.34× |
| PHASES | 207.97 | 85.31 | 2.44× | 158.292 | 2.306 | 68.64× |

After the scan, 0.13.0 generated zero loop iterations. Version 0.14.0 generated 3,134,912 across the six batches. In the capacity case, 93 compilations left 64 units resident after 29 evictions. In the phase case 392 plans were evicted and 128 remained. The new release also pays for tracking reuse. Small hot kernels in the separate tier and direct-call controls ranged from about 4% faster to 10% slower on this run.

The real decoder comparison used three fresh processes per version. Each value below is the median of three process results. Each process measured the first call and the median of five subsequent calls separately. The second stage uses the same engine with the already warmed decoder.

| Workload | Tier | 0.13 first | 0.14 first | 0.13 warm | 0.14 warm | Warm speedup |
|---|---|---:|---:|---:|---:|---:|
| brotli | INTERPRETER | 101.838 | 81.387 | 93.337 | 72.763 | 1.28× |
| decode+sum | INTERPRETER | 106.858 | 85.135 | 106.828 | 85.535 | 1.25× |
| brotli | PREDECODED | 96.831 | 91.531 | 95.023 | 90.225 | 1.05× |
| decode+sum | PREDECODED | 109.498 | 105.516 | 110.216 | 105.816 | 1.04× |
| brotli | COMPILED | 131.176 | 145.631 | 95.059 | 87.175 | 1.09× |
| decode+sum | COMPILED | 107.811 | 91.438 | 108.971 | 87.768 | 1.24× |

All three 0.14.0 runs produced identical counters for each tier and workload. Brotli used generated instruction groups but no whole compiled loops. The second module added 391,865 generated loop iterations. The interpreter was fastest for this input. Version 0.14.0 also specializes ordinary memory loads by width, so the version comparison includes that improvement. A single repetitive payload cannot predict throughput for other compressed data.

## Guarded direct calls

Run the [call benchmarks](calls.lisp) and [live changes](redefine-call.lisp) with SBCL and wasm-backend-lisp 0.13.0 from this directory.

```bash
cl-repo run -- sbcl --noinform --no-userinit --no-sysinit --script calls.lisp
cl-repo run -- sbcl --noinform --no-userinit --no-sysinit --script redefine-call.lisp
```

The benchmark compares the same sum written three ways. `plain` computes 3n − 2 directly, `single` calls a helper for the subtraction and `chain` calls a helper that calls another helper. Each sums 200,000 terms. `store` adds a memory write per iteration. `twice` runs the chain twice per term. Results are checked against a closed-form sum wrapped to i32 and the store is checked byte by byte. The two other workloads measure a loop with 500,000 identity calls and a straight-line caller invoked 100,000 times through a saved export.

The live demo interrupts a running caller, reads its counter with `eval-in-frame` and changes its innermost callee to return zero. The handler resumes the existing frame. The next call must see the replacement, so the loop exits. Another definition can run inline again. A separate check edits a helper 80 times while keeping the caller export, exercising the engine's compilation limit.

The [raw output](demo-output.txt) shows both registry versions. Run the same `calls.lisp` in a separate project resolved to 0.12.0 for the baseline. The live demo requires the new counters. Cold is the first batch, including any compilation. Warm times are medians of seven batches after one additional warmup batch. Setup and validation are outside the timer. Inlined counts are totals over the seven measured batches and include nested calls.

These measurements used fresh SBCL 2.6.11 processes on macOS arm64. Times are CPU milliseconds. Speedup compares the two warmed compiled tiers.

| Workload | 0.12.0 compiled | 0.13.0 interpreter | 0.13.0 compiled cold | 0.13.0 compiled warm | Speedup |
|---|---:|---:|---:|---:|---:|
| `identity` | 92.245 | 96.716 | 3.208 | 1.281 | 72.01× |
| `direct` | 88.510 | 78.372 | 68.237 | 64.999 | 1.36× |
| `plain` | 0.841 | 43.538 | 4.491 | 0.853 | 0.99× |
| `single` | 53.103 | 69.651 | 6.297 | 1.153 | 46.06× |
| `chain` | 86.387 | 102.354 | 9.128 | 1.751 | 49.34× |
| `store` | 106.119 | 119.812 | 12.432 | 2.029 | 52.30× |
| `twice` | 152.504 | 177.347 | 12.941 | 3.449 | 44.22× |

On this machine the single helper cost 0.30 ms more than the directly written loop over 200,000 terms. Each standalone call through the saved export still crosses the Lisp to Wasm boundary. For short workloads, compare the cold batch as well. Each workload starts with a fresh engine, so these measurements do not cover saturation of the engine's plan cache.

The last part of `redefine-call.lisp` changes a leaf from a second thread without a debugger stop. The worker can leave its loop only after the new definition takes effect. The check runs 12 times. Timing determines how many iterations finish before a cross-thread edit takes effect.

## Compare execution tiers at the REPL

With wasm-backend-lisp 0.12.0 or later and SBCL, run [tiers.lisp](tiers.lisp) from this directory. The script uses Common Lisp throughout.

```bash
cl-repo run -- sbcl --noinform --no-userinit --no-sysinit --script tiers.lisp
cl-repo run -- sbcl --noinform --no-userinit --no-sysinit --script interrupt-loop.lisp
```

The same module runs on the interpreter, the predecoded tier and the compiled tier. After warming the caller, the demo stops at a breakpoint, edits a local with `eval-in-frame`, resumes and then redefines the callee. It checks that the edit affects one call and the new definition reaches both the saved export and its caller. A second check steps inside a hot integer loop and verifies the exact trap path at every fuel boundary.

[interrupt-loop.lisp](interrupt-loop.lisp) waits for a worker to complete generated iterations, interrupts it from another thread and checks the live counter against the last store. The handler evaluates a local, redefines the function and restarts the frame with its original argument. The script then runs a nested conditional with operands live across both arms. For eight starting addresses near a page boundary and every fuel budget from 0 through 500, it compares the compiled result or trap path and the final 64 bytes against the interpreter.

The table reports CPU milliseconds. Setup includes parsing and instantiation. First measures one invocation, including any compilation it triggers. Warmup and median measure batches, with five samples for the median. The identity benchmark uses 150,000 invocations per batch, the scan uses four and the other benchmarks use one each. The bytes column measures allocation for the median sample. Decoded and compiled count runs of prepared and compiled code across the five measured batches. Units counts successful compilations since engine creation. A zero count helps identify fallback to another tier.

The last two columns count entries into generated loops and iterations completed by those loops. Both are totals across five timed samples. Compare the same script in a project pinned to 0.11.0 to isolate the change from compiled instruction groups to whole loops. That release has no loop counters, so those columns read zero. Use `--baseline` only for versions older than 0.11.0.

The extra workloads cover both arms of a branch, an early-exit byte scan, a byte transform and unaligned reads and writes to the same word. The scan processes 60,000 bytes four times per batch. The transform processes 60,000 bytes once. The branch and word loops each execute 300,000 iterations. Input initialization and output checks are outside the timer. A separate test stops on an out-of-bounds load, grows memory, edits a byte and retries. Replaying the preceding store would overwrite the edit and fail the check.

### Whole-loop measurements

The [captured output](demo-output.txt) includes runs of the same script on the two registry releases in separate SBCL 2.6.11 processes on macOS arm64. Times are CPU milliseconds. Speedup divides the old compiled median by the new compiled median. The first call uses a single invocation even for `scan` and `id`. The setup column in the raw output covers parsing and instantiation separately.

| Kernel | 0.11.0 compiled median | 0.12.0 interpreter median | 0.12.0 compiled first | 0.12.0 compiled median | Speedup |
|---|---:|---:|---:|---:|---:|
| `id` | 51.372 | 49.393 | 0.002 | 49.725 | 1.03× |
| `call` | 99.980 | 92.628 | 97.069 | 97.210 | 1.03× |
| `block` | 147.254 | 154.418 | 7.367 | 4.815 | 30.58× |
| `f32` | 27.876 | 36.808 | 21.331 | 18.734 | 1.49× |
| `f64` | 37.520 | 48.273 | 31.258 | 28.658 | 1.31× |
| `mix` | 22.433 | 64.020 | 6.233 | 3.241 | 6.92× |
| `memory-loop` | 80.424 | 75.428 | 4.868 | 1.239 | 64.91× |
| `branch` | 84.129 | 73.469 | 4.872 | 0.814 | 103.35× |
| `scan` | 60.761 | 70.770 | 5.354 | 1.222 | 49.72× |
| `transform` | 16.553 | 17.857 | 5.732 | 0.262 | 63.18× |
| `overlap` | 95.528 | 84.693 | 7.590 | 1.430 | 66.80× |

Nine kernels ran generated loops. The `call` and `id` controls recorded zero loop iterations and changed little between releases. On this run `call` was about 5% slower than the 0.12.0 interpreter. The cost of compilation is visible on the byte transform, which took 5.73 ms on first use and 0.26 ms warmed. These are measurements of individual kernels on one machine. Test a representative workload before choosing a tier.

### Earlier comparison of instruction groups

On SBCL 2.6.11 the 0.11.0 compiled tier took 22.2 ms for the integer loop, versus 52.0 ms predecoded and 65.6 ms interpreted. Compiled f32 and f64 loops were about 1.39× and 1.29× faster than the same release's interpreter. The predecoded conditional benchmark took 9% longer. Identity calls, the internal call loop and the memory loop recorded no compiled groups and ran close to interpreter speed. The script also compares 62,400 float results bit for bit across the tiers.

## Other Wasm demos

`harness-demos-wasm` shows **wasm-protocol 0.18** (WAT as Lisp forms: [#56](https://github.com/egao1980/wasm-protocol/issues/56)), **wasm-protocol 0.17** and **wasm-backend-lisp 0.10.0** (the rest of WebAssembly 3.0: [#44](https://github.com/egao1980/wasm-protocol/issues/44), [wasm-backend-lisp#19](https://github.com/egao1980/wasm-backend-lisp/issues/19), [#20](https://github.com/egao1980/wasm-backend-lisp/issues/20)), **repl-backend-wasm 0.3.0** and **wasm-protocol 0.16** (printed REPL values for 3.0 results, [repl-backend-wasm#6](https://github.com/egao1980/repl-backend-wasm/issues/6)), **wasm-protocol 0.14** (WebAssembly 3.0 slices 1–6: [#30](https://github.com/egao1980/wasm-protocol/issues/30)–[#35](https://github.com/egao1980/wasm-protocol/issues/35), plus canonical type identity, [#45](https://github.com/egao1980/wasm-protocol/issues/45)), **wasm-backend-lisp 0.9.0** ([#7](https://github.com/egao1980/wasm-backend-lisp/issues/7)–[#12](https://github.com/egao1980/wasm-backend-lisp/issues/12)), and before them **wasm-protocol 0.6** ([#1](https://github.com/egao1980/wasm-protocol/issues/1), [#2](https://github.com/egao1980/wasm-protocol/issues/2), [#3](https://github.com/egao1980/wasm-protocol/issues/3), [#13](https://github.com/egao1980/wasm-protocol/issues/13), [#19](https://github.com/egao1980/wasm-protocol/issues/19), [#22](https://github.com/egao1980/wasm-protocol/issues/22)) **wasm-backend-lisp 0.3.0** ([#1](https://github.com/egao1980/wasm-backend-lisp/issues/1), [#2](https://github.com/egao1980/wasm-backend-lisp/issues/2), [#3](https://github.com/egao1980/wasm-backend-lisp/issues/3)) and **repl-backend-wasm 0.1.0** ([cl-stack#981](https://github.com/egao1980/cl-stack/issues/981)): WebAssembly 2.0 text (WAT) read into Lisp objects and printed back, comments kept, and the same module saved as a standard `.wasm` that Node runs and that loads back with its `$names` and comments, the 2.0 validator, modules run on the Lisp interpreter behind the engine protocol, the live debugger: fix and continue, restarts, stepping, interrupt; and a live session saved as a standard `.wasm` that wasm-tools, Node and Wasmtime accept.

Code: [`src/demo.lisp`](src/demo.lisp), [`src/engine.lisp`](src/engine.lisp), [`src/debug.lisp`](src/debug.lisp), [`src/repl.lisp`](src/repl.lisp), [`src/snapshot.lisp`](src/snapshot.lisp), [`src/wasm3.lisp`](src/wasm3.lisp), [`src/wasm3b.lisp`](src/wasm3b.lisp), [`src/wasm3c.lisp`](src/wasm3c.lisp), [`src/wasm3d.lisp`](src/wasm3d.lisp), [`src/repl3.lisp`](src/repl3.lisp), [`src/wasm3e.lisp`](src/wasm3e.lisp), [`src/forms.lisp`](src/forms.lisp). [`demo-output.txt`](demo-output.txt) is the output of the last run, on the published package.

## Run

```bash
cd harness/wasm
cl-repo run -- sbcl --noinform --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-wasm")' \
  --eval '(harness-demos-wasm:run-demos)' > demo-output.txt 2>&1
node node-check.mjs >> demo-output.txt   # the saved demo.wasm under Node
```

Section 11 runs `wasm-tools validate`, `node session-check.mjs session.wasm` and Wasmtime (`uv run --with wasmtime python`) itself, through process-protocol; a tool not on `PATH` is skipped with a note. `node session-check.mjs` alone prints the saved session's state.

## What it shows

1. **A module.** `;;@think` and `(; … ;)` comments, `$add` and a recursive `$fac`, a memory with an inline export, a data segment with `\u{…}` and `\hh` escapes, and `f64` / `f32 nan:0x…` constants. `read-wat` gives the model: inline exports expanded in place, `$names` beside their indices, data as octets, floats as exact bit patterns, comments on the node they precede. Printed `:folded` and `:flat`, and both read back `wasm-equal`.
2. **REPL input.** `read-wat-input` against that module: a bare `func` field (`:fields`) and bare instructions, flat and folded (`:instructions`), with `$add` and `$fac` resolved from the module.
3. **A `.wast` script.** `read-wast` on a module, two `assert_return`s, an `assert_malformed` quote module and a `register`.
4. **Errors and restarts.** Malformed text gives `wat-syntax-error` with line and column. A module with one bad field is read with `skip-field`. An unknown `$ad` is fixed with `use-value 0`; the call takes the target's name `$add` (wasm-protocol#8, fixed in 0.3.2), so the printed module reads back.

5. **Save as `.wasm` and load back.** `write-wasm` to octets and to `demo.wasm`: a standard binary with the `name` section and a `cl-stack.comments` custom section (other runtimes ignore it). `read-wasm` of the file equals `module-binary-form` of the module: `$demo`, `$add`, `$a` / `$b`, the `;;@think` and `;; adds two numbers` comments and `call $fac` come back; the implicit types the binary needs are now explicit fields. A truncated file gives `wasm-binary-error` with the octet offset; a damaged comments section gives `wasm-custom-section-error`, taken with `skip-section` (the section stays opaque, names still load). [`node-check.mjs`](node-check.mjs) loads `demo.wasm` in Node: `add`, `fac` (i64 as BigInt) and the greeting in memory.
6. **Validate.** `validate-module` on the module from 1. `type-instructions` types bare expressions as a REPL would: `i64.eqz i32.add` gives results `(i32)` and params `(i32 i64)`, `call $fac` takes its `i64` as a param, after `unreachable` the stack is polymorphic; a sequence that does not fit gives `instructions: i32.add (instructions 2): type mismatch: expected [i32 i32], got [i32 i64]`. `validate-fields` accepts a new `$square` with an inline export and refuses a `$half` whose body leaves an `f64`. Redefining `$add` as `i64`: `read-wat-input` against the session module with `:redefine t` gives the new field and, as a third value, the `(new . old)` pairs; `validate-fields` with those as `:replaces` re-checks the caller: `func 1 $double: call (body 2): type mismatch: expected [i64 i64], got [i32 i32]` ([wasm-protocol#12](https://github.com/egao1980/wasm-protocol/issues/12), 0.4.1). With the same type, a body that calls the module's `$double` is read the same way and only the new body is checked. A module with four errors gives `wasm-validation-error` with `skip-field`; a handler that records each and skips collects all four, in the reference interpreter's order.
7. **Run it.** A `wasm-backend-lisp:lisp-engine` instantiates a module whose `$add` calls a Lisp host function (`make-host-function`). `invoke` with Lisp values: `add(2, 3)` = 10 (the host doubles), `#xFFFFFFFF` goes in unsigned and comes out signed, `fac(20)` as i64, an `f64` result as a `wasm-float` bit pattern. A mutable global and the memory read and written from Lisp. `div(7, 0)` traps: `wasm-integer-divide-by-zero` (`integer divide by zero: func 2 $div, i32.div_s (body 2)`), seen by a `handler-bind` handler at the trap site, before the call unwinds; `i32.div_s` overflow gives `wasm-integer-overflow`. The host function fails: `wasm-host-error` with the Lisp error as cause, taken with `use-value '(99)`, and the call finishes with 99. Instantiating without the import: `wasm-link-error` (`unknown import`), fixed with `use-value` and a host function. `down(50000)` runs 50 001 wasm frames on the interpreter's own frame stack; with `:max-depth 1000` it ends in `wasm-call-stack-exhausted`, with `:fuel 10` `fac(20)` ends in `wasm-fuel-exhausted`. Trap restarts (retry, restart or return from a frame): item 9.
8. **The spec suite.** `wasm-protocol/conformance:run-wast` over the 90 frozen wg-2.0 files on the interpreter: per-file reports (i32, f64, call_indirect, traps shown), about 1 s on SBCL, no failures.

9. **Fix and continue: the debugger** ([`src/debug.lisp`](src/debug.lisp)). `report(5, 0)` calls `avg(50, 0)`, which divides by zero. A `handler-bind` handler at the trap, with the frames still live: the restarts offered (`retry-instruction`, `use-value`, `restart-frame`, `return-from-frame`), the backtrace from `call-frames` (`func 0 $avg, i32.div_s (body 2)`, `func 1 $report, call (body 7)`), the locals by name (`$sum` 50, `$n` 0; `$report`'s `$scaled` 50), the operands, `eval-in-frame` of `(i32.mul (local.get $sum) (i32.const 2))` = 100. Then `redefine-fields` with an `$avg` that returns 0 for `$n` = 0 and `restart-frame` on its frame: the call finishes with 1000. The export `avg` is the same cell (EQ) before and after. `peek(70000)` reads past the one page of memory: the handler grows the memory from Lisp, writes 42 and takes `retry-instruction`; the load gives 42. Stepping: `invoke … :step t` on `main(3)` = `sq(3) + 1`, a handler on `wasm-stepped` prints each stop and picks step-over, step-into (into `$sq`), step-out (back in `$main`), continue. Interrupt: `spin()` loops forever in a concurrency-protocol thread (`:fuel` 10^9 as a hang guard); the main thread finds it with `engine-calls` and calls `interrupt-call`; the looping thread's handler shows the `wasm-interrupted` stop (frame, `$i`, restarts) and continues; a second interrupt is left by a non-local exit. The thread is joined with a deadline, `engine-calls` is empty, and a plain `invoke` works afterwards.

10. **The REPL** ([`src/repl.lisp`](src/repl.lisp)): `repl-backend-wasm` through `repl-protocol` only, as a harness whose replies are annotated WAT would drive it. The session's first module imports a Lisp `print`. A `;;@think 1: …` comment and a `func $avg` with an inline export: `added func 1 $avg`, `added export "avg"`; the comment comes back from `repl-documentation`, the type from `repl-arglist`. Bare instructions run as `$repl:<results>`: `(i32.const 2)`; flat input with two results; the host's output as the eval's output; `i32.add` alone is refused (`instructions take operands: [i32 i32]`). `$avg(10, 0)` stops as a `debugger-state` with the engine's restarts; backtrace `func 1 $avg, i32.div_s (body 2)` / `func 2 $repl:i32, call (body 2)`, locals `$sum` / `$n`, eval in frame 0. Redefining `$avg` while stopped and `repl-restart-frame 0` gives `(i32.const 0)`. A memory trap: `USE-VALUE` with `:arguments ("(i32.const 7)")`; then a grow from another input and `RETRY-INSTRUCTION`. `;;@step` and `repl-step` into `$avg` and out. An endless loop: `repl-timeout`, its `interrupt` restart returns the `interrupted` stop, `ABORT`; the session goes on.

11. **Save a session** ([`src/snapshot.lisp`](src/snapshot.lisp), [wasm-backend-lisp#3](https://github.com/egao1980/wasm-backend-lisp/issues/3)). A session on a `lisp-engine`: a module with globals `$count` (i32), `$total` (i64), `$note` (mutable `externref`), a memory, a table and functions; `visit(5)`, `visit(-3)` change the globals and log into memory, `set(2)` puts `$seven` in the table, Lisp writes a text at 1000, grows the memory and writes at 70000; `redefine-fields` replaces `$seven`'s body (7 → 77) and adds `$average` with its export and a global `$mode` ([wasm-protocol#22](https://github.com/egao1980/wasm-protocol/issues/22)). `per(0)` traps and its handler tries `snapshot-instance`: `wasm-call-running` (`cannot save an instance while a call runs`), the stopped call among its calls. A Lisp object in `$note` has no constant form: `wasm-snapshot-value-error` (`no constant form for a value: global 2`), taken with `use-null`; the instance keeps its object. The snapshot validates and `write-wasm` saves `session.wasm` (500 octets); printed: the globals with their current values as constants, the memory at 2 pages, and the generated active segments (three data stretches, the table element). Loaded back with `read-wasm` + `instantiate` on a fresh engine: same globals and memory octets, `$note` null, `via(2)` = 77 (the redefined body through the table), `average()` works. `wasm-tools validate` passes; [`session-check.mjs`](session-check.mjs) under Node and the same reads under Wasmtime print the same line as Lisp computes.

12. **WebAssembly 3.0, slices 1–2** ([`src/wasm3.lisp`](src/wasm3.lisp)). One module with two memories, `$a` (i32) and `$b` (`i64 1 4`), and an `i64` table. `limits-address-type` gives `(:i32 :i64)`; it validates. On the interpreter: `$b` grows to 2 pages, a store and load at 70000; `ld(2^32)` traps (`wasm-memory-out-of-bounds`): i64 addresses do not wrap. `memory.copy $a $b` copies across memories; `call_indirect` through the i64 table. Tail calls: `count(10^6, 0)` by `return_call` runs a million steps in one frame (500000500000), while `deep(10^6)` by plain `call` ends in `wasm-call-stack-exhausted`. `snapshot-instance` saves `wasm3.wasm`; loaded back in Lisp, validated by `wasm-tools`, run by Node and by Wasmtime (memory64, multi-memory, tail calls switched on): all print `size=2 ld(70000)=42 ld-a(5)=7 via(1)=9 count(10^6)=500000500000`.

13. **WebAssembly 3.0, slices 3–4** ([`src/wasm3b.lisp`](src/wasm3b.lisp)): typed function references and exceptions. A table of non-null `(ref $ii)` starts every slot as `$inc` from its init expression; `call_ref` calls through it. `$check` throws `$oops` two frames down; `safe` catches it with `try_table (catch $oops $h)` and gets the payload on the label. Called from Lisp, `check(500)` ends in a `wasm-exception` carrying the instance's tag and `(500)`. `snapshot-instance` saves `wasm3b.wasm`; it loads back in Lisp, `wasm-tools` validates it, and Node and Wasmtime run it: all print `apply(0,41)=42 apply(1,21)=42 safe(5)=5 safe(500)=1500`.

14. **WebAssembly 3.0, slice 5: SIMD** ([`src/wasm3c.lisp`](src/wasm3c.lisp), [wasm-protocol#34](https://github.com/egao1980/wasm-protocol/issues/34), [wasm-backend-lisp#11](https://github.com/egao1980/wasm-backend-lisp/issues/11)). A module with `v128`: `dot` loads two `i32x4` vectors from memory with `v128.load`, multiplies them with `i32x4.mul`, adds the lanes with `i32x4.extract_lane` (70) and adds the products into a mutable `v128` global `$acc`; Lisp sees `$acc` as one unsigned integer, lane 0 in the low bits (`#x000000400000002A000000180000000A`, lanes 10 24 42 64). `f32x4.sqrt` of 1 4 9 16 (lanes add to 10), `i8x16.shuffle` reverses a vector's lanes (4321), `i8x16.relaxed_swizzle` picks bytes (index `0x80` gives 0 on every profile). `f32x4.relaxed_madd` of (1+2⁻¹²)² − (1+2⁻¹¹) gives 0: the interpreter takes the deterministic profile (unfused; fused would give 2⁻²⁴). `v128.load` past the end of memory gives `wasm-memory-out-of-bounds`. `snapshot-instance` saves `wasm3c.wasm` with `$acc` as a `v128.const`; it loads back in Lisp, `wasm-tools` validates it, and Node and Wasmtime run it (the exports return `i32`: `v128` does not cross to JS or wasmtime-py): all print `acc=140 dot=70 acc=210 roots=10 shuffle=4321 pick=6587`.

15. **WebAssembly 3.0, slice 6: GC** ([`src/wasm3d.lisp`](src/wasm3d.lisp), [wasm-protocol#35](https://github.com/egao1980/wasm-protocol/issues/35), [#45](https://github.com/egao1980/wasm-protocol/issues/45), [wasm-backend-lisp#12](https://github.com/egao1980/wasm-backend-lisp/issues/12)). A rec group of four types: `$shape` with a packed `i8` tag, `$leaf` and a final `$node` as its subtypes, and `$kids`, an array of `anyref`. Wasm builds the tree `(1 (leaf 10) (node 5 (leaf 20)))`, with an `i31` as the first kid, and sums it (36). `br_on_cast` classifies each kid (i31, `$leaf`, `$node`; the kids array itself matches none). `ref.cast` of a node to `$leaf` gives `wasm-cast-failure`; `array.get` past the end gives `wasm-array-out-of-bounds`. In Lisp, `invoke` returns a `gc-struct`: `gc-struct-type` gives its type-def, `gc-struct-field` the packed tag unsigned (253; `struct.get_s` gives -3) and the kids, `gc-array-element` an `i31` and a `$leaf`. `(setf gc-struct-field)` sets the leaf's mutable `$val` to 100 and wasm's sum sees 126; on the immutable tag it gives `wasm-access-error` (`immutable field`). Canonical type identity: a second module with the same rec group gets the same `canonical-type` for `$node` (EQ, also `value-type-identity` of the tree), imports `make` by type and casts its kid to its own `$leaf` (10); the same module with an `i16` tag does not link (`wasm-link-error`, `incompatible import type`). `snapshot-instance` saves `wasm3d.wasm` with the tree in the mutable global `$tree` as nested `struct.new` / `array.new_fixed` constants; it loads back in Lisp, `wasm-tools` validates it, and Node and Wasmtime run it (the exports return `i32`): all print `total=36 kinds=123 bump=37 total=37`. The same tree in a second global, `$alias`, has no constant form (a constant cannot share it): `wasm-snapshot-value-error`, taken with `use-null`.

16. **REPL values for WebAssembly 3.0** ([`src/repl3.lisp`](src/repl3.lisp), [repl-backend-wasm#6](https://github.com/egao1980/repl-backend-wasm/issues/6), repl-backend-wasm 0.3.0 on wasm-protocol 0.16.0's `value-constant`). A value wasm can build again prints as the WAT that builds it, on one line: `(v128.const i16x8 1 … 8)` prints as `(v128.const i32x4 0x20001 0x40003 0x60005 0x80007)`; a `$line` of two `$point`s as nested `struct.new`, and pasted into `(call $len …)` it gives 3; a packed `i8` array with its stored bits (`-1` → `255`); `(ref.i31 (i32.const -5))`; a struct as `externref` as `(extern.convert_any (struct.new …))`; typed nulls. A value it cannot build prints as a `;;` comment that runs nothing when pasted back: a cycle `;; (ref $node) struct (i32.const 1) <struct $node>`, one struct shared by an array's elements, a caught exception `;; exn $oops (i32.const 7)`, a Lisp object as `externref`. Kept in a global, the cycle is used from there; `repl-arglist` prints `(ref $line)`; a stopped frame shows its struct local the same way. Failure path: `save-session` with the cycle in `$keep` signals `wasm-snapshot-value-error` (`no constant form for a value: global 0`), taken with `use-null`.

17. **WebAssembly 3.0, the rest** ([`src/wasm3e.lisp`](src/wasm3e.lisp), [wasm-protocol#44](https://github.com/egao1980/wasm-protocol/issues/44)). Extended constants: global `$end` is `$base + $stride`, `$stride` is `4 * 16`, `$big` is `10^6 * 10^6 - 1`, and the data segment's offset is `$base + 8`. An `(@note …)` annotation is read and dropped; a function named `$"read byte"` prints back quoted. A global reading a later global, one reading a mutable global, and an `i32.div_s` in a constant are refused. The module runs on the interpreter, saves as `wasm3e.wasm` and loads back. `wasm-tools` validates it, and Node and Wasmtime compute the same constants: all print `end=1064 big=999999999999 greeting=26984`. Then GC values from Lisp ([wasm-backend-lisp#19](https://github.com/egao1980/wasm-backend-lisp/issues/19), [#20](https://github.com/egao1980/wasm-backend-lisp/issues/20)): a `$id` struct set into a `(ref null $point)` global gives `wasm-value-error`. An engine with `:max-array-length 4096` traps `array.new_default` of 100000 elements with `wasm-exhaustion` ("out of memory"); the handler raises the bound and takes `retry-instruction`, and the call returns 100000. Last, both frozen spec suites run on the interpreter: wg-3.0, all 258 files, 65199 commands, no failures; wg-2.0, 90 files, with the 41 commands that 3.0 changed skipped.

18. **WAT as Lisp forms** ([`src/forms.lisp`](src/forms.lisp), [wasm-protocol#56](https://github.com/egao1980/wasm-protocol/issues/56), wasm-protocol 0.18.0). A Lisp loop inside a backquote builds `$sq0` … `$sq3` and a `$sum` that calls them; the `wat` macro reads it, the interpreter runs it (`sum()` = 14). `redefine-fields` takes forms: `$sq3` becomes a cube with the value spliced in, and `sum()` gives 32. The same module written as literal WAT behind the opt-in `#w` reader macro (`wat-readtable`; comments, `$ids` and `0x1` kept) reads to an equal module. `wat-forms` gives a module read from text back as forms: `(:id "Mix")` for an id with upper case, `1.5` as a Lisp float, bytes that are not text as a vector; they read back equal, also through `prin1` and `read`. Failure paths: an unknown operator in forms is a `wat-syntax-error`, taken with `skip-field`; unclosed WAT after `#w` is a `wat-reader-error` (also a `reader-error`) at read time.

Every expected value is checked; the last line counts mismatches.
