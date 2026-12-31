# cl-stack-demos

Small, runnable programs that show [cl-stack](https://github.com/egao1980/cl-stack) at work.

They serve three purposes:

- **Show** what the stack can do, with real code you can run.
- **Find bugs.** Every demo runs against the published packages.
- **Find gaps.** When a demo hits a missing feature, that goes on an issue.

There are two kinds of demo:

- **App ports** (`src/apps/`): 15 small Python programs from well-known projects, rewritten in Common Lisp.
- **Harness demos** (`harness/`): about 100 projects, one per feature area, each with the output of its last run saved next to it.

## App ports

Each port takes a small slice of a real Python project and rewrites it on cl-stack. The Python originals are in `python/apps/` so you can compare the two. [SOURCES.md](SOURCES.md) says where each one comes from, and [COVERAGE.md](COVERAGE.md) shows which ones pass.

| Demo | Ported from | Uses |
|------|-------------|------|
| `pathlib-organize` | tfeldmann/organize | cl-stack-pathlib |
| `settings-env` | pydantic-settings | cl-stack-config |
| `requests-json` | requests (quickstart) | cl-stack-http, json-protocol |
| `jsonlines-io` | wbolster/jsonlines | serdes-protocol |
| `object-tape` | pprint / literal_eval | io-protocol |
| `click-naval` | click (naval example) | cli-protocol |
| `structlog-run` | hynek/structlog | log-protocol |
| `flask-echo` | flask | http-server-protocol, cl-stack-http |
| `websockets-echo` | python-websockets | ws-protocol |
| `sqlalchemy-notes` | SQLAlchemy ORM tutorial | sql-orm |
| `pyjwt-hs256` | jpadilla/pyjwt | cl-stack-jwt |
| `authlib-pkce` | authlib (PKCE) | cl-stack-oauth2 |
| `records-sql` | kennethreitz/records | sql-protocol |
| `csvkit-report` | csvkit | sql-query-csv |
| `asyncio-sleep` | asyncio docs | event-protocol |

## Harness demos

Each folder under [`harness/`](harness/) is its own small project. It loads published packages from GHCR, runs a set of demos and saves what they print in `demo-output.txt`. The full list is in [harness/README.md](harness/README.md), and the package versions are in [harness/PACKAGES.md](harness/PACKAGES.md).

Roughly by area:

- **Coding agent:** [code](harness/code/), [agent](harness/agent/), [plan](harness/plan/), [image](harness/image/), [code-index](harness/code-index/), [supervisor](harness/supervisor/), [isolation](harness/isolation/), [unkernel](harness/unkernel/), [eval](harness/eval/), [micro](harness/micro/), [acp](harness/acp/) and the screen recordings in [zed-sample](harness/zed-sample/), [terminal-sample](harness/terminal-sample/), [mcp-terminal](harness/mcp-terminal/).
- **LLMs and MCP:** [llm-timeouts](harness/llm-timeouts/), [llm-live-stream](harness/llm-live-stream/), [llama-grammar](harness/llama-grammar/), [mcp-host](harness/mcp-host/), [mcp-stdio-concurrent](harness/mcp-stdio-concurrent/), [lisp-mcp-inspect](harness/lisp-mcp-inspect/), [repl](harness/repl/).
- **Web and network:** [http-facade](harness/http-facade/), [shared-loop](harness/shared-loop/), [http-cancel-h2c](harness/http-cancel-h2c/), [routes](harness/routes/), [middleware](harness/middleware/), [canvas](harness/canvas/), [css](harness/css/), [browser](harness/browser/), [io-socket-server](harness/io-socket-server/), [unix-sockets](harness/unix-sockets/), [dns](harness/dns/), [mime-multipart](harness/mime-multipart/), [s3-minio](harness/s3-minio/), [openapi-binding](harness/openapi-binding/), [stale-replay](harness/stale-replay/).
- **Data and file formats:** [data](harness/data/) (SQL, DuckDB, Arrow), [mysql](harness/mysql/), [redis](harness/redis/), [services](harness/services/), [json-schema](harness/json-schema/), [proto-schema](harness/proto-schema/), [xml-xpath](harness/xml-xpath/), [yaml](harness/yaml/), [markdown-gfm](harness/markdown-gfm/), [documents](harness/documents/), [office-files](harness/office-files/), [pdf-render](harness/pdf-render/), [image-ops](harness/image-ops/), [image-icons](harness/image-icons/), [zip-interop](harness/zip-interop/), [template](harness/template/).
- **Python interop:** [python-interop](harness/python-interop/), [python-data-report](harness/python-data-report/).
- **Security:** [x509](harness/x509/), [rsa-oaep](harness/rsa-oaep/), [tls-handshake](harness/tls-handshake/), [policy](harness/policy/), [sexp-safe-read](harness/sexp-safe-read/).
- **Logic and verification:** [sat](harness/sat/), [sat-proofs](harness/sat-proofs/), [logic](harness/logic/), [quint-models](harness/quint-models/), [property](harness/property/).
- **Music:** [music-theory](harness/music-theory/), [midi](harness/midi/), [musicxml](harness/musicxml/), [score](harness/score/), [engrave](harness/engrave/), [audio](harness/audio/).
- **Tooling and runtime:** [cl-repo](harness/cl-repo/), [app-packaging](harness/app-packaging/), [imports](harness/imports/), [coverage](harness/coverage/), [mocks](harness/mocks/), [fs](harness/fs/), [executors](harness/executors/), [task-groups](harness/task-groups/), [signals-lisps](harness/signals-lisps/), [telemetry](harness/telemetry/), [tui-controls](harness/tui-controls/), [tui-wake](harness/tui-wake/), [ui-headless](harness/ui-headless/), [ui-agent](harness/ui-agent/), [ui-row-keys](harness/ui-row-keys/).

## Running them

You need SBCL (through Roswell) and the [`cl-repo`](https://github.com/egao1980/cl-repository) client. The [cl-stack QUICKSTART](https://github.com/egao1980/cl-stack/blob/main/docs/QUICKSTART.md) sets both up. Packages come from GHCR, so there is nothing to clone or install by hand.

One app port, from the repo root:

```bash
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "cl-stack-demos")' \
  --eval '(cl-stack-demos:run-app "click-naval")'
```

`(cl-stack-demos:run-all)` runs all 15.

One harness project, from its folder:

```bash
cd harness/data
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-data")' \
  --eval '(harness-demos-data:run-demos)' > demo-output.txt 2>&1
```

Some projects need an extra tool (a local model server, `uv`, Chrome, MinIO, Redis) and skip those steps when it is missing. Their own README says which.

The Python originals:

```bash
uv sync
uv run python scripts/run_all.py
uv run python -m apps.click_naval ship new Destiny
```

## When a demo breaks

We don't work around it in the demo. The bug or gap is filed on the package's repo (or on [cl-stack](https://github.com/egao1980/cl-stack/issues)) and logged in [ISSUES.md](ISSUES.md).

## License

MIT for the demo code. The ported projects keep their own licenses; see [SOURCES.md](SOURCES.md).
