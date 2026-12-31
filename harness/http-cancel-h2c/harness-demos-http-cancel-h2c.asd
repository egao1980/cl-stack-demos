(defsystem "harness-demos-http-cancel-h2c"
  :version "0.1.0"
  :description "Demo of http-backend-async 0.9.0: cancel tokens and deadlines on a request, HTTP/2 over cleartext on one pooled connection, a pooled HTTP/2 connection whose server restarted, and DROP-LOOP-CONNECTIONS for a loop of your own"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "http-backend-async" "0.9.0")
               "http-backend-async/http2"
               "http-protocol"
               "event-protocol"
               "event-backend-libuv"
               "process-backend-uiop"
               (:version "http-server-protocol" "0.13.0")
               (:version "http-server-backend-http2" "0.12.1")
               "concurrency-protocol"
               "encoding-protocol")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
