# CME sessions traded for the day but not settled

`harness-demos-cme-settlement` runs **cl-stack-calendars 0.76.0** from GHCR ([cl-stack-calendars#147](https://github.com/egao1980/cl-stack-calendars/issues/147)). The setting: a back office books CME futures trades by trade date.

- A regular day clears on its own date and settles.
- A Globex holiday halt (MLK Day) has no settlement; its trades are for the next trade date.
- An abbreviated Good Friday equity session (2021, 2023, 2026) and the 9 January 2025 day of mourning trade for that day's own trade date but are not settled: marks roll forward from the day before (CME Clearing advisories).

Every result with a known answer is checked, and the last line counts the mismatches. Code: [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is one run.

## Run

```bash
cd harness/cme-settlement
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-cme-settlement")' \
  --eval '(harness-demos-cme-settlement:run-demos)' > demo-output.txt 2>&1
```

No network after the packages are installed.

## What each section shows

1. **Good Friday 2026 per product group.** Equity trades, is `exchange-unsettled-p`, and `exchange-trade-date` is the Friday itself; interest-rate and FX settle.
2. **Every unsettled session in the data**, each its own trade date, and the calendar-level `exchange-calendar-unsettled-p` on `CME-EQUITY` vs `CME-INTEREST-RATE`.
3. **A halt for contrast.** MLK Day 2024: no settlement, not unsettled, trade date Tuesday. Closed Good Friday 2024: no trade date.
4. **Booking a week.** Sessions of 30 March – 6 April 2026 grouped by trade date; Good Friday is its own trade date, flagged unsettled (before 0.76.0 its sessions were booked on Monday 6 April).
5. **Failure path.** `find-exchange "XNYM" :product-group :equity` signals `exchange-product-group-not-found`; the `use-value nil` restart falls back to the headline energy group, closed on Good Friday.
