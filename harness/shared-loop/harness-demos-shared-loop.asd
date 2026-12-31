(defsystem "harness-demos-shared-loop"
  :version "0.1.0"
  :description "Demo of http-backend-async 0.4.0: a loop group (several I/O threads, #108) per client / process for blocking requests from many threads (#105): loops made and connections reused for 8 threads through one client and through fresh HTTP:REQUEST calls, a 60-thread burst paced by :MAX-IN-FLIGHT-PER-HOST, :WANT-STREAM bodies read from 4 threads, a timeout, an interrupted caller and CLOSE-ASYNC-CLIENT (HTTP-CLIENT-CLOSED-ERROR) on the caller's thread, the TLS-RAGGED-EOF-ERROR CONTINUE restart, req/s for 1 and 8 threads against per-thread loops, and the IPv6 Host brackets (#104), all against a loopback Hunchentoot server through http-server-protocol"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "http-backend-async" "0.4.0")
               "http-protocol"
               "event-protocol"
               "event-backend-libuv"
               "process-backend-uiop"
               "http-server-protocol"
               "http-server-backend-hunchentoot"
               ;; the ragged-EOF origin's server side of TLS; cl-stack-ssl
               ;; loads cl+ssl against its own OpenSSL
               "cl-stack-ssl"
               (:version "rove" "0.15.1")
               "rove/mock"
               "usocket" "bordeaux-threads" "babel")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "origin")
               (:file "demo")))
