(defsystem "harness-demos-io-socket-lisps"
  :version "0.1.0"
  :description "Demo of io-socket 0.10.1 on SBCL, CCL, ECL and ABCL (io-protocol#34, #39, #35, #41, #42): UDP echo connected and unconnected with read timeouts, IPv6 UDP, SO_BROADCAST, IPv4 and IPv6 multicast on loopback with join and leave, Unix-domain listeners with peer credentials, TCP peer credentials refused, the io-unimplemented cases; then a cross-Lisp UDP and Unix-socket matrix with Python as a fifth peer"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "io-socket" "0.10.1")
               "bordeaux-threads"
               "babel"
               (:feature :sbcl "process-backend-uiop"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "support")
               (:file "lisp-demos")
               (:file "matrix-peer")
               (:file "driver" :if-feature :sbcl)))
