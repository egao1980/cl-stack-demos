(defsystem "harness-demos-rsa-oaep"
  :version "0.1.0"
  :description "Demo of crypto-protocol 0.9.1's RSA-ENCRYPT (RSAES-OAEP, RFC 8017) with PEM public keys made by the openssl CLI: SHA-1 (the MySQL caching_sha2_password case), SHA-256 and SHA-512, labels, the empty and the longest message, every ciphertext decrypted by PyCA cryptography (through uv) and by openssl pkeyutl, and the errors for a too-long message, a non-RSA key and an unsupported padding"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "crypto-protocol" "0.9.1")
               "cl-stack-ssl"
               (:version "process-protocol" "0.4.1")
               (:version "process-backend-uiop" "0.3.4"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
