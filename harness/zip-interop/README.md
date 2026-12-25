# Zip demo: deflate and dates, opened by CPython zipfile

`harness-demos-zip-interop` writes one set of entries with **compression-protocol 0.10.0** from GHCR ([compression-protocol#23](https://github.com/egao1980/compression-protocol/issues/23)), stored and deflated, and has CPython's `zipfile` open both. It is the `zipfile.ZipFile(..., "w", ZIP_DEFLATED)` job behind the [Python to Common Lisp](https://egao1980.github.io/python-to-cl/) archives page.

Every result with a known answer is checked (130 checks). Section 4 shows compression-protocol 0.12.0 / compression-backend-chipz 0.6.0 ([compression-protocol#39](https://github.com/egao1980/compression-protocol/issues/39)): junk after a bzip2 stream. Section 5 shows compression-protocol 0.14.0 ([#47](https://github.com/egao1980/compression-protocol/issues/47), [#50](https://github.com/egao1980/compression-protocol/issues/50)): tar entry modes and dates, read back by CPython `tarfile`. Everything is in [`src/demo.lisp`](src/demo.lisp), [`python/zipfile_view.py`](python/zipfile_view.py) and [`python/tarfile_view.py`](python/tarfile_view.py). The demo needs compression-protocol 0.14.0 and compression-backend-chipz 0.6.2. [`demo-output.txt`](demo-output.txt) is the output of the last run, on macOS arm64 with SBCL 2.6.11 and CPython 3.15, home and temp paths replaced by `~` and `<tmp>`.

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
4. **Junk after a bzip2 stream.** One `hello world` stream from CPython `bz2` plus 25 octets of junk (4 zeros, some text), decoded six ways: (a) the default with no handler prints `WARNING: 25 octets of trailing data at offset 52, after the last bzip2 stream` and returns the data; (b) a `handler-bind` prints the `trailing-data-warning`, its offset and count and the `continue` restart, then muffles it; (c) the decompressing stream over a file, the handler invokes `continue`; (d) `:trailing-data :error` is a `trailing-data-error`; (e) `:trailing-data :ignore` returns the data with no condition; (f) a second stream that starts and is cut short is still a `compression-error`.
5. **Tar modes and dates.** Five entries written as `:tar.gz` with one archive-wide `:date` (2026-12-25 09:30:00 UTC): `bin/run.sh` with `:mode #o755` and its own `:date`, `etc/app.conf` 0644, `private/` 0700, and a file and a directory with no `:mode` (0644 and 0755). `archive-entry-mode` and `archive-entry-date` read each back; two writes of the same entries are equal. CPython `tarfile` reads the same modes and mtimes. A `:mode` past 7 octal digits and a `:date` before 1970 are each an `archive-error`, with nothing written.
