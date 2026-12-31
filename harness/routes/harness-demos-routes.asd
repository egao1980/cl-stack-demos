(defsystem "harness-demos-routes"
  :version "0.1.0"
  :description "Demo of http-server-protocol 0.5.2 named routes (#15, PR #28) on a real loopback Hunchentoot server (http-server-backend-hunchentoot 0.3.1), driven by the stack HTTP client (http-backend-async 0.4.0 on event-backend-libuv 0.2.8): templates and converters (int, float, uuid, path, a custom DAY converter class), Werkzeug match order with backtracking, method dispatch with HEAD and 405 + Allow, the 308 trailing-slash redirect (query kept), 400 on a bad percent escape, %2F kept inside its segment, mounts (a sub-router with a namespace, a parameterised prefix, nested namespaces, a plain Clack app, a router app as a plain app), URL-FOR with query params and namespaced names, ROUTE-PROPERTIES / MAP-ROUTES / ROUTE-PARAMETERS, :ON-MATCH and :NOT-FOUND, the routing conditions with USE-VALUE and REPLACE-ROUTE invoked, and a cross-check of the same route table against Werkzeug 3.1 (python/werkzeug_routes.py)."
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "http-server-protocol" "0.11.0")
               (:version "http-server-backend-hunchentoot" "0.3.1")
               (:version "http-protocol" "0.5.2")
               (:version "http-backend-async" "0.4.0")
               (:version "event-backend-libuv" "0.2.8")
               "process-backend-uiop"
               (:version "encoding-protocol" "0.6.2"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "routes")
               (:file "demo")
               (:file "werkzeug")))
