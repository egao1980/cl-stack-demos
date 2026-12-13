(defsystem "harness-demos-rpc-stdio-serve"
  :version "0.1.0"
  :description "Demo of rpc-backend-stdio 0.6.0: rpc-serve with :dispatch :reader (a slow request holds a fast one) and :concurrent (the fast one answers at once; initialize as a barrier), and a handler that exhausts the stack answered -32603 while the server goes on"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "rpc-backend-stdio" "0.6.0") "rpc-protocol" "bordeaux-threads")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
