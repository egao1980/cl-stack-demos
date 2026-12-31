(defsystem "harness-demos-openapi-import"
  :version "0.1.0"
  :description "Demo of openapi-protocol 0.6.0: a client and a server generated from one OpenAPI document, talking over loopback; errors and restarts; a backend of one's own; the Matrix client-server API."
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "openapi-protocol" "0.6.0")
               "openapi-protocol/client"
               "openapi-protocol/server"
               (:version "json-backend-jzon" "0.13.3")
               (:version "http-backend-async" "0.10.2")
               (:version "event-backend-libuv" "0.2.17")
               "process-backend-uiop"
               (:version "http-server-backend-async" "0.7.1"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "library")
               (:file "demo")))
