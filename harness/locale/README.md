# Locale identity, negotiation and locale parameters

`harness-demos-locale` runs **locale-protocol 0.3.0** and **datetime-protocol 0.11.0** from GHCR ([cl-stack#1083](https://github.com/egao1980/cl-stack/issues/1083), [locale-protocol#2](https://github.com/egao1980/locale-protocol/issues/2)). The setting: a web service picks a response locale from the request header or the process environment, and a small formatting layer takes explicit arguments (week start, currency, calendar) that default from that locale.

Every result with a known answer is checked, and the last line counts the mismatches. Code: [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is one run.

## Run

```bash
cd harness/locale
cl-repo run -- sbcl --noinform --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-locale")' \
  --eval '(harness-demos-locale:run-demos)' > demo-output.txt 2>&1
```

Pure Lisp, no network after the package is installed. A run takes under a second.

## What each section shows

1. **Canonical form.** Case, extlang (`zh-yue-HK` → `yue-HK`), legacy codes (`iw` → `he`), grandfathered tags, sorted `-u-` keywords, as Java `Locale` gives them.
2. **Parents.** Truncation down to the root: `zh-Hant-TW` → `zh-Hant` → `zh` → `und`.
3. **OS discovery.** `os-locale` with an `:environment` alist: empty `LC_ALL` is unset, `LC_MESSAGES` beats `LANG`, `@euro` → `-u-cu-eur`, `C.UTF-8` → root. A BCP 47 tag in `LC_ALL` is malformed POSIX: the `continue` restart skips it and `LANG` decides. The last line is this machine's own locale.
4. **Negotiation.** `Accept-Language` headers against the service's locales: RFC 4647 Lookup, then basic filtering (`en` picks `en-US`), `*`, junk entries dropped, `:default`.
5. **Locale parameters.** The demo defines `:week-start` (`-u-fw-`), `:currency` (`-u-cu-`) and `:calendar` (`-u-ca-`, default `:gregory`), with `locale-default` methods as the data. `describe-week` takes explicit keyword arguments that default from the locale; the source of each value is shown (the locale that answered, `:extension`, `:default`, `:override`). `with-locale-parameters` overrides one value in a scope, a nested `with-locale` drops it.
6. **Failures.** `malformed-locale-tag` with the position of a repeated variant; `use-value` for a bad `?lang=` value; `missing-locale-parameter` (`:currency` for `ja`) with `use-value`; an unregistered key is `unknown-locale-parameter`.
7. **Text encoding and line end** (0.2.0). `codeset-encoding` maps POSIX codesets (`eucJP`, `SJIS`, `CP1251`) to IANA / Java keywords. `parse-posix-locale` keeps the codeset as `:encoding`; `os-locale` takes it from `LC_ALL` > `LC_CTYPE` > `LANG` whatever the category and adds `:line-end` (`platform-line-end`). `C` / `POSIX` / no codeset give UTF-8. `with-locale-parameters` sets both explicitly. An unknown codeset signals `unknown-codeset`: `use-value` supplies an encoding, `continue` keeps the tag and falls back to UTF-8. An OS locale carries these overrides, so section 3 compares `locale-tag`.
8. **First day of the week** (datetime-protocol 0.11.0, [datetime-protocol#37](https://github.com/egao1980/datetime-protocol/issues/37)). `parse-time-range "last week"` and `weekly` take `:week-start` and `:locale`. The demo registers `:first-day-of-week`; until [l10n-protocol#8](https://github.com/egao1980/l10n-protocol/issues/8) does it with the CLDR data, every locale starts on Monday. The rule is the WKST example of RFC 5545. A rule reads a locale only when it is given one, because it is stored data.

## Issues found

None in this run. Open edges from the protocol review: [locale-protocol#4](https://github.com/egao1980/locale-protocol/issues/4), [#5](https://github.com/egao1980/locale-protocol/issues/5), [#6](https://github.com/egao1980/locale-protocol/issues/6). macOS GUI processes with no `LANG` get the root until [locale-protocol#1](https://github.com/egao1980/locale-protocol/issues/1).
