(defsystem "harness-demos-openapi-binding"
  :version "0.1.0"
  :description "Demo of openapi-protocol 0.3.0 request binding (#2, PR #3; problem detail and 413 Connection: close #4) on a real loopback Hunchentoot server (http-server-protocol 0.6.0 router, http-server-backend-hunchentoot 0.4.0) driven by the stack client (http-backend-async 0.4.0 on event-backend-libuv 0.2.8): an Items API declared once with schema-protocol path / query / body schemas through ADD-OPERATION; good requests and the bound instances the handlers get; 422 with FastAPI-shaped loc paths for path, query and body errors at once; 400 bad JSON, 415 media type, 413 too large, all as problem+json; REQUEST-VALIDATION-ERROR with USE-VALUE invoked in a HANDLER-BIND (in process and on a lenient route); the generated OpenAPI 3.1 document checked by @hyperjump/json-schema through Node; the same requests against the same API in FastAPI on loopback (python/fastapi_items.py)."
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "openapi-protocol" "0.3.0")
               (:version "schema-protocol" "0.2.4")
               "json-protocol"
               (:version "json-backend-jzon" "0.3.1")
               (:version "http-server-protocol" "0.6.0")
               (:version "http-server-backend-hunchentoot" "0.4.0")
               (:version "http-protocol" "0.5.2")
               (:version "http-backend-async" "0.4.0")
               (:version "event-backend-libuv" "0.2.8")
               (:version "encoding-protocol" "0.6.2")
               (:version "process-protocol" "0.4.2")
               (:version "process-backend-uiop" "0.3.5")
               "flexi-streams"
               "bordeaux-threads")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "api")
               (:file "client")
               (:file "demo")
               (:file "fastapi")))
