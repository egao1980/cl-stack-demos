(defsystem "harness-demos-blackboard-journal"
  :version "0.1.0"
  :description "Demo of blackboard-journal 0.2.0: a board written by several threads replays as memory had it, a direct UPDATE-SECTIONS is one event, a merge answered by a restart replays as answered, and a write the journal cannot record is refused (TASK-SERIALIZATION-ERROR, USE-VALUE)"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "blackboard-journal" "0.2.0")
               (:version "blackboard-protocol" "0.6.0")
               (:version "task-protocol" "0.9.1")
               (:version "concurrency-protocol" "0.5.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
