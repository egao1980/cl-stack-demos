(defsystem "harness-demos-task-journal"
  :version "0.2.0"
  :description "Demo of task-protocol 0.10.0: four threads append to one in-memory journal and every event is there, an append costs the same on a long history, DELETE-TASK-EVENTS-BEFORE drops the events before a snapshot while others append, and a wrong SEQ is a TYPE-ERROR answered with STORE-VALUE"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "task-protocol" "0.10.0")
               (:version "concurrency-protocol" "0.5.0")
               (:version "task-backend-sql" "0.4.0")
               "sql-backend-sqlite3")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
