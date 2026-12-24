(defsystem "harness-demos-io-socket-tls-lisps"
  :version "0.1.0"
  :description "Demo of io-socket 0.13.0 (io-protocol#72): TLS-ACCEPT and WRAP-TLS with the same code on SBCL and on Lisps whose sockets have no descriptor (Miser, CCL, ECL), a reader thread and a writer thread on one TLS-STREAM, TLS-CLOSE-NOTIFY as a half close, TLS-RAGGED-EOF-ERROR + CONTINUE, IO-READ-TIMEOUT + EXTEND-DEADLINE, TLS over a Windows named pipe"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "io-socket" "0.13.0")
               "io-socket/tls"
               "cl-stack-ssl"
               (:version "process-protocol" "0.4.0")
               "process-backend-uiop"
               "usocket"
               "bordeaux-threads")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "support")
               (:file "demo")))
