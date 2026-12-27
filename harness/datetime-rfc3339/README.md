# Strict RFC 3339 timestamps, zone suffixes and durations

`harness-demos-datetime-rfc3339` runs **datetime-protocol 0.10.0** from GHCR, with cl-stack-tzdata for named zones ([datetime-protocol#19](https://github.com/egao1980/datetime-protocol/issues/19)). The setting: an API that takes timestamps, times of day and durations from untrusted JSON and checks them the way JSON Schema `format` asks.

Every result with a known answer is checked, and the last line counts the mismatches. Code: [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is one run.

## Run

```bash
cd harness/datetime-rfc3339
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-datetime-rfc3339")' \
  --eval '(harness-demos-datetime-rfc3339:run-demos)' > demo-output.txt 2>&1
```

No network after the packages are installed. A run takes about a second.

## What each section shows

1. **Lenient vs strict.** `parse-rfc3339` still reads ISO 8601 forms (`+0100`, a space separator); `:strict t` takes the RFC 3339 grammar only. Both check field ranges. A leap second is valid only at 23:59:60 UTC and reads as 23:59:59.
2. **RFC 9557 suffixes.** `[Europe/Paris]` gives a named zone, tags come back as the second value, `(key value critical-p)`. A tzdata link resolves to its canonical zone. A critical zone (`[!Europe/Paris]`) that disagrees with the numeric offset is refused; an elective one keeps the offset. Bad suffix grammar is a parse error.
3. **Unknown zone.** `[Europe/Atlantis]` signals `zone-suffix-not-found` (a `datetime-parse-error` and a `zone-not-found`). Under `(handler-bind ((zone-suffix-not-found #'use-offset-zone)) …)` the restart keeps the parsed `+01:00`.
4. **Full-time.** `parse-rfc3339-time` returns the time of day and the offset. `15:59:60-08:00` is a leap second, `16:59:60-08:00` is not. `:leap-seconds nil` refuses `:60`, as JSON Schema 2020-12+ `time` does.
5. **Durations.** `parse-iso-duration` splits Y M W D (a calendar `period`) from H M S (an exact `duration`). Added to 09:00 in Paris the day before the 2026 DST change, `P1D` lands on 09:00 and `PT24H` on 10:00. `:strict t` is RFC 3339 Appendix A: no fraction, no sign, no gaps (`P1Y2D`), weeks alone.
6. **JSON-Schema-Test-Suite.** The string cases of commit e2a68a15 ([`suite-cases.sexp`](suite-cases.sexp), from `validation/tests/format-date-time.json`, `format-time.json` and `format-duration.json`): date-time 57 of 57, time 39 of 39, duration 45 of 45 agree.
7. **Invalid Gregorian dates.** `make-date` rejects February 31. The caller can inspect the fields on `invalid-date` and invoke `normalize-date` to carry the extra days into March.
8. **A date a zone left out.** A delivery calendar for 28 to 31 December 2011 asks `local-date-exists-p`: Apia has three dates, because Samoa crossed the date line and had no 30 December; Pago Pago has four. A delivery at noon on the 30th moves to the 31st, or signals `nonexistent-local-time` with `:on-gap :strict`.

## Issues found

- `resolve-zone-id` with tzdata loaded took any name: cl-stack-tzdata's `canonical-zone-id` echoes an unknown id back. Fixed in datetime-protocol 0.7.0 (it uses `find-zone`).
- schema-protocol-json's `date-time` / `time` checkers predate these parsers and it has no `duration` checker: [schema-protocol-json#21](https://github.com/egao1980/schema-protocol-json/issues/21).
