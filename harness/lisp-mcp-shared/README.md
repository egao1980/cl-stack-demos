# lisp-mcp: one server for every session

`harness-demos-lisp-mcp-shared` uses **lisp-mcp 0.23.0** ([egao1980/lisp-mcp#118](https://github.com/egao1980/lisp-mcp/issues/118), [#127](https://github.com/egao1980/lisp-mcp/issues/127)) from GHCR: one long-lived HTTP server on loopback serves every client session. Before, each client session started its own pair of stdio servers (`--tools code`, `--tools image`), and a dropped client left their images behind. The server runs in this image (`lisp-mcp:serve-http`, what `lisp-mcp --transport http` runs). The clients are mcp-protocol's streamable HTTP client over http-backend-async × libuv. The images are shell sessions (repl-backend-shell), which cost no memory. The demo is about the server's bookkeeping; a Slynk image works the same way. Code: [`src/demo.lisp`](src/demo.lisp). Last run: [`demo-output.txt`](demo-output.txt).

## Run

```bash
cd harness/lisp-mcp-shared
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-lisp-mcp-shared")' \
  --eval '(harness-demos-lisp-mcp-shared:run-demos)' > demo-output.txt 2>&1
```

You need SBCL, `cl-repo` and bash. There is no model, network or git. `run-demos` returns `T` when every check passes.

## What each section shows

1. **Endpoints.** `GET /health` returns `lisp-mcp VERSION`. `/code` has the source and edit tools, `/image` has the image tools, and `/mcp` has both. Claude Code mounts `/code` and `/image` under the old names `lisp-code` and `lisp-image`.
2. **Sessions own their images.** Sessions A and B each spawn an image named `img`. These are two images. `repl-list` lists your own images first, then other sessions' images with their session label and state.
3. **A reconnect.** A ends its session (DELETE), as a client does when it goes away. Its image is kept and listed as `ended`. The new session A' cannot reach `img` by name. B also has an `img`, so `adopt=img` asks which one. A' then calls `adopt=s2/img`, with the label from `repl-list`. That moves the image to A', and its shell variable is still set. B's image is untouched. (`--orphan-timeout S` stops ended sessions' images instead.)
4. **The guard.** These requests are refused:
   - no bearer token, or a wrong one: 401;
   - a foreign `Host` (DNS rebinding): 403;
   - a foreign `Origin` (a web page): 403;
   - a `Lisp-Mcp-Root` outside the server root: 403.
5. **The session root.** A session sends `Lisp-Mcp-Root: <root>/proj-a`. It reads files there. An edit of `../proj-b/b.lisp` is refused, and the file stays unchanged.
6. **Several roots (0.23.0).** A second server has two roots, `home/` and `work/` (what `lisp-mcp --root A --root B` does; the Windows launcher passes `$HOME` and the project's drive). A session with no `Lisp-Mcp-Root` resolves paths in the first root. A session rooted at `work/proj` reads its file. The roots' common parent is refused (403).
