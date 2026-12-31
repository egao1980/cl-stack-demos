(defsystem "harness-demos-middleware"
  :version "0.9.1"
  :description "Demo of middleware-cors 0.3.1's CORS mixin CORS-HANDLER (decisions on policy-protocol 0.4.1: one :FORBID-OVERRIDES options policy with a named default per action, scoped by :FOR-ACTION; no process-wide lock) on a loopback Hunchentoot server through http-server-protocol, driven by http-backend-async over real HTTP and checked against the WHATWG Fetch Standard: a test oracle (src/oracle.lisp) runs the spec's CORS-preflight fetch and CORS check on the real responses and says whether a browser allows each case, next to what the configuration means; server-side header rules (3.3.3, 3.3.4, the HTTP cache advice); EXPLAIN-CORS texts that name a rule, CORS-REQUEST-REFUSED and CORS-REFUSED-REASON, a :CORS-POLICY layer that only tightens (static * off with a layer), an option list changed in place, the options policy's layers, scoped named defaults (DECISION-RULE, DECISION-DEFAULT-P, POLICY-EXPLAIN, POLICY-PROOF-TEXT), a hard forbid beating a matching permit, (:EXACT ...) option patterns against a glob, option functions of the request, CORS-OPTION-ERROR with STORE-VALUE / USE-VALUE, ERROR-HANDLER and DECLINE, INVALID-MIXINS and USE-VALUE, composition with RESPONSE-HEADERS-HANDLER and TIMING-HANDLER, a streamed head; and (section 10) middleware-protocol 0.4.0 MAP-RESPONSE-ERRORS: ERROR-HANDLER on a Clack streaming body that fails before or after its head over real HTTP, on rejected blackbird promises (replacement, DECLINE, :ERROR-TYPE), FINISH-RESPONSE skipped for a mapped error, and the dispatch benchmark; (section 11) concurrent requests over HTTP, from one event loop and from 8 client threads with a libuv loop each (event-backend-libuv 0.2.6, #31 fixed), and threads in process, with 0 wrong answers, and a slow user CORS-POLICY method that blocks no other handler"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "middleware-protocol" "0.4.0")
               "middleware-protocol/bench"
               (:version "middleware-backend-clack" "0.2.0")
               (:version "middleware-backend-blackbird" "0.2.0")
               "blackbird"
               "bordeaux-threads"
               (:version "middleware-cors" "0.4.0")
               (:version "rpc-backend-http" "0.2.0")
               (:version "ag-ui-protocol" "0.6.1")
               (:version "ag-ui-backend-sse" "0.3.0")
               "encoding-protocol"
               (:version "concurrency-protocol" "0.4.0")
               (:version "policy-protocol" "0.4.1")
               (:version "logic-backend-datalog" "0.4.1")
               (:version "middleware-timing" "0.1.0")
               (:version "middleware-headers" "0.1.0")
               (:version "http-server-protocol" "0.3.0")
               (:version "http-server-backend-hunchentoot" "0.1.1")
               (:version "http-protocol" "0.5.0")
               (:version "http-backend-async" "0.2.38")
               (:version "event-backend-libuv" "0.2.6")
               "process-backend-uiop"
               "event-protocol/promises"
               "closer-mop")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "oracle")
               (:file "demo")
               (:file "deferred-errors")
               (:file "threads")
               (:file "origin-guard")
               (:file "ag-ui-guard")))
