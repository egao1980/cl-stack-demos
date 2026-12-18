(defsystem "harness-demos-io-socket-server"
  :version "0.2.0"
  :description "Demo of io-socket 0.5.0 listeners (io-protocol#19) and 0.6.0 UDP (io-protocol#20): WITH-LISTENER + SOCKET-ACCEPT serving an echo protocol to client threads, IO-ACCEPT-TIMEOUT and its EXTEND-DEADLINE restart, CLOSE-LISTENER waking a blocked acceptor, TLS-ACCEPT with a self-signed certificate made at run time, IPv4 and IPv6; 0.7.0 TLS conditions (io-protocol#27): ragged EOF as end of file, :STRICT-EOF and TLS-RAGGED-EOF-ERROR + CONTINUE, TLS-HANDSHAKE-ERROR; UDP round trips, truncated datagrams, UDP-CONNECT, UDP-CLOSE waking a receive, multicast on loopback; a Python socket/ssl peer cross-check"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "io-socket" "0.12.0")
               "io-socket/tls"
               "cl-stack-ssl"
               (:version "process-protocol" "0.4.0")
               "process-backend-uiop"
               "usocket"
               "bordeaux-threads"
               "babel")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "support")
               (:file "tcp")
               (:file "udp")
               (:file "python")
               (:file "demo")))
