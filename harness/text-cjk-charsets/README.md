# Japanese and Chinese charsets, octet for octet with Python

`harness-demos-text-cjk-charsets` shows **encoding-protocol 0.18.0** ([egao1980/encoding-protocol#8](https://github.com/egao1980/encoding-protocol/issues/8)) and **mime-protocol 0.6.0**. `shift_jis`, `cp932`, `euc_jp`, `gb2312` and `gbk` are now one encoding each, equal to Python's codec of that name. Before, `shift_jis` meant CP932, `gb2312` meant GBK and EUC-JP had no JIS X 0212. Mail sends CP932 and GBK under the `shift_jis` and `gb2312` labels, so mime-protocol's `charset-superset` maps those labels back.

Code: [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is the last run on the published packages. Expected octets come from Python 3.12.

## Run

```bash
cd harness/text-cjk-charsets
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-text-cjk-charsets")' \
  --eval '(harness-demos-text-cjk-charsets:run-demos)'
```

## What it shows

1. **On-demand load.** With `*auto-load-charsets*` off, `"cp932"` signals `encoding-unknown-encoding` naming `encoding-protocol/iso-2022-jp`; the `load-charset-system` restart loads it and the encode goes on.
2. **Names.** `Shift_JIS` / `sjis` → `:shift-jis`, `windows-31j` / `MS932` → `:cp932`, `EUC-JP` / `ujis` → `:euc-jp`, `GB2312` / `EUC-CN` → `:gb2312`, `GBK` / `cp936` → `:gbk`.
3. **Octets.** `〜` / `～` and `81 60`, `①` (CP932 only), half-width katakana, `é` as JIS X 0212 in EUC-JP, `測` (GBK only): each encode and decode equals Python, errors included.
4. **Mail labels.** `(mime:charset-superset :shift-jis)` → `:cp932`; `=?shift_jis?q?=87=40=81=60?=` decodes to `①～`, `=?gb2312?q?=9C=79?=` to `測`.
5. **Failure paths.** Strict Shift_JIS refuses `①` with `encoding-transcode-error` (index 1); the handler falls back to `:cp932`. A truncated `8F AB` in EUC-JP does not decode.

The last line counts mismatches.
