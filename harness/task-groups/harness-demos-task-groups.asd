(defsystem "harness-demos-task-groups"
  :version "0.1.0"
  :description "Demo of event-protocol 0.5.0 cancel tokens and task groups (event-protocol#32) on event-backend-libuv 0.2.7 and event-backend-libev 0.2.3: tokens (reasons, ON-CANCEL order, :PARENT, :TIMEOUT, CANCEL-AFTER, CHECK-CANCEL, CLOSE-CANCEL-TOKEN), :TOKEN on sleep / defer / submit / await, WITH-TASK-GROUP / TASK-GROUP / SPAWN-TASK scenarios side by side with Python asyncio.TaskGroup, cancel from another thread through WAKE-CALL, and cancelling a real HTTP request on a slow loopback server with http-backend-async 0.4.0"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "event-protocol" "0.5.0")
               "event-protocol/promises"
               (:version "event-backend-libuv" "0.2.7")
               (:version "event-backend-libev" "0.2.3")
               (:version "http-backend-async" "0.4.0")
               "http-protocol"
               "usocket" "bordeaux-threads" "babel")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "origin")
               (:file "demo")))
