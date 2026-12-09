# Office files demo: one document to XLSX and DOCX

`harness-demos-office-files` is a tour of **doc-extract-render-ooxml 0.3.0** from GHCR: the openpyxl / python-docx job behind the [Python to Common Lisp](https://egao1980.github.io/python-to-cl/) office files page. One `extracted-document`, built in code (a title, two heading levels, bold and italic runs, a bulleted list with a nested numbered list, a table with typed cells), is rendered to both formats.

Every result with a known answer is checked (26 checks). [`output/`](output/) holds the two files; [`demo-output.txt`](demo-output.txt) is the last run, on macOS arm64 with SBCL 2.6.11.

## Run

```bash
cd harness/office-files
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-office-files")' \
  --eval '(harness-demos-office-files:run-demos)' > demo-output.txt 2>&1
```

Section 2 runs [`python/read_office.py`](python/read_office.py) with `uv run --with openpyxl --with python-docx`; without `uv` its checks count as mismatches.

## What each section shows

1. **Render.** `report.xlsx` (3,453 bytes) and `report.docx` (4,358 bytes), each rendered twice with the same SHA-256: the zip entries carry a fixed date.
2. **openpyxl and python-docx.** One sheet named after the section; `120` an int, `62.5%` a float with `0.0%`, dates as `datetime` with `yyyy-mm-dd` / `yyyy-mm-dd h:mm:ss`, booleans, `"007"` kept a string, bold header cells, column widths from the longest text (A 30, D 21, E 9). In the DOCX: `Title`, `Heading 1` / `Heading 2`, `List Bullet` and `List Number 2` for the nested numbered list, the bold and italic runs, a `Table Grid` table.
3. **`parse-document`.** The XLSX back as a `Sales` section with typed cell attrs; the DOCX back as nested sections, lists and the table.

LibreOffice is not installed here, so the headless `soffice` check is skipped (the library's own tests run it when present).

## Issues found

None new. Booleans and General numbers read back from XLSX as text with no type attrs: [doc-extract-protocol#14](https://github.com/egao1980/doc-extract-protocol/issues/14) (open).
