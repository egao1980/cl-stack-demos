# Telemetry demo: Prometheus text 0.0.4 and OpenMetrics 1.0

`harness-demos-telemetry` shows **telemetry-protocol 0.3.0** (telemetry-protocol#5, PR #7): metrics recorded on the new `aggregating-telemetry-backend`, rendered by `render-prometheus` in both formats, served on a loopback `/metrics` endpoint and checked by prometheus_client.

- Every package comes from GHCR through `cl-repo`.
- The server is http-server-protocol on Hunchentoot, and the Lisp client is http-backend-async on libuv.
- The Python side is [`python/prom_check.py`](python/prom_check.py), run with `uv run --no-project --with prometheus-client==0.26.0 python -I`.

The code is in [`src/demo.lisp`](src/demo.lisp), and [`demo-output.txt`](demo-output.txt) is the last run, from the version line on. The cl-repo sync and compile output before it is cut.

## Run

```bash
cd harness/telemetry
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-telemetry")' \
  --eval '(harness-demos-telemetry:run-demos)' > demo-output.txt 2>&1
```

- Takes a few seconds once the packages are installed. The first uv run fetches prometheus-client.
- The server listens on `127.0.0.1:18493` (`run-demos :port`) during sections 8 to 10 only. No other network is used.
- Without `uv` on PATH, the Python columns and section 10 are skipped. promtool is used when installed (section 11). It was not installed for this run.

## What each section shows

1. **A request handler loop.** A seeded fake handler sends 40 requests through the instruments:
   - a counter by method, route and status
   - an up-down counter of requests in flight, with 2 left at the end
   - a latency histogram with custom boundaries (unit `s`)
   - a body-size histogram with the default OTel boundaries (unit `By`)
   - a queue gauge, whose HELP has a newline and a backslash
   - a `jobs.processed_total` counter

   `(render-prometheus backend)` prints all of it in text 0.0.4. Checks: the counter sums to 40, and no `_created` series is printed.
2. **OpenMetrics.** `:format :openmetrics` differs from text 0.0.4 in these ways:
   - the counter `# TYPE` has no `_total`
   - `# UNIT` lines are added
   - the text ends with `# EOF`

   The section also shows:
   - `prometheus-content-type` for both formats
   - `:stream s` returns NIL and writes the same text as the string result
   - `:stream t` writes to standard output
   - an instrument that was never recorded has no family (`""`, or just `# EOF`)
3. **Histogram boundaries.**
   - With no `:boundaries`, the OTel defaults apply.
   - `(10 1 5 5.0 +Inf NaN 1/4)` is sorted, and the duplicates and non-finite values are dropped.
   - A NaN observation goes into `+Inf` and `_count`, but prometheus_client counts it in neither. Both outputs are printed side by side (telemetry-protocol#11).
4. **Names and labels.** `prometheus-name` on 15 inputs:
   - dots, dashes, `/` and non-ASCII characters become `_`, and a leading digit gets a `_` prefix
   - a counter's `_total` is dropped
   - UCUM `s` `ms` `By` `1` become words, `{request}` is dropped, and a unit that is already there is kept once
   - `ns:sub.metric` keeps its colon

   Attributes as labels:
   - keyword keys and values
   - escaping of `"`, `\` and newline
   - the first of two keys that map to one label wins
   - integer and ratio values
   - the default `*redaction-policy*` is NIL. Bound to `make-default-redaction-policy`, it drops `auth.token`.
   - a single-float value prints as `0.5f0` (telemetry-protocol#10).
5. **Numbers.** 24 values are rendered by telemetry-protocol and passed through prometheus_client's own `floatToGoString`. The values include -0.0, 1/3, 1e+07, the Go quirk for 7 to 16 integer digits, 2^60, 10^400 (+Inf), ±Inf and NaN. All 24 match.
6. **Conditions and restarts.** Each bad value signals `invalid-metric-value`. A `handler-bind` prints the instrument, the value and the restarts, then invokes one:
   - `use-value 3` for a counter's -3
   - `continue` for a -1
   - `use-value 21.5d0` for a gauge's `"21.5"`
   - `continue` for a histogram's `#C(1 2)` and a gauge's NIL

   The rendered result shows what was kept. A counter accepts +Inf and NaN, as in prometheus_client. Unhandled, the condition is a `telemetry-error`. `:format :json`, `prometheus-content-type :xml` and `(render-prometheus 42)` each signal `telemetry-error`. With `:stream s`, nothing is written to `s`.
7. **Collectors.**
   - A user collector (`app_build_info`) is registered twice and added once.
   - The SBCL GC collector's five families are read before and after about 160 MB of consing and `(sb-ext:gc :full t)`. Consed bytes and GC time go up, and dynamic-space usage goes down.
   - `unregister-collector` removes a third collector.
8. **`/metrics` over HTTP.** A Clack app picks the format from `Accept`, as prometheus_client does. http-backend-async scrapes it three times. Each scrape returns 200 with the right Content-Type, and its text equals `render-prometheus` (apart from the `sbcl_*` numbers, which move). `/nope` returns 404.
9. **Threads.** Four threads each record 2,500 jobs (a counter and a histogram) while the main thread scrapes `/load` 40 times over HTTP.
   - In every scrape, each histogram series is whole: the buckets are cumulative and `+Inf` equals `_count`.
   - The counter never goes down, and all 10,000 records are counted after the join.
   - Within one scrape, the counter can be a few records ahead of the histogram, because a worker records them in two calls.
10. **prometheus_client.** `prom_check.py` scrapes `/metrics` with urllib in both formats. It parses the text with `parser.text_string_to_metric_families` and the OpenMetrics with the strict `openmetrics.parser`: 12 families and 151 samples each, with the same 146 non-`sbcl_*` samples. It then replays the same 126 operations with prometheus_client (`disable_created_metrics`), with a Python collector for `app_build_info`. Its `generate_latest` output and the OpenMetrics one are each byte-for-byte equal to the scrape once the `sbcl_*` lines are removed.
11. **promtool.** It was not installed, so this section is skipped and says so.

## Issues found

- [telemetry-protocol#10](https://github.com/egao1980/telemetry-protocol/issues/10): a single-float attribute value prints as `0.5f0` in its label. `0.5` read with the default reader is a single-float, so this is the common case.
- [telemetry-protocol#11](https://github.com/egao1980/telemetry-protocol/issues/11): a NaN histogram observation counts in `+Inf` and `_count`, which matches Go's client_golang but not prometheus_client. It needs a decision in the brief.

Everything else matched: both formats are byte-for-byte equal to prometheus_client's for the same operations, and all 24 numbers format the same way.
