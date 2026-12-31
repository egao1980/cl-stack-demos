(defsystem "harness-demos-task-groups"
  :version "0.2.0"
  :description "Demo of event-protocol cancel tokens and task groups (event-protocol#32, #53) on event-backend-libuv and event-backend-libev: tokens (reasons, ON-CANCEL order, :PARENT, :TIMEOUT, CANCEL-AFTER, CHECK-CANCEL, CLOSE-CANCEL-TOKEN), :TOKEN on sleep / defer / submit / await, WITH-TASK-GROUP / TASK-GROUP / SPAWN-TASK scenarios side by side with Python asyncio.TaskGroup, cancel from another thread through WAKE-CALL, cancelling a real HTTP request on a slow loopback server, and a worker thread blocked in a socket read that a token gets out"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "event-protocol" "0.10.0")
               "event-protocol/promises"
               (:version "event-backend-libuv" "0.2.17")
               "process-backend-uiop"
               (:version "event-backend-libev" "0.2.9")
               (:version "http-backend-async" "0.9.0")
               (:version "io-socket" "0.18.0")
               "http-protocol"
               "usocket" "bordeaux-threads" "babel")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "origin")
               (:file "demo")))
