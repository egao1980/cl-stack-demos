(defsystem "harness-demos-http-server-async"
  :version "0.1.0"
  :description "Demo of http-server-backend-async 0.1.0 (http-server-protocol#49): the first-party HTTP/1.1 server backend on io-socket, event-backend-libuv and the http-protocol 0.12.0 codec, driven by the stack HTTP client and a raw io-socket client: port 0, keep-alive and pipelining on one connection, request bodies (length and chunked), a streamed chunked reply, the error rules (500 before the head, abort after it, 400 + close on bad framing), the MAX-WORKERS cap, TLS with a throwaway certificate, a soft stop that lets a running reply finish, and a bind failure handled with a USE-OTHER-PORT restart."
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "http-server-protocol" "0.11.0")
               (:version "http-server-backend-async" "0.7.0")
               (:version "http-protocol" "0.12.0")
               (:version "http-backend-async" "0.8.1")
               (:version "event-backend-libuv" "0.2.14")
               "process-backend-uiop"
               (:version "io-socket" "0.13.0")
               (:version "encoding-protocol" "0.19.0")
               "concurrency-protocol")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
