(asdf:defsystem "harness-demos-http-client-policy"
  :version "0.1.0"
  :description "http-protocol 0.11.0: URL userinfo, request-head checks, Cache-Control, cancel tokens, h2c, close-http-client"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "http-protocol" "0.11.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
