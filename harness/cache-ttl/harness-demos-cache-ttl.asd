(defsystem "harness-demos-cache-ttl"
  :version "0.4.0"
  :description "Cache expiry, atomic updates and memoization in memory and over Redis"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "cache-protocol" "0.4.0")
               (:version "cache-backend-redis" "0.5.1")
               (:version "sexp-protocol" "0.9.0")
               (:version "binary-protocol" "0.3.0")
               "bordeaux-threads")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
