(defsystem "harness-demos-collab"
  :version "0.2.0"
  :description "Demo of collab-protocol 0.2.0 and collab-backend-sql 0.1.0: hosts and lane presence with the CHECKOUT-SHARED warning, version reservations refused with VERSION-HELD / VERSION-PUBLISHED and the TAKE-NEXT-VERSION and USE-VALUE restarts, a message board with a long-poll wait, a work queue with needs, TASK-ALREADY-TAKEN and TAKE-NEXT-TASK, TASK-NOT-HELD, and the same records in a SQLite file shared by several store objects"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "collab-protocol" "0.2.0")
               (:version "collab-backend-sql" "0.1.0")
               (:version "sql-protocol" "0.7.0")
               (:version "concurrency-protocol" "0.2.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")
               (:file "sql-store")))
