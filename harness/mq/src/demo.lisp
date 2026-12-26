;;;; UNSUBSCRIBE of mq-protocol 0.3.0 (egao1980/mq-protocol#6): end a push
;;;; subscription and see where the messages go afterwards.

(in-package #:harness-demos-mq)

(defvar *mismatches* 0 "Results that differed from their expected value.")

(defun out (control &rest args)
  (format t "~&~?~%" control args))

(defun banner (title)
  (out "~%== ~A" title))

(defun check (label expected actual)
  "Print LABEL with ACTUAL; count a mismatch with EXPECTED."
  (let ((same (equal expected actual)))
    (unless same (incf *mismatches*))
    (out "  ~A: ~S~@[   MISMATCH, expected ~S~]" label actual (unless same expected))))

(defun text (message)
  (stack-encoding:decode (stack-mq:mq-message-payload message)))

(defun polled (backend destination &rest args)
  "Take and ack what DESTINATION holds. → the payloads as strings."
  (loop for m in (apply #'stack-mq:poll-messages backend destination :n 10 args)
        collect (text m)
        do (stack-mq:ack backend m)))

;;; 1. Subscribe, unsubscribe

(defun demo-unsubscribe ()
  (banner "1. Subscribe, then unsubscribe")
  (let* ((b (stack-mq:make-in-memory-mq-backend))
         (handled '())
         (sub (stack-mq:subscribe b "orders" (lambda (m)
                                               (push (text m) handled)
                                               (stack-mq:ack b m)))))
    (stack-mq:publish b "orders" "order 1")
    (check "unsubscribe" t (stack-mq:unsubscribe b sub))
    (stack-mq:publish b "orders" "order 2")
    (check "the handler got" '("order 1") (reverse handled))
    (check "the topic queues for poll again" '("order 2") (polled b "orders"))
    (check "a second unsubscribe" nil (stack-mq:unsubscribe b sub))))

;;; 2. A handler that stops itself

(defun demo-first-n ()
  (banner "2. A handler ends its own subscription after two messages")
  (let* ((b (stack-mq:make-in-memory-mq-backend))
         (seen '())
         (sub nil))
    (setf sub (stack-mq:subscribe b "ticks" (lambda (m)
                                              (push (text m) seen)
                                              (stack-mq:ack b m)
                                              (when (= 2 (length seen))
                                                (stack-mq:unsubscribe b sub)))))
    (dotimes (i 4)
      (stack-mq:publish b "ticks" (format nil "tick ~D" (1+ i))))
    (check "handled" '("tick 1" "tick 2") (reverse seen))
    (check "left for poll" '("tick 3" "tick 4") (polled b "ticks"))))

;;; 3. Work in progress when the subscription ends

(defun demo-in-flight ()
  (banner "3. A delivery still open when the subscription ends")
  (let* ((b (stack-mq:make-in-memory-mq-backend))
         (open '())
         (sub (stack-mq:subscribe b "jobs" (lambda (m) (push m open)))))
    (stack-mq:publish b "jobs" "job 1")
    (stack-mq:unsubscribe b sub)
    (check "open deliveries" 1 (length open))
    (stack-mq:nack b (first open) :requeue t)
    (let ((again (first (stack-mq:poll-messages b "jobs"))))
      (check "nack puts it back, the next consumer gets" "job 1" (text again))
      (check "redelivered" t (stack-mq:mq-message-redelivered-p again))
      (stack-mq:ack b again))))

;;; 4. A backend that only pulls

(defun demo-pull-only ()
  (banner "4. Kafka's librdkafka driver only pulls")
  (let ((b (mq-backend-kafka:make-kafka-backend :bootstrap-servers "127.0.0.1:1"))
        (sub (stack-mq:subscribe (stack-mq:make-in-memory-mq-backend) "orders" #'identity)))
    (unwind-protect
         (progn
           (check "subscribe supported" nil
                  (stack-mq:mq-capability-supported-p (stack-mq:mq-backend-capabilities b) :subscribe))
           (check "unsubscribe signals mq-error" "the Kafka driver does not support unsubscribe"
                  (handler-case (stack-mq:unsubscribe b sub)
                    (stack-mq:mq-error (c) (stack-mq:mq-error-message c))))
           (check "restart use-value" :nothing-to-cancel
                  (handler-bind ((stack-mq:mq-error (lambda (c) (use-value :nothing-to-cancel c))))
                    (stack-mq:unsubscribe b sub))))
      (close b))))

;;; 5. RabbitMQ

(defun wait-for (test)
  (loop repeat 100 until (funcall test) do (sleep 0.05))
  (funcall test))

(defun demo-rabbitmq (url)
  (banner "5. RabbitMQ: Basic.Cancel")
  (if (null url)
      (out "  skipped: set DEMO_AMQP_URL (amqp://user:password@host/) to run it")
      (mq-backend-amqp:with-amqp-backend (b :url url)
        (let* ((queue (mq-backend-amqp:amqp-declare-queue b "" :exclusive t))
               (handled '())
               (sub (stack-mq:subscribe b queue (lambda (m) (push (text m) handled)))))
          (stack-mq:publish b queue "order 1")
          (wait-for (lambda () handled))
          (check "unsubscribe" t (values (stack-mq:unsubscribe b sub)))
          (stack-mq:publish b queue "order 2")
          (check "stays in the queue" '("order 2") (polled b queue :timeout 2))
          (check "the handler got" '("order 1") (reverse handled))
          (check "a second unsubscribe" nil (values (stack-mq:unsubscribe b sub)))))))

(defun run-demos ()
  "Run every section. → T when every result was the expected one."
  (setf *mismatches* 0)
  (demo-unsubscribe)
  (demo-first-n)
  (demo-in-flight)
  (demo-pull-only)
  (demo-rabbitmq (stack-process:environment-variable "DEMO_AMQP_URL"))
  (out "~%mismatches: ~D" *mismatches*)
  (zerop *mismatches*))
