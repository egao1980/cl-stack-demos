# Zip demo: deflate and dates, opened by CPython zipfile

`harness-demos-zip-interop` writes one set of entries with **compression-protocol 0.10.0** from GHCR ([compression-protocol#23](https://github.com/egao1980/compression-protocol/issues/23)), stored and deflated, and has CPython's `zipfile` open both. It is the `zipfile.ZipFile(..., "w", ZIP_DEFLATED)` job behind the [Python to Common Lisp](https://egao1980.github.io/python-to-cl/) archives page.

Every result with a known answer is checked (90 checks). Everything is in [`src/demo.lisp`](src/demo.lisp) and [`python/zipfile_view.py`](python/zipfile_view.py). [`demo-output.txt`](demo-output.txt) is the output of the last run, on macOS arm64 with SBCL 2.6.11 and CPython 3.15, home and temp paths replaced by `~` and `<tmp>`.

Parity, from compression-protocol's own tests: 5 of 5 entries of a CPython-written fixture agree with `zipfile` both ways (we read Python's zip, Python reads ours).

## Run

```bash
cd harness/zip-interop
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-zip-interop")' \
  --eval '(uiop:quit (if (harness-demos-zip-interop:run-demos) 0 1))' > demo-output.txt 2>&1
```

Needs `uv` on PATH: section 2 runs `uv run --no-project python -I python/zipfile_view.py` through process-protocol. A run takes a few seconds.

## What each section shows

1. **Stored and deflated.** Five entries (a repeated text, a 300-row CSV, 4 KiB of incompressible bytes, a non-ASCII name, an empty file) written with `write-archive-bytes … :method :stored` and `:method :deflate`, one `:date` of 2026-12-08 14:30:17 UTC. In the deflated archive the random blob keeps `:method :stored`, an entry's own key over the archive default. A table of size, size in the zip, method and CRC-32 per entry, and the archive sizes (16898 vs 8221 bytes). Each entry is read back and equals its input; `archive-entry-date` gives 14:30:16, since DOS time keeps even seconds.
2. **CPython zipfile.** `zipfile.ZipFile` opens both files: `testzip()` is `None`, `compress_type` is `ZIP_DEFLATED` / `ZIP_STORED` as written, `file_size`, `compress_size`, `CRC` and `date_time` `(2026, 12, 8, 14, 30, 16)` match, the CRC-32 of the bytes it reads matches, and the non-ASCII name carries the UTF-8 flag.
3. **Dates out of range.** A `:date` in 1979 is an `archive-error`: DOS dates cover 1980–2107.
