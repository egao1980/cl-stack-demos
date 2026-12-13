(defpackage #:harness-demos-mq-push
  (:use #:cl)
  (:local-nicknames (#:mq #:mq-protocol)
                    (#:amqp #:mq-backend-amqp)
                    (#:proc #:process-protocol))
  (:export #:run-demos))
