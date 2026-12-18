(defsystem "harness-demos-http2-headers"
  :version "0.1.0"
  :description "Read repeated HTTP/2 request fields in arrival order"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "http-server-backend-http2" "0.8.0") "http2/server/threaded")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
