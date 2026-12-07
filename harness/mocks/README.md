# Function and method mocks: rove/mock

`harness-demos-mocks` is a tour of **rove 0.13.2**'s opt-in system **`rove/mock`**. It was added in [egao1980/rove#12](https://github.com/egao1980/rove/pull/12) (0.13.0), with package metadata fixes in [#13](https://github.com/egao1980/rove/pull/13) and [#14](https://github.com/egao1980/rove/pull/14). Tracking issue: [cl-stack#590](https://github.com/egao1980/cl-stack/issues/590). It is the `unittest.mock` role in the stack: `with-mocked-functions`, `with-mocked-methods`, call records and the `assert_called_*` style checks.

The code under test is a small rate-quoting service ([`src/app.lisp`](src/app.lisp)):
- it asks a rates service with **cl-stack-http**'s `get`
- it caches each rate for 60 s by the **datetime-protocol** clock (`dt:now`)
- it converts with an inlined `to-cents`
- it fetches several currencies at once, one thread each
- it pages on-call through `page-oncall`, a function the ops module defines and that is not loaded here

The tests mock the HTTP client and the clock. A loopback rates service on 127.0.0.1 ([`src/origin.lisp`](src/origin.lisp)) answers the real calls: the first run, and the `:wraps` spy.

Files:
- [`src/suite.lisp`](src/suite.lisp): a plain Rove suite.
- [`src/demo.lisp`](src/demo.lisp): sections 1 to 12 and `run-demos`.
- [`python/xcheck.py`](python/xcheck.py): the same app and scenarios with Python `unittest.mock`, stdlib only.
- [`demo-output.txt`](demo-output.txt): the output of the last run.

Every result with a known answer is checked, and the summary counts the mismatches.

## Run

```bash
cd harness/mocks
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-mocks")' \
  --eval '(harness-demos-mocks:run-demos)' > demo-output.txt 2>&1
```

You need SBCL, `cl-repo` and `uv`. Section 12 runs `uv run --no-project python -I python/xcheck.py`; without `uv`, that section is skipped. The only network access is the first GHCR fetch; the demo itself uses 127.0.0.1 only. A run takes about 3 s once the packages are compiled. The committed file starts at the first demo line: the cl-repo sync and compile lines are cut, and the home directory is shown as `~`.

## Installing rove 0.13.2 through cl-repo

`cl-repo info rove` shows `0.13.2` with `dev.common-lisp.system.depends-on: dissect,bordeaux-threads,trivial-gray-streams,cl-ppcre,closer-mop`. Before #13, the metadata lacked `closer-mop` ([cl-repository#164](https://github.com/egao1980/cl-repository/issues/164)).

A clean check: a throwaway `.asd` that depends on `(:version "rove" "0.13.2")` and `"rove/mock"`, synced into an empty store (`XDG_DATA_HOME` and `XDG_CACHE_HOME` pointed at an empty directory). `cl-repo run` pulled closer-mop 1.0.0 together with alexandria, bordeaux-threads, cl-ppcre, dissect, global-vars, trivial-features, trivial-garbage and trivial-gray-streams. It then loaded `rove/mock` with no errors. The only style warnings were in dissect and cl-ppcre. Section 1 prints where closer-mop was loaded from: the cl-repo systems store.

## What each section shows

1. **Setup.** The rove version, `rove/mock` loaded, and closer-mop's version and directory. Then a real run with no mocks: `(quote-price 1999 "EUR")` gives 2167 and `"JPY"` gives 302589, both from the loopback service, with its request log.
2. **`with-mocked-functions` options.**
   - a. A replacement function (`fake-get`) for `http:get`. The `:as` handle prints as `#<MOCK CL-STACK-HTTP:GET 2 calls>`.
   - b. `:returns` is evaluated once: three fetches, one evaluation. `:returns (values …)` gives multiple values.
   - c. No option: the mock returns NIL and records the call; the real `clear-cache` does not run.
   - d. `:wraps t`, a spy: the real cl-stack-http `get` goes to the loopback service. The record has the URL, the headers, the `http-response` (200, `"0.7931"`) and `returned-p T`, and the service's log shows the request.
   - e. `:create t` on the undefined `page-oncall`: it is bound inside and unbound again after.
   - f. A replacement together with `:returns` or `:wraps` is refused when the form is expanded.
3. **Call records and checks.** Three fetches; the third signals an error.
   - Each record prints its args, values, `returned-p` (NIL for the failing call) and thread.
   - Then each check beside its `unittest.mock` name: `mock-call-count`, `mock-called-p`, `mock-last-call-args`, `mock-call-args-list`, `mock-called-with-p` (latest call only), `mock-any-call-p`, `mock-called-once-with-p`, then `mock-reset`.
   - `make-mock` + `mock-function` as a standalone recording callback.
4. **A mocked clock.** `dt:now` reads 1000, 1030, 1059, 1060, 1090, 1150, and `http:get` is mocked. GET runs at 1000, at 1060 (the rate is exactly 60 s old), for GBP at 1090, and at 1150: 4 calls for 6 quotes.
5. **Restore on every exit.** After an error, `throw`, `return-from` and `go`, the original `http:get` is back (`eq`). The call that signalled is recorded with `returned-p NIL`.
6. **Nesting.** The outer mock returns 1.10 and the inner one 2.20. Rates come out 11/10, 11/5, 11/10. Each mock records only its own calls, and the original comes back at the end. Two names in one form are put back too.
7. **Real threads.** `fetch-rates` starts four threads, named `rate EUR` and so on. Every call reaches the mock, and each record keeps its thread. None comes from the demo thread. Then 8 threads × 50 GETs into one mock: 400 records, 50 per thread, all returned.
8. **`with-mocked-methods` on datetime-protocol's `clock-now`.**
   - a. An eql specializer on `dt:*clock*`: `now-seconds` gives 1800000000, while another `system-clock` still reads the real time.
   - b. `:around` with `call-next-method`: the clock runs 3600 s ahead, and is back after the form.
   - c. Replacing `fixed-clock`'s own method: `with-fixed-clock 7` reads 42 inside and 7 after. The method count is unchanged and the same method object is back.
   - d. A new generic function `rate-audit` with `&key`: it is created, records `("GBP" 7931/10000 :source :http)`, and is unbound again after.
   - e. A plain function signals `mock-error`.
9. **`mock-inline-warning`.**
   - Mocking the inline `to-cents` warns: "it is declaimed inline". The compiled-in caller `quote-price` keeps the original (2167). `(funcall 'to-cents …)` sees the mock (0). A `#'to-cents` taken before the form keeps the original.
   - Code compiled while the mock is in place still inlines the original. Only a `notinline` call sees the mock. See the issue below.
   - A `defstruct` accessor warns "SBCL has a source transform". The compiled call keeps the original, and so does `(funcall 'rate-row-rate row)`. `funcall` of the symbol held in a variable, and `fdefinition`, see the mock.
10. **`mock-undefined-function`.**
    - Without `:create t`, a `handler-bind` gets the condition (restarts `create-function`, `continue`, `abort`…) and invokes `create-function`. `quote-or-page` with a failing GET then pages once with `"rates down for EUR"`, and `page-oncall` is unbound after.
    - Unhandled, it is a `mock-error`.
    - `mock-error` for `get-universal-time` (COMMON-LISP), the macro `dt:with-fixed-clock` and `if`.
11. **A Rove suite.** Six tests that use mocks, run with `rove:run-suite :style :spec`; Rove's report is printed unedited. One test, `cache-never-refetches`, is wrong on purpose. Rove shows the failing `mock-called-once-with-p` form, and the mock in it prints as `#<MOCK HTTP:GET 2 calls>`.
12. **Python `unittest.mock`.** `python/xcheck.py` runs six scenarios with `patch.object`:
    - cache, records, threads and nesting: `side_effect` / `return_value`
    - spy: `wraps=`, against Python's own loopback `http.server`
    - outage: `create=True`

    Each side prints its records as plists, and every key is compared: call counts, call argument lists (URL and headers), quotes, `called_with` / `called_once_with` / `any_call` results, `reset_mock`, calling thread names, the spy's request as the service logged it, and restore after error and nesting. All 25 values agree.

## Issues found

- **[cl-stack#661](https://github.com/egao1980/cl-stack/issues/661)** (docs; rove's issue tracker is off).
  - The README and the `mock-inline-warning` report say calls through the symbol and code compiled later see the mock.
  - For a declaimed-inline function, code compiled later still inlines the original. Only `notinline` sees the mock.
  - For a `defstruct` accessor, `(funcall 'accessor x)` with a quoted symbol is compiled as a direct call and misses the mock.
  - Section 9 prints both as measured.

Everything else behaved as documented: restore on every exit, nesting, records from 8 threads, the method mocks, the conditions and the restart. No step was worked around.
