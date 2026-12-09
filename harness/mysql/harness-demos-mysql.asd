(defsystem "harness-demos-mysql"
  :version "0.1.0"
  :description "Demo of mysql-protocol 0.1.0, sql-backend-mysql 0.1.0, sql-query-mysql 0.1.0 and sql-query 0.3.0 against a scratch MariaDB / MySQL server started for the run with a throwaway TLS cert: a TLS login with no native client library, a table with DECIMAL / DATETIME / TIMESTAMP / TIME / JSON / BLOB / BIT / BIGINT UNSIGNED columns filled through sql-query-mysql, an ON DUPLICATE KEY UPDATE upsert with INSERTED, the Lisp types read back, a backslash-and-quote string round trip, a rolled-back transaction and a lock-wait timeout as sql-busy-error. Skips with a message when no server binary is found."
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "mysql-protocol" "0.1.0")
               (:version "sql-backend-mysql" "0.1.0")
               (:version "sql-protocol" "0.4.0")
               (:version "sql-query-mysql" "0.1.0")
               (:version "sql-query" "0.3.0")
               (:version "datetime-protocol" "0.6.0")
               (:version "io-socket" "0.2.0")
               (:version "process-protocol" "0.4.2")
               (:version "process-backend-uiop" "0.3.5"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
