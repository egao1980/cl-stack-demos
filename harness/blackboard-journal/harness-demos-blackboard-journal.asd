(defsystem "harness-demos-blackboard-journal"
  :version "0.3.0"
  :description "Demo of blackboard-journal 0.4.0: a board written by several threads replays as memory had it, a direct UPDATE-SECTIONS is one event, a merge answered by a restart replays as answered, a write the journal cannot record is refused (TASK-SERIALIZATION-ERROR, USE-VALUE), a snapshot is one event and replay starts from the newest one, :COMPACT drops the events before it, and a journal compacted by task-protocol replays"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "blackboard-journal" "0.4.0")
               (:version "blackboard-protocol" "0.6.0")
               (:version "task-protocol" "0.10.0")
               (:version "concurrency-protocol" "0.5.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
