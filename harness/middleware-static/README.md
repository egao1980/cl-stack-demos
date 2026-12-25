# Static files demo: a web build served beside another handler

`harness-demos-middleware-static` shows **middleware-static 0.2.0** from GHCR ([middleware-protocol#6](https://github.com/egao1980/middleware-protocol/issues/6)): `static-files-app`, a Clack app that serves a [cl-stack-pathlib](https://github.com/egao1980/cl-stack-pathlib) directory, and the `static-files-handler` mixin behind it.

The demo writes a small web build (an entry page, JavaScript, a `.wasm` module, a source map, a service worker, fonts, an SVG, a 200000-octet binary, a hidden `.env`) into a temporary directory, with a secret file beside the root, and serves it on a loopback Hunchentoot server through `http-server-protocol:serve`. One Clack lambda sends `/ws` to another handler and every other path to the static app, the way ui-wire's `make-wire-listener … :app` mounts an app beside the wire. Each request is a raw request line on an io-socket connection, so hostile targets reach the server as written.

```lisp
(static-files-app root :cache-control #'cache-control)   ; "no-cache" for the entry page and the
                                                         ; service worker, immutable for the rest
```

[`demo-output.txt`](demo-output.txt) is the last run, from the version line on. The cl-repo sync and compile output before it is cut.

## Run

```bash
cd harness/middleware-static
cl-repo sync
cl-repo run -- ros +Q run -- --non-interactive --eval '(require :asdf)' \
  --eval '(asdf:load-system :harness-demos-middleware-static)' \
  --eval '(uiop:quit (if (harness-demos-middleware-static:run-demos) 0 1))' > demo-output.txt 2>&1
```

On Windows the client is `cl-repo.cmd`. Network: 127.0.0.1 only, on a port the system picks. `run-demos` returns true when every check passes.

## What each section shows

1. **Media types and cache headers.** Nine files of the build: status, `Content-Type` (from mime-protocol: `application/wasm`, `font/otf`, `font/woff2`, JSON for the source map, `; charset=utf-8` on text), the per-file `Cache-Control`, `X-Content-Type-Options: nosniff`.
2. **ETag, 304, HEAD.** The strong ETag is the SHA-256 of the content; the same request with `If-None-Match` gets 304 with no body and the same ETag; another tag gets 200; HEAD of the large file carries its `Content-Length` and no body.
3. **Byte ranges.** The large file whole (streamed in 64 KiB chunks) and compared octet for octet; `bytes=100000-100009` → 206 with `Content-Range`; a suffix range; a range past the end → 416 with `bytes */200000`.
4. **Directories, methods, the other handler.** `/assets` → 308 to `/assets/`, which serves its `index.html`; a directory without an index file is 404, never a listing; POST → 405 with `Allow: GET, HEAD`; `/ws` is answered by the other handler.
5. **Hostile request targets.** `..` plain, escaped and nested, an escaped slash and backslash, an empty segment, a drive, a stream suffix, a trailing dot and space, a NUL, a bad escape, overlong UTF-8, a hidden file and a hidden directory: each 404, neither the secret beside the root nor the hidden content in any answer. The reason of each refusal (`:traversal`, `:malformed`, `:policy`) is what the server's `handler-bind` saw as `static-request-refused`. A target escaped twice is decoded once: it names a file that does not exist, with no refusal. On Windows three more rows, refused as an alias (`:alias`): an existing file under another case, a device name, a wildcard.
6. **The decision is a policy.** `static-files-decision` for a plain name and for `/.env`; `explain-static-files` prints policy-protocol's explanation of the refusal; with `:static-hidden t` the same name is allowed.
7. **The failure path.** `:etag :md5` signals `static-option-error` (a `type-error` that names the option). A `handler-bind` that calls `store-value` with `:stat` gets a working app, whose ETag is the weak stat form.
