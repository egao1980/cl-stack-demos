(defsystem "harness-demos-concurrency"
  :version "0.3.0"
  :description "Demo of concurrency-protocol 0.4.0: threads with all join values and a failed thread's cause (THREAD-FAILED, USE-VALUE), JOIN-TIMEOUT, a lost-update counter against WITH-LOCK, WITH-LOCK :TIMEOUT with the RETRY and USE-VALUE restarts, a semaphore bounding concurrency, a bounded producer/consumer queue on condition variables, INTERRUPT-THREAD and DESTROY-THREAD, special bindings in new threads, CONCURRENCY-FEATURES, a weak intern table shared by threads (MAKE-WEAK-HASH-TABLE), and stack exhaustion handled in a server thread (CALL-WITH-STACK-GUARD)"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "concurrency-protocol" "0.4.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
