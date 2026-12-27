# WebAssembly: read, print, recover, run, save

## Faster compact dispatch

wasm-backend-lisp 0.25.0 runs a warm CPython route in **213 ms instead of 481 ms** and a warm mixed Brotli decode in **102 ms instead of 187 ms**, compared with 0.23.0. Allocation did not change.

A CPU profile and a count of executed operations showed where the time went. **43% of the 273 million instructions CPython runs are `block`**: compilers open one block per `br_table` target, nested directly inside each other, and each one went through the whole dispatch loop. Such a chain now opens in one step. Brotli spends its time on locals, constants and i32 arithmetic. Stretches of those now run in one loop that keeps the position and stack height in local variables and writes them back before anything that can trap, call or stop.

Four alternating pairs of fresh processes on Apple Silicon, macOS, SBCL 2.6.11. Medians across the processes. CPython routes use the guest's clock, the rest CPU time.

| | 0.23.0 | 0.25.0 |
|---|---:|---:|
| CPython, one warm route, ms | 481 | 213 |
| CPython, whole process, user s | 11.4 | 7.5 |
| Brotli, first mixed decode, ms | 194 | 109 |
| Brotli, warm mixed decode, ms | 187 | 102 |
| Brotli, whole process, user s | 4.1 | 3.5 |
| CPython, peak RSS, MB | 717 | 653 |
| Brotli, peak RSS, MB | 443 | 441 |

The CPython peak varies between runs (659 to 717 MB before, 649 to 658 MB now), so do not read much into that row.

What did not help: writing the i32 operations into the existing loop and flattening its dispatch. That changed nothing for Brotli (186 to 191 ms) and made CPython slightly slower (490 to 520 ms) in single runs in one image, most likely because the loop's variables lived on the stack across every call. The gain came from a separate loop without calls.

The default interpreter tier is not faster. Its remaining cost is mostly two generic readers in wasm-protocol, see [wasm-protocol#78](https://github.com/egao1980/wasm-protocol/issues/78).

Every route returned cost 105 and distance sum 15,148, and every Brotli byte matched. The mixed input still takes exactly 75,111,245 direct dispatches over eight calls. The compact tier passed 93,176 commands across 348 spec files, and [interrupt-loop.lisp](interrupt-loop.lisp), [compact.lisp](compact.lisp) and [regions.lisp](regions.lisp) passed as before. To repeat the timings, run `cpython.lisp` and `brotli-memory.lisp` as described under [the phase counters](#reproduce-the-phase-counters); `BR-MS` lists the eight decodes.

### What the backend tells you

[refusals.lisp](refusals.lisp) shows two additions from 0.24.0. With the log level at `:debug` the compiled tier logs one line for each compilation. A redefinition that asks for more memory than the host can give is refused as a whole, and the instance keeps its old functions and memory.

```sh
cl-repo run -- sbcl --noinform --no-userinit --no-sysinit --script refusals.lisp
```

## Allocation by phase

On the compact tier, CPython 3.15.3 allocated **70% fewer bytes** from setup through shutdown, and eight mixed Brotli decodes allocated **85% fewer bytes**. The live heap stayed almost unchanged. The shorter startup helped a six-route Python job finish sooner, but each warm route took **8% longer** in alternating tests. Brotli improved both at setup and during decoding.

SBCL allocation sampling pointed to two different costs. During instantiation, collecting instruction operands and visiting compact code accounted for about 59% of samples. During execution, the dispatch and call paths dominated. After frame reuse, integer operations accounted for most of the remaining Brotli samples. These samples guided the changes. The byte counts below come from independent runs without the profiler.

[wasm-protocol 0.21.0](https://github.com/egao1980/wasm-protocol/pull/65) reads block and indirect-call signatures from compact code when assigning types. It skips the temporary scalar argument lists that showed up in the instantiation profile. Validation still runs on every instantiation.

[wasm-backend-lisp 0.22.0](https://github.com/egao1980/wasm-backend-lisp/pull/52) reuses unobserved frames within an outer call. Each of the 64 small local counts has room for two retired frames. Larger frames share two slots. A local vector must match the new length and all parameters and locals are initialized on entry. Frames exposed to the debugger and frames borrowing another frame's locals stay out of the cache. Integer handlers specialize on the width. A logical right shift by a multiple of 64 keeps the original signed value.

### Where the allocations changed

| Compact workload | 0.21.0 MiB | 0.22.0 MiB | Allocation change |
|---|---:|---:|---:|
| CPython instantiation | 654.41 | 246.88 | 62.3% lower |
| Startup to READY | 211.99 | 25.25 | 88.1% lower |
| Six routes through shutdown | 51.66 | 0.62 | 98.8% lower |
| First route | 3.75 | 0.06 | 98.3% lower |
| Warm route | 3.75 | 0.00 | Below resolution |
| CPython total including setup | 919.75 | 274.43 | 70.2% lower |
| Brotli instantiation | 74.46 | 33.11 | 55.5% lower |
| First decode | 30.19 | 13.09 | 56.6% lower |
| Warm decode | 19.59 | 1.62 | 91.7% lower |
| Eight decodes | 167.42 | 24.54 | 85.3% lower |

Numbers in MiB are cumulative SBCL allocations, including reclaimable temporaries. The CPython and Brotli counters start after reading and preparing the module. Instantiation includes validation and excludes constructing the import list. CPython startup runs through the first flushed `READY`. Each route is bracketed by its two WASI monotonic clock reads. The script uses the first six pairs after `READY`, excluding shutdown clock reads. The after-ready total includes the six routes, reporting and shutdown. Brotli measures eight checked decodes of the mixed input, including copying and comparing the output, with fixture preparation excluded.

The counter advances in allocation regions. A reported zero means the counter did not advance during that interval. Use the longer intervals to assess small allocations. The first and warm rows are subsets of the full workload.

### Timing and live memory

| Alternating releases | 0.21.0 ms | 0.22.0 ms | Time change |
|---|---:|---:|---:|
| Warm Python route | 441.54 | 478.14 | 8.3% higher |
| Mixed Brotli setup | 76.91 | 33.37 | 56.6% lower |
| Warm mixed decode | 201.95 | 192.15 | 4.9% lower |
| Eight mixed decodes | 1,622.51 | 1,542.03 | 5.0% lower |

We alternated the two published versions for four pairs of fresh processes per workload, reversing the order on every pair. The table compares medians across those processes. This reduces the effect of changes in host speed between runs. The following independent three-run comparison includes launch and shutdown for Python and separates setup from execution for Brotli.

| Compact workload | Release | Ready or setup ms | First ms | Warm ms | Total or eight calls ms |
|---|---|---:|---:|---:|---:|
| CPython | 0.21.0 | 5,090.40 | 499.26 | 491.29 | 8,459.06 |
| CPython | 0.22.0 | 4,320.00 | 470.42 | 474.44 | 7,574.82 |
| Mixed Brotli | 0.21.0 | 77.52 | 200.56 | 202.83 | 1,621.53 |
| Mixed Brotli | 0.22.0 | 33.26 | 191.66 | 189.91 | 1,521.11 |

| Workload | Release | Live heap MiB | Peak RSS MiB |
|---|---|---:|---:|
| CPython | 0.21.0 | 177.71 | 690.6 |
| CPython | 0.22.0 | 177.75 | 619.9 |
| Mixed Brotli | 0.21.0 | 59.27 | 440.3 |
| Mixed Brotli | 0.22.0 | 59.28 | 419.1 |

Peak RSS fell 10.2% for CPython and 4.8% for Brotli. Most of the avoided allocations were temporary. Warm Python timing moved in opposite directions in the two comparisons. For steady-state performance we give more weight to the alternating tests. All four pairs favored 0.21.0 on warm routes, as did six earlier pairs against a source checkout of the candidate (445.2 vs 475.7 ms). We have not isolated the cause of that slowdown. The paired command including cl-repo took 12.58 vs 12.23 seconds for the six-route job. The three-run application benchmark below the paired results excludes the outer cl-repo launcher.

Both releases ran on an Apple M4, macOS 27.2.1, SBCL 2.6.11. Except for the alternating pairs, each benchmark column reports the median of three fresh processes. The timed runs omit phase instrumentation and heap collections. [CPython routing](#python-routing-benchmark) measures elapsed time across six routes. [Brotli](#profile-guided-regions) measures CPU time and excludes binary loading. Warm is the median after the first call in each process. The diagnostic runs measure live dynamic space after two full collections with the instance still reachable and peak RSS over the whole process, including the launcher.

### Determinism and live editing

Both releases produced cost 105 and distance sum 15,148 on every route. Python reads the WASI clock, so guest dispatch counts can vary. On the fixed mixed Brotli input both releases made exactly 75,111,245 direct dispatches over eight calls. At six mixed and twelve repeated-input fuel limits the compact and compiled tiers matched interpreter traps, locations and memory.

With 0.22.0 the compact suite passed 93,176 commands across 348 spec files. The readers agreed on 9,328 valid modules and errors. The [interrupt demo](interrupt-loop.lisp) checked 4,008 nested-branch cases per optimized tier, stopped execution, inspected memory and restarted an edited function. In [the live-edit demo](compact.lisp) the stopped call finished its original definition with the edited argument. A saved export and a restored snapshot both used the replacement.

### Reproduce the phase counters

Set the absolute paths described under [Python](#python-routing-benchmark) and [Brotli](#profile-guided-regions). From this directory run the following commands with cl-repo and SBCL.

```sh
WASM_ALLOCATION_PHASES=1 WASM_LIVE_HEAP=1 sh cpython.sh compact
WASM_ALLOCATION_PHASES=1 BROTLI_TIER=compact cl-repo run -- sbcl \
    --noinform --dynamic-space-size 4608 --control-stack-size 64 \
    --no-userinit --no-sysinit --script brotli-memory.lisp
```

`PY-BYTES` lists instantiation, startup, all activity after `READY` and six individual routes. `BR-BYTES` lists instantiation followed by eight decodes. The Python `STATS` byte counter also includes setup around instantiation and heap reporting. For the recorded RSS results the Python files were unpacked ahead of time as in [cpython.sh](cpython.sh). We set `CPYTHON_WASI_DIR` to that directory and `CPYTHON_BENCH_TIER=compact`, then ran `cpython.lisp` with the same flags as Brotli. Prefix each direct cl-repo command with `/usr/bin/time -l` on macOS.

For the old measurements run the same diagnostic scripts by absolute path from [the 0.21.0 demo checkout](https://github.com/egao1980/cl-stack-demos/tree/84c661f/harness/wasm) with wasm-protocol 0.20.0 and wasm-backend-lisp 0.21.0. Unset the diagnostic variables and follow [the application benchmarks](#reproduce-the-measurements) for timing. See [captured runs](demo-output.txt) for individual results. For alternating timings run `cpython.lisp` and `regions.lisp` separately in both locked checkouts with the same SBCL flags as above and no diagnostic variables. Use `/usr/bin/time -p` for whole-command time. Run old then new, new then old, and repeat once. The sections below describe earlier releases.

## Shared compact code

With [wasm-protocol 0.20.0](https://github.com/egao1980/wasm-protocol/pull/63) and [wasm-backend-lisp 0.21.0](https://github.com/egao1980/wasm-backend-lisp/pull/50), a function uses one set of tag and operand arrays from validation through execution. The default reader and interpreter are unchanged. In a Lisp image with both systems loaded, try this on a module with defined functions.

```lisp
(let* ((source (stack-wasm:read-wasm #p"app.wasm" :compact t))
       (prepared (wasm-backend-lisp:compact-module source)))
  (assert (every (lambda (a b)
                   (eq (stack-wasm:func-code a) (stack-wasm:func-code b)))
                 (stack-wasm:module-funcs source)
                 (stack-wasm:module-funcs prepared)))
  (stack-wasm:validate-module prepared))
```

[check-decode.lisp](check-decode.lisp) compared the reader and backend by object identity, including both arms of nested conditionals. CPython shared 105,934 nonempty sequences covering 1,870,035 positions. Brotli shared 8,560 covering 172,588. Neither validation pass created an instruction object or expanded a nonempty function body. Both normalized binaries matched the reference writer byte for byte.

The reader still buffers the file and finalizes private growable buffers after resolving names and comments. Preparation still allocates lightweight wrappers for debugger locations. The shared arrays are read-only. Instantiation and validation remain separate operations and each instance has its own mutable state.

### Loading and validation

The combined time fell **23.7% for CPython** and **33.1% for Brotli** relative to 0.20.0. Validation itself took 38.2% less time for CPython and 39.4% less for Brotli. The CPython reader took 30.6% longer because it now finalizes the executable arrays. Preparation alone fell from 75.876 to 1.940 ms, so looking only at that step would overstate the improvement.

Across the three phases, total allocation decreased 17.1% for CPython and 13.2% for Brotli. The retained modules were 14.0% and 15.6% smaller respectively.

| Input | Release | Read ms | Prepare ms | Validate ms | Combined ms | Peak RSS MiB |
|---|---|---:|---:|---:|---:|---:|
| CPython | 0.20.0 | 259.171 | 75.876 | 579.526 | 914.926 | 789.2 |
| CPython | 0.21.0 | 338.594 | 1.940 | 358.435 | 697.771 | 692.0 |
| Brotli | 0.20.0 | 34.623 | 10.369 | 55.641 | 100.531 | 485.6 |
| Brotli | 0.21.0 | 32.328 | 1.219 | 33.712 | 67.259 | 421.1 |

| Input | Release | Read MiB | Prepare MiB | Validate MiB | Combined MiB | Retained MiB |
|---|---|---:|---:|---:|---:|---:|
| CPython | 0.20.0 | 279.2 | 78.3 | 359.7 | 717.2 | 96.2 |
| CPython | 0.21.0 | 325.9 | 2.6 | 265.9 | 594.5 | 82.7 |
| Brotli | 0.20.0 | 35.4 | 10.3 | 34.0 | 79.7 | 8.1 |
| Brotli | 0.21.0 | 41.4 | 1.6 | 26.2 | 69.2 | 6.9 |

The validator reads tags and operands directly. Common operations check types on the operand stack without copying the values into temporary lists. Short stacks, polymorphic control flow and errors retain the general validation path. Only non-defaultable locals outside the parameters need initialization tracking. The reader shares small memory operands within the module.

The two releases were measured again on the same Apple M4 with macOS 27.2.1 and SBCL 2.6.11. Each column reports the median of three fresh processes. Combined time is the median of each run's phase sum. These elapsed times exclude Lisp startup. Allocation counts cumulative bytes, including temporary data. Retained size estimates the prepared module by subtracting released heap from loaded heap after two full collections each. Peak RSS includes the launcher.

### Application measurements

| Python | Ready ms | First ms | Warm ms | Total ms | Allocated MiB |
|---|---:|---:|---:|---:|---:|
| Compact 0.20.0 | 5,143.297 | 462.017 | 466.219 | 8,423.850 | 771.4 |
| Native CPython | 100.988 | 0.092541 | 0.078875 | 103.440 | — |
| Wasmtime 52.0.0 | 688.541 | 0.143542 | 0.129625 | 697.688 | — |
| Lisp interpreter | 8,191.148 | 831.566 | 825.669 | 13,767.194 | 468.9 |
| Lisp compiled tier | 13,018.265 | 2,491.501 | 2,453.078 | 29,583.769 | 1,508.3 |
| Compact 0.21.0 | 4,885.714 | 475.242 | 471.534 | 8,167.123 | 919.7 |

[The routing program](route.py) printed `READY` before six routes. Each returned cost 105 and distance sum 15,148. Warm time is the median of the last five. Total includes launch and shutdown. Allocation covers instantiation through execution, excluding binary reading and preparation.

| Input | Setup ms | First ms | Warm ms | Eight calls ms | Direct instructions |
|---|---:|---:|---:|---:|---:|
| Mixed 0.20.0 | 94.806 | 200.037 | 197.879 | 1,585.743 | 75,111,245 |
| Mixed 0.21.0 | 76.981 | 199.740 | 202.144 | 1,615.139 | 75,111,245 |
| Repeated 0.20.0 | 95.255 | 59.623 | 58.433 | 475.730 | 29,514,837 |
| Repeated 0.21.0 | 80.123 | 60.346 | 59.046 | 473.154 | 29,514,837 |
| Tiled 0.20.0 | 96.089 | 57.472 | 57.236 | 458.333 | 28,899,309 |
| Tiled 0.21.0 | 77.131 | 58.730 | 58.188 | 466.281 | 28,899,309 |

[Brotli](regions.lisp) uses CPU time. Setup includes instantiation and validation of an already prepared module. Warm is the median of the last seven decodes. The mixed input expands 19,949 bytes to the first 64 KiB of the Wasm file. The direct dispatch counts cover all eight calls.

| Input | Release | Live heap MiB | Peak RSS MiB |
|---|---|---:|---:|
| CPython | 0.20.0 | 191.2 | 756.5 |
| CPython | 0.21.0 | 177.7 | 691.5 |
| Brotli | 0.20.0 | 60.6 | 442.3 |
| Brotli | 0.21.0 | 59.3 | 440.4 |

The application memory measurements use three additional processes per input and release. The live Lisp heap includes the instance after two full collections. Peak RSS covers the process lifetime.

CPython reached `READY` 5.0% sooner and completed six routes 3.0% sooner. Its peak RSS fell 8.6% and its live heap fell 7.0%. **Cumulative allocation from instantiation through execution rose 19.2%**, despite the smaller loaded module. The next diagnostic is to measure instantiation, guest startup and each route separately. The current counter combines them.

Mixed Brotli setup fell 18.8%. Its application peak RSS changed by only 0.4%. Warm times rose 1.1% for CPython and 2.2% for mixed Brotli. These three-run samples show no steady-state speedup. Both releases ran the same number of direct instructions on all fixed Brotli inputs.

### Checks and reproduction

[Reader comparisons](decode-spec.lisp) agreed on 3,739 valid, 4,180 invalid and 1,409 malformed binary commands. [Execution checks](compact-spec.lisp) passed 348 specification files. The [REPL demo](compact.lisp) paused at a breakpoint, edited a local and redefined the function. The suspended call returned 13 on its old body. Both the saved export and a restored snapshot mapped 7 to 17. [Loop checks](interrupt-loop.lisp) covered cross-thread interruption, frame restart and 4,008 nested branch comparisons per optimized tier. Brotli matched the interpreter at 18 fuel limits including trap function, path, opcode and full memory.

Follow [the loader commands](#run-the-comparison) with `DECODE_MODE=direct` and [the application commands](#reproduce-the-measurements) using the compact tier for the memory runs. Repeat each memory command three times under `/usr/bin/time -l` on macOS. The baseline used [demo revision a3498ba](https://github.com/egao1980/cl-stack-demos/tree/a3498ba/harness/wasm) with wasm-protocol 0.19.0 and wasm-backend-lisp 0.20.0. Check the version printed in each run. [Raw readings](demo-output.txt) include both sets of samples. The sections below describe earlier releases.

## Direct binary loading and validation

[wasm-protocol 0.19.0](https://github.com/egao1980/wasm-protocol/pull/61) can read function bodies directly into compact sequences. [wasm-backend-lisp 0.20.0](https://github.com/egao1980/wasm-backend-lisp/pull/48) prepares those sequences for dispatch and validates them by position. To opt in at the REPL, load both systems and supply a binary with no required imports.

```lisp
(let* ((code (stack-wasm:read-wasm #p"app.wasm" :compact t))
       (module (wasm-backend-lisp:compact-module code))
       (engine (make-instance 'wasm-backend-lisp:lisp-engine :execution-tier :compact)))
  (stack-wasm:instantiate engine module))
```

The default reader still produces a tree, and the default engine uses the interpreter. The direct path still buffers the input and copies portable compact sequences into engine-specific arrays. The portable sequences can then be collected. Initializers and segment expressions keep ordinary instructions. Explicit inspection, writing a module or reporting a validation error can materialize instructions on demand.

### Where time and memory went

Against the previous release, CPython loaded and validated in **20.2% less time** with **63.3% fewer bytes allocated**. The peak fell by 443 MiB. Brotli allocated **60.1% fewer bytes**, but took **5.3% longer** and its peak barely changed. On the same 0.20.0 release, direct loading reduced the three-phase time by 22.8% for CPython and 4.2% for Brotli relative to the tree path.

Validation accounts for most of the allocation savings. Both inputs allocated about 73% fewer bytes during validation. Brotli validation still took 9.2 ms longer than before and consumed over half of loading time. Preparing the second compact representation also allocated more than packing from a tree, though the reader saved more than that increase.

| Input | Backend and loader | Read ms | Prepare ms | Validate ms | Total ms |
|---|---|---:|---:|---:|---:|
| CPython | 0.19.0 tree | 429.9 | 94.6 | 626.9 | 1152.3 |
| CPython | 0.20.0 tree | 420.2 | 104.8 | 662.4 | 1190.2 |
| CPython | 0.20.0 direct | 256.7 | 77.3 | 585.1 | 919.2 |
| Brotli | 0.19.0 tree | 40.2 | 9.8 | 45.8 | 95.2 |
| Brotli | 0.20.0 tree | 36.3 | 13.1 | 55.3 | 104.7 |
| Brotli | 0.20.0 direct | 34.5 | 10.7 | 55.0 | 100.3 |

All rows use the compact execution format. The 0.19.0 backend used wasm-protocol 0.18.0. The two 0.20.0 rows use the same validator, so compare those rows to isolate the reader and preparation changes. Each column is a median of three fresh processes on an Apple M4 with macOS 27.2.1 and SBCL 2.6.11. Total is the median of the three phase sums, so rounded columns may differ. Elapsed times exclude Lisp startup and the heap census.

| Input | Backend and loader | Read MiB | Prepare MiB | Validate MiB | Total MiB | Retained MiB | Peak RSS MiB |
|---|---|---:|---:|---:|---:|---:|---:|
| CPython | 0.19.0 tree | 562.7 | 38.7 | 1353.8 | 1955.2 | 113.4 | 1232.0 |
| CPython | 0.20.0 tree | 561.5 | 40.6 | 359.5 | 961.6 | 113.4 | 1232.1 |
| CPython | 0.20.0 direct | 279.2 | 78.3 | 359.7 | 717.2 | 96.2 | 789.2 |
| Brotli | 0.19.0 tree | 68.3 | 4.5 | 127.2 | 200.0 | 9.2 | 485.0 |
| Brotli | 0.20.0 tree | 67.1 | 6.5 | 34.0 | 107.6 | 9.2 | 485.4 |
| Brotli | 0.20.0 direct | 35.4 | 10.3 | 34.0 | 79.7 | 8.1 | 485.4 |

Allocation counts cumulative bytes, including temporary data that GC can reclaim. Retained size estimates just the prepared module by subtracting the released heap from the loaded heap after two full collections each. Peak RSS includes cl-repo and the SBCL process, measured with `/usr/bin/time -l` over the entire diagnostic run. See [raw readings](demo-output.txt).

### Application results

[The Python driver](#python-routing-benchmark) measured elapsed time in three fresh processes per runtime. Each process printed `READY` before calculating six routes, each with cost 105 and distance sum 15,148. Warm is the median of the last five routes, then the median across processes.

| Runtime | Ready (ms) | First (ms) | Warm (ms) | Total (ms) |
|---|---:|---:|---:|---:|
| Native CPython | 86.291 | 0.089333 | 0.076500 | 89.144 |
| Wasmtime 52.0.0 | 524.729 | 0.144917 | 0.126625 | 529.550 |
| Lisp interpreter | 6,293.876 | 701.734 | 695.164 | 11,049.730 |
| Lisp compiled tier | 11,695.510 | 2,365.793 | 2,350.319 | 26,712.775 |
| Lisp compact tier | 5,093.766 | 450.265 | 449.645 | 8,204.262 |

Compared with the previous compact tier, time to `READY` was nearly unchanged (5,097 vs 5,094 ms). Warm route time fell **9.3%** from 495.859 ms, and elapsed time through all six routes fell **3.4%** from 8,497.003 ms. The compact process allocated **75.1% less** between instantiation and completion (3,094.9 to 771.4 MiB). That counter excludes reading and preparation. The backend also changed how small operands are shared. Warm timings measure the combined release and cannot isolate the cause of that difference.

[Brotli](#profile-guided-regions) uses CPU time for eight decodes per process. Warm is the median of the last seven, then the median across three processes. The mixed input expands 19,949 bytes to the first 64 KiB of the Wasm binary.

| Warm CPU time, ms | Compact 0.19.0 | Compact 0.20.0 | Interpreter 0.20.0 | Compiled 0.20.0 |
|---|---:|---:|---:|---:|
| Repeated | 58.488 | 58.496 | 75.586 | 5.219 |
| Tiled | 57.330 | 57.200 | 74.720 | 7.407 |
| Mixed | 199.903 | 199.283 | 306.034 | 494.099 |

Warm compact decoding was effectively unchanged. For mixed data the first decode went from 205.692 to 201.909 ms and all eight decodes from 1,603.785 to 1,598.888 ms. Creating the engine and instantiating the prepared module took **95.938 ms**, up from **66.836 ms**. That setup includes validation and excludes reading and preparation. Adding it to the loader table would count validation twice. All fixed-input counters repeated exactly, including 75,111,245 direct dispatches per mixed run.

| Application | Live heap MiB 0.19.0 | Live heap MiB 0.20.0 | Peak RSS MiB 0.19.0 | Peak RSS MiB 0.20.0 |
|---|---:|---:|---:|---:|
| CPython | 208.2 | 191.2 | 1,167.3 | 756.8 |
| Mixed Brotli | 61.5 | 60.6 | 443.1 | 442.1 |

These are single diagnostic runs with the full instance live after two collections. The CPython process peaked **35.2% lower**. Brotli's peak changed by less than 1%. For a workload that creates short-lived Brotli instances, the next measurement to make is a CPU profile of validation and instantiation.

### What the checks cover

- [check-decode.lisp](check-decode.lisp) counted 1,870,035 CPython and 172,588 Brotli function instructions in the reference trees. The direct path skipped them all. It kept 6,016 and 5,092 other nodes respectively. Validation of both compact forms created zero instruction objects and expanded zero nonempty function bodies. Normalized encodings matched the tree writer byte for byte over 32,147,172 and 1,056,860 bytes.
- [decode-spec.lisp](decode-spec.lisp) compared both readers across 9,328 binary commands in the WebAssembly 2.0 and 3.0 fixtures. They agreed on 3,739 valid, 4,180 invalid and 1,409 malformed cases. Valid modules also matched after re-encoding. [compact-spec.lisp](compact-spec.lisp) checked execution across 348 fixture files.
- [compact.lisp](compact.lisp) stopped at a breakpoint, changed a local and redefined the function. The suspended call returned 13 using its original body. The saved export and a restored snapshot both returned 17 for input 7. [interrupt-loop.lisp](interrupt-loop.lisp) checked interruption from another thread, live frame state, restart and 4,008 nested control-flow cases per optimized tier.
- [regions.lisp](regions.lisp) checked 12 alternating Brotli decodes and 18 fuel limits covering repeated and mixed data. The trap function, path, opcode and full linear memory matched the interpreter.

### Run the comparison

Use a clean SBCL image for each run. The commands assume cl-repo, the [CPython WASI archive](#cpython-on-the-lisp-wasm-engine) and the [Brotli input files](#profile-guided-regions). Set `CPYTHON_WASI_ZIP`, `BROTLI_WASM` and `BROTLI_PREFIX` to absolute paths. The first two scripts accept either binary.

```sh
work=$(mktemp -d)
unzip -p "$CPYTHON_WASI_ZIP" python.wasm > "$work/python.wasm"
for binary in "$work/python.wasm" "$BROTLI_WASM"; do
    export DECODE_WASM="$binary"
    for mode in tree direct; do
        for run in 1 2 3; do
            DECODE_MODE="$mode" /usr/bin/time -l cl-repo run -- sbcl --noinform \
                --dynamic-space-size 4608 --control-stack-size 64 \
                --no-userinit --no-sysinit --script decode.lisp
        done
    done
    cl-repo run -- sbcl --dynamic-space-size 4608 --control-stack-size 64 --script check-decode.lisp
done
cl-repo run -- sbcl --script decode-spec.lisp
cl-repo run -- sbcl --script compact-spec.lisp
cl-repo run -- sbcl --script compact.lisp
cl-repo run -- sbcl --script interrupt-loop.lisp
```

The `-l` flag is specific to macOS. For the historical baseline run the same [decode.lisp](decode.lisp) by absolute path from the [0.19.0 backend checkout](https://github.com/egao1980/wasm-backend-lisp/tree/31d3dba), with wasm-protocol 0.18.0 and `DECODE_MODE=tree`. Check the versions printed by each process. On 0.20.0 the tree mode still uses the new validator, which isolates the reader change. For application times use [the five-way Python driver](#python-routing-benchmark) and [the Brotli benchmark](#profile-guided-regions). The compact configurations now load the binary directly.

For the previous application runs use [the 0.19.0 demo revision](https://github.com/egao1980/cl-stack-demos/tree/30d43b5/harness/wasm) with the matching dependency versions. The following section records those historical results.

## Compact instructions and direct dispatch

[wasm-backend-lisp 0.19.0](https://github.com/egao1980/wasm-backend-lisp/pull/46) can pack each instruction sequence into 16-bit tags and an operand vector. The compact engine dispatches by position and checks fuel before every operation. Use [compact.lisp](compact.lisp) to try an instruction breakpoint, change a local in a live frame, replace the function while stopped and resume. After the edit the paused call adds 1 to 12 and returns 13. The saved export and a restored snapshot both return 17 for input 7.

### Execution time

On Apple M4, macOS 27.2.1 and SBCL 2.6.11 the compact tier ran the warm CPython route **1.41×** as fast as the same-version interpreter and **4.76×** as fast as the compiled tier. Mixed Brotli saw **1.42×** and **2.44×** respectively. Compiled loops still win on repeated and tiled input. See [raw runs](demo-output.txt).

| Runtime | Ready (ms) | First (ms) | Warm (ms) | Total (ms) |
|---|---:|---:|---:|---:|
| Native CPython | 73.441 | 0.093250 | 0.077792 | 75.923 |
| Wasmtime 52.0.0 | 555.543 | 0.140792 | 0.125584 | 560.732 |
| Lisp interpreter | 6,206.291 | 703.317 | 700.299 | 11,000.460 |
| Lisp compiled tier | 11,718.286 | 2,325.154 | 2,358.767 | 26,801.301 |
| Lisp compact tier | 5,096.994 | 492.976 | 495.859 | 8,497.003 |

Each time is the median of three fresh processes. [Python routing](#python-routing-benchmark) uses elapsed time, including parsing, packing, validation and guest startup in Ready. Each process ran six routes with identical cost 105 and distance sum 15,148. The last STATS column counts directly dispatched compact instructions. The preceding column counts bytes allocated during instantiation and execution. The compact median was 273,140,602 instructions. The benchmark reads a live clock, so those counts can vary.

| Brotli or control | Interpreter (ms) | Compiled (ms) | Compact (ms) | Interpreter time / compact | Direct instructions |
|---|---:|---:|---:|---:|---:|
| Repeated | 74.359 | 5.227 | 58.488 | 1.27× | 29,514,837 |
| Tiled | 72.110 | 7.238 | 57.330 | 1.26× | 28,899,309 |
| Mixed | 284.286 | 487.589 | 199.903 | 1.42× | 75,111,245 |
| Nested loop control | 43.251 | 1.383 | 34.022 | 1.27× | 19,922,968 |

[regions.lisp](regions.lisp) uses CPU time. Warm is the median of seven decodes after the first, then the median of three runs. The decoder setup column excludes reading and packing. The nested control case uses ordinary WAT input, so setup includes the compact engine's preparation. Direct instructions cover all eight calls. Mixed expands 19,949 bytes to the first 64 KiB of the decoder. Compact mixed setup took 66.836 ms, the first decode took 205.692 ms and all eight took 1603.785 ms. All fixed-input counters repeated exactly.

For context, 0.18.0 took 658.831 ms in the interpreter and 2290.477 ms compiled per warm Python route. The corresponding mixed Brotli times were 268.969 and 448.044 ms. Those are historical runs on the same machine. Use the same-version rows above to compare tiers.

### Memory in MiB

| Retained module | Decoded | Compact | Reduction |
|---|---:|---:|---:|
| CPython | 404.9 | 113.4 | 72.0% |
| Brotli | 36.9 | 9.2 | 75.0% |

| Tier | Python live heap | Python peak RSS | Brotli live heap | Brotli peak RSS | Python allocated |
|---|---:|---:|---:|---:|---:|
| Interpreter | 498.9 | 1146.5 | 89.1 | 471.2 | 593.8 |
| Compiled | 499.4 | 1149.5 | 89.9 | 473.9 | 1636.3 |
| Compact | 208.2 | 1167.3 | 61.5 | 443.1 | 3094.9 |

Live heap and peak RSS come from one separate diagnostic run per tier per binary. The final column is the median cumulative allocation across the three timed Python processes. These bytes can be reclaimed during execution. The loader first builds the original instruction tree, then allocates the packed representation. Validation creates temporary views. The CPython live heap fell 58.3%, while peak RSS grew 1.8%. Brotli's live heap fell 31.0% and its peak fell 5.9%. The RSS measurement includes the cl-repo launcher.

In a separate validation pass on CPython, SBCL allocated 1,352.1 MiB for compact code and 285.0 MiB for decoded code. The corresponding Brotli figures were 124.2 and 24.0 MiB. These isolated measurements explain part of the extra allocation. [Version 0.20.0](#direct-binary-loading-and-validation) addresses those temporary allocations.

### Checks

- [compact-spec.lisp](compact-spec.lisp) runs the protocol fixtures through the compact engine. All 90 WebAssembly 2.0 and 258 WebAssembly 3.0 files passed.
- [interrupt-loop.lisp](interrupt-loop.lisp) interrupted a compact nested loop from another thread, checked locals against memory and restarted the edited function with the original argument. The compact tier matched the interpreter on 4,008 nested branch, fuel and out-of-bounds cases.
- [regions.lisp](regions.lisp) compared trap function, path, opcode and every memory byte at 12 repeated-input and six mixed-input fuel limits. It also checked 12 alternating repeated and tiled decodes in one instance.
- The normalized binaries written from the original and compact modules matched byte for byte for both libraries. This checks the writer's output, which can differ from the input file.

### Reproduce the measurements

Run from this directory. Use SBCL and a configured cl-repo. See [the Python setup](#python-routing-benchmark) for native CPython and Wasmtime and [the Brotli setup](#profile-guided-regions) for `BROTLI_WASM` and `BROTLI_PREFIX`. Set both Brotli variables to absolute paths. You can set `CPYTHON_WASI_ZIP` to reuse the verified download.

```sh
cl-repo run -- sbcl --script compact.lisp
cl-repo run -- sbcl --script compact-spec.lisp
cl-repo run -- sbcl --script interrupt-loop.lisp
sh cpython.sh benchmark
for i in 1 2 3; do
    cl-repo run -- sbcl --noinform --no-userinit --no-sysinit --script regions.lisp
done
sh cpython.sh memory
for tier in interpreter compiled compact; do
    WASM_LIVE_HEAP=1 sh cpython.sh "$tier"
    BROTLI_TIER="$tier" cl-repo run -- sbcl --dynamic-space-size 4608 --control-stack-size 64 \
        --noinform --no-userinit --no-sysinit --script brotli-memory.lisp
done
```

For the macOS peak RSS measurement, run `/usr/bin/time -l` immediately before `cl-repo run`. For CPython this is the final command in [cpython.sh](cpython.sh) with the single-tier argument. This keeps archive extraction outside the measurement. The 4,608 MiB argument limits SBCL's dynamic heap. The peak column measures resident pages.

[compact-memory.lisp](compact-memory.lisp) loads a decoded module, compacts it, then drops it. At each step it performs two full collections and prints SBCL's dynamic space in use. The loader thread exits before the first measurement so its stack cannot keep the input buffer alive. Subtract the released reading from each of the first two to estimate retained module bytes. [brotli-memory.lisp](brotli-memory.lisp) and the single-tier CPython commands measure the whole live Lisp heap after two full collections while keeping the instance reachable. These diagnostic runs are separate from the timed comparisons.

## Constant-time cache replacement and immutable plans

In 0.18.0 the engine samples five plans or seven generated units when a cache fills. Restored plans reuse the immutable decoded positions and operations. Active limits stay at 128 plans, 64 generated units and 1,024 indexed entries.

For this historical comparison, check out demo revision `eb2f0f4`. Run [the CPython benchmark](#python-routing-benchmark) and [the two Brotli scripts](#persistent-regions). For 0.17.0 use the same demo sources with the minimum backend version in the ASDF file changed to 0.17.0 in a separate checkout. Check the actual version printed by each run. Repeat both Brotli scripts three times per version with a fresh core path each time. The CPython driver runs three rounds by itself.

### Release comparison on Apple M4, macOS 27.2.1

Each cell is the median over three fresh processes on SBCL 2.6.11. CPython 3.15.3 uses elapsed time. Startup includes the time to reach the first flushed Python output. Warm is the median of five subsequent routes. Brotli uses CPU time and the median of seven subsequent decodes. Unqualified compiled Brotli rows use no shared cache. Speedup divides old time by new time. See [all measurements](demo-output.txt).

| Workload | 0.17.0 (ms) | 0.18.0 (ms) | Speedup | Time change |
|---|---:|---:|---:|---:|
| CPython compiled startup | 15,437.276 | 11,475.953 | 1.35× | -25.7% |
| CPython compiled warm route | 4,508.513 | 2,290.477 | 1.97× | -49.2% |
| CPython compiled full run | 43,449.038 | 26,072.961 | 1.67× | -40.0% |
| CPython interpreter warm route | 671.530 | 658.831 | 1.02× | -1.9% |
| Repeated Brotli compiled warm | 4.616 | 4.918 | 0.94× | 6.5% |
| Tiled Brotli compiled warm | 7.153 | 6.819 | 1.05× | -4.7% |
| Mixed Brotli compiled warm | 481.817 | 448.044 | 1.08× | -7.0% |
| Mixed Brotli compiled first | 611.220 | 661.014 | 0.92× | 8.1% |
| Mixed Brotli compiled eight decodes | 3,995.609 | 3,835.323 | 1.04× | -4.0% |
| Mixed Brotli interpreter warm | 271.017 | 268.969 | 1.01× | -0.8% |
| Mixed Brotli shared cache warm | 462.201 | 442.990 | 1.04× | -4.2% |
| Mixed Brotli predecoded warm | 446.869 | 444.147 | 1.01× | -0.6% |
| Mixed Brotli restored image warm | 455.098 | 428.963 | 1.06× | -5.7% |

The updated compiled tier still takes 3.48× the interpreter time per warm Python route. Compare that with 6.71× before. The interpreter also wins on mixed Brotli. Tiled Brotli recovered from the initial slowdown. The repetitive case took 0.302 ms longer per warm decode. The first mixed decode took 49.794 ms longer, though the full eight-decode run was 160.286 ms faster. Small differences in elapsed time can reflect normal run-to-run variation.

| Compiled CPython, full run | 0.17.0 | 0.18.0 |
|---|---:|---:|
| Generated code runs | 1,570,101 | 1,043,693 |
| Compilations | 254 | 201 |
| Compiled unit evictions | 226 | 189 |
| Plan evictions | 5,733,299 | 171,736 |
| Plan restores | 5,613,105 | 44,757 |
| Slot selections | unavailable | 172,065 |
| Candidate inspections | unavailable | 859,063 |
| Peak inspections per selection | unavailable | 7 |
| Immutable restores | unavailable | 44,757 |
| Allocated bytes | 14,661,483,664 | 1,697,113,824 |

The extended STATS rows add total selections, total probes, maximum probes, immutable restorations and allocated bytes. Earlier engines print zero for unavailable cache fields. These are medians of the three process counters. The Python program reads the live clock and prints timings, so the executed paths can differ between runs. The fixed-input Brotli counters were identical across the three runs within each configuration. The restored 0.18.0 mixed run recorded 27 shared region hits and 0 region compilations.

### What each optimization changed

These are single-process diagnostics, separate from the three-process release results. CPython uses the median of five warm routes and Brotli the median of seven warm decodes. The times illustrate the tradeoff that led to the final policy.

| Configuration | CPython route (ms) | Tiled Brotli (ms) | Mixed Brotli (ms) |
|---|---:|---:|---:|
| 0.17.0 | 4,287.334 | 7.099 | 483.108 |
| Initial bounded replacement only | 3,339.188 | 29.121 | 517.438 |
| Immutable plans only | 3,896.646 | 7.273 | 497.937 |
| Both before tuning | 2,670.033 | 26.469 | 524.001 |
| Both with pressure and lookup fixes | 2,167.220 | 6.850 | 450.122 |

The initial replacement policy evicted useful plans on tiled data. The final policy samples nonadjacent slots, ages only the first candidate, and waits longer before reactivating retired entries after sustained turnover. A synchronous lock callback now uses dynamically scoped lookup inputs, so SBCL can avoid allocating a closure for every lookup. Compilation dependencies and mutable execution state stay local to each activation.

To reproduce individual variants, use separate checkouts of [wasm-backend-lisp](https://github.com/egao1980/wasm-backend-lisp/pull/44). The original release is `e7c3b78`. The replacement-only build is `21687f4`. For sharing alone apply `9ff0e53` to `0315b01`. Both before tuning is `9ff0e53`, and the final change is `05ea5c4`. Run `cl-repo run -- sbcl` from each backend checkout with the absolute paths of this demo's scripts. Use the same Brotli input variables as below. For CPython use `CPYTHON_BENCH_TIER=compiled` and set `CPYTHON_WASI_DIR` to the directory containing `python.wasm` and `python315.zip` prepared by [the launcher](cpython.sh). Use the same SBCL heap and stack arguments as the launcher.

### Memory use

The allocation counter sums bytes allocated by SBCL during `run-python`, including instantiation, guest startup and six routes. It excludes reading the Wasm module and ZIP. Garbage collection can reclaim and reuse this space. Peak resident memory measures a different quantity.

One separate macOS `/usr/bin/time -l` run per configuration measured these maximum resident set sizes for the local checkout command, including the cl-repo launcher.

| Tier | 0.17.0 (bytes) | 0.18.0 (bytes) |
|---|---:|---:|
| Interpreter | 1,176,174,592 | 1,201,946,624 |
| Compiled | 1,203,552,256 | 1,205,551,104 |

The compiled runs both peaked near 1.12 GiB. The 4,608 MiB SBCL dynamic space argument sets a heap limit. It does not describe the resident set.

The 32,520,953-byte CPython binary has 10,668 defined functions. Walking the parsed function bodies and recursively counting instructions in block bodies and alternate branches yielded 1,870,035 instructions with 1,484,347 operands. CPython's custom section payloads add 24,385,107 bytes to the binary. The workload uses this exact unstripped file in every Wasm runtime.

In a separate SBCL image, full collection followed by `(room t)` showed 482,465,072 dynamic bytes with the module and 57,914,656 after dropping the module and collecting again. The 404.9 MiB difference included about 221.6 MiB of simple vectors, 102.1 MiB of instances and 53.8 MiB of cons cells. These are approximate heap differences by object type, not a breakdown of peak RSS.

## CPython on the Lisp Wasm engine

Run [squares.py](squares.py) in CPython 3.15.3 compiled for WASI. SBCL runs the interpreter through `wasm-backend-lisp`. There is no native Python, Node.js or external Wasm runtime in the execution path.

From this directory, with a configured cl-repo, 64-bit SBCL, curl, shasum, unzip and zip on your path, run

```sh
sh cpython.sh
```

```text
cpython wasi
[1, 4, 9, 16, 25]
sum = 55
```

The first line comes from Python's own `sys.implementation.name` and `sys.platform`. The demo checks the exact output, empty standard error and successful exit. See [captured output](demo-output.txt).

[The launcher](cpython.sh) downloads a [third-party CPython WASI build](https://github.com/brettcannon/cpython-wasi-build/releases/tag/v3.15.3) into a temporary directory and checks its SHA-256 before extraction. To reuse a download, set `CPYTHON_WASI_ZIP` to the absolute path of `python-3.15.3-wasi_sdk-33.zip`. It packages only the startup codecs and encodings in an uncompressed ZIP.

[The Lisp host](cpython.lisp) reads the unmodified `python.wasm`, validates it during instantiation, and calls `_start` with `-B -S -c` and the Python source. It links all 42 imports using their declared types. The guest sees a virtual root and one read-only archive in memory. The clock, environment and hash seed are fixed. Unexpected calls fail the demo. This small WASI Preview 1 host supports this trusted example only. It provides neither general filesystem access nor the full Python standard library.

## Python routing benchmark

[route.py](route.py) computes shortest paths from one corner of a 16 × 16 grid to all 256 cells. It builds a weighted map, then runs Dijkstra's algorithm using ten rotating queues for weights from 1 through 9. Each call checks the opposite corner's distance (105) and the sum of all distances (15,148) after timing. The two reference values were independently checked by repeated edge relaxation.

Run from this directory with the same prerequisites as [the squares example](#cpython-on-the-lisp-wasm-engine), native CPython **3.15.3** and a Wasmtime CLI. Set the two executable paths if they are not already available as `python3.15` and `wasmtime`.

```sh
export NATIVE_PYTHON="$(brew --prefix python@3.15)/bin/python3.15"
export WASMTIME="$(command -v wasmtime)"
sh cpython.sh benchmark
```

[The Lisp driver](compare-python.lisp) launches one fresh child at a time in three rounds, reversing the order for the second round. The four Wasm cases share the same unmodified CPython binary and byte-identical startup ZIP. Wasmtime mounts a temporary directory and disables its compilation cache. All three Lisp modes use the in-memory WASI host. Python receives the same source via `-B -S -c` and the same hash seed in all five cases.

### Historical 0.17.0 timing on Apple M4, macOS 27.2.1

Times are elapsed milliseconds. Each column reports the median across three processes per runtime. See [all samples and counters](demo-output.txt).

- **Ready** measures launch through the first flushed line from Python, including interpreter setup, loading the program and any Wasm engine startup. Download, archive preparation and the parent driver are outside the timer.
- **First** times one call to the routing function. **Warm** is the median of the five following calls in that process. Python uses `monotonic_ns()`. Only the benchmark enables a live monotonic clock in the Lisp host. Its resolution here is one microsecond.
- **Total** measures from launch to exit, including all six routes, correctness checks and output. The raw rows also give all six route times in nanoseconds.

The native build comes from Homebrew. The Wasm build is the pinned WASI distribution above. Both are CPython 3.15.3. The hosts and build configurations differ, so the comparison measures the whole execution environment. The two Lisp tiers use the same host and SBCL 2.6.11 with wasm-backend-lisp 0.17.0.

| Runtime | Ready (ms) | First (ms) | Warm (ms) | Total (ms) |
|---|---:|---:|---:|---:|
| Native CPython | 70.289 | 0.081875 | 0.075542 | 72.853 |
| Wasmtime 52.0.0 | 514.397 | 0.143709 | 0.125875 | 520.883 |
| Lisp interpreter | 5,999.118 | 651.906 | 651.300 | 10,481.331 |
| Lisp compiled tier | 14,812.951 | 4,322.921 | 4,389.771 | 42,004.764 |

Across the 72 calls, all four runtimes returned the expected results. Wasmtime took 1.67× as long as native CPython per warm route. The Lisp interpreter took about 5,174× as long as Wasmtime. The compiled Lisp tier took 6.74× as long as the interpreter per warm route and 4.01× as long from launch to exit. For this program, use the interpreter when running inside Lisp.

The first five STATS columns count executions of compiled code, compilations, compilation evictions, plan evictions and plan restores over the whole process. The compiled tier did execute generated code (1.37–1.66 million runs). It evicted 221–236 compilations and about 5.73 million plans per process, with about 5.61 million restores. These counts varied between timed runs. The [0.18.0 comparison](#constant-time-cache-replacement-and-immutable-plans) measures what changed after bounding slot selection and sharing immutable plans.

## Indexed execution plans

Run the [persistent regions commands](#persistent-regions) below with the same two 64 KiB outputs. [regions.lisp](regions.lisp) compares fresh engines without shared code. [persistent.lisp](persistent.lisp) also tests reuse across engines, restoration of a saved Lisp image and predecoded execution without compilation. Every row reparses the decoder. Only the explicit region cache transfers between engines. The plan index is local to one engine.

For the 0.16.0 baseline use the same scripts from a separate backend worktree at `ca4f26d`. Pass absolute paths to the demo scripts and input files. The worktree procedure is described in [Profile-guided regions](#profile-guided-regions). Run three times per version, choosing a new core path each time. Confirm the backend version in each run.

The last five counters in [the captured output](demo-output.txt) first appeared in 0.17.0. Earlier versions print zeros for missing fields. Direct hits reuse prepared plans. Skips record recognized bodies without a useful plan. Restores bring back previously decoded plans after eviction. Preparations count analysis attempts, including rejected ones. Indexed counts entries still present at the end. The bypass count includes lookups that avoid admission, so it can stay high even when the lookup itself becomes cheaper.

### Index results on macOS arm64, SBCL 2.6.11

The mixed input is 19,949 bytes of Brotli data. It expands to the first 65,536 bytes of the decoder module. Times are CPU milliseconds. Each cell is the median of three fresh runs. First measures one decode. Warm is the median of the next seven. Eight includes all eight decodes. Startup, parsing, setup, core I/O and byte checks are outside the timers. Each restored run uses its own saved core.

| Mixed data | First 0.16.0 | First 0.17.0 | Warm 0.16.0 | Warm 0.17.0 | Eight 0.16.0 | Eight 0.17.0 | Warm speedup |
|---|---:|---:|---:|---:|---:|---:|---:|
| Interpreter | 271.682 | 271.412 | 270.321 | 273.082 | 2167.344 | 2184.325 | 0.99× |
| Predecoded | 532.075 | 468.816 | 511.621 | 445.681 | 4135.593 | 3593.900 | 1.15× |
| Compiled | 859.089 | 612.311 | 711.800 | 483.031 | 5895.718 | 4001.211 | 1.47× |
| Empty cache | 897.898 | 632.305 | 705.916 | 457.238 | 5868.462 | 3859.431 | 1.54× |
| Reused cache | 757.872 | 514.947 | 712.537 | 456.027 | 5745.103 | 3710.017 | 1.56× |
| Restored image | 772.797 | 521.170 | 686.457 | 450.965 | 5653.673 | 3693.439 | 1.52× |

The compiled tier without a shared cache took 32.1% less warm CPU time. The interpreter still finished fastest on this input. On the repetitive input, warm compiled times went from 5.058 to 4.632 ms. On tiled data they went from 9.042 to 7.260 ms.

After image restoration the mixed run reported 43 shared region hits and 0 region compilations. In the fresh engine, eight decodes produced 3,364,396 direct hits, 6,461,325 skips and 3,559 reactivations. The engine made 831 preparation attempts and retained 906 index entries. Counters matched across the three runs of each configuration. Active plan evictions rose from 2,374 to 3,837 on this workload. Retaining a decoded plan lets the engine reactivate it without repeating the analysis.

## Persistent regions

[persistent.lisp](persistent.lisp) uses a separate 128-entry cache for each of two Brotli inputs. The first pass starts with an empty cache. The second reparses the decoder into a fresh engine with the same cache. An optional third pass starts a separate SBCL process from a saved image and creates fresh engines again. Each row measures eight decodes. The demo verifies every byte and requires real cache hits on both reuse passes.

Run from this directory with sibling checkouts as described in [Profile-guided regions](#profile-guided-regions). The Brotli command creates the mixed input. The interpreter and compiled comparisons in `regions.lisp` use no persistent cache.

```bash
work="$(mktemp -d)"
export BROTLI_WASM="$PWD/../../../wasm-executable-memory/studies/fixtures/heldout/original.wasm"
export BROTLI_PREFIX="$work/decoder.br"
head -c 65536 "$BROTLI_WASM" | brotli -q 9 -c > "$BROTLI_PREFIX"
cl-repo run -- sbcl --noinform --no-userinit --no-sysinit --script regions.lisp
PERSIST_CORE="$work/trained.core" cl-repo run -- sbcl --noinform --no-userinit --no-sysinit --script persistent.lisp
sbcl --core "$work/trained.core" --noinform --no-userinit --no-sysinit --disable-debugger
```

Omit `PERSIST_CORE` and the last command to stay in one process. A core saves the whole Lisp image, including other live objects. Create it in a dedicated process, keep it private and only restore your own trusted image with the matching SBCL build. The image is outside the measured decode times. Setup includes engine creation and instantiation, with the decoder already parsed.

### Cache results on macOS arm64, SBCL 2.6.11

The [raw measurements](demo-output.txt) cover three fresh processes per version and three separate image saves and restores. Times are CPU milliseconds. Each cell reports the median of that statistic across processes. First is one decode, warm is the median of seven subsequent decodes, and eight is their combined time. These numbers exclude startup, image I/O, parsing, setup and output checks. Repeat both commands three times with a fresh temporary directory each time. To reproduce the baseline, run `regions.lisp` from a backend worktree at `203aefd` as described below.

First compare compiled tiers with no persistent cache. Version 0.16.0 delays promotion by two eligible visits for each instruction beyond 24. This is a deterministic estimate of compilation cost. It applies to the candidate and its fragments.

| Input | First 0.15.1 | First 0.16.0 | Warm 0.15.1 | Warm 0.16.0 | Eight 0.15.1 | Eight 0.16.0 |
|---|---:|---:|---:|---:|---:|---:|
| REPEAT | 217.442 | 167.837 | 4.970 | 5.079 | 260.410 | 213.012 |
| TILES | 261.436 | 191.065 | 9.063 | 9.126 | 328.694 | 255.089 |
| WASM | 948.655 | 865.025 | 685.705 | 720.414 | 5838.726 | 5939.333 |
| NESTED | 17.224 | 13.767 | 1.325 | 1.312 | 26.492 | 22.963 |

Next compare fresh engines on 0.16.0. EMPTY can benefit from reuse within the same eight calls. REUSE uses the warmed cache, RESTORED uses the saved image and PREDECODED runs without compilation. Hits count installed cached functions. Regions counts newly compiled regions, a subset of all compilations. The last two counters measure bypasses and evictions in the engine's local plan cache. All reported counters repeated across the three runs of each case.

| Input | Phase | First | Warm | Eight | Hits | Regions | All compilations | Bypasses | Plan evictions |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| REPEAT | EMPTY | 191.141 | 5.212 | 237.311 | 0 | 11 | 63 | 28148 | 281 |
| REPEAT | REUSE | 50.035 | 5.114 | 95.380 | 11 | 0 | 52 | 28148 | 281 |
| REPEAT | RESTORED | 41.816 | 5.066 | 86.426 | 11 | 0 | 52 | 28148 | 281 |
| REPEAT | PREDECODED | 93.385 | 92.437 | 742.516 | 0 | 0 | 0 | 28056 | 271 |
| WASM | EMPTY | 889.007 | 699.457 | 5853.620 | 20 | 16 | 197 | 6339206 | 2374 |
| WASM | REUSE | 750.216 | 704.613 | 5743.065 | 36 | 0 | 181 | 6339206 | 2374 |
| WASM | RESTORED | 773.444 | 686.721 | 5631.346 | 36 | 0 | 181 | 6339206 | 2374 |
| WASM | PREDECODED | 514.129 | 511.296 | 4127.441 | 0 | 0 | 0 | 6338643 | 2332 |

The strongest result is REPEAT's first decode. A restored engine reused 11 compiled regions. Its first call took 41.816 ms versus 191.141 ms with an empty cache. That difference does not include the work of training or restoring the image.

The mixed WASM case populated 16 distinct entries and reused them 36 times in each subsequent engine. No regions needed recompilation. The other 181 compilations and over six million plan bypasses remained. With no persistent cache the new cost estimate reduced total compilations from 246 to 217 but the mixed warm median rose about 5%. This workload also went from 38 nested batches to zero. The synthetic NESTED test still ran 4,864 nested batches. The 0.16.0 interpreter's mixed warm median was 273.779 ms, faster than all the other modes. Cache hits alone are a poor guide to overall speed.

## Profile-guided regions

[regions.lisp](regions.lisp) measures the 944-function Rust Brotli decoder and a generated nested loop. Use the original [decoder binary](https://github.com/egao1980/wasm-executable-memory/blob/8b361af4edda762741272795338c40a13a82b717/studies/fixtures/heldout/original.wasm) described below. The commands assume sibling checkouts of the demo and research repositories. Run them from this directory.

```bash
export BROTLI_WASM="$PWD/../../../wasm-executable-memory/studies/fixtures/heldout/original.wasm"
# Optional third payload. Only fixture preparation needs the Brotli CLI.
export BROTLI_PREFIX="$(mktemp)"
head -c 65536 "$BROTLI_WASM" | brotli -q 9 -c > "$BROTLI_PREFIX"
cl-repo run -- sbcl --noinform --no-userinit --no-sysinit --script regions.lisp
cl-repo run -- sbcl --noinform --no-userinit --no-sysinit --script interrupt-loop.lisp
```

The initial instruction profile on 0.14.0 attributed 2,751,844 of 3,690,117 dispatched instructions to a 42-instruction copy loop with three conditional exits. The next three loops accounted for another 843,700 instructions. The timings use uninstrumented releases.

Each decoder input expands to 65,536 bytes. REPEAT uses the original 25-byte input. TILES uses a 78-byte encoding of a 256 by 256 array of letter runs generated by the formula in `check-tiles`. WASM uses the first 65,536 bytes of the decoder itself. Brotli 1.2.1 compressed this prefix to 19,949 bytes with SHA-256 `4441e9a25e9d868d16f5e97a08b3cd4b671551e902788d65c05dd8f658e4294e`. Omit `BROTLI_PREFIX` to skip that case.

NESTED is a separate synthetic benchmark. It executes 16,384 rows of eight updates, followed by an untimed early-exit check after 1,001 updates. Decode timing includes input allocation, invocation, output transfer and deallocation. All bytes are checked outside the timer. Each tier and case starts with a fresh engine. Decoder setup includes instantiation of the already parsed binary.

The same script also alternates REPEAT and TILES 12 times on one instance. A separate comparison warms the compiled engine, creates fresh instances and compares the trapping function, instruction path, opcode and every byte of linear memory against the interpreter. It tests 12 fuel limits for REPEAT and six for WASM. The [interrupt demo](interrupt-loop.lisp) waits for generated execution, inspects the frame, replaces the running function and restarts it through the saved export. From 0.15.0 it exercises a nested loop in addition to the original memory loop.

The [captured output](demo-output.txt) reports CPU milliseconds. Cold is one invocation, median covers seven further calls and total sums all eight. Region counts include warmup. Entries count batches of generated code and backedges count branches taken back to loop headers. Nested counts entries executing nested control flow. Missing counters on 0.14.0 print as zero.

To compare the same script at all three revisions, keep the environment above and use a sibling clone of [wasm-backend-lisp](https://github.com/egao1980/wasm-backend-lisp). Run in temporary worktrees so the active checkout stays unchanged. Check the version printed at the start of each run.

```bash
demo="$PWD/regions.lisp"
backend="$PWD/../../../wasm-backend-lisp"
for revision in 9c69d0c 87dab87 aa668e1; do
  work="$(mktemp -d)"
  git -C "$backend" worktree add --detach "$work" "$revision" || exit 1
  (cd "$work" && for run in 1 2 3; do
    cl-repo run -- sbcl --noinform --no-userinit --no-sysinit --script "$demo" || exit 1
  done) || exit 1
  git -C "$backend" worktree remove "$work" || exit 1
done
```

### Results on macOS arm64, SBCL 2.6.11

Each value is the median of the corresponding statistic from three fresh processes per version, in CPU milliseconds. Speedups divide the 0.14.0 compiled time by the 0.15.1 compiled time. Timings exclude engine setup. The three decoder cases all produced exactly 64 KiB per call.

| Warm call | Compiled 0.14.0 | Compiled 0.15.0 | Compiled 0.15.1 | Interpreter 0.15.1 | Compiled speedup |
|---|---:|---:|---:|---:|---:|
| REPEAT | 86.520 | 5.038 | 4.932 | 72.385 | 17.54× |
| TILES | 87.540 | 8.894 | 8.844 | 71.230 | 9.90× |
| WASM | 877.920 | 1146.285 | 683.120 | 277.383 | 1.29× |
| NESTED | 51.012 | 1.304 | 1.301 | 42.880 | 39.21× |

| Compiled | First 0.14.0 | First 0.15.1 | Eight calls 0.14.0 | Eight calls 0.15.1 | Eight-call speedup |
|---|---:|---:|---:|---:|---:|
| REPEAT | 140.615 | 213.932 | 748.138 | 257.333 | 2.91× |
| TILES | 141.443 | 251.946 | 756.108 | 319.004 | 2.37× |
| WASM | 877.668 | 932.974 | 7075.666 | 5740.038 | 1.23× |
| NESTED | 52.769 | 16.016 | 410.589 | 25.090 | 16.36× |

On REPEAT and TILES, the first call costs more because it compiles code. The eight-call totals already recover that cost. Both cases used compiled conditional exits and recorded zero nested batches. The NESTED test recorded 4,864 nested batches. It measures a generated loop pair separately from decoder performance.

WASM exercised a larger working set and did execute nested regions in the decoder. It exposed [repeated compilation under cache pressure](https://github.com/egao1980/wasm-backend-lisp/issues/37). Across eight calls 0.15.0 compiled 1,869 units for 64 resident slots, including 248 region compilations. Version 0.15.1 raises the reuse threshold after repeated capacity evictions. It compiled 246 units including 39 regions, with 597,403 generated backedges and 38 nested batches. The interpreter still completed this case about 2.46 times faster than the warmed compiled tier. Use the interpreter for one-off decodes and measure representative inputs before choosing a tier.

Every measured counter repeated exactly across the three serial runs of each case and version. All output checks and all 18 trap and memory comparisons passed. These checks cover the measured traces. Equivalence for arbitrary programs remains unproven.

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

`harness-demos-wasm` shows **wasm-protocol 0.23** (macros over WAT forms, positions, `:style :source`, `:on-start`, telemetry spans), **wasm-protocol 0.18** (WAT as Lisp forms: [#56](https://github.com/egao1980/wasm-protocol/issues/56)), **wasm-protocol 0.17** and **wasm-backend-lisp 0.10.0** (the rest of WebAssembly 3.0: [#44](https://github.com/egao1980/wasm-protocol/issues/44), [wasm-backend-lisp#19](https://github.com/egao1980/wasm-backend-lisp/issues/19), [#20](https://github.com/egao1980/wasm-backend-lisp/issues/20)), **repl-backend-wasm 0.3.0** and **wasm-protocol 0.16** (printed REPL values for 3.0 results, [repl-backend-wasm#6](https://github.com/egao1980/repl-backend-wasm/issues/6)), **wasm-protocol 0.14** (WebAssembly 3.0 slices 1–6: [#30](https://github.com/egao1980/wasm-protocol/issues/30)–[#35](https://github.com/egao1980/wasm-protocol/issues/35), plus canonical type identity, [#45](https://github.com/egao1980/wasm-protocol/issues/45)), **wasm-backend-lisp 0.9.0** ([#7](https://github.com/egao1980/wasm-backend-lisp/issues/7)–[#12](https://github.com/egao1980/wasm-backend-lisp/issues/12)), and before them **wasm-protocol 0.6** ([#1](https://github.com/egao1980/wasm-protocol/issues/1), [#2](https://github.com/egao1980/wasm-protocol/issues/2), [#3](https://github.com/egao1980/wasm-protocol/issues/3), [#13](https://github.com/egao1980/wasm-protocol/issues/13), [#19](https://github.com/egao1980/wasm-protocol/issues/19), [#22](https://github.com/egao1980/wasm-protocol/issues/22)) **wasm-backend-lisp 0.3.0** ([#1](https://github.com/egao1980/wasm-backend-lisp/issues/1), [#2](https://github.com/egao1980/wasm-backend-lisp/issues/2), [#3](https://github.com/egao1980/wasm-backend-lisp/issues/3)) and **repl-backend-wasm 0.1.0** ([cl-stack#981](https://github.com/egao1980/cl-stack/issues/981)): WebAssembly 2.0 text (WAT) read into Lisp objects and printed back, comments kept, and the same module saved as a standard `.wasm` that Node runs and that loads back with its `$names` and comments, the 2.0 validator, modules run on the Lisp interpreter behind the engine protocol, the live debugger: fix and continue, restarts, stepping, interrupt; and a live session saved as a standard `.wasm` that wasm-tools, Node and Wasmtime accept.

Code: [`src/demo.lisp`](src/demo.lisp), [`src/engine.lisp`](src/engine.lisp), [`src/debug.lisp`](src/debug.lisp), [`src/repl.lisp`](src/repl.lisp), [`src/snapshot.lisp`](src/snapshot.lisp), [`src/wasm3.lisp`](src/wasm3.lisp), [`src/wasm3b.lisp`](src/wasm3b.lisp), [`src/wasm3c.lisp`](src/wasm3c.lisp), [`src/wasm3d.lisp`](src/wasm3d.lisp), [`src/repl3.lisp`](src/repl3.lisp), [`src/wasm3e.lisp`](src/wasm3e.lisp), [`src/forms.lisp`](src/forms.lisp), [`src/source.lisp`](src/source.lisp). [`demo-output.txt`](demo-output.txt) is the output of the last run, on the published package.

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

19. **Macros, positions, spans** ([`src/source.lisp`](src/source.lisp), wasm-protocol 0.23.0). `define-wat-macro` defines `repeated` and `sum-of`; a module that uses them reads as three globals and a nested `i32.add`, and `sum()` gives 6 ([wasm-protocol#57](https://github.com/egao1980/wasm-protocol/issues/57)). `invoke … :on-start` hands over the call before its first instruction, and `interrupt-call` stops an endless loop with it ([#26](https://github.com/egao1980/wasm-protocol/issues/26)). `write-wat :style :source` prints a body the way it was typed, partly folded ([#7](https://github.com/egao1980/wasm-protocol/issues/7)). `node-position` gives a field's line and column, and a validation error ends with `(line 4, column 5)` ([#6](https://github.com/egao1980/wasm-protocol/issues/6)). With a recording telemetry backend, loading a binary leaves the spans `wasm.read`, `wasm.validate` and `wasm.instantiate` ([#74](https://github.com/egao1980/wasm-protocol/issues/74)).

Every expected value is checked; the last line counts mismatches.
