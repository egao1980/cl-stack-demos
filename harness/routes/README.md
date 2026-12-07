# Named routes demo

`harness-demos-routes` shows the router of **http-server-protocol 0.5.0** ([#15](https://github.com/egao1980/http-server-protocol/issues/15), [PR #28](https://github.com/egao1980/http-server-protocol/pull/28), [README "Named routes"](https://github.com/egao1980/http-server-protocol#named-routes)) over real HTTP.

One router ([`src/routes.lisp`](src/routes.lisp), `build-router`) is served as `(router-app router :on-match … :not-found …)` by **http-server-backend-hunchentoot 0.3.0** on 127.0.0.1:18519. Every request goes through the stack client: `http:request` on **http-backend-async 0.4.0** with **event-backend-libuv 0.2.8**, `:max-redirects 0`, so 308s show as they are. Each route's handler answers one line, `match <name> <param>=<value> …`, built from `route-params` and `route-parameters`.

The main route table is the same one [`python/werkzeug_routes.py`](python/werkzeug_routes.py) gives Werkzeug 3.1 (with `Submount` + `EndpointPrefix` for the `admin` namespace and a `DateConverter` for the custom converter). Section 11 sends the same 51 requests over HTTP, makes the same 14 URLs with `url-for`, and compares each line with [`python/werkzeug-output.txt`](python/werkzeug-output.txt).

[`demo-output.txt`](demo-output.txt) is the last run, from the version line on; the cl-repo sync and compile output before it is cut.

## Run

```bash
cd harness/routes
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-routes")' \
  --eval '(harness-demos-routes:run-demos)' > demo-output.txt 2>&1
```

The Werkzeug side (only when the Python script changes):

```bash
cd harness/routes
uv run --with werkzeug python -I python/werkzeug_routes.py > python/werkzeug-output.txt
```

No network beyond 127.0.0.1.

## What each demo shows

1. **One router, one server.** Port, client, the handler's answer format.
2. **Templates and converters.** `int` (`007` → 7, `-1` is no int), `float` (needs a dot), `uuid` (lowercased), `path` (several segments). A custom converter class: `day-converter`, a `segment-converter` subclass with `parse-route-value` / `format-route-value`, registered with `register-route-converter` as `{d:date}`. It refuses `2026-02-29`, which then falls to `{slug}`. The same paths through `match-route` in process, with the Lisp types of the values (integer, double-float, string, `day`). Six bad templates and their `route-template-error`.
3. **Match order and backtracking.** Static beats `{id:int}` beats `{name}`. `/users/42/tab`: `{id:int}` has no `/tab`, so the walk goes back and `{name}="42"` matches. `{p:path}` stops before a static `/meta`. `/archive/2026-13-45`: the date converter refuses, `{slug}` takes it.
4. **Method dispatch.** Two routes on one template (GET, PUT). 405 with `Allow` (`GET, HEAD, PUT`), also for OPTIONS. `:method t` takes PATCH and DELETE. HEAD on a GET route: 200, the GET handler's headers, empty body.
5. **Trailing slash.** `/users` → `308 /users/`, the query kept, also for POST and inside a mount. The client follows it with `:max-redirects 1`. `/about/` is 404, and that 404 comes from the `:not-found` app.
6. **Percent-encoding.** `%20`, UTF-8, `%2F` kept inside its segment (`{name}="a/b"`, also before `/tab`). 400 for `%ZZ`, `abc%2` and `%C3%28`. In process: `route-bad-path` with the decoder's `encoding-decode-error` as cause.
7. **Mounts.** A sub-router under `/admin`, namespace `admin`, with a nested router under `/audit` (`admin:audit:log`). A parameterised prefix `/orgs/{org}`: the mount's `org` joins the route's `n`. A plain Clack app under `/static` gets `:script-name` / `:path-info` and any method. A `router-app` mounted as a plain app under `/legacy`: its 308 keeps the script name.
8. **url-for.** Unused keys become the query (`?tab=posts&page=2`, `x y` → `x+y`). Encoding per converter: `{name}` encodes `/` as `%2F`, `{p:path}` keeps it. The custom converter formats a `day`. Namespaced names through the mounts, also with a mount parameter. Round trips: `url-for` → GET → the same values back (`a/b`, `caf é`, `a?b#c`, `ACME & co`). A handler that builds links from `:route.router` in its env.
9. **route-properties, map-routes, route-parameters.** `(setf route-properties)` on a live route, then an OpenAPI-like table of all 23 routes from `map-routes`: qualified name, methods, full template, parameters with converters, properties.
10. **Conditions and restarts, invoked.** `match-route` with `handler-bind` + `(invoke-restart 'use-value :fallback)` on `route-not-found`, `route-method-not-allowed` (its `route-allowed-methods`), `route-redirect` (its location), `route-bad-path`. `url-for` with `use-value` on `route-not-defined` (also a namespaced one) and `url-build-error` (missing, wrong type, negative int, bad uuid, a string for a `day`). `add-route` of a second `version` route on the live router: `route-conflict`, `replace-route`, and the server then answers `v2`. On a scratch router: an overlapping method (`:method t`) conflicts with GET and DELETE routes; `handler-case` leaves the table as it was, `replace-route` leaves only the new one. `mount` with a taken namespace + `replace-route`. A route name with a colon.
11. **Cross-check against Werkzeug 3.1.8.** 60 lines the same, 5 known differences, 0 unexpected:
    - `GET /users/a%2Fb` and `/users/a%2Fb/tab`: here `%2F` stays in `{name}`; Werkzeug decodes first and finds no route. This is the difference the README names.
    - `GET /users/%ZZ`: 400 here; Werkzeug (WSGI `unquote`) keeps `%ZZ` as text and matches `{name}`.
    - `GET /archive/2026-13-45`: here a converter that refuses goes back to `{slug}`; Werkzeug's `ValidationError` ends in 404.
    - `build user_by_name name="a/b"`: `url-for` gives `/users/a%2Fb`, which matches the route again; Werkzeug builds `/users/a/b`, which matches nothing.
12. **`:on-match`.** The access log the `:on-match` hook kept: request count and the last five templates.

Last run: 173 checks, 0 mismatches.

## Notes

- `GET /users/%ZZ` and `/users/abc%2` never reach the router: Hunchentoot answers with its own HTML 400 and logs `Error when creating REQUEST object: attempt to THROW to a tag that does not exist: HUNCHENTOOT::HANDLER-DONE` (the `[ERROR]` lines in the output). Only `/users/%C3%28` gets the router's `text/plain` 400. Filed as [http-server-protocol#29](https://github.com/egao1980/http-server-protocol/issues/29). The status is 400 either way, so the Werkzeug line still reads `400`.
- A `router-app` mounted as a plain app works on Clack's decoded `:path-info`, so `/legacy/n/a%2Fb` is 404 there while the same sub-router mounted as a router matches. Filed as [http-server-protocol#30](https://github.com/egao1980/http-server-protocol/issues/30).
- Condition reports with `NIL` (`route template NIL: unknown route converter "nope"`, `routing: NIL /users/%ZZ`) and an opaque `#<ROUTE-MOUNT {…}>` in a namespace conflict: [http-server-protocol#31](https://github.com/egao1980/http-server-protocol/issues/31).
- `:on-match` runs on a Hunchentoot worker thread, so the demo's access log is a global variable, not a `let` binding.
