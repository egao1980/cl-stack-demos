# PDF render demo: pages to images with libpdfium

`harness-demos-pdf-render` is a tour of `render-page`, new in doc-extract-backend-pdf 0.2.0, here on **doc-extract-backend-pdf 0.3.0**. It rasterizes a PDF page into an [image-protocol](https://github.com/egao1980/image-protocol) `stack-image:image` through libpdfium. The PDF backend and its native overlay (pdfium 154.0.8035 from pdfium-binaries, BSD-3-Clause) come from GHCR, along with image-backend-stb for the PNG (0.3.1 in the last run) and crypto-protocol on crypto-backend-ironclad for the checksums. Section 7 prints a PDF from HTML with **browser-protocol 0.4.0** `print-pdf` on headless Chrome and renders it back.

Every number comes from the run. The sizes are checked against values worked out by hand, probe pixels against the fixture's colors, every pixel format against image-protocol's `convert-image`, and the PNG against its decoded pixels. The summary line reports the mismatches (110 checks, 0 mismatched). The code is in [`src/demo.lisp`](src/demo.lisp), and [`demo-output.txt`](demo-output.txt) is the output of the last run (macOS arm64, SBCL 2.6.11, Chrome 158).

![Page 0 of the fixture at 150 dpi](output/page-1-150dpi.png)

[`output/page-1-150dpi.png`](output/page-1-150dpi.png) (12,818 bytes) is page 0 at 150 dpi as written by the last run.

![Page 0 of the A4 PDF printed from HTML, at 72 dpi](output/from-html-72dpi.png)

[`output/from-html.pdf`](output/from-html.pdf) is an A4 PDF printed from HTML by headless Chrome (section 7), and [`output/from-html-72dpi.png`](output/from-html-72dpi.png) its first page rendered back.

## Run

```bash
cd harness/pdf-render
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-pdf-render")' \
  --eval '(harness-demos-pdf-render:run-demos)' > demo-output.txt 2>&1
```

It needs SBCL and `cl-repo`, and no model or network. Section 7 needs Chrome, Chromium or Edge (`find-browser-executable`: `$CHROME_PATH`, the usual install paths, `google-chrome` / `chromium` on `PATH`). Without one it prints `SKIPPED:` and the reason, and sections 1 to 6 run as before. libpdfium and stb come with their packages' native overlays (linux amd64 and arm64, darwin arm64, windows amd64), so nothing has to be installed. With a warm cache the command takes about 5 seconds on an M-series Mac, and `run-demos` itself under half a second. `run-demos` returns `NIL` if a check fails or a section stops on an error, and CI runs it on Linux, macOS and Windows.

## The input

[`fixtures/pages.pdf`](fixtures/pages.pdf) is three pages (1,527 bytes, uncompressed), written byte by byte for this demo by [`fixtures/make-pages-pdf.py`](fixtures/make-pages-pdf.py) with the Python standard library: no third-party content ([`fixtures/PROVENANCE.md`](fixtures/PROVENANCE.md)).

| Page | Box | Content |
|------|-----|---------|
| 0 | 300 × 200 pt | red, green and blue rectangles, a 50 % gray bar, a line of Helvetica |
| 1 | A4, 595.2756 × 841.8898 pt | a black 2 × 2 inch square one inch from the corner, two lines of Helvetica |
| 2 | 300 × 200 pt CropBox in a 400 × 400 MediaBox, `/Rotate 90` | red left half; a blue strip outside the CropBox |

The fixture is written by hand so that every size and colour has an exact expected value. When this demo was first written, the plan was to print it from HTML with browser-protocol's `print-pdf`, but the published browser-protocol could not read Chrome's replies (browser-protocol#1) and `print-pdf` took no paper size (browser-protocol#5). Both are fixed in browser-protocol 0.4.0, and section 7 now prints a real A4 document that way.

## What each section shows

1. **The input.** The fixture's size and SHA-256 (crypto-protocol, Base16 through encoding-protocol), and `extract-metadata` from the same backend: 3 pages, the title.
2. **`render-page` at 72, 150 and 300 dpi.** Every page at each dpi: width × height, pixel count and milliseconds. Each side is points × dpi / 72, to the nearest pixel, halves up: 300 × 200 pt is 625 × 417 at 150 dpi, and A4 is 2480 × 3508 at 300. Probe pixels are checked at every dpi, and every render is checked as opaque. Page 0 has dark text pixels, because pdfium substitutes a font for the non-embedded Helvetica. Page 2 is 200 × 300 on screen, its red half on top, and has no blue pixel because the CropBox hides the strip. A pathname source and an octet source give the same pixels.
3. **Pixel formats.** Page 0 at 150 dpi in `:rgba`, `:rgb`, `:gray` and `:gray-alpha`: bytes per pixel, byte counts and the probe values. Each format is byte for byte `(convert-image rgba format)`. Gray is BT.601 luma (red 76, green 150, blue 29), checked at every probe against the demo's own formula.
4. **Limits.** A4 at 300 dpi with `:max-pixels 4000000` is refused with `stack-image:image-limit-exceeded` (`:pixels`, allowed 4,000,000, actual 8,699,840, format `:pdf`) in 0.2 ms, before any bitmap exists. `render-page` offers no restart there, so the demo sets up its own: `render-smaller` scales the dpi by √(allowed / actual), and the handler invokes it. The retry renders at 203 dpi (1678 × 2374 = 3,983,572 pixels), and the only restart between the handler and the signal is the caller's. `:limits` takes an `image-limits`: `:max-width 2000` refuses 2480 px, and `:max-bytes` 16 MiB refuses a `:gray` render. The check counts the 4-byte BGRA bitmap behind it (34,799,360 bytes), not the 8,699,840-byte gray result.
5. **Errors and restarts.** Index 3 of 3 pages gives `pdf-page-not-found` (index 3, page-count 3, a `doc-extract-error`). Index -1 fails `check-type`, and `store-value 0` renders page 0. For `pdfium-not-loaded`, the demo hides the loaded library the way the backend's missing-library tests do, by binding its internal `*pdfium-loaded*` and `*pdfium-search-enabled*` to `NIL`. It then shows the condition (a `doc-extract-unsupported`) and its restarts `USE-VALUE` and `DX:RETRY` (exported by doc-extract-protocol now). A handler on `doc-extract-unsupported` returns the caller's own image with `use-value`, and a handler that calls `load-pdfium` and then does `(invoke-restart 'dx:retry)` gets the real page.
6. **PNG.** Page 0 at 150 dpi as `:rgb`, through `encode-image :png` on image-backend-stb, written to `output/page-1-150dpi.png`, with its size and SHA-256. Decoding the file gives the same pixels.
7. **A PDF printed from HTML.** A two-page HTML document (a blue `#1f4e8c` band 1 in tall, an orange `#e07a1f` 2 in box at 1 in, 3 in, a page break) goes through `print-pdf :page-size :a4 :margins 0.5 :print-background t` on a headless Chrome the run starts itself, and is saved as [`output/from-html.pdf`](output/from-html.pdf) (19,085 bytes). `extract-metadata` reads 2 pages (producer `Skia/PDF m158`). At 72 dpi each page is 596 × 842 pt, A4 (210 × 297 mm; 8.27 in is 595.4 pt, so the check allows 1 pt). Probe pixels on page 0 are exact: the band 31 78 140, the box 224 122 31, white in the 0.5 in margin and under the box. The same print without `:print-background` has a white band, Chrome's default. Page 0 at 72 dpi is written as [`output/from-html-72dpi.png`](output/from-html-72dpi.png). With no browser the section prints `SKIPPED:` and the reason.

## Issues found

- **egao1980/doc-extract-protocol#9** (fixed). `retry` was not exported, so `(invoke-restart 'retry)` from another package found no restart. doc-extract-protocol now exports `retry`, and the demo invokes `'dx:retry`.
- **egao1980/doc-extract-backend-pdf#16** (fixed). The `pdfium-not-loaded` report repeated its message; 0.3.0 prints `libpdfium is not loaded (PDF)`.
- **egao1980/doc-extract-backend-pdf#22** (open). `extract-document`'s `page-info` has no width or height, so section 7 reads the paper size from a 72 dpi render.

No step was dropped or worked around.
