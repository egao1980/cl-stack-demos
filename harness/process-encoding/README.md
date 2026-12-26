# Text pipes: encoding from the locale

`harness-demos-process-encoding` runs **process-protocol 0.18.0** with **process-backend-uiop 0.9.2** and **locale-protocol 0.2.0** from GHCR ([process-protocol#48](https://github.com/egao1980/process-protocol/issues/48)). The setting: a child writes text in a legacy encoding (EUC-JP, Shift_JIS, windows-1251, KOI8-R), and the encoding to decode it with comes from the locale.

```lisp
(locale-protocol:with-locale-parameters (:encoding :euc-jp)
  (process-protocol:default-external-format))          ; => :EUC-JP
(process-protocol:default-external-format
 (locale-protocol:os-locale :environment '(("LANG" . "ja_JP.SJIS"))))  ; => :SHIFT_JIS
```

The child is `printf` with octal escapes. Every `ok` line is a check; the last line counts the mismatches. Code: [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is one run.

## Run

```bash
cd harness/process-encoding
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-process-encoding")' \
  --eval '(uiop:quit (if (harness-demos-process-encoding:run-demos) 0 1))' > demo-output.txt 2>&1
```

## What each section shows

1. **The default follows the locale.** `default-external-format` gives the locale's `:encoding`: `:utf-8` without a codeset, `:euc-jp` / `:shift_jis` / `:windows-1251` from a POSIX `LANG`, an override from `with-locale-parameters`. Read at each call.
2. **Real decoding.** The child's octets go through `run :output :string :external-format (default-external-format locale)` and come back as `"日本語"` / `"Привет"`. An explicit `:external-format` wins; `:octets` capture is never decoded.
3. **The backend half** (process-backend-uiop 0.7.0, [#63](https://github.com/egao1980/process-backend-uiop/issues/63)). With `:external-format` left out, the backend reads the locale itself: EUC-JP, Shift_JIS and windows-1251 output decodes, string `:input` is encoded with it, and `launch` character streams use it.
4. **Failures.** `LANG=uk_UA.KOI8-Q` signals `unknown-codeset`; `use-value :koi8-r` gives a locale whose default decodes the child's KOI8-R octets; `continue` falls back to `:utf-8`. An encoding the backend cannot map (`:x-bogus`) is a `process-error`, passed explicitly or taken from the locale; an `:octets` run never reads it.
5. **Replacement** (process-backend-uiop 0.9.0, [#71](https://github.com/egao1980/process-backend-uiop/issues/71)). `:external-format '(:utf-8 :replacement #\?)` puts `?` for a broken octet in `run` output and in `launch` pipes, `nil` drops it, plain `:utf-8` signals `process-error`. On `launch`'s stdin `?` stands for characters the encoding lacks.

## Issues found

- [process-backend-uiop#63](https://github.com/egao1980/process-backend-uiop/issues/63): the backend did not read `default-external-format` (fixed in 0.7.0, section 3).
