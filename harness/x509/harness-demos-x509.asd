(defsystem "harness-demos-x509"
  :version "0.1.0"
  :description "Demo of crypto-protocol 0.3.0 (X.509 and key files, crypto-protocol#16) on crypto-backend-openssl 0.1.1: RSA / EC P-256 / P-384 / Ed25519 / Ed448 keys, a CA and leaf certificates with DNS and IP SANs, PEM and DER, the certificate readers and fingerprints, signature checks on good and tampered certificates, PKCS#8 plain / encrypted / traditional with CRYPTO-PASSWORD-REQUIRED, CRYPTO-BAD-PASSWORD and the USE-PASSWORD restart, PKCS#12 round trips, the leaf served on a loopback io-socket TLS listener to Lisp and Python clients that trust only the CA, a PyCA cryptography and openssl CLI cross-check, and what the default crypto-backend-ironclad does with the same calls"
  :author "egao1980"
  :license "MIT"
  :depends-on ((:version "crypto-protocol" "0.3.0")
               (:version "crypto-backend-openssl" "0.1.1")
               (:version "crypto-backend-ironclad" "0.2.3")
               (:version "io-socket" "0.7.0")
               "io-socket/tls"
               "cl-stack-ssl"
               (:version "ip-protocol" "0.1.1")
               (:version "process-protocol" "0.4.0")
               "process-backend-uiop"
               "bordeaux-threads"
               "babel")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "support")
               (:file "keys-certs")
               (:file "key-files")
               (:file "tls")
               (:file "crosscheck")
               (:file "ironclad")
               (:file "demo")))
