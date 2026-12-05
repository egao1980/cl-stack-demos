(defsystem "harness-demos-middleware"
  :version "0.5.0"
  :description "Demo of middleware-cors 0.2.2's CORS mixin CORS-HANDLER (decisions on policy-protocol, options layer :LAST-MATCH) on a loopback Hunchentoot server through http-server-protocol, driven by http-backend-async over real HTTP and checked against the WHATWG Fetch Standard: a test oracle (src/oracle.lisp) runs the spec's CORS-preflight fetch and CORS check on the real responses and says whether a browser allows each case, next to what the configuration means; server-side header rules (3.3.3, 3.3.4, the HTTP cache advice); EXPLAIN-CORS texts that name a rule, CORS-REQUEST-REFUSED and CORS-REFUSED-REASON, a :CORS-POLICY layer that only tightens (static * off with a layer), an option list changed in place, the options layer's rule order, option functions of the request, CORS-OPTION-ERROR with STORE-VALUE / USE-VALUE, ERROR-HANDLER and DECLINE, INVALID-MIXINS and USE-VALUE, composition with RESPONSE-HEADERS-HANDLER and TIMING-HANDLER, a streamed head"
  :author "egao1980"
  :license "MIT"
  :depends-on ((:version "middleware-protocol" "0.3.0")
               (:version "middleware-backend-clack" "0.1.0")
               (:version "middleware-cors" "0.2.2")
               (:version "policy-protocol" "0.1.0")
               (:version "middleware-timing" "0.1.0")
               (:version "middleware-headers" "0.1.0")
               (:version "http-server-protocol" "0.1.0")
               (:version "http-server-backend-hunchentoot" "0.1.0")
               (:version "http-protocol" "0.5.0")
               (:version "http-backend-async" "0.2.38")
               (:version "event-backend-libuv" "0.2.5")
               "closer-mop")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "oracle")
               (:file "demo")))
