# Middleware demo: the CORS mixin on a real server, next to Flask-CORS

`harness-demos-middleware` shows **middleware-protocol 0.2.0**'s CORS mixin, `cors-handler` ([middleware-protocol#4](https://github.com/egao1980/middleware-protocol/issues/4), [PR #9](https://github.com/egao1980/middleware-protocol/pull/9)), from GHCR. Each CORS configuration is one handler:

```lisp
(make-handler '(cors-handler clack-handler) :app #'hello-app :cors-origins '("https://a.example" …))
```

`clack-app` turns it into a Clack app, mounted under `/<config>/` on one Hunchentoot server (http-server-protocol 0.1.0, http-server-backend-hunchentoot 0.1.0, 127.0.0.1:18473). Requests go over real HTTP through http-backend-async on libuv.

The same 23 cases run through **Flask-CORS 6** ([`python/flask_cors_cases.py`](python/flask_cors_cases.py), Flask's test client, no server). The demo starts the Python side itself through process-protocol, with `uv run --with flask --with 'flask-cors>=6' python -I …`, and prints both sets of headers side by side.

[`demo-output.txt`](demo-output.txt) is the last run, from the version line on. The cl-repo sync and compile output before it is cut.

## Run

```bash
cd harness/middleware
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-middleware")' \
  --eval '(harness-demos-middleware:run-demos)' > demo-output.txt 2>&1
```

It needs `uv` on PATH for the Flask side. Without it, section 2 shows the CL side alone. A run takes a few seconds once the packages and the uv cache are in place. The network is 127.0.0.1 only.

The Python side on its own:

```bash
uv run --with flask --with 'flask-cors>=6' python -I python/flask_cors_cases.py
```

## What each demo shows

1. **The stacks.** The 12 configurations, CL initargs next to the `CORS(app, …)` call, and a default handler's options through the accessors: origins `:all`, the seven methods, allow-headers `:all`, no credentials, no max-age, no wildcard.
2. **Real requests, next to Flask-CORS.** 23 cases. Only `Access-Control-*` and `Vary` are shown. List headers are compared as sets, because Flask-CORS sorts them. A header sent twice counts as one comma-joined header. Result: **20 agree, 3 differ on purpose, 0 differ unexpectedly.**
   - Simple requests: an allowed origin is echoed with `Vary: Origin`; a refused one gets no CORS headers, and the app still runs; `POST`; `expose-headers`.
   - Preflights (`OPTIONS` with `Access-Control-Request-Method`) are answered at once with 200, and the app does not run (checked for each one):
     - all allowed: methods, the allowed request headers as sent, `max-age 600`;
     - a method not allowed: origin headers only;
     - one header not allowed (`x-token, x-other` → `x-token`);
     - a refused origin: 200 with no CORS headers.
   - An `OPTIONS` without `Access-Control-Request-Method` is not a preflight: it reaches the app.
   - Credentials: `Access-Control-Allow-Credentials: true`, and with origins `:all` the origin is echoed, never `*`.
   - `:cors-send-wildcard t` gives `*` with no `Vary`, on simple requests and preflights.
   - The app's own `Vary: Accept-Encoding` becomes `Accept-Encoding, Origin`. The app's own `Access-Control-Allow-Origin` is kept as it is.
   - `:cors-origins #'trusted-origins`, a function of the request, against Flask-CORS's regex origin.
   - The three differences:
     - **no `Origin`**: Flask-CORS's `always_send` adds the first configured origin; `cors-handler` adds nothing (in the brief);
     - **one configured origin**: Flask-CORS omits `Vary: Origin`; `cors-handler` sends it (in the brief);
     - **`send_wildcard` with credentials**: Flask-CORS refuses the pair when `CORS()` is set up (`ValueError`). `cors-handler` takes it and echoes the origin with credentials, never `*`.
3. **Option functions.** `:cors-origins` and `:cors-credentials` look a tenant up in the query string. Tenant a allows A with credentials, tenant b allows B, others nothing. The calls are counted: 2 for an allowed origin, 1 for a refused one, and 0 without `Origin`.
4. **`type-error`.**
   - Seven bad plain values are refused at `make-instance`: `max-age -1` and `"600"`, origins `42` and a list with a keyword, methods `"GET"`, allow-headers `:some`, expose-headers with a number. The library offers no restart for these.
   - `(:cors-origins nil)` is valid: every origin is refused.
   - A function that returns `"600"` for max-age:
     - in process, a preflight signals `type-error`, while a simple GET doesn't read max-age and passes;
     - over HTTP with nothing to catch it, Clack's Hunchentoot handler answers 500 and prints the error on stderr (it shows in the output);
     - with `error-handler` (0.1.x) outside `cors-handler`, the error function makes its own 500 body; the `decline` restart is there before unwinding;
     - an error function that invokes `decline` hands the same `type-error` on to the caller.
   - `(setf cors-handler-max-age)` does not check, but the next preflight does.
   - The reports name an internal deftype (`%CORS-MAX-AGE-VALUE`) and not the option: filed as [middleware-protocol#11](https://github.com/egao1980/middleware-protocol/issues/11).
5. **Composition with the 0.1.x mixins.**
   - `response-headers-handler` (`X-Content-Type-Options: nosniff`) outside `cors-handler` adds it to preflight answers too. Inside, the preflight never reaches it, so only the GET gets it.
   - `timing-handler` outermost reports the preflight and the GET.
   - A Clack streaming response gets the CORS headers in its streamed head.
   - An app `Vary` that already names `origin` is not doubled.
   - `invalid-mixins` (cors-handler listed twice) is fixed through its `use-value` restart with the corrected list, and `make-handler` goes on.

The summary line counts the self-checks: 57 checks, 0 mismatches.

## Notes

- Not shown: [middleware-protocol#10](https://github.com/egao1980/middleware-protocol/issues/10). A circular option list hangs the type check.
- The Python case table repeats the Lisp one (`+cases+` in [`src/demo.lisp`](src/demo.lisp)), with the same ids in the same order.
