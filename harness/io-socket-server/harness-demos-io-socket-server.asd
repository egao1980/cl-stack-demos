(defsystem "harness-demos-io-socket-server"
  :version "0.4.0"
  :description "Demo of io-socket 0.5.0 listeners (io-protocol#19) and 0.6.0 UDP (io-protocol#20): WITH-LISTENER + SOCKET-ACCEPT serving an echo protocol to client threads, IO-ACCEPT-TIMEOUT and its EXTEND-DEADLINE restart, CLOSE-LISTENER waking a blocked acceptor, TLS-ACCEPT with a self-signed certificate made at run time, IPv4 and IPv6; 0.7.0 TLS conditions (io-protocol#27): ragged EOF as end of file, :STRICT-EOF and TLS-RAGGED-EOF-ERROR + CONTINUE, TLS-HANDSHAKE-ERROR; UDP round trips, truncated datagrams, UDP-CONNECT, UDP-CLOSE waking a receive, multicast on loopback; a Python socket/ssl peer cross-check; 0.14.0 DEADLINE-STREAM-PEER-HOST / -PORT (io-protocol#82)"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "io-socket" "0.17.0")
               "ip-protocol"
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
               (:file "peer")
               (:file "tls-server")
               (:file "demo")))
