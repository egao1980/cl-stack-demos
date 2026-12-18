(defsystem "harness-demos-rpc-stdio-serve"
  :version "0.2.0"
  :description "Concurrent stdio RPC, recoverable handler errors and portable transport conditions"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "rpc-backend-stdio" "0.8.0")
               (:version "rpc-protocol" "0.4.0") "bordeaux-threads")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
