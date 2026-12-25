# lisp-mcp ui-capture: the capture as an MCP image

`harness-demos-lisp-mcp-ui-capture` drives **lisp-mcp 0.32.0** ([egao1980/lisp-mcp#151](https://github.com/egao1980/lisp-mcp/issues/151)) over stdio, the way an MCP client does. `ui-capture` on a run whose backend captures an `image-protocol` image now returns two content blocks: a text line, then an MCP image block (`image/png`, base64). A client with image support sees the picture; one without still has the text.

Everything is in [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is the last run (macOS, SBCL 2.6.11, the published lisp-mcp 0.32.0). [`capture.png`](capture.png) is the PNG the client got.

## Run

```bash
cd harness/lisp-mcp-ui-capture
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require :asdf)' \
  --eval '(asdf:load-system :harness-demos-lisp-mcp-ui-capture)' \
  --eval '(harness-demos-lisp-mcp-ui-capture:run-demos)' > demo-output.txt 2>&1
```

SBCL, `cl-repo` and Roswell (`repl-spawn`'s default). About 15 s once installed, no display. `run-demos` returns `T` when every check passes.

## Setup

The demo spawns an image, loads `ui-protocol/headless`, `ui-protocol/gallery` and `image-backend-lisp` there, and starts two headless counter runs: `photo` on `gradient-cam` (a headless backend with `:capture` whose capture is a 32x8 RGBA gradient) and `plain` on the stock headless backend.

## What each section shows

1. **The image block.** `ui-capture {run: photo}` gives `Captured ["main"]: 32x8 PNG, 733 bytes` and an `image/png` block. The client decodes the base64 with `encoding-protocol` and the PNG with `image-protocol`, checks the size and five pixels against the gradient, and writes `capture.png`.
2. **A run that cannot capture.** `ui-capture {run: plain}` is a tool error (`unsupported`). The client signals it as `TOOL-ERROR`; its handler takes the `USE-RUN` restart, which captures the same path in `photo`.
3. **No PNG encoder.** The image drops its image backends. The capture still answers, in text only: `32x8 image, no PNG: No backend can encode png`. Not a tool error.

## Not shown

- A real window. `ui-backend-webview` 0.1.0 has `:capture` through `ui-backend-webview/window`, but needs a display; the gradient backend keeps the demo headless.
