# Middleware demo: the CORS mixin, checked against the Fetch Standard

`harness-demos-middleware` shows **middleware-cors 0.4.0**'s CORS mixin, `cors-handler`, from GHCR, on **policy-protocol 0.4.1** and logic-backend-datalog 0.4.1. Since 0.2.0 every allow / deny decision and the `Access-Control-Allow-Origin` form come from policy-protocol's `evaluate-policy` ([middleware-cors PR #7](https://github.com/egao1980/middleware-cors/pull/7)). 0.2.1 ([PR #11](https://github.com/egao1980/middleware-cors/pull/11)) makes a `:cors-policy` layer turn off the static `*` and rebuilds the policy when an option list changes in place. 0.2.2 ([PR #13](https://github.com/egao1980/middleware-cors/pull/13)) names a rule in every refusal and adds `cors-refused-reason`. 0.3.0 ([PR #14](https://github.com/egao1980/middleware-cors/pull/14)) drops the process-wide lock ([#10](https://github.com/egao1980/middleware-cors/issues/10)), matches option values as `(:exact ...)` patterns and goes back to `:forbid-overrides`. 0.3.1 ([PR #16](https://github.com/egao1980/middleware-cors/pull/16)) builds one `cors-options` policy with a named default per action, scoped by policy-protocol 0.4.0's `:for-action` ([policy-protocol PR #11](https://github.com/egao1980/policy-protocol/pull/11)). `cors-policy` now returns a layered policy: the options policy, plus the `:cors-policy` layer when there is one. It runs on middleware-protocol 0.4.0 and middleware-backend-clack 0.2.0. Each CORS configuration is one handler:

```lisp
(make-handler '(cors-handler clack-handler) :app #'hello-app :cors-origins '("https://a.example" …))
```

`clack-app` turns it into a Clack app, mounted under `/<config>/` on one Hunchentoot server (http-server-protocol 0.3.0, http-server-backend-hunchentoot 0.1.1, 127.0.0.1:18473). Requests go over real HTTP through http-backend-async on libuv.

The CORS protocol is defined by the [WHATWG Fetch Standard](https://fetch.spec.whatwg.org/) (read 2026-12-05). The demo plays the browser: for each case it sends what `fetch()` would send, and a small test oracle, [`src/oracle.lisp`](src/oracle.lisp), runs the spec's browser-side steps on the real response headers. Each step carries its section number in a comment. The oracle is the same as for 0.1.0, 0.2.0 and 0.2.2.

Section 11 shows the threads part of 0.3.0 ([#10](https://github.com/egao1980/middleware-cors/issues/10), fixed): code in [`src/threads.lisp`](src/threads.lisp).

Section 10 shows **middleware-protocol 0.4.0** (M2, [PR #17](https://github.com/egao1980/middleware-protocol/pull/17)) with **middleware-backend-clack 0.2.0** ([PR #1](https://github.com/egao1980/middleware-backend-clack/pull/1)) and **middleware-backend-blackbird 0.2.0** ([PR #1](https://github.com/egao1980/middleware-backend-blackbird/pull/1)): `error-handler` now maps errors raised while a deferred response is produced, through the new generic `map-response-errors`. Its code is in [`src/deferred-errors.lisp`](src/deferred-errors.lisp).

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

1. **The stacks.** The 18 configurations and their initargs. A default handler's options through the accessors (origins `:all`, the seven methods, allow-headers `:all`, no credentials, no max-age, no wildcard, no policy). Then `(cors-policy handler request)`: a `layered-policy`; the demo walks `layered-policy-layers` and prints each layer's `policy-defaults` and `policy-rules`. A default handler has one layer, `cors-options`; `/layered/` has two, `cors-options` > `demo-cors-layer`. Then the demo's `:cors-policy` layer, written with `defpolicy`. (On 0.3.0 this section stopped: `policy-rules` has no method for a layered policy. Listing the layers is the API's way, so no issue.)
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
6. **One options policy, `:forbid-overrides`, named defaults per action (0.3.1).**
   - a) The `cors-options` layer of `/preflight/` (three scoped defaults, 13 rules) and `/star/` (no origin default, since origins are `:all`). Each default is `(forbid :id "…-not-allowed" :for-action "<action>" :feedback "…")`; `policy-defaults` lists them, `policy-rules` does not.
   - b) A refused origin, method and header on `/preflight/`: the check's policy decision shows `decision-rule` (the default's id), `decision-default-p` `T`, the feedback, `policy-explain` (names the default and its action) and `policy-proof-text`. `decision-why-not` of the other two defaults is `:action`: a default never fires for another action. An allowed preflight: each permit names its own rule (`origin-0`, `method-2`, `header-1`).
   - c) A hard forbid beats a permit that matches too: on `/star/` the `authorization` header is refused by `header-any-authorization` while `header-any` applied; on `/default/` `https://a.example/app` is refused by `origin-malformed` while `origin-any` applied (`trace-applicable-rules`).
   - d) `:cors-allow-headers ("X-*")` becomes `(:exact "x-*")`: `x-token` is refused, a header literally named `x-*` passes. The same value as a glob in a hand-written policy permits `x-token`.
   - e) All 51 cases of sections 2 and 5 again, output hidden: all 51 as meant. The 0.2.2 run had all 51 as meant too, so no verdict changed. A diff of sections 2-5 against the 0.2.2 output shows the same requests, answers, headers and oracle verdicts. Only the `policy-explain` lines differ: a refusal now reads `No rule decided; the layer's default origin-not-allowed (forbid) for action "origin" applies.` where 0.2.2 named a fallback rule, and `(:path "x-token")` became `(:exact "x-token")`.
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

10. **Errors in deferred responses** (middleware-protocol 0.4.0, `map-response-errors`).
    - **a) Clack streaming over real HTTP.** Each stack is `(response-headers-handler error-handler audit-hook clack-handler)`; `audit-hook` counts `finish-response` calls. What the client gets:

      | path | what fails | client sees | error fn | finish-response |
      |---|---|---|---|---|
      | `/ok-stream/` | nothing | 200 `"streamed ok"` | 0 | 1 |
      | `/immediate/` | the app, inside `handle` | 500 `"mapped: …"` + nosniff | 1 | 0 |
      | `/early/` | the streaming body, before its head (new) | 500 `"mapped: …"` + nosniff | 1 | 0 |
      | `/head-only/` | same; error fn returns `(503 (:retry-after "1"))` | 503, `Retry-After: 1`, empty body, `Content-Length: 0` | 1 | 0 |
      | `/restart/` | same; error fn invokes the body's own `use-value` | 200 `"rows: cached-1, cached-2"` | 1 | 1 |
      | `/other-type/` | same; `:error-type type-error` | 500 `"Internal Server Error"` from Clack | 0 | 0 |
      | `/late/` | the body, after head + one chunk | broken response: `http-incomplete-response` | 0 | 1 |

      - A mapped deferred error skips the `finish-response` hooks, as an immediate one does. The outer `response-headers-handler` still sees the replacement (nosniff).
      - The error function runs in the Hunchentoot worker thread, before unwinding: `/restart/` shows the body's own restart is live, next to `decline`.
      - `/late/`: as specified, nothing can change once the head is out; the condition goes to the server. Since http-server-backend-hunchentoot 0.1.1 ([http-server-protocol PR #17](https://github.com/egao1980/http-server-protocol/pull/17), fixes [#16](https://github.com/egao1980/http-server-protocol/issues/16)) the server logs it once and aborts the connection: no last chunk, so the client sees `incomplete HTTP response after 231 response octets`. On 0.1.0 it was a clean 200.
      - `/head-only/`: the adapter sends `(503 (:retry-after "1") ())`; since 0.1.1 the empty body goes out as is (`Content-Length: 0`). On 0.1.0 Hunchentoot filled it with its own HTML page.
      - Loading 0.1.1 needed http-server-protocol 0.3.0 ([#13](https://github.com/egao1980/http-server-protocol/issues/13), fixed by [PR #21](https://github.com/egao1980/http-server-protocol/pull/21)). The old `http-server-protocol:0.2.0` tag held the multi-system http2 image, which carries hunchentoot 0.1.0. Until then cl-repo stopped with "the dependency closure mixes package lines" ([cl-repository#328](https://github.com/egao1980/cl-repository/issues/328)). The demo pins `http-server-protocol` 0.3.0.
    - **b) blackbird promises, in process.** `(error-handler audit-hook function-handler)` answering a pending promise; a worker thread settles it.
      - resolved: `(200 () ("ok"))`, `finish-response` ran once;
      - rejected: `handle` returns a pending promise; after the worker rejects it, it resolves with the error function's 502. The error function got the request, ran in thread `"worker"`, and saw the restarts `decline`, `blackbird:reject-promise`; `finish-response` did not run;
      - `(decline c)` in the error function: rejected with the same condition object (`eq`);
      - `:error-type type-error` for a `body-error`: rejected with the same condition, error function not called;
      - a promise of a Clack streaming body that fails before its head: the server's responder gets `(500 () ("body failed: …"))`.
    - **c) Dispatch cost.** The demo calls the published `middleware-protocol/bench`. `cl-repo test middleware-protocol/bench` works against the GHCR package too; on this Mac (SBCL 2.6.11) it gave: `handle` with no mixin 20.9 ns; per layer pass-through 1.0 ns, mapping 7.1 ns; closure chain 0.2 ns (tail call), 1.7 ns (mapping). The middleware-protocol README says 20 / 1.0 / 7.0 / 0.2 / 1.7. The demo run (in `demo-output.txt`, other work in the same image) is a little slower: 26.0 / 0.9 / 9.0 / 0.2 / 1.8.

    Section 10 has 16 self-checks.

11. **Threads: no process-wide lock** (0.3.0, [#10](https://github.com/egao1980/middleware-cors/issues/10)).
    - a) Eight kinds of request (allowed and refused GETs, allowed and refused preflights, a layer refusal, an option function), each once. Then the same mix two ways, on the same handlers:
      - **One loop:** 8 rounds of 25 requests in flight at once: `http:request-async` on one libuv loop, gathered with `evp:gather`. Hunchentoot decides them on 25 worker threads in parallel. **200 requests, 200 right, 0 wrong.**
      - **Client threads:** 8 real threads, each with its own http-backend-async client and its own libuv loop, 25 requests each, 5 at a time (40 in flight in all). **200 right, 0 wrong, 0 errors**, in 0.05 to 0.09 s. Run 3 times in a row: 258 checks, 0 mismatches each time.
      - Before event-backend-libuv 0.2.6 this crashed the image: 39 of 200 failed with `Unsafe concurrent operations on #<HASH-TABLE …>` and `uv_loop_close failed: resource busy`, then the process died. 0.2.6 ([PR #37](https://github.com/egao1980/event-backend-libuv/pull/37)) keeps the handle tables per loop: [#31](https://github.com/egao1980/event-backend-libuv/issues/31) fixed.
      - Why 5 at a time: with all 25 at once per thread (200 connects at once) 2 of 8 threads failed with `connect failed: errno 54` (connection reset); one loop with 200 at once fails the same way. That is the server's accept queue: the Hunchentoot backend ignores `:backlog`, so the listen backlog stays 50 ([http-server-protocol#26](https://github.com/egao1980/http-server-protocol/issues/26), open). No hash-table errors, no crash.
    - b) 8 real threads x 250 `cors-decision` calls on one shared `/layered/` handler and one `/preflight/` handler, six requests mixed (allowed, refused origin / method / header, layer refusal): **2000 decisions, 0 different** from the one-thread answer.
    - c) `/slow/` is `(slow-policy cors-handler clack-handler)`; its `cors-policy` method sleeps 1 s, then calls the next method. Two GETs to `/slow/` and five to `/listed/` go out at once: the five `/listed/` answers are done at 0.001 s, both `/slow/` answers at 1.008 s (in parallel, not 2 s). With the old global lock `/listed/` would have waited.

12. **The Host / Origin guard** (middleware-cors 0.4.0, [#18](https://github.com/egao1980/middleware-cors/issues/18)) and **credentials need listed origins** ([#17](https://github.com/egao1980/middleware-cors/issues/17)). Code in [`src/origin-guard.lisp`](src/origin-guard.lisp).
    - a) `(cors:wrap-origin-guard #'app)` mounted at `/guard/`. A local server is reachable from any page; with DNS rebinding a page can also read the answer. The guard answers 403 when Host or Origin does not name the server (localhost, 127.0.0.1, [::1] at the bound port, plus `:allowed-hosts`). Over HTTP: no Origin and same-origin pass; another site, `null`, another port are refused. In process (a client cannot forge them): a rebinding Host and Origin, a look-alike origin, no Host. The app runs only for the allowed ones. Then the decision: `origin-guard-decision` with refusal `:host`, the rule `host-not-allowed` from policy-protocol, `policy-explain`, the `origin-guard-refused` signal; a listed host passes. A string for `:origin-guard-allowed-hosts` signals `origin-guard-option-error`; `store-value` fixes it.
    - b) rpc-backend-http 0.2.0's `make-rpc-app` behind the guard, over HTTP: a cross-site POST gets 403, `text/plain` (no preflight in a browser) or JSON; a local `text/plain` POST 415; a local JSON client 200. The guard runs first. The handler runs only for the last one ([rpc-backend-http#11](https://github.com/egao1980/rpc-backend-http/issues/11)).
    - c) `:cors-credentials t` with the default `:cors-origins :all` now signals `cors-credentials-origins-error` (`store-value` with a list fixes it). `:all-with-credentials` opts in, echoes another origin, never `null`. The section 2 configurations `creds-all`, `wildcard-creds` and `star-creds` use it; `get-null-creds-all` was an allow on 0.3.1 and is now refused, marked fixed by #17.
    - d) **AG-UI, the same guard** (ag-ui-protocol 0.6.1, [ag-ui-protocol#22](https://github.com/egao1980/ag-ui-protocol/issues/22)). Code in [`src/ag-ui-guard.lisp`](src/ag-ui-guard.lisp). `(agui:make-ag-ui-app agent :path "/agui/" :max-body-bytes 512)` mounted at `/agui/`, over HTTP: a local GET (capabilities) 200; a DNS-rebinding Host `evil.example:<port>` 403, with the `origin-guard-refused` report logged by a `handler-bind`; a 2 KB body 413; a `text/plain` POST 415. The agent runs for none of them. A local JSON run is 200 and the agent runs: its five events (`RUN_STARTED` … `RUN_FINISHED`, the reply `"hello"`) come back as `text/event-stream` and are shown. On 0.6.0 this was a 500 (the SSE answer was a `(lambda (stream))`, not a Clack body; [ag-ui-protocol#25](https://github.com/egao1980/ag-ui-protocol/issues/25), fixed in 0.6.1: a Clack response function, events streamed as they come).
    - e) **ag-ui-backend-sse 0.3.0** `serve-ag-ui` passes `:allowed-hosts`, `:allowed-origins`, `:max-body-bytes` on ([ag-ui-backend-sse#9](https://github.com/egao1980/ag-ui-backend-sse/issues/9)). Its own server on the next port with `:allowed-hosts '("agent.example") :max-body-bytes 1024`: Host `agent.example` and `127.0.0.1` 200, `evil.example` 403, a 2 KB POST 413. The sse client (`:url` to that server) runs a full turn over HTTP: five events through `:on-event`, the echo reply (needs ag-ui-protocol 0.6.1). The sse client (`:url` to `/agui/`) with a 2 KB input gets `ag-ui-run-error` code 413; restarts `RETRY`, `USE-VALUE`, `ABORT`; `use-value` hands back a `RUN_ERROR` event list and `run-agent` returns it.

The summary line counts the self-checks: 314 checks, 0 mismatches. A case on an open issue counts as passing while its finding shows; once fixed, it shows up as a mismatch, so the demo gets updated. No case is on an open issue now (12d, ag-ui-protocol#25, fixed in 0.6.1).

## The spec checklist

What the spec asks, and how `cors-handler` (middleware-cors 0.3.1) does. All 19 rows pass, as on 0.2.2. "Pass" means every case on that line ends as the configuration meant. On 0.1.0 rows 7, 8, 14 and 19 failed; on 0.2.0 row 14 failed for a `:cors-policy` layer with a static `*` (#8).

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
- Library issues, not spec rows: [#8](https://github.com/egao1980/middleware-cors/issues/8) and [#9](https://github.com/egao1980/middleware-cors/issues/9) fixed in 0.2.1 (section 5), [#12](https://github.com/egao1980/middleware-cors/issues/12) fixed in 0.2.2 (sections 3, 4), [#10](https://github.com/egao1980/middleware-cors/issues/10) fixed in 0.3.0 (section 11).
- Section 10: [http-server-protocol#16](https://github.com/egao1980/http-server-protocol/issues/16) is fixed in http-server-backend-hunchentoot 0.1.1: a body that fails after its head now gives a broken response. The demo does not show [#18](https://github.com/egao1980/http-server-protocol/issues/18): a wrong-type chunk after the head still ends as a clean 200.
- Section 11: client threads with a libuv loop each work since event-backend-libuv 0.2.6 ([#31](https://github.com/egao1980/event-backend-libuv/issues/31) fixed). Over 50 connects at once still overflow the server's accept queue ([http-server-protocol#26](https://github.com/egao1980/http-server-protocol/issues/26)).
- `Access-Control-Expose-Headers` still goes on preflight answers too, where a browser ignores it (a note in the output, not a failure).
