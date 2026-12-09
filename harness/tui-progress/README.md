# TUI demo: tqdm-style progress and rich-style tables, without a terminal

`harness-demos-tui-progress` runs **tui-protocol 0.3.0** (`tui-protocol/widgets`) from GHCR: the tqdm and rich jobs on the [Python to Common Lisp](https://egao1980.github.io/python-to-cl/) terminal page. Nothing needs a TTY: progress goes to a string stream, tables are printed at a given width, and a `progress-group` is drawn on a headless canvas.

Everything is in [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is the output of the last run, on macOS arm64 with SBCL 2.6.11, home and temp paths replaced by `~` and `<tmp>`.

## Run

```bash
cd harness/tui-progress
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-tui-progress")' \
  --eval '(harness-demos-tui-progress:run-demos)' > demo-output.txt 2>&1
```

No network after install; under a second (all clocks are fake). `run-demos` returns `NIL` when one of its 16 checks fails or a section stops on an error.

The rich reference is frozen in [`fixtures/rich-tables.txt`](fixtures/rich-tables.txt); regenerate it with `cd fixtures && uv run --with rich==15.0.0 python gen_rich_tables.py`. The tqdm strings in section 2 were recorded with `uv run --with tqdm==4.70.1 python` (`tqdm.format_meter` on the same arguments) and are in the source.

## What each section shows

1. **`do-progress` on a plain stream.** Eight items, 0.5 s each on a fake clock, written to a string stream (`interactive-stream-p` is `NIL`): one plain line per second of progress, no `\r`, no escapes. The 100% line shows twice (the update at 4.0 s, then the close), as tqdm also writes it twice.
2. **`format-meter`.** Seven tqdm lines: a Unicode bar, an ASCII bar, an unknown total, bytes with `:unit-scale t :unit-divisor 1024`, a slow `s/it` rate, a fixed `:ncols 60`, and an `H:MM:SS` elapsed time. Each equals tqdm 4.70.1's `format_meter`.
3. **`print-table`.** One four-column table (a right-justified column, a `:fold` column, a title) with `:box :rounded` and `:box :ascii`, at 80 and 40 columns: word wrap, folding and `…` cut-offs at 40. All four equal rich 15.0.0's `Table` at the same width. The 19 box style names.
4. **`progress-group`.** Three bars (bytes with SI units, a count, an unknown total) advanced with `make-progress-message` as a worker would send them, then drawn with `widget-view` on a 64×3 canvas and read back with `canvas-lines`.
5. **Parity**, the library's own numbers: 300 `format_meter`, 14 `format_interval`, 36 `format_sizeof` and 56 table layouts against tqdm 4.70.1 and rich 15.0.0, 406 of 406 equal.

## Issues found

None.
