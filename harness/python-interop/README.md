# Python interop demo: CPython inside SBCL

`harness-demos-python-interop` is a tour of **python-backend-cffi 0.2.0** from GHCR, with **asdf-python 0.4.2** making the venv. The `.asd` asks for Python 3.14 and numpy; loading the system creates the venv, installs numpy and starts CPython in the Lisp image. There is no init code in the demo.

```lisp
:components ((:python-requirements "python" :packages ("numpy") :python-version "3.14"
                                   :venv "harness-demos-python-interop")
             (:cffi-python "python-cffi")
             (:file "package")
             (:file "demo" :depends-on ("package" "python-cffi")))
```

38 results are checked. Everything is in [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is a run on Python 3.14 and [`demo-output-3.14t.txt`](demo-output-3.14t.txt) the same demo on the free-threaded 3.14t build, both on macOS arm64 with SBCL 2.6.11.

## Run

```bash
cd harness/python-interop
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-python-interop")' \
  --eval '(harness-demos-python-interop:run-demos)' > demo-output.txt 2>&1

# free-threaded build, in a venv of its own
UV_PYTHON_PREFERENCE=only-managed ASDF_PYTHON_VERSION=3.14t ASDF_PYTHON_VENV=harness-demos-python-interop-3.14t \
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-python-interop")' \
  --eval '(harness-demos-python-interop:run-demos)' > demo-output-3.14t.txt 2>&1
```

Needs `uv` on `PATH`; uv downloads the Python build when it is missing. The venv gets its own name because a venv keeps its Python version, and the shared `default` venv may already run another one. `UV_PYTHON_PREFERENCE` may be set or not: the committed 3.14t run sets it to `only-managed` and makes its venv from scratch (asdf-python 0.4.1 fixed [asdf-python#11](https://github.com/egao1980/asdf-python/issues/11)).

## What each section shows

1. **Calling Python.** `py-call` on `math.sqrt`, `sorted` with `:reverse t` and `str.title`; the `statistics` module wrapped as the Lisp package `PY-STATS` with `define-python-module`, calling `mean` and `median` (listed in `:functions`, so the compiled code can name them).
2. **Python calling Lisp.** A Lisp lambda in `map`, `#'length` as `sorted(key=…)`. A Lisp error inside a callback: Python code catches it as `lisp.LispError` with the condition's report; with no Python handler, Lisp's `handler-case` gets back the very condition object that was signalled (`eq`).
3. **numpy with no copy.** An 8-double `:static` buffer shown to numpy through `py-memoryview`: numpy fills it, Lisp reads the values, and numpy's `a.ctypes.data` is the Lisp pointer. A 10,000,000-double numpy array seen from Lisp with `py-buffer`: Lisp writes the first and last element, numpy reads them, same address again. Then the timing: making the view vs `big.tolist()` converted to a Lisp list.
4. **asyncio.** `py-await` on a coroutine. 1000 `asyncio.sleep(0.5)` coroutines as stack promises, gathered with `evp:gather` on a libuv loop, in about 0.6 s wall time. A Python coroutine awaiting a Lisp function made with `py-async-function`. `cancel-promise` on a running coroutine: the promise is rejected with `event-canceled` and the coroutine sees `CancelledError`.
5. **A Python class written in Lisp.** `define-python-class` subclasses `json.JSONEncoder` with a `default` method that writes fractions as `"n/d"`. Python's `json.dumps(…, cls=FractionEncoder)` uses it on a Lisp hash table holding `1/3`; other objects go to the base class, which raises `TypeError`.
6. **A CLOS class as a Python type.** `py-export-class` shows the class `account` to Python as `lisp.types.Account`. Python makes one with `Account(owner='ann')` (that is `make-instance`), calls `a.deposit(10)` (a generic function) and `a.balance += 5` (the accessor), and Lisp gets back the CLOS object. A Lisp-made account crosses the other way as an `Account` too.
7. **A Lisp vector lent to numpy.** A million doubles in an ordinary `:lisp` buffer, which the GC may move. `with-python-view` pins it for the scope: numpy's `ctypes.data` is the vector's address, still the same after a full GC, and `a *= 3` writes the Lisp vector. A memoryview Python kept past the scope raises `ValueError`, and nothing stays pinned.
8. **Lisp threads calling Python.** Four calls of a pure-Python loop, one after another and then from four Lisp threads at once. The closing line prints the Python version, the runtime class the detector picked and whether the build is free-threaded.

Numbers from the committed runs (taken one after the other, with no other Lisp process running on the machine):

| | Python 3.14 | Python 3.14t |
|---|---|---|
| Lisp view of 10M doubles (`py-buffer`) | 0.010 ms | 0.011 ms |
| `big.tolist()` into a Lisp list | 738 ms | 733 ms |
| gather of 1000 × `asyncio.sleep(0.5)` | 609 ms | 614 ms |
| `with-python-view` scope over 1M doubles, `a *= 3`, full GC included | 91 ms | 89 ms |
| 4 × `burn(3,000,000)`, one thread | 271 ms | 258 ms |
| the same from 4 Lisp threads | 258 ms (1.05x) | 75 ms (3.43x) |

The 0.1.2 runs showed 2.31x on 3.14t; they were taken while other Lisp tests ran on the machine.

## Issues found

- [asdf-python#11](https://github.com/egao1980/asdf-python/issues/11): with `:python-version`, asdf-python passed uv `--managed-python`, which uv refuses when `UV_PYTHON_PREFERENCE` is set. Fixed in asdf-python 0.4.1: with the variable set, uv follows it. The 3.14t run now sets it.
