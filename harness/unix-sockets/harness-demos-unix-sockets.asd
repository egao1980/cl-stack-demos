(defsystem "harness-demos-unix-sockets"
  :version "0.1.1"
  :description "Demo of io-socket 0.8.0 Unix-domain sockets (io-protocol#21) and tls-stream-info (io-protocol#31) on macOS: WITH-UNIX-LISTENER with :MODE, UNIX-CONNECT echo, SOCKET-PEER-CREDENTIALS against this process and child processes, timeouts and *IO-DEADLINE* with EXTEND-DEADLINE, stale socket files replaced, live listeners and non-socket files refused, CLOSE-LISTENER removing the file, TLS-ACCEPT over a Unix socket with TLS-STREAM-INFO, many concurrent clients, and Python socket.AF_UNIX / multiprocessing.connection / ssl peers"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "io-socket" "0.15.0")
               "io-socket/tls"
               (:version "cl-stack-ssl" "3.5.9.9")
               (:version "process-protocol" "0.4.0")
               (:version "sysinfo-protocol" "0.1.3")
               (:feature :darwin "sysinfo-backend-darwin")
               (:feature :linux "sysinfo-backend-linux")
               "cffi"
               "process-backend-uiop"
               "bordeaux-threads"
               "babel")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "support")
               (:file "unix")
               (:file "tls")
               (:file "python")
               (:file "demo")))
