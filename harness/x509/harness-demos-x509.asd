(defsystem "harness-demos-x509"
  :version "0.3.1"
  :description "Demo of crypto-protocol 0.5.1 (X.509 and key files, crypto-protocol#16; PQ and key defaults) on crypto-backend-openssl 0.3.0: RSA / EC P-256 / P-384 / Ed25519 / Ed448 keys, a CA and leaf certificates with DNS and IP SANs, PEM and DER, the certificate readers and fingerprints, signature checks on good and tampered certificates, PKCS#8 plain / encrypted / traditional with CRYPTO-PASSWORD-REQUIRED, CRYPTO-BAD-PASSWORD and the USE-PASSWORD restart, PKCS#12 round trips, the leaf served on a loopback io-socket TLS listener to Lisp and Python clients that trust only the CA, a PyCA cryptography and openssl CLI cross-check, certificates, key files and PKCS#12 on the default crypto-backend-ironclad 0.4.0 cross-checked with OpenSSL, the 2026-12 key defaults (crypto-protocol 0.4.0) with CRYPTO-WEAK-KEY and its restarts, ML-KEM and hybrid X25519MLKEM768 KEMs, ML-DSA and SLH-DSA signatures and an ML-DSA certificate cross-checked with PyCA and the openssl CLI, and the TLS key-share group of loopback handshakes (cl-stack-ssl 3.5.9.9)"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "crypto-protocol" "0.5.1")
               (:version "crypto-backend-openssl" "0.3.0")
               (:version "crypto-backend-ironclad" "0.4.0")
               (:version "io-socket" "0.15.0")
               "io-socket/tls"
               (:version "cl-stack-ssl" "3.5.9.9")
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
               (:file "pq")
               (:file "demo")))
