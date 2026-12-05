# Middleware demo: the CORS mixin, checked against the Fetch Standard

`harness-demos-middleware` shows **middleware-cors 0.1.0**'s CORS mixin, `cors-handler` (moved from middleware-protocol 0.2.0 with no behaviour change; it runs on middleware-protocol 0.3.0 and middleware-backend-clack 0.1.0) ([middleware-protocol#4](https://github.com/egao1980/middleware-protocol/issues/4), [PR #9](https://github.com/egao1980/middleware-protocol/pull/9)), from GHCR. Each CORS configuration is one handler:

```lisp
(make-handler '(cors-handler clack-handler) :app #'hello-app :cors-origins '("https://a.example" …))
```

`clack-app` turns it into a Clack app, mounted under `/<config>/` on one Hunchentoot server (http-server-protocol 0.1.0, http-server-backend-hunchentoot 0.1.0, 127.0.0.1:18473). Requests go over real HTTP through http-backend-async on libuv.

The CORS protocol is defined by the [WHATWG Fetch Standard](https://fetch.spec.whatwg.org/) (read 2026-12-05). The demo plays the browser: for each case it sends what `fetch()` would send, and a small test oracle, [`src/oracle.lisp`](src/oracle.lisp), runs the spec's browser-side steps on the real response headers. Each step carries its section number in a comment.

[`demo-output.txt`](demo-output.txt) is the last run, from the version line on. The cl-repo sync and compile output before it is cut.

## Run

```bash
cd harness/middleware
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-middleware")' \
  --eval '(harness-demos-middleware:run-demos)' > demo-output.txt 2>&1
```

A run takes a few seconds once the packages are in place. The network is 127.0.0.1 only.

## What each section shows

1. **The stacks.** The 15 configurations and their initargs, and a default handler's options through the accessors: origins `:all`, the seven methods, allow-headers `:all`, no credentials, no max-age, no wildcard.
2. **Real requests, checked against the spec.** 41 cases. Each is a `fetch()` call (origin, method, headers, credentials mode) or a raw request no browser makes. For each one the output shows:
   - the intent: what the configuration means to allow;
   - the preflight, when [4.1 step 12](https://fetch.spec.whatwg.org/#main-fetch) asks for one, built as [4.8 steps 1-5](https://fetch.spec.whatwg.org/#cors-preflight-fetch) say, and its real answer;
   - the request and its real answer;
   - the oracle's verdict: "a browser allows this", or "a browser blocks this: 4.8 step 7.5 fails, …";
   - which response headers a script can read, for the expose cases;
   - server-side rules that fail (header grammar, the cache advice).

   A case where the verdict and the intent differ, or a server-side rule fails, is a finding. Result: **29 as meant, 12 findings, all filed, 0 unexpected.**
   - [middleware-cors#3](https://github.com/egao1980/middleware-cors/issues/3): refused and no-`Origin` responses have no `Vary: Origin`; a static `*` is sent only when the request has `Origin` (8 cases).
   - [middleware-cors#4](https://github.com/egao1980/middleware-cors/issues/4): `fetch(url, {method: "patch"})` sends `Access-Control-Request-Method: patch`. The library matches it with `STRING-EQUAL` and answers `Allow-Methods: …, PATCH, …`. A browser compares methods byte for byte, so it blocks.
   - [middleware-cors#5](https://github.com/egao1980/middleware-cors/issues/5): `"*"` in `:cors-methods` / `:cors-allow-headers` is matched as a name. Nothing goes out, so a preflight the spec's wildcard would allow is blocked.
   - [middleware-cors#6](https://github.com/egao1980/middleware-cors/issues/6): with origins `:all`, two `Origin` headers or a space-separated origin list are echoed into `Access-Control-Allow-Origin`, which breaks its grammar. No browser sends these.
   - The capability brief says a request without `Origin` goes out unchanged: [cl-stack#608](https://github.com/egao1980/cl-stack/issues/608).
3. **Option functions.** `:cors-origins` and `:cors-credentials` look a tenant up in the query string. Tenant a allows A with credentials, tenant b allows B, others nothing. The calls are counted: 2 for an allowed origin, 1 for a refused one, and 0 without `Origin`.
4. **`type-error`.**
   - Seven bad plain values are refused at `make-instance`: `max-age -1` and `"600"`, origins `42` and a list with a keyword, methods `"GET"`, allow-headers `:some`, expose-headers with a number. The library offers no restart for these.
   - `(:cors-origins nil)` is valid: every origin is refused.
   - A function that returns `"600"` for max-age:
     - in process, a preflight signals `type-error`, while a simple GET doesn't read max-age and passes;
     - over HTTP with nothing to catch it, Clack's Hunchentoot handler answers 500 and prints the error on stderr (it shows in the output);
     - with `error-handler` (middleware-protocol) outside `cors-handler`, the error function makes its own 500 body; the `decline` restart is there before unwinding;
     - an error function that invokes `decline` hands the same `type-error` on to the caller.
   - `(setf cors-handler-max-age)` does not check, but the next preflight does.
   - The reports name an internal deftype (`%CORS-MAX-AGE-VALUE`) and not the option: filed as [middleware-cors#2](https://github.com/egao1980/middleware-cors/issues/2).
5. **Composition with the other mixins** (middleware-headers, middleware-timing).
   - `response-headers-handler` (`X-Content-Type-Options: nosniff`) outside `cors-handler` adds it to preflight answers too. Inside, the preflight never reaches it, so only the GET gets it.
   - `timing-handler` outermost reports the preflight and the GET.
   - A Clack streaming response gets the CORS headers in its streamed head.
   - An app `Vary` that already names `origin` is not doubled.
   - `invalid-mixins` (cors-handler listed twice) is fixed through its `use-value` restart with the corrected list, and `make-handler` goes on.

The summary line counts the self-checks: 72 checks, 0 mismatches. A filed finding counts as a passing check; a new one would count as a mismatch.

## The spec checklist

What the spec asks, and how `cors-handler` (middleware-cors 0.1.0) does. "Pass" means every case on that line ends as the configuration meant.

| # | Requirement | Where | Result | Cases |
|---|---|---|---|---|
| 1 | `Access-Control-Allow-Origin` is `*` or exactly the request's serialized origin | [4.10](https://fetch.spec.whatwg.org/#cors-check) steps 1-4 | pass: the origin is echoed as sent | get-default, get-listed, get-own-acao |
| 2 | `*` fails when credentials mode is "include" | [4.10](https://fetch.spec.whatwg.org/#cors-check) step 3, [3.3.5](https://fetch.spec.whatwg.org/#cors-protocol-and-credentials) | pass: never `*` with credentials; `*` from a no-credentials config blocks a credentialed fetch | get-wildcard-creds, get-wildcard-include |
| 3 | `Access-Control-Allow-Credentials` is exactly `true` | [4.10](https://fetch.spec.whatwg.org/#cors-check) step 7, [3.3.4](https://fetch.spec.whatwg.org/#http-new-header-syntax) | pass | get-creds, get-creds-all |
| 4 | Credentials support shows on the preflight answer too | [3.3.3](https://fetch.spec.whatwg.org/#http-responses) | pass | preflight-auth-all |
| 5 | A preflight answer has an ok status (200-299) | [4.8](https://fetch.spec.whatwg.org/#cors-preflight-fetch) step 7, [2.2.3](https://fetch.spec.whatwg.org/#ok-status) | pass: 200 | all preflights |
| 6 | Allow-Methods / Allow-Headers parse as `#method` / `#field-name` lists | [4.8](https://fetch.spec.whatwg.org/#cors-preflight-fetch) steps 7.1-7.3 | pass | all preflights |
| 7 | The method is in Allow-Methods, compared byte for byte; GET, HEAD, POST need no listing | [4.8](https://fetch.spec.whatwg.org/#cors-preflight-fetch) step 7.5, [2.2.1](https://fetch.spec.whatwg.org/#concept-method-normalize) | **fail** for a method in another case: [middleware-cors#4](https://github.com/egao1980/middleware-cors/issues/4) | preflight-patch, preflight-patch-lowercase, preflight-bad-method |
| 8 | `*` is a wildcard for methods and headers only without credentials | [3.3.4](https://fetch.spec.whatwg.org/#http-new-header-syntax), [3.3.5](https://fetch.spec.whatwg.org/#cors-protocol-and-credentials) | **fail**: `"*"` is never sent: [middleware-cors#5](https://github.com/egao1980/middleware-cors/issues/5) | preflight-star, preflight-star-creds |
| 9 | Authorization is never covered by `*`; it is listed by name | [4.8](https://fetch.spec.whatwg.org/#cors-preflight-fetch) step 7.6, [2.2.2](https://fetch.spec.whatwg.org/#cors-non-wildcard-request-header-name) | pass: `:all` echoes `authorization` by name | preflight-auth-all, preflight-star-auth |
| 10 | Each CORS-unsafe header name is in Allow-Headers, in any case | [4.8](https://fetch.spec.whatwg.org/#cors-preflight-fetch) step 7.7 | pass | preflight-ok, preflight-header-case, preflight-bad-header, post-json |
| 11 | Safelisted request-headers and `text/plain` need no preflight | [2.2.2](https://fetch.spec.whatwg.org/#cors-safelisted-request-header), [4.1](https://fetch.spec.whatwg.org/#main-fetch) step 12 | pass | get-safelisted-headers, post-text |
| 12 | `Access-Control-Max-Age` is `delta-seconds`, on preflight answers | [3.3.3](https://fetch.spec.whatwg.org/#http-responses), [3.3.4](https://fetch.spec.whatwg.org/#http-new-header-syntax), [4.8](https://fetch.spec.whatwg.org/#cors-preflight-fetch) step 7.8 | pass: 600 on the preflight, none on the request | preflight-ok |
| 13 | `Access-Control-Expose-Headers` on the actual response; `*` means all only without credentials | [3.3.3](https://fetch.spec.whatwg.org/#http-responses), [4.1](https://fetch.spec.whatwg.org/#main-fetch) step 14.1 | pass (it also goes on preflight answers, where it is unused) | get-expose, put-expose, get-star-expose, get-star-expose-creds |
| 14 | `Vary: Origin` when Allow-Origin depends on the request; a static `*` on every response | [CORS protocol and HTTP caches](https://fetch.spec.whatwg.org/#cors-protocol-and-http-caches) | **fail** on refused and no-`Origin` responses: [middleware-cors#3](https://github.com/egao1980/middleware-cors/issues/3) | get-refused, get-no-origin, get-no-origin-wildcard, … |
| 15 | `OPTIONS` without `Access-Control-Request-Method` is not a preflight | [3.3.2](https://fetch.spec.whatwg.org/#http-requests) | pass: it reaches the app | options-no-acrm |
| 16 | A refused origin's preflight fails (no Allow-Origin); 403 is optional | [4.8](https://fetch.spec.whatwg.org/#cors-preflight-fetch) step 8, [3.3.3](https://fetch.spec.whatwg.org/#http-responses) | pass: 200, no CORS headers, the app does not run | preflight-refused-origin |
| 17 | The `null` origin is an origin like any other | [3.3.3](https://fetch.spec.whatwg.org/#http-responses), [RFC 6454 6.1](https://www.rfc-editor.org/rfc/rfc6454#section-6.1) | pass: refused when not listed, echoed for `:all` | get-null, get-null-creds-all |
| 18 | Another scheme or port is another origin; a serialized origin has no trailing slash | [3.3.5](https://fetch.spec.whatwg.org/#cors-protocol-and-credentials) table, RFC 6454 | pass (a configured `"https://a.example/"` matches nothing, silently) | get-other-scheme, get-other-port, get-slash-config |
| 19 | `Access-Control-Allow-Origin = origin-or-null / wildcard` | [3.3.4](https://fetch.spec.whatwg.org/#http-new-header-syntax), [RFC 6454 7.3](https://www.rfc-editor.org/rfc/rfc6454#section-7.3) | **fail** for malformed `Origin` with `:all`: [middleware-cors#6](https://github.com/egao1980/middleware-cors/issues/6) | two-origin-headers, origin-list |

## Notes

- The oracle covers fetch() from a page: no redirects, no CORS-preflight cache between cases, no use-CORS-preflight flag. The MIME parse for `Content-Type` is cut down to the type and subtype.
- The cache advice (row 14) is in the spec's background part, written for server developers. The demo checks it on every response that is not a preflight answer.
- The http client joins a repeated response header with `", "`, as the spec's "get" does.
- Not shown: [middleware-cors#1](https://github.com/egao1980/middleware-cors/issues/1). A circular option list hangs the type check.
