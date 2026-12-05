(defsystem "harness-demos-middleware"
  :version "0.1.0"
  :description "Demo of middleware-protocol 0.2.0's CORS mixin CORS-HANDLER (middleware-protocol#4, PR #9) on a loopback Hunchentoot server through http-server-protocol, driven by http-backend-async over real HTTP: simple requests (allowed, refused, no Origin), preflights answered at once (allowed, refused origin, method and header not allowed), credentials, wildcard rules (never * with credentials), Vary merged with the app's, an app's own Access-Control-Allow-Origin kept, option functions of the request, TYPE-ERROR for bad option values (at MAKE-INSTANCE, per request), ERROR-HANDLER and its DECLINE restart, INVALID-MIXINS and USE-VALUE, composition with RESPONSE-HEADERS-HANDLER and TIMING-HANDLER, a streamed head; the same cases through Flask-CORS 6 (uv, Flask's test client) side by side"
  :author "egao1980"
  :license "MIT"
  :depends-on ((:version "middleware-protocol" "0.2.0")
               (:version "middleware-protocol/clack" "0.2.0")
               (:version "http-server-protocol" "0.1.0")
               (:version "http-server-backend-hunchentoot" "0.1.0")
               (:version "http-protocol" "0.5.0")
               (:version "http-backend-async" "0.2.38")
               (:version "event-backend-libuv" "0.2.5")
               (:version "process-protocol" "0.4.1")
               (:version "process-backend-uiop" "0.3.4")
               "closer-mop")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
