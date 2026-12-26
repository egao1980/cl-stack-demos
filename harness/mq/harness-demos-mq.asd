(defsystem "harness-demos-mq"
  :version "0.1.0"
  :description "Demo of mq-protocol 0.3.0 UNSUBSCRIBE: the in-memory backend, a handler that ends its own subscription, a delivery settled after the subscription ended, a pull-only Kafka driver (MQ-ERROR, USE-VALUE), and RabbitMQ when DEMO_AMQP_URL names a broker"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "mq-protocol" "0.3.0")
               (:version "mq-backend-amqp" "0.8.0")
               (:version "mq-backend-kafka" "0.2.4")
               "encoding-protocol"
               "process-protocol")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
