(defsystem "harness-demos-tls-handshake"
  :version "0.3.0"
  :description "Demo of the cl-stack-ssl client handshake surface (3.5.9.15), condition type (3.5.9.16) and client stream (3.5.9.19, chain-only mode 3.5.9.20): a client SSL* on two memory BIOs whose ciphertext the demo carries over an io-socket connection, SNI and ALPN against a Python ssl server, the peer certificate as DER with its SHA-256 fingerprint, ssl-verify-peer for a good chain, a wrong host and an untrusted chain, a pin restart, with-global-context and current-global-context across threads, ssl-io-error on a non-TLS peer, cl+ssl-error catching cl+ssl's own handshake conditions, and make-tls-client-stream with :verify :chain, tls-error, ssl-verify-error, tls-handshake-error and a trust-ca-file restart"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "cl-stack-ssl" "3.5.9.22")
               "io-socket" "cl+ssl" "io-protocol"
               (:version "crypto-protocol" "0.5.1")
               "crypto-backend-ironclad"
               "process-protocol"
               "process-backend-uiop"
               "bordeaux-threads")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "support")
               (:file "peers")
               (:file "client")
               (:file "demo")))
