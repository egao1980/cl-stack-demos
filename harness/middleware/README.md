# Middleware demo: the CORS mixin, checked against the Fetch Standard

`harness-demos-middleware` shows **middleware-cors 0.2.2**'s CORS mixin, `cors-handler`, from GHCR. Since 0.2.0 every allow / deny decision and the `Access-Control-Allow-Origin` form come from policy-protocol 0.1.0's `evaluate-policy` ([middleware-cors PR #7](https://github.com/egao1980/middleware-cors/pull/7)). 0.2.1 ([PR #11](https://github.com/egao1980/middleware-cors/pull/11)) makes a `:cors-policy` layer turn off the static `*` and rebuilds the policy when an option list changes in place. 0.2.2 ([PR #13](https://github.com/egao1980/middleware-cors/pull/13)) names a rule in every refusal, adds `cors-refused-reason`, and builds the options layer as `:last-match`. It runs on middleware-protocol 0.3.0 and middleware-backend-clack 0.1.0. Each CORS configuration is one handler:

```lisp
(make-handler '(cors-handler clack-handler) :app #'hello-app :cors-origins '("https://a.example" …))
```

`clack-app` turns it into a Clack app, mounted under `/<config>/` on one Hunchentoot server (http-server-protocol 0.1.0, http-server-backend-hunchentoot 0.1.0, 127.0.0.1:18473). Requests go over real HTTP through http-backend-async on libuv.

The CORS protocol is defined by the [WHATWG Fetch Standard](https://fetch.spec.whatwg.org/) (read 2026-12-05). The demo plays the browser: for each case it sends what `fetch()` would send, and a small test oracle, [`src/oracle.lisp`](src/oracle.lisp), runs the spec's browser-side steps on the real response headers. Each step carries its section number in a comment. The oracle is the same as for 0.1.0 and 0.2.0.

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

1. **The stacks.** The 18 configurations and their initargs. A default handler's options through the accessors (origins `:all`, the seven methods, allow-headers `:all`, no credentials, no max-age, no wildcard, no policy). Then `(cors-policy handler request)`: the policy-protocol rules the options turn into, and the demo's `:cors-policy` layer, written with `defpolicy`.
2. **Real requests, checked against the spec.** 44 cases. Each is a `fetch()` call (origin, method, headers, credentials mode) or a raw request no browser makes. For each one the output shows:
   - the intent: what the configuration means to allow;
   - the preflight, when [4.1 step 12](https://fetch.spec.whatwg.org/#main-fetch) asks for one, built as [4.8 steps 1-5](https://fetch.spec.whatwg.org/#cors-preflight-fetch) say, and its real answer;
   - the request and its real answer;
   - the oracle's verdict: "a browser allows this", or "a browser blocks this: 4.8 step 7.5 fails, …";
   - which response headers a script can read, for the expose cases;
   - server-side rules that fail (header grammar, the cache advice).

   A case where the verdict and the intent differ, or a server-side rule fails, is a finding. Result: **44 as meant, 0 findings, 0 unexpected.**
   - The 12 cases that were findings on 0.1.0 are marked with their closed issue and now pass: [#3](https://github.com/egao1980/middleware-cors/issues/3) `Vary: Origin` on refused and no-`Origin` responses, static `*` on every response (8 cases); [#4](https://github.com/egao1980/middleware-cors/issues/4) `patch` is refused, byte for byte; [#5](https://github.com/egao1980/middleware-cors/issues/5) `"*"` is the spec wildcard; [#6](https://github.com/egao1980/middleware-cors/issues/6) two `Origin` headers and an origin list are refused, never echoed (2 cases).
   - A marked case that shows a finding again counts as a mismatch.
   - New cases: a preflight for POST where only PUT is listed (safelisted methods need no listing), a credentialed `Allow-Headers: *` (a plain name, so X-Token is blocked), an `Origin` with a path (refused, never echoed).
3. **`explain-cors`.** The `cors-decision` (refusal, allow-origin, each check's policy effect) and the text `explain-cors` returns, as is, for: a refused origin, a refused method (DELETE and PATCH on `/preflight/`, lowercase `patch` on `/default/` where `PATCH` is listed), a refused header among allowed ones, a layer refusal (B on `/layered/`), and one allowed preflight. Since 0.2.2 ([#12](https://github.com/egao1980/middleware-cors/issues/12), closed) the first line names the rule and layer and says what is allowed, e.g. `CORS preflight refused: header "x-other" (rule header-not-allowed, layer cors-options). The header is not in the allowed headers (content-type, x-token).`, then `Allowed request headers: x-token.` The checks look for the rule id, the names and the feedback, and that the header line leaves out x-token.
4. **`cors-request-refused`.** `/logged/` wraps the Clack app in a `handler-bind` that logs `cors-refused-reason` of each refusal. Over HTTP: an allowed GET, a refused origin, a refused method, a refused header, a GET without `Origin`. The log has three lines, one per refusal, naming `origin-not-allowed`, `method-not-allowed` and `header-not-allowed`; the request goes on.
5. **A `:cors-policy` layer only tightens.** `'demo-cors-layer` forbids origin B and permits origin C. `/layered/` lists A and B: A passes, B is refused (GET and preflight), C stays refused (a layer permit cannot widen). `/layer-star/` is origins `:all` with send-wildcard plus the layer. Since 0.2.1 a layer turns off the static `*`: A gets `*` with `Vary: Origin`; B's GET and preflight are refused, no Allow-Origin, and the GET has `Vary: Origin` (layer-star-b, a finding on 0.2.0, now a pass marked fixed by [#8](https://github.com/egao1980/middleware-cors/issues/8)). The decision is checked in process too. Then [#9](https://github.com/egao1980/middleware-cors/issues/9): `/inplace/` is built with an origins list holding A; between two GETs from B the demo `nconc`s B onto that same list; B is refused, then allowed.
6. **Rule order (`:last-match`).** 0.2.2 builds the options layer in three groups: fallback forbids (`origin-not-allowed`, `method-not-allowed`, `header-not-allowed`), permits, hard forbids. The last rule that applies wins, so a hard forbid still beats every permit. The section prints the rules of `/preflight/` (16) and `/star/` (15) in order, by group, and shows two hard forbids winning over a matching permit: `header-any-authorization` on `/star/` and `origin-malformed` on `/default/`. Then it runs all 51 cases of sections 2 and 5 again with the output hidden and lists each verdict: all 51 as meant, the same intents as the 0.2.0 run (the oracle compares them), so the switch changed no decision.
7. **Option functions.** `:cors-origins` and `:cors-credentials` look a tenant up in the query string. Tenant a allows A with credentials, tenant b allows B, others nothing. Each function runs once per request with `Origin` (2 calls), and 0 times without.
8. **`cors-option-error`.**
   - Eight bad plain values at `make-instance`: the report names the option and what it wants, e.g. `CORS option :CORS-MAX-AGE: "600" is not NIL or a non-negative integer` (was an internal deftype: [#2](https://github.com/egao1980/middleware-cors/issues/2), closed).
   - A circular `:cors-methods` list gives an option error, no hang ([#1](https://github.com/egao1980/middleware-cors/issues/1), closed).
   - `store-value` at `make-instance`: the handler is built with the stored 600.
   - A max-age function that returns `"600"`: `use-value 600` fixes one request; the next one signals again. A simple GET signals too (every option is read per request).
   - Over HTTP with nothing to catch it, Clack's Hunchentoot handler answers 500 and prints the report on stderr (it shows in the output). `error-handler` outside `cors-handler` makes its own 500 body; `decline` hands the error to the caller. `(setf cors-handler-max-age)` does not check, the next request does.
9. **Composition with the other mixins** (middleware-headers, middleware-timing).
   - `response-headers-handler` (`X-Content-Type-Options: nosniff`) outside `cors-handler` adds it to preflight answers too. Inside, the preflight never reaches it, so only the GET gets it.
   - `timing-handler` outermost reports the preflight and the GET.
   - A Clack streaming response gets the CORS headers in its streamed head.
   - An app `Vary` that already names `origin` is not doubled.
   - `invalid-mixins` (cors-handler listed twice) is fixed through its `use-value` restart with the corrected list, and `make-handler` goes on.

The summary line counts the self-checks: 204 checks, 0 mismatches. A case on an open issue counts as passing while its finding shows; once fixed, it shows up as a mismatch, so the demo gets updated. No case is on an open issue today.

## The spec checklist

What the spec asks, and how `cors-handler` (middleware-cors 0.2.2) does. "Pass" means every case on that line ends as the configuration meant. On 0.1.0 rows 7, 8, 14 and 19 failed; on 0.2.0 row 14 failed for a `:cors-policy` layer with a static `*` (#8).

| # | Requirement | Where | Result | Cases |
|---|---|---|---|---|
| 1 | `Access-Control-Allow-Origin` is `*` or exactly the request's serialized origin | [4.10](https://fetch.spec.whatwg.org/#cors-check) steps 1-4 | pass: the origin is echoed as sent | get-default, get-listed, get-own-acao |
| 2 | `*` fails when credentials mode is "include" | [4.10](https://fetch.spec.whatwg.org/#cors-check) step 3, [3.3.5](https://fetch.spec.whatwg.org/#cors-protocol-and-credentials) | pass: never `*` with credentials; `*` from a no-credentials config blocks a credentialed fetch | get-wildcard-creds, get-wildcard-include |
| 3 | `Access-Control-Allow-Credentials` is exactly `true` | [4.10](https://fetch.spec.whatwg.org/#cors-check) step 7, [3.3.4](https://fetch.spec.whatwg.org/#http-new-header-syntax) | pass | get-creds, get-creds-all |
| 4 | Credentials support shows on the preflight answer too | [3.3.3](https://fetch.spec.whatwg.org/#http-responses) | pass | preflight-auth-all |
| 5 | A preflight answer has an ok status (200-299) | [4.8](https://fetch.spec.whatwg.org/#cors-preflight-fetch) step 7, [2.2.3](https://fetch.spec.whatwg.org/#ok-status) | pass: 200 | all preflights |
| 6 | Allow-Methods / Allow-Headers parse as `#method` / `#field-name` lists | [4.8](https://fetch.spec.whatwg.org/#cors-preflight-fetch) steps 7.1-7.3 | pass | all preflights |
| 7 | The method is in Allow-Methods, compared byte for byte; GET, HEAD, POST need no listing | [4.8](https://fetch.spec.whatwg.org/#cors-preflight-fetch) step 7.5, [2.2.1](https://fetch.spec.whatwg.org/#concept-method-normalize) | pass: `patch` is refused when `PATCH` is listed; POST passes where only PUT is listed (was [#4](https://github.com/egao1980/middleware-cors/issues/4)) | preflight-patch, preflight-patch-lowercase, preflight-bad-method, preflight-safelisted-method |
| 8 | `*` is a wildcard for methods and headers only without credentials | [3.3.4](https://fetch.spec.whatwg.org/#http-new-header-syntax), [3.3.5](https://fetch.spec.whatwg.org/#cors-protocol-and-credentials) | pass: `Allow-Methods: *` without credentials; with credentials `*` is a plain name (was [#5](https://github.com/egao1980/middleware-cors/issues/5)) | preflight-star, preflight-star-creds, preflight-star-creds-header |
| 9 | Authorization is never covered by `*`; it is listed by name | [4.8](https://fetch.spec.whatwg.org/#cors-preflight-fetch) step 7.6, [2.2.2](https://fetch.spec.whatwg.org/#cors-non-wildcard-request-header-name) | pass: `:all` echoes `authorization` by name | preflight-auth-all, preflight-star-auth |
| 10 | Each CORS-unsafe header name is in Allow-Headers, in any case | [4.8](https://fetch.spec.whatwg.org/#cors-preflight-fetch) step 7.7 | pass | preflight-ok, preflight-header-case, preflight-bad-header, post-json |
| 11 | Safelisted request-headers and `text/plain` need no preflight | [2.2.2](https://fetch.spec.whatwg.org/#cors-safelisted-request-header), [4.1](https://fetch.spec.whatwg.org/#main-fetch) step 12 | pass | get-safelisted-headers, post-text |
| 12 | `Access-Control-Max-Age` is `delta-seconds`, on preflight answers | [3.3.3](https://fetch.spec.whatwg.org/#http-responses), [3.3.4](https://fetch.spec.whatwg.org/#http-new-header-syntax), [4.8](https://fetch.spec.whatwg.org/#cors-preflight-fetch) step 7.8 | pass: 600 on the preflight, none on the request | preflight-ok |
| 13 | `Access-Control-Expose-Headers` on the actual response; `*` means all only without credentials | [3.3.3](https://fetch.spec.whatwg.org/#http-responses), [4.1](https://fetch.spec.whatwg.org/#main-fetch) step 14.1 | pass (it also goes on preflight answers, where it is unused) | get-expose, put-expose, get-star-expose, get-star-expose-creds |
| 14 | `Vary: Origin` when Allow-Origin depends on the request; a static `*` on every response | [CORS protocol and HTTP caches](https://fetch.spec.whatwg.org/#cors-protocol-and-http-caches) | pass: `Vary: Origin` on refused and no-`Origin` responses; static `*` without `Origin` too (was [#3](https://github.com/egao1980/middleware-cors/issues/3)); with a `:cors-policy` layer the `*` is decided per request and goes with `Vary: Origin`, a refused origin gets none (was [#8](https://github.com/egao1980/middleware-cors/issues/8)) | get-refused, get-no-origin, get-no-origin-wildcard, layer-star-a, layer-star-b, … |
| 15 | `OPTIONS` without `Access-Control-Request-Method` is not a preflight | [3.3.2](https://fetch.spec.whatwg.org/#http-requests) | pass: it reaches the app | options-no-acrm |
| 16 | A refused origin's preflight fails (no Allow-Origin); 403 is optional | [4.8](https://fetch.spec.whatwg.org/#cors-preflight-fetch) step 8, [3.3.3](https://fetch.spec.whatwg.org/#http-responses) | pass: 200, no CORS headers, the app does not run | preflight-refused-origin |
| 17 | The `null` origin is an origin like any other | [3.3.3](https://fetch.spec.whatwg.org/#http-responses), [RFC 6454 6.1](https://www.rfc-editor.org/rfc/rfc6454#section-6.1) | pass: refused when not listed, echoed for `:all` | get-null, get-null-creds-all |
| 18 | Another scheme or port is another origin; a serialized origin has no trailing slash | [3.3.5](https://fetch.spec.whatwg.org/#cors-protocol-and-credentials) table, RFC 6454 | pass (a configured `"https://a.example/"` matches nothing, silently) | get-other-scheme, get-other-port, get-slash-config |
| 19 | `Access-Control-Allow-Origin = origin-or-null / wildcard` | [3.3.4](https://fetch.spec.whatwg.org/#http-new-header-syntax), [RFC 6454 7.3](https://www.rfc-editor.org/rfc/rfc6454#section-7.3) | pass: a malformed `Origin` is refused, never echoed (was [#6](https://github.com/egao1980/middleware-cors/issues/6)) | two-origin-headers, origin-list, origin-with-path |

## Notes

- The oracle covers fetch() from a page: no redirects, no CORS-preflight cache between cases, no use-CORS-preflight flag. The MIME parse for `Content-Type` is cut down to the type and subtype.
- The cache advice (row 14) is in the spec's background part, written for server developers. The demo checks it on every response that is not a preflight answer.
- The http client joins a repeated response header with `", "`, as the spec's "get" does.
- Library issues, not spec rows: [#8](https://github.com/egao1980/middleware-cors/issues/8) and [#9](https://github.com/egao1980/middleware-cors/issues/9) fixed in 0.2.1 (section 5), [#12](https://github.com/egao1980/middleware-cors/issues/12) fixed in 0.2.2 (sections 3, 4). Still open: [#10](https://github.com/egao1980/middleware-cors/issues/10) (one global lock; not shown).
- `Access-Control-Expose-Headers` still goes on preflight answers too, where a browser ignores it (a note in the output, not a failure).
