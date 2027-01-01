# Harness demos

Each folder here is a small [`cl-repo`](https://github.com/egao1980/cl-repository) project. It loads the published cl-stack packages from GHCR, runs a set of demos, and saves what they print in `demo-output.txt` (home and temp paths are replaced with `~` and `<tmp>`).

The demos show that each feature works on the packages people actually install. They also find bugs: anything a demo trips over is filed on the repo that owns it and left visible in the output, so nobody works around it in the demo. Most of them grew out of the coding-agent harness work (plan: cl-workspace `docs/HARNESS-PLAN.md`).

There are about a hundred projects, one per feature area, and a few screen recordings.

## Run one project

You need SBCL through Roswell and the `cl-repo` client. The [cl-stack QUICKSTART](https://github.com/egao1980/cl-stack/blob/main/docs/QUICKSTART.md) sets both up. From the project's folder:

```bash
cd harness/data
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-data")' \
  --eval '(harness-demos-data:run-demos)' > demo-output.txt 2>&1
```

Swap `data` for the folder you want. Packages come from GHCR through `cl-repo`, and `--no-userinit` keeps your own `~/.sbclrc` out of the run.

Some projects need more. Without it, they skip that step and print why.

- **`uv`** for the Python side of `zip-interop`, `office-files` and `python-data-report` (which downloads about 50 MB once).
- **A local model server** for the live-model steps in `agent`, `code`, `image`, `isolation` and `supervisor`. Without one they use scripted mocks or skip. See [LIVE-MODELS.md](LIVE-MODELS.md).
- **Chrome** for `browser`, `canvas-csp`, the browser page in `repl` and the PDF in `python-data-report`.
- **MinIO** in Docker for `s3-minio`: run its `scripts/run.sh`, which starts MinIO and cleans up after.
- **valkey-server or redis-server** for `redis`.
- **`jj`** for `fs` and for `code` Demo j.
- **`git`** 2.43 or later for `fs`, and 2.56 or later for `code`.
- **Setup scripts:** `cl-repo` needs its `scripts/setup.sh` first, and `unkernel` needs Node 24 or later plus a one-time `setup.sh` from its backend package.
- **`zed-sample`** runs with `./rehearse.sh` instead of the command above. `micro`, `terminal-sample` and `mcp-terminal` are recordings with their own scripts.

Each project's README says what it needs.

A project that names an HTTP client backend (`http-backend-async`, `http-backend-dexador`) also names `process-backend-uiop`, unless one of its other dependencies brings a process backend: http-protocol needs one to read the proxy settings on Windows. `cl-repo test` in the repository root checks this ([`tests/process-backend.lisp`](../tests/process-backend.lisp)).

## Model settings

These pick the model for the live steps. Details are in [LIVE-MODELS.md](LIVE-MODELS.md).

| Variable | What it does |
|----------|--------------|
| `HARNESS_DEMOS_MODEL` | The exact model id to use. Unset, each project picks one from the server's list. |
| [`ui-tui/`](ui-tui/) | The UI gallery in a terminal (ui-backend-tui on tui-protocol): text captures of every program against a headless twin, keys turned into node events, an agent driving it by key path, a loop on the in-memory terminal; a file desk with a tree, a list, a combobox, a popover and a context menu worked from the keyboard (video); an agent that edits a text field beside the person (video); a layout by constraints that changes with the width (video); two terminals side by side on one run, over a WebSocket (video); a person answers what an agent asks to do (video); captured runs on real consoles of Windows and Linux; an unsupported node and a rejected key rule with their restarts. | [README](ui-tui/README.md) |
| `HARNESS_DEMOS_BASE_URL` | Any OpenAI-compatible `/v1` server. Default: LM Studio on `http://127.0.0.1:1234/v1`. |
| `HARNESS_DEMOS_API_KEY` | The key for that server. Unset, `LM_API_TOKEN` is used. It is never printed. |
| `HARNESS_DEMOS_MODE` | The sampling preset: `thinking` (default) or `instruct`. |

## Projects

### Coding agent

| Project | What it shows | README |
|---------|---------------|--------|
| [`code/`](code/) | The `cl-stack-code` agent end to end: headless runs, interactive mode, plan mode, checkpoints, the Lisp image, the SDK. | [README](code/README.md) |
| [`agent/`](agent/) | Agent building blocks: saved approvals, the file and shell tools, terminal widgets and prompt caching. | [README](agent/README.md) |
| [`agent-runs/`](agent-runs/) | What an agent run reports: its log lines, every kind of event, an observer for one kind. | [README](agent-runs/README.md) |
| [`agent-guardrails/`](agent-guardrails/) | A tool with typed parameters, a refused call explained, and content checks that redact or refuse a leaked key. | [README](agent-guardrails/README.md) |
| [`agent-root/`](agent-root/) | File tools that stay beneath their root: a symlink swapped in after the path check is refused; a write's `:check` sees the resolved path; an in-root link retargeted after the permission check fails with `path-changed-error`. `sh -c 'rm x'` under a deny on `rm` asks, and the question names the ban. | [README](agent-root/README.md) |
| [`plan/`](plan/) | Plan mode headless, against a scripted model server. | [README](plan/README.md) |
| [`image/`](image/) | lisp-mcp's tools inside an agent: spawned Lisp images, observe mode, background debuggers and a seeded bug fixed. | [README](image/README.md) |
| [`code-index/`](code-index/) | The lisp-mcp code index over a generated tree of forty repositories, and the index kept on disk across restarts (`--index-cache`). | [README](code-index/README.md) |
| [`lisp-mcp-miser-host/`](lisp-mcp-miser-host/) | lisp-mcp hosted by Miser next to one hosted by SBCL: both endpoints, the same bytes from both, 20 sessions at once. | [README](lisp-mcp-miser-host/README.md) |
| [`lisp-mcp-readtables/`](lisp-mcp-readtables/) | lisp-mcp on a file in other readtables' syntax (`in-readtable`, `#w`, `#?"…"`, `[a, b]`): outlined, checked and edited, its regions kept byte for byte; compiled in an image with the file's readtable. | [README](lisp-mcp-readtables/README.md) |
| [`lisp-mcp-read-roots/`](lisp-mcp-read-roots/) | lisp-mcp read-only roots (`--read-root`): a published system's installed source outlined, read and checked by absolute path; `edit` refused, the file unchanged; not scanned by `source-find-*`. | [README](lisp-mcp-read-roots/README.md) |
| [`lisp-mcp-interface/`](lisp-mcp-interface/) | lisp-mcp's exported in-process interface: the tool catalog, tools run on a host's own state with no MCP hop, the argument readers with `bad-argument` and a restart, and `close-state` killing a spawned image. | [README](lisp-mcp-interface/README.md) |
| [`supervisor/`](supervisor/) | The process supervisor: units, restarts with backoff, logs, search, and an agent fixing a failure from logs. | [README](supervisor/README.md) |
| [`isolation/`](isolation/) | Copy-on-write clones and sandboxed commands, shell tools and plan mode, with a live model meeting the sandbox. | [README](isolation/README.md) |
| [`confined-terminal/`](confined-terminal/) | A sandboxed shell command may use its own terminal and no other; a pty that has a name before its child starts. | [README](confined-terminal/README.md) |
| [`unkernel/`](unkernel/) | Commands confined in Linux compiled to wasm under Node. | [README](unkernel/README.md) |
| [`eval/`](eval/) | Terminal-Bench style tasks run with three agents and scored. | [README](eval/README.md) |
| [`micro/`](micro/) | cl-stack-micro: a model whose replies are Lisp run in a live image fixes a batch in place. WAT mode (0.10.0): replies in annotated WebAssembly text, a divide-by-zero trap fixed by redefinition and `(restart-frame 0)`, the session saved as `session.wasm`, resumed, and run by Node. 0.11.0: `--wat --replay` of `session.wat` after a `kill -9`, GC results printed as `struct.new`. [Shared UI](micro/recording/ui.mp4) (0.13.0) on TUI, WebView and IUP with a scripted model. | [README](micro/README.md) |
| [`micro/live/`](micro/live/) | Micro and its evaluation image both run on Miser. Fix the Zed sample’s duration bug with OpenAI in a browser and verify it from the terminal in the same session. | [Film](micro/live/live.mp4) · [Run](micro/live/README.md) |
| [`acp/`](acp/) | A Lisp agent driving the Zed editor over ACP. | [README](acp/README.md) |
| [`sample/`](sample/) | cl-stack-code, from the workspace launcher, fixing a bug in a fresh clone of cl-stack-sample. | [README](sample/README.md) |
| [`zed-sample/`](zed-sample/) | The Zed demo rehearsed headless: cl-stack-code over ACP fixes a bug in cl-stack-sample. | [README](zed-sample/README.md) |
| [`terminal-sample/`](terminal-sample/) | Screen recording: cl-stack-code in iTerm2 fixes a seeded bug in cl-stack-sample. | [README](terminal-sample/README.md) |
| [`mcp-terminal/`](mcp-terminal/) | Screen recording: cl-stack-code finds the breaking commit through a git MCP server. | [README](mcp-terminal/README.md) |
| [`code-resilience/`](code-resilience/) | cl-stack-code headless when the model server is slow or fails: retries and typed errors. | [README](code-resilience/README.md) |
| [`code-mcp-requests/`](code-mcp-requests/) | An MCP server asking cl-stack-code for sampling and input, and tools loaded on demand. | [README](code-mcp-requests/README.md) |

### LLMs and MCP

| Project | What it shows | README |
|---------|---------------|--------|
| [`llm-timeouts/`](llm-timeouts/) | Request, stream-idle and connect timeouts on the OpenAI and Anthropic backends. | [README](llm-timeouts/README.md) |
| [`llm-live-stream/`](llm-live-stream/) | An LLM answer streamed as it arrives instead of after the whole body. | [README](llm-live-stream/README.md) |
| [`llama-grammar/`](llama-grammar/) | Grammar-constrained generation with llama.cpp that does not abort. | [README](llama-grammar/README.md) |
| [`decisions/`](decisions/) | Typed questions to a small local decision model, its coherence and a fitted calibration map; image and box requests for Jev and OpenAI; a chat model used as a decision model. | [README](decisions/README.md) |
| [`mcp-host/`](mcp-host/) | An MCP host answering sampling and elicitation requests from a server. | [README](mcp-host/README.md) |
| [`mcp-client-info/`](mcp-client-info/) | A tool that knows its client's name and capabilities and asks it, in 2025-11-25 and 2026-07-28 sessions; log messages at the level asked for; one trace through client and server; a question nobody answers, with a restart. | [README](mcp-client-info/README.md) |
| [`mcp-http-auth/`](mcp-http-auth/) | MCP over HTTP with one bearer token per machine: principals in tool handlers, 401 before the body, sessions bound to their principal. | [README](mcp-http-auth/README.md) |
| [`mcp-http-stream/`](mcp-http-stream/) | MCP over HTTP: a server request answered inside its POST stream, the GET stream, a legacy HTTP+SSE server, the unsupported-transport condition with a restart; `mcp-serve` sending progress while a tool runs, `:principal-test`, sessions that end with their client, `x-mcp-header` parameters, a client that hangs up. | [README](mcp-http-stream/README.md) |
| [`mcp-stdio-concurrent/`](mcp-stdio-concurrent/) | Several MCP requests in flight at once over stdio; a cancelled tool call stops, even in a blocked read. | [README](mcp-stdio-concurrent/README.md) |
| [`lisp-mcp-inspect/`](lisp-mcp-inspect/) | lisp-mcp inspector handles over stdio. | [README](lisp-mcp-inspect/README.md) |
| [`lisp-mcp-shared/`](lisp-mcp-shared/) | One lisp-mcp HTTP server for every session: images per session, a reconnect that adopts its image, the Host / Origin / token guard, several server roots. | [README](lisp-mcp-shared/README.md) |
| [`repl/`](repl/) | One REPL API over Lisp, Python, JavaScript, shells and PowerShell. | [README](repl/README.md) |
| [`cdp-attach/`](cdp-attach/) | Attach to a running Node or browser by its port. | [README](cdp-attach/README.md) |
| [`repl-concurrency/`](repl-concurrency/) | REPL calls from several threads on one connection. | [README](repl-concurrency/README.md) |
| [`repl-readtables/`](repl-readtables/) | Compile a function in a live image with its file's own readtable, on Slynk and Swank. | [README](repl-readtables/README.md) |
| [`rpc-stdio-serve/`](rpc-stdio-serve/) | Serve concurrent requests and distinguish peer errors, timeouts and disconnects. | [README](rpc-stdio-serve/README.md) |

### Web and network

| Project | What it shows | README |
|---------|---------------|--------|
| [`http-codecs/`](http-codecs/) | Register an HTTP body codec, read an alias and override the decoder temporarily. | [README](http-codecs/README.md) |
| [`http-facade/`](http-facade/) | The cl-stack-http facade, promises and optional HTTP systems. | [README](http-facade/README.md) |
| [`http-client-policy/`](http-client-policy/) | http-protocol 0.11.0: URL userinfo as Basic auth, CR LF refused, Cache-Control freshness, cancel tokens, h2c, closing clients. | [README](http-client-policy/README.md) |
| [`http-wire/`](http-wire/) | http-protocol 0.12.0 server wire codec: pipelined requests, chunked and length bodies, refused heads with their status, a chunked response with a trailer. | [README](http-wire/README.md) |
| [`http-telemetry/`](http-telemetry/) | http-protocol 0.15.0: a span tree and log lines for a retried request, a failed one with a restart, request cookies, an origin that answers conditional and range requests with the exported parsers. | [README](http-telemetry/README.md) |
| [`http2-headers/`](http2-headers/) | Read repeated HTTP/2 fields in order and look up the last value. | [README](http2-headers/README.md) |
| [`shared-loop/`](shared-loop/) | Many HTTP requests sharing one I/O loop. | [README](shared-loop/README.md) |
| [`http-cancel-h2c/`](http-cancel-h2c/) | http-backend-async 0.9.0: cancel tokens and deadlines, HTTP/2 without TLS on one connection, a restarted server, `drop-loop-connections`. | [README](http-cancel-h2c/README.md) |
| [`dexador-http/`](dexador-http/) | The Dexador HTTP backend: proxies, timeouts, request bodies and redirects. | [README](dexador-http/README.md) |
| [`response-limits/`](response-limits/) | Response size limits on both HTTP client backends: endless heads, lying lengths, gzip bombs. | [README](response-limits/README.md) |
| [`stale-replay/`](stale-replay/) | http-backend-async 0.8.0: a stale pooled connection; GET replayed by default, POST only on opt-in. | [README](stale-replay/README.md) |
| [`http-server-errors/`](http-server-errors/) | How each HTTP server backend reports response errors, a request body that stops, and the host the app gets. | [README](http-server-errors/README.md) |
| [`http-server-async/`](http-server-async/) | The first-party HTTP/1.1 server backend: keep-alive, pipelining, streaming, error rules, worker cap, TLS, soft stop, a bind failure with a restart. | [README](http-server-async/README.md) |
| [`http-server-cleartext/`](http-server-cleartext/) | HTTP/2 and HTTP/1.1 on one cleartext port, request spans and log lines, the read timeout, a resumed mutual-TLS session, HTTP/2 flow control and the stream limit. | [README](http-server-cleartext/README.md) |
| [`http-server-media-type/`](http-server-media-type/) | http-server-protocol 0.10.0: request Content-Type check, 415 condition and restart, over real HTTP. | [README](http-server-media-type/README.md) |
| [`routes/`](routes/) | Named routes on an HTTP server, over real HTTP. | [README](routes/README.md) |
| [`openapi-binding/`](openapi-binding/) | Requests checked and bound against an OpenAPI description. | [README](openapi-binding/README.md) |
| [`openapi-import/`](openapi-import/) | A client and a server generated from one OpenAPI document, over real HTTP; errors with restarts; a backend of one's own; the whole Matrix client-server API. | [README](openapi-import/README.md) |
| [`middleware/`](middleware/) | The CORS middleware, checked against the Fetch Standard; the Host / Origin guard, also in AG-UI (`make-ag-ui-app`, ag-ui-backend-sse `serve-ag-ui`). | [README](middleware/README.md) |
| [`a2a-callers/`](a2a-callers/) | A2A tasks per caller: a bearer token mapped to a name by `:authenticate`, `serve-a2a` and the JSON-RPC binding over loopback HTTP, and the gRPC binding (token as call metadata); alice, bob and an anonymous caller each see only their own tasks. | [README](a2a-callers/README.md) |
| [`a2a-retry/`](a2a-retry/) | A2A restarts: `retry` around a transport backend but not the in-memory agent, `with-auto-retry` bounded by a retry policy (attempts, delay, which errors), and a handler's error kept on the failed task in blocking, streaming and background mode. | [README](a2a-retry/README.md) |
| [`a2a-wire/`](a2a-wire/) | A2A wire types (0.8.0): text, file and data parts as three classes on an unchanged wire, data parts holding `false` / `null`, pre-1.0 field names, a caller's `encode-part` method, and a part with two kinds rejected as -32602 with `use-value` to recover. | [README](a2a-wire/README.md) |
| [`middleware-static/`](middleware-static/) | Static files from a directory as a Clack app beside another handler: media types, ETag and 304, ranges, the directory redirect, hostile request targets refused, the policy's explanation, an option error with `store-value`. | [README](middleware-static/README.md) |
| [`middleware-ops/`](middleware-ops/) | Metrics, health checks and rate limits as middleware. | [README](middleware-ops/README.md) |
| [`canvas/`](canvas/) | Live htmx views served straight from the running image; the default theme as data: tokens, states answered by Datalog, the generated token CSS, a derived theme, the JSON form; stacked bars, box plots, heat maps and chart grids, with a video; charts as SVG files that need no page. | [README](canvas/README.md) |
| [`htmx-context/`](htmx-context/) | Two htmx apps over one handler table, each with its own `:context`, read by every handler kind including SSE streams. | [README](htmx-context/README.md) |
| [`canvas-csp/`](canvas-csp/) | Canvas pages and the security policy for styles, checked in headless Chrome. | [README](canvas-csp/README.md) |
| [`canvas-wasm/`](canvas-wasm/) | Move a slider to redraw a chart in the browser, then replace its Wasm transform from a running Lisp REPL. | [README](canvas-wasm/README.md) |
| [`wasm-worker/`](wasm-worker/) | Common Lisp in a web worker: a Miser image in WebAssembly answers a page with no server behind it, as a small PWA that starts offline ([video](wasm-worker/hello.mp4)). Ten stack libraries, a `ui-protocol` run and both ends of `ui-wire` load on the wasm VM. Sizes, start-up times and memory measured in headless Edge. | [README](wasm-worker/README.md) |
| [`web-worker-app/`](web-worker-app/) | cl-stack-web-worker 0.5.0, js-bridge-protocol 0.2.0 and js-bridge-backend-miser 0.2.0: a small application on the web-worker facade, in a browser ([video](web-worker-app/web-worker-app.mp4)) and on any Lisp with the loopback bridge as the page. A call from the page, a call to JavaScript, a timer as a later message, operations that wait and the order of their answers, configuration from the page, a log record in the console, failures as conditions with restarts, the rules for what may load. Measured in headless Chrome. | [README](web-worker-app/README.md) |
| [`http-fetch/`](http-fetch/) | http-backend-fetch 0.3.0 and cl-stack-web-worker 0.4.2: HTTP requests of a Lisp image in a web worker, in a browser ([video](http-fetch/http-fetch.mp4)) and on any Lisp with the loopback bridge as the browser. A JSON document with a blocking request, a binary download, a streamed response and its cancellation, a CORS refusal and a header the browser keeps, each as its condition. Measured in headless Edge. | [README](http-fetch/README.md) |
| [`web-worker-storage/`](web-worker-storage/) | web-worker-storage 0.1.1 and cl-stack-web-worker 0.4.2: a notes application whose Lisp image runs in a web worker and keeps the notes in a file that is still there after a reload ([video](web-worker-storage/notes.mp4)), in the browser's origin private file system or IndexedDB. A second tab and a full quota as conditions with restarts. Flush and start times measured in headless Edge. | [README](web-worker-storage/README.md) |
| [`web-worker-pwa/`](web-worker-pwa/) | cl-stack-web-worker 0.4.2, http-backend-fetch 0.3.0, web-worker-storage 0.1.1 and ui-wire 0.16.0 in one installable application: a departures board whose program and interface are a Lisp image in a web worker ([video](web-worker-pwa/departures.mp4)). It fetches a document, keeps it in a file, shows it after a reload before any request, and starts with the server stopped, where a refresh fails as its condition. A manifest and a service worker, an update, times measured in headless Edge. | [README](web-worker-pwa/README.md) |
| [`web-worker-canvas/`](web-worker-canvas/) | canvas-backend-html 0.2.0 with canvas-protocol 0.22.0 and cl-stack-web-worker 0.4.2: a chart that a Lisp image in a web worker builds and draws on a canvas of the page ([video](web-worker-canvas/chart.mp4)), laid out again when the canvas is resized, at the device's pixel ratio, in the system's colour scheme, animated on the browser's frames. In a headless browser: canvas-protocol's 41 draw conformance cases read back as pixels, text widths equal to the browser's, images and read-backs as octets, frame time and where it goes, first picture and download. | [README](web-worker-canvas/README.md) |
| [`web-worker-drawn-ui/`](web-worker-drawn-ui/) | ui-backend-rendered-html 0.1.0 with ui-protocol 0.29.1 and cl-stack-web-worker 0.5.0: the programs of ui-protocol's gallery, unchanged, with their widgets laid out and drawn by a Lisp image in a web worker on a canvas of the page ([video](web-worker-drawn-ui/drawn-ui.mp4)). Mouse, keys, typing, an input method, copy and paste, Tab in and out, resize, the dark scheme, checked and measured in headless Chrome. Not accessible yet. | [README](web-worker-drawn-ui/README.md) |
| [`wasm-pages/`](wasm-pages/) | Two static pages with a Miser image in WebAssembly in a web worker, each an installable PWA that starts offline: a one-line REPL ([video](wasm-pages/repl.mp4)), and a `ui-protocol` to-do list whose run end (`ui-wire` on a post channel, no thread) is in the worker and whose page is a view end in JavaScript ([video](wasm-pages/todo.mp4)). Sizes, start-up times and per-event cost measured in headless Edge. | [README](wasm-pages/README.md) |
| [`css/`](css/) | A classless page styled by a stylesheet built in Lisp, with themes, scoping and unused-rule checks. | [README](css/README.md) |
| [`browser/`](browser/) | Playwright-style jobs on a real headless Chrome. | [README](browser/README.md) |
| [`io-socket-server/`](io-socket-server/) | Socket listeners, TLS accept and read deadlines, UDP, peer address of a stream. | [README](io-socket-server/README.md) |
| [`io-socket-lisps/`](io-socket-lisps/) | Sockets on SBCL, CCL, ECL and ABCL, with a cross-Lisp matrix. | [README](io-socket-lisps/README.md) |
| [`io-socket-tls-lisps/`](io-socket-tls-lisps/) | The same TLS server and client on SBCL, CCL and Miser, whose sockets have no descriptor; `tls-connect` / `wrap-tls-client` and their handshake failures (io-socket 0.15.0). | [README](io-socket-tls-lisps/README.md) |
| [`unix-sockets/`](unix-sockets/) | Unix-domain sockets and TLS stream details. | [README](unix-sockets/README.md) |
| [`dns/`](dns/) | DNS lookups against a small local zone; record types in one form and the privacy policy (dns-protocol 0.5.0); the answer cache (0.7.0); SVCB and HTTPS records (0.8.0); serve-stale, RFC 8767 (0.10.0); designated resolvers, RFC 9462 (0.11.0), over DoT with dns-backend-dot 0.4.0; a backend lowers the cache lifetime (0.12.0); records from text or RDATA, checked against dnspython (0.13.0); the `:string-rest` field kind, URI text that reads back (0.14.0). | [README](dns/README.md) |
| [`dns-system/`](dns-system/) | The OS resolver (dns-backend-system 0.2.0): getaddrinfo for A/AAAA, `res_nquery` for other types, NXDOMAIN with `use-value`, a timeout with `retry` through the seam; every record type, also on ABCL (0.2.0). | [README](dns-system/README.md) |
| [`private-dns/`](private-dns/) | DNS over HTTPS and DNS over TLS on loopback; designated resolvers over DoH, RFC 9462 (dns-backend-doh 0.3.0); the answer cache on each backend and the exchange restarts (dns-protocol 0.9.0). | [README](private-dns/README.md) |
| [`mime-message-limit/`](mime-message-limit/) | Stop reading a mail that is too large. | [README](mime-message-limit/README.md) |
| [`mime-multipart/`](mime-multipart/) | Nested MIME messages and browser form uploads. | [README](mime-multipart/README.md) |
| [`s3-minio/`](s3-minio/) | S3 object storage against a live MinIO server. | [README](s3-minio/README.md) |
| [`s3-credentials/`](s3-credentials/) | SHA-1, TOTP and the AWS credential chain, with no AWS account. | [README](s3-credentials/README.md) |

### Data and file formats

| Project | What it shows | README |
|---------|---------------|--------|
| [`data/`](data/) | Diffs and merges, a revision history, SQL result keys, schemas and migrations. | [README](data/README.md) |
| [`mysql/`](mysql/) | MySQL and MariaDB on a scratch server. | [README](mysql/README.md) |
| [`mysql-offline/`](mysql-offline/) | MySQL logins and the ORM with no database server. | [README](mysql-offline/README.md) |
| [`mq/`](mq/) | Message queues: end a subscription in memory, on RabbitMQ, and on a Kafka driver that only pulls. | [README](mq/README.md) |
| [`redis/`](redis/) | Redis and Valkey on a scratch server: hashes, sorted sets, streams, pub/sub. | [README](redis/README.md) |
| [`services/`](services/) | Cache, Redis, mail, AMQP and Kafka jobs done with cl-stack packages. | [README](services/README.md) |
| [`cache-ttl/`](cache-ttl/) | Expiry, atomic updates, and memoization in memory and with the Redis serializer. | [README](cache-ttl/README.md) |
| [`cache-metrics/`](cache-metrics/) | Hits, misses, evictions and size of two caches on a Prometheus page, without a key or a value of them (cache-protocol 0.5.0); a Redis cache on the same page (cache-backend-redis 0.6.0). | [README](cache-metrics/README.md) |
| [`value-records/`](value-records/) | Immutable value records and flat vectors, on a million notes. | [README](value-records/README.md) |
| [`serdes/`](serdes/) | Backend errors translated in place, with the backend's restarts still reachable. | [README](serdes/README.md) |
| [`serdes-events/`](serdes-events/) | The same serdes events for a JSON and a YAML document; pulling one key; aliases, merges and several documents as events; one depth-limit handler for both formats with a retry restart; anchors and aliases as reference events; partial YAML closed through `:partial t` and the `close-document` restart. | [README](serdes-events/README.md) |
| [`serdes-partial/`](serdes-partial/) | serdes-protocol 0.6.0: `:aliases :reference` events rebuilding shared and circular values; partial documents closed with `decode :partial t`, the `close-document` restart and `:partial t` event parsers; limits never closed. | [README](serdes-partial/README.md) |
| [`json-path/`](json-path/) | RFC 9535 JSONPath queries over decoded JSON: selectors, normalized paths, the five standard functions, null against false, a syntax error recovered with the caller's `use-value`. | [README](json-path/README.md) |
| [`json/`](json/) | Choose the first or last JSON value, or reject duplicate names on both backends; foreign errors translated with restarts kept, `json-protocol/http` bodies, hash-table keys in code point order; symbols, characters, structures and objects written alike on every backend through `json-value`; complex numbers through a caller's `json-complex-value` method; several JSON texts in one file read with `decode-all`, a syntax error reported at its line in the whole file. | [README](json/README.md) |
| [`json-builtin/`](json-builtin/) | json-protocol 0.17.0: JSON decode and encode with no backend system loaded; numbers as jzon reads and writes them, limits, duplicate names, a cut reply closed with `close-document`. | [README](json-builtin/README.md) |
| [`json-partial/`](json-partial/) | json-protocol 0.16.0: a streamed tool-call reply decoded chunk by chunk with `decode :partial t` on jzon and yason; `json-syntax-error` with position and cause, `close-document` for truncation only, the jzon event parser in `:partial` mode; what is never closed. | [README](json-partial/README.md) |
| [`json-schema/`](json-schema/) | JSON Schema validation for every draft from 04 to 2020-12. | [README](json-schema/README.md) |
| [`schema-values/`](schema-values/) | One value checked against a bare type: option strings coerced and bounded, list and nested issues with paths, an unknown type, `use-value` (schema-protocol 0.6.0). | [README](schema-values/README.md) |
| [`proto-schema/`](proto-schema/) | Protocol Buffers `.proto` files read as schema classes. | [README](proto-schema/README.md) |
| [`schema-dump/`](schema-dump/) | schema-protocol 0.9.0: list slots dump as JSON arrays (`[]` for NIL), `dump-field` methods for wire names, `parse` of dump output, `(:nil-is-absent t)` leaves NIL optional slots out, validation errors fixed with `use-value`, field restarts (`use-value` / `skip-field` / `use-default`) on a type mismatch, `validate-field` on a whole list (`[]` included). | [README](schema-dump/README.md) |
| [`schema-runtime/`](schema-runtime/) | schema-protocol 0.7.0: `make-schema` from data (named and anonymous, no functions, slots named `count` / `type`), `defschema (:accessors nil)`, `remove-schema`, `schema-type-warning` kept with `muffle-warning`, `:accessor` refused with `schema-error`. | [README](schema-runtime/README.md) |
| [`schema-union/`](schema-union/) | Checks that belong to a tagged union: a JSON Schema keyword beside `oneOf` + `discriminator` (schema-protocol-json 0.8.7) and a `validate-object-as` method (schema-protocol 0.10.0); a variant parsed on its own stays accepted; a refused payment replaced with `use-value`. | [README](schema-union/README.md) |
| [`yaml/`](yaml/) | Duplicate YAML keys first, last or an error with restarts; UTF-16 and UTF-32 input; unsupported values and a missing backend recovered with `use-value` / `store-value`; Core schema integers. | [README](yaml/README.md) |
| [`xml/`](xml/) | Write a doctype, and keep one without fetching the external DTD. | [README](xml/README.md) |
| [`xml-xpath/`](xml-xpath/) | XPath queries over a namespaced XML catalogue. | [README](xml-xpath/README.md) |
| [`markdown-gfm/`](markdown-gfm/) | A GitHub-flavoured Markdown note parsed, written and parsed again. | [README](markdown-gfm/README.md) |
| [`documents/`](documents/) | Text and data pulled out of PDF, Word, Excel, YAML, `.env` and image files. | [README](documents/README.md) |
| [`office-files/`](office-files/) | One document written as Excel and Word files, read back by Python. | [README](office-files/README.md) |
| [`pdf-render/`](pdf-render/) | PDF pages rendered to images. | [README](pdf-render/README.md) |
| [`image-ops/`](image-ops/) | Image resizing and its backend hook. | [README](image-ops/README.md) |
| [`image-icons/`](image-icons/) | One logo to a Windows `.ico` and a macOS `.icns`, and both read back. | [README](image-icons/README.md) |
| [`zip-interop/`](zip-interop/) | Zip files written in Lisp and opened by Python's `zipfile`; junk after a bzip2 stream warned about, refused or ignored; tar modes and dates read back by `tarfile`; a 4 MiB tar entry streamed in 64 KiB blocks; tar symlinks and hard links read with their targets, an oversized entry skipped with a restart; a `.deb` written as an `ar` archive and read by `ar` and `dpkg-deb`; long `ar` member names by the GNU and BSD conventions. | [README](zip-interop/README.md) |
| [`template/`](template/) | Mustache templates: partials, block overrides, lambdas and errors. | [README](template/README.md) |
| [`template/jinja/`](template/jinja/) | Jinja templates: inheritance, includes, imports, translations, the center filter, the per-render value budget, and operators that follow the template's syntax (Python's rules under Jinja, a front end with its own rule). | [README](template/jinja/README.md) |
| [`template/html/`](template/html/) | HTML-aware Jinja templates, with markup and node output. | [README](template/html/README.md) |

### Python interop

| Project | What it shows | README |
|---------|---------------|--------|
| [`python-interop/`](python-interop/) | CPython running inside SBCL: calls both ways, shared numpy memory, asyncio, threads. | [README](python-interop/README.md) |
| [`python-data-report/`](python-data-report/) | A data report from DuckDB through numpy to charts and a PDF, driven from Lisp. | [README](python-data-report/README.md) |

### Security

| Project | What it shows | README |
|---------|---------------|--------|
| [`x509/`](x509/) | Keys, a certificate authority, certificates, key files, a TLS listener and post-quantum keys. | [README](x509/README.md) |
| [`rsa-oaep/`](rsa-oaep/) | RSA-OAEP encryption checked against PyCA and OpenSSL. | [README](rsa-oaep/README.md) |
| [`jwk/`](jwk/) | JSON Web Keys from a JWKS imported, bad ones skipped through a restart, the RFC JWS examples verified; cl-stack-oauth2 ID tokens checked against a JWKS from a loopback endpoint (keys by kid and alg, rate-limited refetch, `use-cached-keys` restart). | [README](jwk/README.md) |
| [`matrix-encryption/`](matrix-encryption/) | An encrypted Matrix room between three devices: signed one-time keys, the room key over Olm, a member who joins later and gets placeholders through `use-value`, a server that meddles, verification by short strings, an account stored and read back. | [README](matrix-encryption/README.md) |
| [`tls-handshake/`](tls-handshake/) | Loaded OpenSSL libraries, TLS client handshake, verified client streams, chain-only mode and raw SSL calls on cl+ssl streams (`with-ssl-stream-io`). | [README](tls-handshake/README.md) |
| [`policy/`](policy/) | Layered agent permissions written as Datalog rules. | [README](policy/README.md) |
| [`policy-to-lisp/`](policy-to-lisp/) | A trust-settings policy compiled to one plain `defun` (policy-protocol 0.7.0), committed, 256 of 256 contexts equal to `evaluate-policy`, run in a bare SBCL; the relations it reads (`policy-relations`, 0.8.0) and bad facts refused by both. | [README](policy-to-lisp/README.md) |
| [`sexp-safe-read/`](sexp-safe-read/) | Read untrusted settings and successive stream messages with `safe-read-sexp`. | [README](sexp-safe-read/README.md) |
| [`atomic/`](atomic/) | Publish a value with a ready flag and memory barriers. | [README](atomic/README.md) |
| [`csv/`](csv/) | Round-trip escaped fields and distinguish blank lines from empty fields. | [README](csv/README.md) |
| [`logging/`](logging/) | A library's log lines under its own name, filtered by it; API keys and tokens masked in fields and message (`redact-secrets`, `add-redactor`); a failing redactor writes nothing. | [README](logging/README.md) |
| [`secrets/`](secrets/) | Tokens from the OS source, and two-factor login with one-time passwords (`otpauth://` URI, clock drift, no code twice, secret supplied through `use-value`), and an API key in the Keychain, Credential Manager or libsecret. | [README](secrets/README.md) |

### Logic and verification

| Project | What it shows | README |
|---------|---------------|--------|
| [`sat/`](sat/) | A SAT solver: cardinality rules, optimisation, cores, and two solvers compared. | [README](sat/README.md) |
| [`sat-sessions/`](sat-sessions/) | Incremental SAT sessions that keep what they learnt. | [README](sat-sessions/README.md) |
| [`sat-proofs/`](sat-proofs/) | SAT proofs written, checked, and refused by backends that cannot write them. | [README](sat-proofs/README.md) |
| [`sat-certificates/`](sat-certificates/) | Optimal answers and cores from the solvers, checked by certificates. | [README](sat-certificates/README.md) |
| [`logic/`](logic/) | Weak constraints in Datalog, solved through a SAT bridge. | [README](logic/README.md) |
| [`logic-check-model/`](logic-check-model/) | An independent checker for Datalog models, proofs and why-nots. | [README](logic-check-model/README.md) |
| [`optimize/`](optimize/) | An exact linear programme, also in one form with `with-solution` (optimize-protocol 0.9.0): optimum, duals, a checked certificate, and the core of an infeasible plan. Strengths and `:lex` objectives on two backends, and a layout session: window sizes, a dragged divider, an impossible width and its core, times per pointer move. Quadratic objectives on the exact QP backend: a least-squares fit, KKT certificates, squared against absolute levels, the layout with squared wishes, a non-convex objective and its restarts, solve times. Integer and Boolean variables (optimize-protocol 0.5.0, optimize-backend-simplex 0.2.0): branch and bound to a proof, a budgeted run that answers `:feasible` with a bound and a gap and is accepted or refused for its purpose by acceptance criteria, 0-1 problems through the bridge to sat-protocol and back, coarseness relative to an estimate, `optimize-not-zero-one` with `use-backend`, times of branch and bound next to the bridge. The region of a problem (optimize-protocol 0.6.0, optimize-backend-simplex 0.3.0): the range a width can take, a constraint that follows with evidence a checker reads or a counterexample, projection to one canonical form and why each of its rows holds, a float backend refused, a budget on an elimination, times. | [README](optimize/README.md) |
| [`optimize/facts/`](optimize/facts/) | An optimization problem stated as facts of a Datalog program (optimize-protocol/logic, optimize-protocol 0.11.0): a layout derived by rules, fact deltas re-solved through a session, an impossible layout explained down to application facts and rules, integer and Boolean choices from facts, acceptance criteria that speak of pairs, `logic-optimize-error` with `continue`, times up to 500 panels, and the region of the problem asked in pairs: ranges, an entailment whose evidence names the facts behind it, a projection. | [README](optimize/facts/README.md) |
| [`optimize/session-answer/`](optimize/session-answer/) | The answer a layout session shows, judged by the acceptance criteria without a second solve (optimize-protocol 0.12.0). | [README](optimize/session-answer/README.md) |
| [`optimize/heuristic/`](optimize/heuristic/) | Heuristic optimization (optimize-protocol 0.7.1, optimize-backend-local-search 0.1.1): a black-box objective the exact backend refuses and local search solves, an anytime run watched incumbent by incumbent, stopped by acceptance criteria and resumed for a stricter purpose, the same seed giving the same run, a heuristic answer judged against an exact bound from the simplex backend (and refused without one by the bounded criteria, which take a proven answer), the three strategies on one landscape, `optimize-unlimited-run`, `stop-run` and `optimize-refuted-bound` (from a run and from `solution-with-bound`) with their restarts, steps per second. | [README](optimize/heuristic/README.md) |
| [`optimize/highs/`](optimize/highs/) | The same plan on the native HiGHS solver: answers proved by the exact checker, 15000 variables, an answer the checker refuses, and the acceptance criteria that judge it good enough (or not, with the reason). | [README](optimize/highs/README.md) |
| [`optimize/osqp/`](optimize/osqp/) | Convex quadratic problems on the native OSQP solver: answers in doubles with a stated accuracy, judged by the acceptance criteria; least-squares layouts up to 1000 panels against the exact QP backend, linear problems against HiGHS and the exact simplex, and `osqp-not-converged` with its restarts. | [README](optimize/osqp/README.md) |
| [`constraint-logic/`](constraint-logic/) | Rules with linear constraints, constraint Datalog (constraint-logic-protocol 0.4.0, constraint-logic-backend-datalog 0.4.0): panels and slots of a dynamic UI, a query answered by constraint sets with their bounds and a sample, a proof as data, a why-not with its infeasible core, subsumption, the termination check, the step budget and the size limit with `store-value`, refused rules and `use-backend`; `update` as one write with its delta, a second program that follows the first by deltas sent as text, incremental against from nothing in counts, a write stopped at its budget and continued, a refused write that changes nothing; integer and Boolean variables: whole slots and a choice of machine next to what the relaxation would allow, the SAT bridge as zero-one backend, a why-not whose core needs the kind, an objective proven or stopped early and judged by acceptance criteria, `:integer-elimination` and the way out; the best of each answer and of a whole relation, soft constraints by strength, and what is proven when a search or the program stopped early. | [README](constraint-logic/README.md) |
| [`quint-models/`](quint-models/) | Quint models of three libraries, with their traces replayed against the real code. | [README](quint-models/README.md) |
| [`property/`](property/) | Property-based tests with shrinking. | [README](property/README.md) |

### Music

| Project | What it shows | README |
|---------|---------------|--------|
| [`music-theory/`](music-theory/) | Pitches, intervals, rhythm, keys, chord symbols and key detection. | [README](music-theory/README.md) |
| [`midi/`](midi/) | Standard MIDI Files written and read, and scores to and from MIDI. | [README](midi/README.md) |
| [`musicxml/`](musicxml/) | MusicXML scores read, split, written and archived. | [README](musicxml/README.md) |
| [`score/`](score/) | The score model: positions, checks, edits, views and the score builder. | [README](score/README.md) |
| [`score-parity/`](score-parity/) | One corpus of scores compared across formats. | [README](score-parity/README.md) |
| [`engrave/`](engrave/) | Engraving engines, SVG pages, id maps, timemaps and the PDF path. | [README](engrave/README.md) |
| [`audio/`](audio/) | Audio buffers, mixing, WAV files, resampling and MIDI rendered to sound. | [README](audio/README.md) |

### Tooling and runtime

| Project | What it shows | README |
|---------|---------------|--------|
| [`cl-repo/`](cl-repo/) | Compare client releases, check a requested SBCL heap, load a private set of packages in a fresh Lisp, start the client from its saved image, run it on Miser, refuse arguments a command would ignore and give a child Lisp the test image's setup (`CL_REPO_IMAGE_SETUP`). | [README](cl-repo/README.md) |
| [`cl-repo-init-bundle/`](cl-repo-init-bundle/) | `cl-repo init` and `cl-repo bundle`. | [README](cl-repo-init-bundle/README.md) |
| [`bundle-gui/`](bundle-gui/) | `cl-repo bundle --gui`: a Windows program with a window, no console, and a bundled helper program. | [README](bundle-gui/README.md) |
| [`cl-repo-own-overlay/`](cl-repo-own-overlay/) | `cl-repo sync` / `test` in a clean clone of a native system: its own published natives copied in, `--no-own-overlay`, an unpublished version. | [README](cl-repo-own-overlay/README.md) |
| [`imports/`](imports/) | Libraries ported from Python, installed from GHCR. | [README](imports/README.md) |
| [`coverage/`](coverage/) | Test coverage reports from `cl-repo test --coverage`. | [README](coverage/README.md) |
| [`mocks/`](mocks/) | Function and method mocks in tests. | [README](mocks/README.md) |
| [`fixtures/`](fixtures/) | Named test fixtures with setup and teardown, per test, per suite or per system. | [README](fixtures/README.md) |
| [`cli-facade/`](cli-facade/) | A command-line program whose only dependency is `cl-stack-cli`: arguments and a subcommand, a config value from a file and the environment, log lines on standard error, a child process, exit codes (an application condition with its own code, a restart), and the same program as a real process. | [README](cli-facade/README.md) |
| [`app-packaging/`](app-packaging/) | One command-line application, built with `cl-repo bundle`, described once and packaged as a `.deb`, a macOS `.app` and a Windows zip: what each target cannot express, the files read back, the program run from the unpacked package, an existing package replaced through a restart. On Windows also a program with a window, started from its package with no console ([video](app-packaging/hello-window.mp4)). | [README](app-packaging/README.md) |
| [`rove-env/`](rove-env/) | Environment variables for one test run (`rove:run :env`), with Rove alone and with cl-stack-rove, on SBCL and ABCL. | [README](rove-env/README.md) |
| [`fs/`](fs/) | Files and processes: safe writes, snapshots, change journals, and git and jj backends. | [README](fs/README.md) |
| [`git-remotes/`](git-remotes/) | Clone, fetch and push with the git backend: progress, prune, a rejected push and its gated `force` restart under a lease. | [README](git-remotes/README.md) |
| [`file-locks/`](file-locks/) | File locks in one image and against another process, a timeout with its `retry` restart, lock families (`:flock` / `:record`) with a refused family and its `use-value` restart, and memory-mapped files read, written and synced. | [README](file-locks/README.md) |
| [`event/`](event/) | Run deferred work and await promises without creating a loop by hand. | [README](event/README.md) |
| [`executors/`](executors/) | Futures, timeouts, cancelling, parallel map and shutdown on thread pools. | [README](executors/README.md) |
| [`executors-blocking/`](executors-blocking/) | Nested tasks deeper than the thread pool, and what happens at the thread limit. | [README](executors-blocking/README.md) |
| [`concurrency/`](concurrency/) | Threads, locks, semaphores, condition variables and weak hash tables on SBCL, CCL, ECL, ABCL and Miser. | [README](concurrency/README.md) |
| [`collab/`](collab/) | Agents sharing machines and repos: lane presence, version reservations with `take-next-version`, a long-poll board and a work queue with `take-next-task`; the same records in a SQLite file shared by two store objects (collab-backend-sql). | [README](collab/README.md) |
| [`collab-delete/`](collab-delete/) | Removing scratch records by id (collab-protocol 0.4.0): a board message by cursor, a task by id, a reservation whoever holds it; cursors and ids never reused, the published mark kept, `task-not-found` and the `use-value` restart on `version-published`. | [README](collab-delete/README.md) |
| [`collab-mcp/`](collab-mcp/) | The `collab` MCP tool over streamable HTTP with no token (collab-mcp 0.6.0): loopback plus a second address (`--host`), an allowed `.local` Host name (`--allow-host`), the Host / Origin guard on; two clients share lanes (one record per item), `gap`, reservations with `next: true`, a board and a work queue; an inbox per lane with questions, answers and replaced warnings, 300 releases as one line; tool errors that list the ops, a `use-host` restart after a 403 for a foreign Host, and the command line: `serve --db` on SQLite and `call` exit codes, then `delete-reservation`, `delete-message` and `delete-task` clearing scratch records there. | [README](collab-mcp/README.md) |
| [`task-groups/`](task-groups/) | Cancel tokens and task groups on the event loop. | [README](task-groups/README.md) |
| [`signals-lisps/`](signals-lisps/) | Process signals on SBCL, ECL, CCL, ABCL and Miser. | [README](signals-lisps/README.md) |
| [`child-signal/`](child-signal/) | Explicit signals to a child owned by the demo: `:signal`, `:tree t`, `:force` precedence, and their conditions and restarts. | [README](child-signal/README.md) |
| [`open-url/`](open-url/) | A URL in the default browser: one argument, no shell, http and https only unless allowed; a recorder stands in for the browser. | [README](open-url/README.md) |
| [`runtime/`](runtime/) | Locate the SBCL runtime and verify a fresh child starts with the same version and a clean package state; process-protocol 0.15.0 `environment` as a child's base environment, a bad entry refused; 0.16.0 `use-lisp-runtime` in a saved executable, a relative runtime refused. | [README](runtime/README.md) |
| [`process-encoding/`](process-encoding/) | Text pipes decoded with the locale's encoding (process-protocol 0.17.0 `default-external-format`): EUC-JP, Shift_JIS, windows-1251 and KOI8-R children, an unknown codeset fixed with `use-value`, a replacement for broken octets. | [README](process-encoding/README.md) |
| [`process-inherit/`](process-inherit/) | Inherited stdio (process-backend-uiop 0.7.0 `:inherit`): a child on a pty sees a terminal, inherited stdout captures nothing, `process-group-error` and a timeout `continue`. | [README](process-inherit/README.md) |
| [`process-pid/`](process-pid/) | Stop a server by its pid file (process-protocol 0.18.0 `signal-pid` / `pid-alive-p`): TERM, then KILL for one that traps TERM; another user's pid refused, `use-value` for an unknown signal, a misspelt `launch` keyword refused. | [README](process-pid/README.md) |
| [`exit-hooks-lisps/`](exit-hooks-lisps/) | Exit hooks and Ctrl-C as one condition on SBCL, ECL, CCL, ABCL and Miser. | [README](exit-hooks-lisps/README.md) |
| [`command-lines/`](command-lines/) | Command strings to argv: POSIX and Windows grammars, and programs whose path holds a space. | [README](command-lines/README.md) |
| [`sysinfo/`](sysinfo/) | CPU, memory, disk and process facts on a live Mac, checked against psutil. | [README](sysinfo/README.md) |
| [`telemetry/`](telemetry/) | Metrics in Prometheus and OpenMetrics text. | [README](telemetry/README.md) |
| [`telemetry-context/`](telemetry-context/) | Route scoped attributes to spans and metrics. | [README](telemetry-context/README.md) |
| [`trace-propagation/`](trace-propagation/) | One trace over two HTTP services and a child process: W3C `traceparent`, `tracestate`, and baggage only by choice; by hand, and by the HTTP client and server when told to. | [README](trace-propagation/README.md) |
| [`redaction/`](redaction/) | Secrets out of texts, URLs, spans and log lines. | [README](redaction/README.md) |
| [`llm-telemetry/`](llm-telemetry/) | Spans, metrics and cost of LLM calls; prompts only on request. | [README](llm-telemetry/README.md) |
| [`command/`](command/) | Commands declared once: enabled and disabled by a rule with its explanation, command lines parsed and unparsed, a pending invocation filled step by step, a run with its restarts. | [README](command/README.md) |
| [`cli-completion/`](cli-completion/) | Shell completion scripts built from a command tree; dynamic completion (callbacks at TAB time, bash calling the program back); typed CLI conditions with restarts. A shell defined outside cli-protocol on the exported completion model. The matched subcommand as a value of `parse`. | [README](cli-completion/README.md) |
| [`tui-controls/`](tui-controls/) | Control characters kept off the terminal. | [README](tui-controls/README.md) |
| [`tui-progress/`](tui-progress/) | Progress bars and tables with no terminal. | [README](tui-progress/README.md) |
| [`tui-loop/`](tui-loop/) | A terminal program on a real pty that lends its terminal to a child process and takes it back; tables with footers and styles, tqdm's `bar_format`, `tui-end`; a recorded video. | [README](tui-loop/README.md) |
| [`tui-wake/`](tui-wake/) | Results of background tasks that show at once: 100 dependent steps on a real pty, with and without wakes; native standard error kept off the screen; the terminal's size without a backend; a headless terminal for a loop of your own; a recorded video. | [README](tui-wake/README.md) |
| [`ui-hello-world/`](ui-hello-world/) | Start here: a greeter of about 100 lines that runs unchanged on the headless, terminal, web page and native backends; its decisions and the layout it gets on each backend are Datalog rules. | [README](ui-hello-world/README.md) |
| [`ui-headless/`](ui-headless/) | The UI library's headless backend. | [README](ui-headless/README.md) |
| [`ui-energy/`](ui-energy/) | A home with solar panels, a battery, an electric car and an hourly power price, shown as a web page and in a native window at the same time; a planner that chooses the charging hours and says why, and a scripted assistant whose suggestion the person approves or refuses in either view ([video](ui-energy/ui-energy.mp4)). | [README](ui-energy/README.md) |
| [`ui-agent/`](ui-agent/) | An agent reads and drives a UI by key path, under a policy, and writes at the caret of a text field. | [README](ui-agent/README.md) |
| [`ui-app/`](ui-app/) | One ticket desk on the headless, terminal, web page and native backends: one view tree whose `choose` places are decided by Datalog over each backend's facts, the same session recorded on each, and an agent (scripted, then Claude) working under a policy. | [README](ui-app/README.md) |
| [`ui-model/`](ui-model/) | The checked models of a UI run, its views, their outbox, the wire and drops: emitted as Quint, checked, replayed on a headless run and over ui-wire; seeded faults and a trace the code does not follow are caught. | [README](ui-model/README.md) |
| [`ui-webview/`](ui-webview/) | The UI gallery in real windows, driven by key path; a screenshot; no WebView2 runtime. A mail program in the page with mouse, keys and drag and drop, as a [video](ui-webview/page.mp4). An agent that edits a letter beside the person who writes it, and a layout that follows the width ([video](ui-webview/editing.mp4)). Charts, light and dark ([video](ui-webview/charts.mp4)). A drawing that follows a slider ([video](ui-webview/drawings.mp4)). | [README](ui-webview/README.md) |
| [`webview-linux/`](webview-linux/) | cl-stack-webview on Linux: WebKitGTK windows from a Lisp image, title and size, a capture, the one-thread rule as a condition, a capture that ends at its time limit; a [video](webview-linux/windows.mp4) made on a virtual display. | [README](webview-linux/README.md) |
| [`ui-offline/`](ui-offline/) | A view of a UI goes away and comes back: outbox by event id, resync by commit, cancel after the away period. | [README](ui-offline/README.md) |
| [`ui-rebase/`](ui-rebase/) | Several people and an agent on one UI: who changed what, a stale change refused and explained, a rebase decided by the update, restarts for an agent's stale write, a read-only field that only the program changes. | [README](ui-rebase/README.md) |
| [`ui-collections/`](ui-collections/) | A catalogue of 10000 items through a window of 20: range requests, a row outside the window and its restart, a layout chosen by a rule over the view's width, a field that moves between layouts and keeps its handle, a view's state handed to another view, the cost against a stack of every row. | [README](ui-collections/README.md) |
| [`ui-mcp/`](ui-mcp/) | An MCP client drives UI runs through lisp-mcp's ui tools: list, tree, find, act, wait, and refusals and approvals as results. | [README](ui-mcp/README.md) |
| [`lisp-mcp-ui-capture/`](lisp-mcp-ui-capture/) | lisp-mcp `ui-capture` returns the capture as an MCP image block (PNG, base64): decoded and checked by the client; a run without `:capture` recovered with a restart; no PNG encoder answers in text. | [README](lisp-mcp-ui-capture/README.md) |
| [`ui-iup/`](ui-iup/) | The UI gallery in real native windows on IUP (ui-backend-iup, cl-stack-iup), driven by key path from a second thread, native state read back; the missing native library and its restarts. A form and a long page that stops at the edge of the screen and scrolls, with a video. A slider, a button and a wheel drawn with IupDraw and worked by key codes, with a video. Children laid out by constraints, and a tree, a list, a slider, a combo box and a popover used by an agent, with videos. | [README](ui-iup/README.md) |
| [`ui-impeller-frame/`](ui-impeller-frame/) | The two native packages under the self-drawn UI backend (cl-stack-sdl3, cl-stack-impeller) on Windows: a paragraph laid out with no window, one frame drawn on an OpenGL ES context, read back, saved as a PNG and presented, everything released in order, the event loop woken from a second thread. A second entry point records an animation, committed as [`demo.mp4`](ui-impeller-frame/demo.mp4). | [README](ui-impeller-frame/README.md) |
| [`ui-impeller-canvas/`](ui-impeller-canvas/) | canvas-protocol draw lists drawn by Impeller (canvas-backend-impeller) on Windows: text measured by string index, pixels read back, both conformance runs, a dashed rounded rect refused and answered with each restart, eight scenes as one PNG. A second entry point pipes the scenes to ffmpeg, committed as [`demo.mp4`](ui-impeller-canvas/demo.mp4). | [README](ui-impeller-canvas/README.md) |
| [`ui-impeller-widgets/`](ui-impeller-widgets/) | A whole UI drawn by the self-drawn backend (ui-backend-impeller) on Windows: the UI gallery unchanged in light and dark; a parcel depot with a split, tree, table, popover, dialog and progress, used by a person with pointer, wheel and keys and by an agent on another thread, with a refused action and a secret that is marks in every picture; ui-layout's tree layout as a floor plan, node props and node facts. The scenes as a video, committed as [`demo.mp4`](ui-impeller-widgets/demo.mp4). | [README](ui-impeller-widgets/README.md) |
| [`ui-miser/`](ui-miser/) | One small program (a chart, a text, a button) with no display, as a page and in an Impeller window at phone and tablet size, on SBCL and on the Miser Lisp: what runs on Miser, what stops the rest, and size, start and memory of the program as one file ([video](ui-miser/demo.mp4)). | [README](ui-miser/README.md) |
| [`ui-impeller-text/`](ui-impeller-text/) | Text input in the self-drawn backend (ui-backend-impeller 0.2.0) on Windows: an order form filled in through SDL's own event queue, with selections, a clipboard double, Hebrew and Arabic beside Latin and digits, a scripted Japanese composition, undo with a program that answers in capitals, a chord bound by a rule, a secret, an agent. Committed as a video, [`ui-impeller-text.mp4`](ui-impeller-text/ui-impeller-text.mp4). A new area, not a part of the widgets demo, since that shows another slice with its own script and video; and this one has a window and a list of ten steps for a person with a real input method. | [README](ui-impeller-text/README.md) |
| [`ui-impeller-a11y/`](ui-impeller-a11y/) | Accessibility of the self-drawn backend (ui-backend-impeller 0.3.0, cl-stack-accesskit) on Windows: a library's front desk read and used by a UI Automation client in a second process, both on a private desktop, with rows, fields, a list, a dialog, text by character, word and line, a password that gives no text and no length, refusals, a tree that is refused with its restart, and what it costs. Committed as a video, [`ui-impeller-a11y.mp4`](ui-impeller-a11y/ui-impeller-a11y.mp4), and with a list of ten steps for a person with Narrator. | [README](ui-impeller-a11y/README.md) |
| [`ui-impeller-windows/`](ui-impeller-windows/) | More of the self-drawn backend (ui-backend-impeller 0.4.0): a walking club's program with two windows in one run and a tray as data, a file and texts dropped from the desktop, a rule that refuses a drop, a map a person draws on and a drawing that moves, a constrained layout, a table whose rows stay their records when sorted, a tree with "1 of 2" for a client. Committed as a video, [`ui-impeller-windows.mp4`](ui-impeller-windows/ui-impeller-windows.mp4). | [README](ui-impeller-windows/README.md) |
| [`ui-rendered/`](ui-rendered/) | The drawn widgets without a window (ui-backend-rendered 0.1.0) on two hosts: a small one that writes SVG with canvas-backend-svg, and an Impeller window. One gallery program with its script on both, the mounted nodes compared after every step, [both pictures side by side](ui-rendered/pictures.png). | [README](ui-rendered/README.md) |
| [`ui-theme/`](ui-theme/) | One token changed in a derived theme (theme-protocol 0.1.0): the same widgets as a page with `canvas.css` and drawn by ui-backend-rendered, [side by side](ui-theme/pictures.png). The widget table, what is new in the CSS and in the draw list, the theme as JSON and back. | [README](ui-theme/README.md) |
| [`ui-views/`](ui-views/) | Several views of one UI run: a compact view class with a tree of its own, a view of one node, a typed value echoed to the other views by an audience rule, the last frame of a run that quits, frames pushed through a transport; a read-only view's click denied and explained, an attach refused. | [README](ui-views/README.md) |
| [`ui-vocabulary/`](ui-vocabulary/) | The wider UI vocabulary: the new nodes as an agent tree and as ops with the extension tail, one selection model and its rules refusing a second key, state a view owns kept across a re-parent and a restoration, an agent on a tree and a listbox, a refused drop explained; where a drop comes from and a text dropped on a window; the new canvas components as HTML. | [README](ui-vocabulary/README.md) |
| [`ui-commands/`](ui-commands/) | Declared commands in a UI (ui-protocol/commands on command-protocol): buttons that follow a rule, a palette used from the keyboard in the terminal backend, forms for missing and secret arguments, an agent that runs one command and has to ask for another, refusals, an access policy that asks, and a form that an agent cannot close while a person is filling it in; with two films of the run | [README](ui-commands/README.md) |
| [`ui-layout/`](ui-layout/) | Layout constraints for a UI (ui-layout on optimize-protocol): a layout as data and the problem it becomes, exact rectangles while a window narrows and wishes give way by strength, content sizes, an impossible layout reported with its restarts, a session with a resize and a dragged divider, squared wishes on the exact QP backend and on OSQP with the acceptance verdict, a constrained container in a headless run, the gallery programs played by an agent, a window whose edge is dragged without a new solve, and a mail program whose panes are arranged by rules over the width and facts, which an agent reads and changes, and two views of one run behind ui-wire, each with its own layout. Two videos, committed as [`rules.mp4`](ui-layout/rules.mp4) (the mail program) and [`views.mp4`](ui-layout/views.mp4) (the two views). | [README](ui-layout/README.md) |
| [`ui-debugger/`](ui-debugger/) | A debugger of a running UI: an agent reads a stock list through a tool window that changes nothing in it, asks which base facts a rule's answer rests on, and answers an error in the update by a restart (skip, then retry after a fix); event results and the act log read back; the two gallery tools; a refused attach and a restart refused to a read-only agent. | [README](ui-debugger/README.md) |
| [`ui-wire/`](ui-wire/) | A UI run and a view that share only JSON texts (ui-wire, wire 1.0): an event answered at most once across a broken link, a missed frame and its resync, an offline outbox replayed with a stale refusal, conformance scripts and a raw JSON Lines peer; a refused version and a denied attach with their restarts; a password and a secret container that no view is sent; a view that pairs with a code, returns with its credential and is revoked; a class the view does not know, assets by name and the source of a drop; a listener that closes silent sockets and a view that stops reading without holding up the run; a view that returns without a commit, and the assets an endpoint declares; a view that notes without end and costs no other view its notes; peers that come and go without pushing out what a quiet one left. | [README](ui-wire/README.md) |
| [`ui-flutter/`](ui-flutter/) | The UI wire over a WebSocket, as the Flutter shells dial it (ui-wire/ws 0.2.0): a gallery program behind a listener, two views on it, a stopped listener and the view that comes back with its queued click, foreign origins and hosts refused by name, the conditions with their restarts. ui-flutter 0.12.0: gallery sessions, ui-wire's player against the Dart view end, `launch-shell` with its token on standard input, `serve-shell` with its page in a headless browser; credentials, a page that pairs with a typed code or with a link that waits for Connect, and the signal of a listener with credentials in clear off loopback (both 0.4.0); declared pictures, a class of the program's own and drags between nodes in the page (wire 1.2), the same drags with the keyboard alone, and a `constrained` container the run lays out while the window is resized (wire 1.3), with videos; a listener that starts the Windows shell on itself, with screenshots; videos of the Windows, macOS, Linux and web shells, and of drags in the macOS and Linux ones. | [README](ui-flutter/README.md) |
| [`wasm-threads/`](wasm-threads/) | Threads for a Lisp image in a web worker: Miser's VM with threads (`make wasm-worker-threads`) under Node and in a cross-origin isolated page, the suites of `concurrency-protocol` and `cl-stack-executors` on it, ten minutes of mixed work, costs and speed-up. Beside it, the fiber kernel of `concurrency-protocol` on the VM without threads (futures, promises and timers driven by `run-scheduler`), fibers on one thread, and two images in two web workers that call each other. | [README](wasm-threads/README.md) |
| [`wasm-assets/`](wasm-assets/) | Load bundled Wasm, compile WAT in Lisp, fetch from a local mirror, then run each module after an offline reload. | [README](wasm-assets/README.md) |
| [`wasm/`](wasm/) | [Write macros over WAT and see the line of a validation error](wasm/#what-it-shows), [see what made the compact tier twice as fast](wasm/#faster-compact-dispatch), [profile allocation by phase](wasm/#allocation-by-phase), [measure shared compact code](wasm/#shared-compact-code), [compare direct binary loading and validation](wasm/#direct-binary-loading-and-validation), [inspect compact instructions and compare live memory](wasm/#compact-instructions-and-direct-dispatch), [measure immutable plans and memory use](wasm/#constant-time-cache-replacement-and-immutable-plans), [compare Python routing across five configurations](wasm/#python-routing-benchmark), [run CPython in the Lisp Wasm engine](wasm/#cpython-on-the-lisp-wasm-engine), [measure direct plan indexing on mixed Brotli](wasm/#indexed-execution-plans), [reuse compiled regions across engines and saved images](wasm/#persistent-regions), [profile Brotli and nested loops](wasm/#profile-guided-regions), [measure adaptive caches](wasm/#adaptive-compilation), [measure direct calls](wasm/calls.lisp), [replace an inlined helper in a running loop](wasm/redefine-call.lisp), and [compare execution tiers](wasm/tiers.lisp) on numeric and memory loops with live frame edits, redefinition, precise fuel stops and a retried load after memory growth. WebAssembly text read into Lisp objects and printed back, comments kept, with recovery from errors; saved as `.wasm` (runs in Node) and loaded back with names and comments; validated, with bare expressions typed and functions redefined REPL-style; run on the Lisp interpreter (host imports, traps as conditions, use-value, fuel, the spec suite); debugged live: fix and continue (backtrace, locals, eval in frame, redefine, restart frame), retry an instruction, stepping, interrupt from another thread; a `repl-protocol` session in annotated WAT (repl-backend-wasm); a live session saved as a standard `.wasm` (snapshot) that loads back and runs under Node and Wasmtime; WebAssembly 3.0 (multi-memory, memory64, tail calls, typed function references, exceptions, SIMD, GC: rec groups, subtypes, packed fields, arrays, i31, casts, GC objects from Lisp, type identity across modules); REPL values for 3.0 results (v128, GC trees as `struct.new`, cycles, exceptions and host objects as `;;` comments); extended constants checked under Node and Wasmtime, annotations, quoted names, GC values checked from Lisp, a bound on `array.new`, and all 258 wg-3.0 spec files; WAT written as Lisp forms (a backquoted loop, the `#w` reader macro, forms printed back). | [README](wasm/README.md) |

### Other

| Project | What it shows | README |
|---------|---------------|--------|
| [`idna/`](idna/) | International domain names converted like ICU does. | [README](idna/README.md) |
| [`cl-idna/`](cl-idna/) | International domain names with the latest Unicode data. | [README](cl-idna/README.md) |
| [`unicode-cl-unicode/`](unicode-cl-unicode/) | Unicode data, emoji properties and opt-in IDNA checks on the portable backend. | [README](unicode-cl-unicode/README.md) |
| [`icu-calls/`](icu-calls/) | cl-stack-icu 79.1.5: non-ASCII MF2 messages, the shared ICU call helpers on locale case mapping, an ICU failure answered by `use-value`, IDNA error bits by name, NUL and lone surrogates reaching ICU, a `foreign-uchars` buffer for a break iterator, and a size guess that saves the size call. | [README](icu-calls/README.md) |
| [`unicode-tiers/`](unicode-tiers/) | Which Unicode backend a Lisp gets (ICU, its own tables, pure Lisp) and the three answering the same questions. | [README](unicode-tiers/README.md) |
| [`binary/`](binary/) | 24-bit integers, variable-length quantities and the bits of floats: a MIDI track, damaged input, PCM samples, NaN payloads through CBOR and Avro. | [README](binary/README.md) |
| [`buffer/`](buffer/) | Write and read a length-prefixed binary packet in memory; preview the start of a large file. | [README](buffer/README.md) |
| [`encoding/`](encoding/) | Round-trip a legacy ZIP entry name in CP437, compare Base64 line breaks, read WebAssembly-style LEB128 integers, talk Latin-1 CR LF lines over a binary stream, run text streams in GB18030, Big5, Shift_JIS, UTF-16LE and the UTF-16 / UTF-32 BOM forms, refuse a lone surrogate, decode reads cut mid-character (`:incomplete :drop`), take a text stream's encoding and line end from the locale, and read damaged text with `:replacement`. | [README](encoding/README.md) |
| [`text-non-bmp/`](text-non-bmp/) | Characters past U+FFFF through every text encoding, on every Lisp. | [README](text-non-bmp/README.md) |
| [`text-cjk-charsets/`](text-cjk-charsets/) | Japanese and Chinese charsets equal to Python's codecs; mail labels read as their supersets. | [README](text-cjk-charsets/README.md) |
| [`ip-global/`](ip-global/) | Which addresses may a service fetch from: private hosts hidden in IPv6 forms (SSRF). | [README](ip-global/README.md) |
| [`mail-addr-spec/`](mail-addr-spec/) | Strict checks of e-mail addresses. | [README](mail-addr-spec/README.md) |
| [`locale/`](locale/) | Canonical locale tags, OS locale discovery, Accept-Language negotiation, formatting arguments that default from the locale, text encoding and line end from the OS codeset, weeks and weekly rules that start on the locale's first day. | [README](locale/README.md) |
| [`datetime-rfc3339/`](datetime-rfc3339/) | Gregorian date validation and recovery, strict internet timestamps, time zone suffixes, durations, and dates a time zone left out. | [README](datetime-rfc3339/README.md) |
| [`cme-settlement/`](cme-settlement/) | CME trades booked for a trade date that has no settlement. | [README](cme-settlement/README.md) |

## More

- [PACKAGES.md](PACKAGES.md): each project's system and the packages it shows, with versions and issues.
- [LIVE-MODELS.md](LIVE-MODELS.md): model settings, sampling presets, and how each model did on the live steps.
- [FINDINGS.md](FINDINGS.md): Windows notes and the bugs these demos found.
