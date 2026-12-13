(defsystem "harness-demos-mq-push"
  :version "0.1.0"
  :description "Demo of mq-backend-amqp 0.5.0 push delivery against a scratch rabbitmq-server (or DEMO_AMQP_URL): SUBSCRIBE with a handler on a dispatch thread that acks after it, a failing handler requeued with AMQP-HANDLER-WARNING and redelivered, :ON-ERROR :SIGNAL with the REJECT-DELIVERY restart, AMQP-UNSUBSCRIBE joining the thread and leaving the queue to POLL-MESSAGES, and AMQP-START-CONSUMING / AMQP-STOP-CONSUMING on a worker thread. Skips without a broker."
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "mq-protocol" "0.2.0")
               (:version "mq-backend-amqp" "0.5.0")
               (:version "process-protocol" "0.4.2")
               (:version "process-backend-uiop" "0.3.5")
               (:version "io-socket" "0.4.0")
               "bordeaux-threads")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
