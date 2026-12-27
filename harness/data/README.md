# Data demo: diffs, revisions, SQL schemas and migrations

`harness-demos-data` loads its packages from GHCR and runs the demos below. [`demo-output.txt`](demo-output.txt) is the output of the last run. The packages and versions are in [PACKAGES.md](../PACKAGES.md).

Demo 3e queries an in-memory SQLite database. It checks that `getf` still finds `:id` and the alias `Qty_batch_42` stays a string without creating a keyword.

## Run

```bash
cd harness/data
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-data")' \
  --eval '(harness-demos-data:run-demos)' > demo-output.txt 2>&1
```

## What it shows

- **data** — unified diffs, three-way merge with conflict markers (default and `:diff3`), tree diffs with rename and mode changes, parsing real `git diff` output and applying / inverting it; a revision DAG with tags and as-of, a ref conflict resolved through the `retry` restart, plans and drift on a target, merge projections resolved with `take-ours`, composite restore (now with a caller `:id`); complete schema diffs and a SQLite table rebuild that keeps rows; migrations with offline SQL and a failing step that is both `step-failed` and `sqlite:sqlite-error`, resumed with `retry-step`.
  - **Demo 5, diff-backend-lisp-source** — a real file, process-protocol's `src/protocol.lisp` at 0.3.0 and 0.4.0 (committed under [`data/fixtures/`](fixtures/)): its top-level forms as units (header comments travel with their form), the 0.3.0 → 0.4.0 diff at `:summary` / `:changes` / `:content` (form adds, nested leaf edits such as `defun kill/2`), `unified-patch` with a path, byte-for-byte apply / invert / `:sexp` round trip; a comment edit, a rename (`alive-p` → `live-p`) and a move; a three-way merge of the real 0.4.0 change with edits to other forms (clean, symmetric) and against an edit of the same `defun kill` (one conflict, the two sides rendered with the `:text` engine); `lisp-source-unreadable` falling back through `use-text-diff`.
  - **Demo 6, diff-protocol 0.3.0 engine API** — an `:env` engine written in the demo (states are alists of strings, not text) registered with `register-diff-engine`, with `apply-change` and `render-unified-content` only: `:unified` of its own diffs, `parse-diff :sexp` finding it by name, diff-protocol's `skip-change` restart on a stale state, the default `merge-states` (one clean key, one conflict), and `.env` files in a tree diff rendered as hunks instead of `Binary files … differ`.
- **float16** (demo 9, arrow-protocol 0.8.0) — a float16 column written to Parquet with the FLOAT16 logical type, read back as float16 and read by DuckDB.
- **metadata** (demo 8, arrow-protocol 0.7.0) — a table with a title, the query it came from, and a description and unit per column. Written to Parquet and Arrow IPC with the file's origin, read back from the footers without decoding a column, and read by DuckDB (`parquet_kv_metadata`). A key the library writes itself is refused.
