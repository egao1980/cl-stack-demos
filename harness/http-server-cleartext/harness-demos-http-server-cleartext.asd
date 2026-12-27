(defsystem "harness-demos-http-server-cleartext"
  :version "0.2.0"
  :description "Demo of http-server-backend-http2 0.12: HTTP/2 and HTTP/1.1 on one cleartext port, the request span and log lines of http-server-protocol 0.13.0, the read timeout, and a resumed TLS session with a client certificate"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "http-server-protocol" "0.19.0")
               (:version "http-server-backend-http2" "0.16.0")
               (:version "http-server-backend-hunchentoot" "0.12.1")
               (:version "telemetry-protocol" "0.9.0")
               (:version "cl-stack-ssl" "3.5.9.30")
               "usocket")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
