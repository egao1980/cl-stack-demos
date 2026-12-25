(defsystem "harness-demos-collab-delete"
  :version "0.1.0"
  :description "Demo of collab-protocol 0.4.0 deletes: a board message by cursor, a task by id, a reservation by repo and version; cursors and ids never reused, the published mark kept, TASK-NOT-FOUND on a deleted task and the USE-VALUE restart on VERSION-PUBLISHED"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "collab-protocol" "0.4.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
