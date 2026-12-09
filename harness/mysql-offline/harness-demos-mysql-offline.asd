(defsystem "harness-demos-mysql-offline"
  :version "0.1.0"
  :description "Demo of mysql-protocol 0.3.0 and sql-orm 0.5.0's MySQL / MariaDB support with no database server: mysql-protocol logs in to a small Python wire stub (caching_sha2_password cold and warm, RSA-OAEP SHA-1 full auth over plain TCP with :server-public-key or :get-server-public-key, the error without a key, a wrong password; TLS through SSLRequest with :tls-verify :auto skipping the check on loopback, verifying on a LAN address, and :tls-ca-file), a refused connect with its RETRY restart, escape-string; sql-orm's canonical MySQL type spellings, last-insert-id-sql and reflection queries, and CREATE TABLE compiled with sql-query-mysql"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "mysql-protocol" "0.3.0")
               (:version "sql-orm" "0.5.0")
               (:version "sql-query-mysql" "0.2.0")
               (:version "process-protocol" "0.4.1")
               (:version "process-backend-uiop" "0.3.5"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
