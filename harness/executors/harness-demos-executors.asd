(defsystem "harness-demos-executors"
  :version "0.1.0"
  :description "Demo of cl-stack-executors 0.2.0 futures: thread-pool and inline executors, future states, the task's own condition re-signalled (EQ), FUTURE-TIMEOUT with KEEP-WAITING / GIVE-UP / USE-VALUE, cancellation, done callbacks, PMAP, WAIT-ALL, AS-COMPLETED, EXECUTOR-SHUTDOWN drain and :CANCEL-FUTURES, the cl-stack-executors/promises bridge awaited on a libuv loop, and a cross-check against Python concurrent.futures"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "cl-stack-executors" "0.2.0")
               "cl-stack-executors/promises"
               (:version "event-protocol" "0.3.1")
               "event-protocol/promises"
               (:version "event-backend-libuv" "0.2.5")
               (:version "blackbird" "0.5.2")
               (:version "bordeaux-threads" "0.9.4")
               (:version "process-protocol" "0.4.1")
               (:version "process-backend-uiop" "0.3.4"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "support")
               (:file "demo")          ; sections 1-10: the core system
               (:file "promises")      ; section 11: the promises bridge on libuv
               (:file "crosscheck")))  ; section 12 + RUN-DEMOS
