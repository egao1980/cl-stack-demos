# cl-stack-demos

Port **thin slices of real GitHub Python projects** onto [cl-stack](https://github.com/egao1980/cl-stack) to (a) showcase the stack, (b) find bugs, (c) find gaps.

Provenance: **[SOURCES.md](SOURCES.md)**. Failures: **[ISSUES.md](ISSUES.md)** — report upstream, do not workaround.

## Apps (15)

| Demo | Python upstream | CL packages |
|------|-----------------|-------------|
| `pathlib-organize` | tfeldmann/organize | cl-stack-pathlib |
| `settings-env` | pydantic/pydantic-settings | cl-stack-config |
| `requests-json` | psf/requests quickstart | cl-stack-http, json-protocol |
| `jsonlines-io` | wbolster/jsonlines | serdes-protocol |
| `object-tape` | pprint / literal_eval | io-protocol |
| `click-naval` | pallets/click naval | cli-protocol |
| `structlog-run` | hynek/structlog | log-protocol |
| `flask-echo` | pallets/flask | http-server-protocol, cl-stack-http |
| `websockets-echo` | python-websockets/websockets | ws-protocol, ws-backend-websocket-driver |
| `sqlalchemy-notes` | sqlalchemy ORM tutorial | sql-orm |
| `pyjwt-hs256` | jpadilla/pyjwt | cl-stack-jwt |
| `authlib-pkce` | authlib PKCE | cl-stack-oauth2 |
| `records-sql` | kennethreitz/records | sql-protocol |
| `csvkit-report` | wireservice/csvkit | sql-query-csv |
| `asyncio-sleep` | asyncio docs | event-protocol |

## Harness demos

Runnable demos of the coding-agent harness packages (revision / diff protocols, git and jj backends, sql-migrate 0.2, pathlib snapshots and areas, agent-tools, TUI widgets and the tty backend, permissions, prompt cache, the cl-stack-code CLI and its interactive mode, lisp-mcp/agent image tools and image events, the product's `--lisp-image`, the supervisor-protocol process supervisor and its unit logs, the unkernel sandbox backend; sat-protocol 0.2 cardinality, optimisation strategies and cores, and sat-backend-cdcl 0.1 against DPLL; logic-protocol 0.2 weak constraints and their Datalog to weighted MaxSAT bridge; doc-extract-backend-pdf 0.2 page rasterization to image-protocol images; midi-protocol 0.1 Standard MIDI Files, written, read, timed and repaired; score-backend-midi 0.1.1 hymn export and performance import, with spelling confidence from the deciding rule and a late last note kept in its bar; score-protocol 0.3 score model (ids, positions, validation and s-expressions), its edit algebra (change sets, undo, composition, re-barring, transposition), views (extracted part, condensed SATB, unfolded repeats and D.C. al Fine) and the score builder (a two-part draft whose tie and slurs name notes not yet minted, resolved in one call) on a hymn tune; score-backend-musicxml 0.1.1 MusicXML 4.0 files and `.mxl` archives read and written with their ids, slur stops closing their own voice, hymnal SATB voices split (unison bars too), `<harmony>` to chord symbols and back, unsupported elements skipped through a restart, and external entities refused; score-parity 0.1 cross-format parity checks over a 34-file public-domain corpus (MusicXML, `.mxl` and MIDI round trips, the hymnal split, the MuseScore and XSD oracles), per piece and per feature, with a corrupted pitch failing and a backend error kept as a result; engrave-protocol 0.1 SVG pages with element id maps, page and system splitting, condensed and part views, skipped notation, conformance checks and exact-millisecond timemaps with repeats unfolded, on the reference null engine; serdes-protocol 0.3 backend errors translated in place, so a MusicXML reader's skip restart and a writer's store-value restart are answered from outside decode and encode, with the cause kept; cache-protocol 0.2 in-memory TTL cache: sub-second expiry, atomic incr and CAS, Redis INCR rules; mime-protocol 0.3 nested multiparts that round-trip, cross-read with Python's email package, and http-protocol 0.4.4 form-data boundaries that differ per process and never occur in a part; the image-protocol 0.3 resize backend hook and image-backend-stb 0.3 native resize, against Pillow; schema-protocol-proto 0.3 `.proto` files as schema classes; crypto-protocol 0.9.1 RSA-OAEP checked by PyCA and OpenSSL; mysql-protocol 0.3 logins against a wire stub, with no server; python-backend-cffi 0.1.2 CPython inside SBCL on 3.14 and free-threaded 3.14t: calls both ways, numpy shared with no copy, asyncio; python-backend-cffi 0.3.0 data pipeline: DuckDB Arrow columns to numpy/scipy with no copy, results checked against SQL, SVG charts and a PDF report made in Lisp) against the published GHCR versions, with captured output: [`harness/`](harness/README.md).

## Run Lisp

```bash
# one-time: OCI client + tomlet pin (see cl-stack QUICKSTART)
oras pull ghcr.io/egao1980/cl-repository/cl-repository-client:0.13.0 -o /tmp/cl-repo-pull
# or resolve :latest anchor → semver (see cl-stack QUICKSTART)
# extract to ~/.local/share/cl-repository-client/ …
ros -l scripts/bootstrap.lisp -l scripts/load-oci-pins.lisp
ros -l scripts/ql-deps.lisp

# workspace siblings on ASDF path (cl-unicode with idna-mapping comes from OCI 0.1.7):
ros -l scripts/bootstrap.lisp -e '(asdf:load-system "ws-backend-websocket-driver")' \
    -l scripts/run-all.lisp
ros -l scripts/bootstrap.lisp -l scripts/run-app.lisp click-naval
```

## Run Python references

```bash
uv sync
uv run python scripts/run_all.py
uv run python -m apps.click_naval ship new Destiny
```

## Policy

No workarounds. If a CL port hits a bug/gap, file `egao1980/<pkg>` or `egao1980/cl-stack`, log it in ISSUES.md, move to another app.

## License

MIT (demo code). Upstream projects retain their licenses — see SOURCES.md.
