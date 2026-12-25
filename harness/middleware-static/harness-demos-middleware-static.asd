(defsystem "harness-demos-middleware-static"
  :version "0.1.0"
  :description "Demo of middleware-static 0.2.0 (STATIC-FILES-APP, STATIC-FILES-HANDLER; middleware-protocol#6): a small web build served from a local directory by a loopback Hunchentoot server beside a second handler, asked over raw sockets: media types, cache headers, ETag and 304, HEAD, a byte range and a 416, the directory redirect, 405, hostile request targets refused with STATIC-REQUEST-REFUSED seen by HANDLER-BIND, the policy's explanation, STATIC-OPTION-ERROR with STORE-VALUE"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "middleware-static" "0.2.0")
               (:version "middleware-protocol" "0.4.0")
               (:version "middleware-backend-clack" "0.2.0")
               (:version "cl-stack-pathlib" "0.27.0")
               (:version "mime-protocol" "0.6.1")
               (:version "http-server-protocol" "0.10.0")
               (:version "http-server-backend-hunchentoot" "0.6.5")
               (:version "io-socket" "0.13.0")
               "bordeaux-threads")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
