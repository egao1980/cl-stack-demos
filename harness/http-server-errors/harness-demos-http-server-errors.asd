(defsystem "harness-demos-http-server-errors"
  :version "0.2.0"
  :description "Demo of the http-server-protocol 0.3.0 response-error contract on three backends side by side (http-server-backend-hunchentoot 0.2.0, http-server-backend-woo 0.4.0, http-server-backend-http2 0.4.0), driven by real loopback clients: a raw-socket HTTP/1.1 client that prints the chunk framing, and the http2 client over TLS with a throwaway certificate. Cases: a clean streaming body, a failure before the head (500), a failure after the head (connection aborted with no last chunk; RST_STREAM INTERNAL_ERROR on HTTP/2 while the connection keeps serving), a wrong-type chunk after the head, a list body with a non-string element, an explicit empty 503, a quiet start-then-stop."
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "http-server-protocol" "0.14.0")
               (:version "http-server-backend-hunchentoot" "0.10.0")
               (:version "http-server-backend-woo" "0.10.0")
               (:version "http-server-backend-http2" "0.13.0")
               (:version "http-server-backend-async" "0.4.0")
               "http2/client"
               "http2/server/threaded"
               "usocket"
               "bordeaux-threads")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "clients")
               (:file "requests")
               (:file "demo")))
