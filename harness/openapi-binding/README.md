# OpenAPI request binding demo

`harness-demos-openapi-binding` shows the request binding of **openapi-protocol 0.2.0** ([#2](https://github.com/egao1980/openapi-protocol/issues/2), [PR #3](https://github.com/egao1980/openapi-protocol/pull/3), [README "Request binding"](https://github.com/egao1980/openapi-protocol#request-binding-020)) over real HTTP.

A small Items API ([`src/api.lisp`](src/api.lisp)) is declared once: each operation names schema-protocol schemas for its path, query and body through `add-operation` on an http-server-protocol 0.5.2 router. The same router feeds `make-document :router`. `wrap-app` serves both on **http-server-backend-hunchentoot 0.3.1** at 127.0.0.1:18631. Every request goes through the stack client: `http:request` on **http-backend-async 0.4.0** with **event-backend-libuv 0.2.8**.

[`python/fastapi_items.py`](python/fastapi_items.py) is the same API in FastAPI. It runs uvicorn on 127.0.0.1:18632 and sends the requests in [`cases.json`](cases.json) with httpx. Section 8 sends the same requests to the Lisp server and compares the two, case by case.

[`demo-output.txt`](demo-output.txt) is the last run, from the version line on; the cl-repo sync and compile output before it is cut. [`openapi.json`](openapi.json) is the document that run served.

## Run

The OpenAPI validator (once, or when `node/package-lock.json` changes; Node 26, nothing global):

```bash
cd harness/openapi-binding/node
npm ci
```

The demo:

```bash
cd harness/openapi-binding
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-openapi-binding")' \
  --eval '(harness-demos-openapi-binding:run-demos)' > demo-output.txt 2>&1
```

The FastAPI side (only when `cases.json` or the Python script changes):

```bash
cd harness/openapi-binding
uv run --with fastapi --with uvicorn --with httpx python -I python/fastapi_items.py \
  cases.json > python/fastapi-output.json
```

No network beyond 127.0.0.1 (npm and uv fetch their packages once).

## What each demo shows

1. **The server.** `(wrap-app (router-app r) (make-document :router r))` on loopback.
2. **One declaration per operation.** The five routes and the schemas on each (`route-operation`): `POST /items` (body `item`), `GET /items` (query `list-query`), `GET /items/{item_id}` (path `item-path`), `PUT /items/{item_id}` (all three), `GET /lenient/items`. The body schema as JSON Schema.
3. **Good requests.** Each with its reply and the bound instances the handler got (`bound-path`, `bound-query`, `bound-body`). The path's `"1"` arrives as an integer. Defaults fill in (`tags` `[]`, `limit` 10). A repeated `tag` fills a vector slot, a repeated scalar key takes the last value. `application/merge-patch+json` counts as JSON. A handler that returns a schema instance sends it as JSON (200). Handlers still send their own 404 and 409.
4. **422.** One `PUT /items/abc?version=0` with a bad path, a bad query and a body with three faults. The handler does not run. All five issues come back in one `application/problem+json`, `loc` in FastAPI's shape (`["body","tags",1]`). Then one part at a time: path, query (0, `abc`, 101), no body, an array body, an empty name, a string price (the body is strict: `"1.5"` is not a number), an unknown field.
   - The message for a bound with only a minimum reads `number not in [1,NIL]` ([schema-protocol#16](https://github.com/egao1980/schema-protocol/issues/16)).
5. **400, 415, 413.** Not JSON → 400 `request-body-malformed`. A form body or `text/plain` → 415 `unsupported-media-type`. A 1.1 MB body → 413 `request-body-too-large`, from Content-Length, before the body is read. All are problem+json.
   - **Bug, shown as it is:** the 413 leaves the body unread on the keep-alive connection. Hunchentoot parses it as the next request, so the client's next GET on that pooled connection gets Hunchentoot's own `400 Bad Request`. Any app that ignores a body hits this ([http-server-protocol#35](https://github.com/egao1980/http-server-protocol/issues/35)). The same GET on a new connection works. [openapi-protocol#4](https://github.com/egao1980/openapi-protocol/issues/4) asks for `Connection: close` on the 413, and for a `detail` without the repeated "400 Bad Request:" prefix.
6. **Conditions and restarts.** `bind-request` on a hand-made Clack env:
   - `handler-case`: the `request-validation-error` report, its status and title, each `schema-issue` (path, message, value).
   - `handler-bind` + `(invoke-restart 'use-value '(:query …))`: `bind-request` returns the given values.
   - `request-body-malformed`, `unsupported-media-type` and `request-body-too-large` (`*max-body-length*` bound to 16), each with its status, report and `problem-response`.
   - Through `add-operation`, the route's `binding-app` catches the error itself (`handler-case`) and answers 422, so an outer `handler-bind` never sees it. To take the restart, a route calls `bind-request` itself: `/lenient/items` does that under `handler-bind`, and a bad `limit` gets the defaults and a 200 over HTTP.
7. **The OpenAPI 3.1 document.** `GET /openapi.json`: paths, operation ids, responses (422 added to each bound operation, with the `validation-problem` schema), the PUT parameters and request body, the list query parameters with `minimum` / `maximum`, the component schemas. Then `node/validate.mjs` checks the file with [`@hyperjump/json-schema`](https://github.com/hyperjump-io/json-schema) 1.18.1 against the OpenAPI 3.1 `schema-base` schema. That schema also checks every Schema Object against the OAS 3.1 dialect: **valid**. A control copy with one parameter `"in": "body"` is **invalid**, with the error at that parameter. The first lines of `GET /openapi.yaml`.
8. **FastAPI cross-check.** 22 requests from `cases.json`, from an empty store on each side. The table shows status codes, 422 locations, and whether the 2xx JSON bodies match. 18 agree. The 4 that differ are known:
   - `bad-json`: 400 here, 422 (`body.15`) in FastAPI (openapi-protocol README).
   - `unknown-field`: schema-protocol forbids unknown fields, Pydantic ignores them by default (openapi-protocol README).
   - `form-body`: 415 here; FastAPI tries JSON and answers 422.
   - `too-large`: 413 here; FastAPI has no body size limit.
   - Then FastAPI's own 422 `detail` for the five-fault request, with the same five locations.
