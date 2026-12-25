(asdf:defsystem "harness-demos-http-wire"
  :version "0.1.0"
  :description "Read HTTP/1.1 requests and write responses with the http-protocol wire codec"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "http-protocol" "0.12.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
