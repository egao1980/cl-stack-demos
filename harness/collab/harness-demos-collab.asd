(defsystem "harness-demos-collab"
  :version "0.4.0"
  :description "Demo of collab-protocol 0.7.0 and collab-backend-sql 0.6.0: hosts and lane presence with the CHECKOUT-SHARED warning, version reservations refused with VERSION-HELD / VERSION-PUBLISHED and the TAKE-NEXT-VERSION and USE-VALUE restarts, a message board with a long-poll wait, a work queue with needs, TASK-ALREADY-TAKEN and TAKE-NEXT-TASK, TASK-NOT-HELD, the same records in a SQLite file shared by several store objects, records as plain data: moved out of that file into a store that keeps them in a log of its own, and a task that asks for bids and that a rule awards"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "collab-protocol" "0.7.0")
               (:version "collab-backend-sql" "0.6.0")
               (:version "sql-protocol" "0.7.0")
               (:version "concurrency-protocol" "0.2.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")
               (:file "sql-store")
               (:file "records")
               (:file "bids")))
