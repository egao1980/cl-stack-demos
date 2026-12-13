;;;; mq-backend-amqp 0.5.0 push delivery (mq-backend-amqp#5) against a
;;;; scratch rabbitmq-server started for the run, or the broker at
;;;; DEMO_AMQP_URL. Every result with a known answer is checked: RUN-DEMOS
;;;; returns NIL when one differs or a section stops on an error.

(in-package #:harness-demos-mq-push)

;;; Output and checks ---------------------------------------------------------

(defvar *checks* 0)
(defvar *mismatches* 0)
(defvar *failed-sections* '())
(defvar *url* nil)
(defvar *out-lock* (bt2:make-lock :name "demo output"))

(defun out (control &rest args)
  "FORMAT to *STANDARD-OUTPUT*, one line at a time across threads."
  (bt2:with-lock-held (*out-lock*)
    (apply #'format t control args)
    (finish-output)))

(defun banner (title)
  (out "~&~%~78,,,'=a~%== ~a~%~78,,,'=a~%" "" title ""))

(defun check (actual expected label &key (test #'equal))
  (incf *checks*)
  (if (funcall test actual expected)
      (let ((*print-pretty* nil)) (out "  ok ~a: ~s~%" label actual))
      (progn (incf *mismatches*)
             (let ((*print-pretty* nil))
               (out "  !! MISMATCH ~a: got ~s, expected ~s~%" label actual expected))))
  actual)

(defmacro section (title &body body)
  `(progn
     (banner ,title)
     (handler-case (progn ,@body)
       (error (c)
         (push ,title *failed-sections*)
         (out "~&!! section stopped on an error: ~a~%   (~s)~%" c (type-of c))))))

(defun text (message)
  (map 'string #'code-char (mq:mq-message-payload message)))

(defun wait-until (thunk &key (seconds 10))
  (loop with end = (+ (get-internal-real-time) (* seconds internal-time-units-per-second))
        until (or (funcall thunk) (> (get-internal-real-time) end))
        do (sleep 1/20))
  (funcall thunk))

(defun dispatch-threads ()
  "Names of the live dispatch threads of this image."
  (loop for th in (bt2:all-threads)
        for name = (bt2:thread-name th)
        when (and name (search "amqp-dispatch" name)) collect name))

(defun queue-depth (b queue)
  (nth-value 1 (amqp:amqp-declare-queue b queue :passive t)))

(defmacro with-backend ((var) &body body)
  `(amqp:with-amqp-backend (,var :url *url*) ,@body))

;;; The scratch broker --------------------------------------------------------

(defun on-path (name)
  (loop for dir in (uiop:split-string (or (uiop:getenv "PATH") "") :separator '(#\:))
        for file = (and (plusp (length dir)) (probe-file (format nil "~a/~a" dir name)))
        when file return (uiop:native-namestring file)))

(defun free-port ()
  (let ((listener (io-socket:socket-listen "127.0.0.1" 0)))
    (unwind-protect (io-socket:socket-listener-port listener)
      (io-socket:close-listener listener))))

(defstruct broker handle dir)

(defun start-broker (binary)
  "BINARY (rabbitmq-server) as a scratch node: its own name, AMQP and
distribution ports, data and log dirs, no plugins. Waits (60 s) until the
AMQP handshake succeeds. → a BROKER, with *URL* set."
  (let* ((port (free-port))
         (dist (free-port))
         (name (format nil "demo-~36r" (random (expt 36 6))))
         (dir (uiop:ensure-directory-pathname
               (merge-pathnames (format nil "harness-~a" name) (uiop:temporary-directory))))
         (plugins (merge-pathnames "enabled_plugins" dir)))
    (ensure-directories-exist dir)
    (with-open-file (s plugins :direction :output :if-exists :supersede)
      (write-line "[]." s))
    (let* ((handle (proc:launch
                    (list "/usr/bin/env"
                          (format nil "RABBITMQ_NODENAME=~a@localhost" name)
                          (format nil "RABBITMQ_NODE_IP_ADDRESS=127.0.0.1")
                          (format nil "RABBITMQ_NODE_PORT=~d" port)
                          (format nil "RABBITMQ_DIST_PORT=~d" dist)
                          (format nil "RABBITMQ_MNESIA_BASE=~a" (uiop:native-namestring dir))
                          (format nil "RABBITMQ_LOG_BASE=~a" (uiop:native-namestring dir))
                          (format nil "RABBITMQ_ENABLED_PLUGINS_FILE=~a" (uiop:native-namestring plugins))
                          binary)
                    :input nil :output nil :error-output nil))
           (broker (make-broker :handle handle :dir dir)))
      (setf *url* (format nil "amqp://guest:guest@127.0.0.1:~d/%2f" port))
      (loop repeat 600
            do (handler-case (progn (close (amqp:connect-amqp-backend :url *url*))
                                    (return-from start-broker broker))
                 (mq:mq-error () (sleep 1/10))))
      (stop-broker broker)
      (error "~a did not answer on port ~d within 60 s" binary port))))

(defun stop-broker (broker)
  (let ((handle (broker-handle broker)))
    (when (proc:alive-p handle)
      (proc:kill handle :tree t)
      (unless (proc:wait handle :timeout 15)
        (proc:kill handle :force t :tree t)
        (proc:wait handle :timeout 5))))
  (uiop:delete-directory-tree (broker-dir broker) :validate t :if-does-not-exist :ignore))

;;; 1. push delivery ------------------------------------------------------------

(defun demo-push ()
  (section "1. subscribe with a handler: a dispatch thread calls it and acks"
    (with-backend (b)
      (let* ((q (amqp:amqp-declare-queue b "" :exclusive t))
             (got '())
             (lock (bt2:make-lock)))
        (mq:subscribe b q (lambda (m)
                            (out "  handler on ~s: ~a~%" (bt2:thread-name (bt2:current-thread)) (text m))
                            (bt2:with-lock-held (lock) (push (text m) got)))
                      :prefetch 10)
        (check (length (dispatch-threads)) 1 "dispatch threads after SUBSCRIBE")
        (with-backend (pub)
          (dotimes (i 5)
            (mq:publish pub q (mq:make-mq-message :payload (format nil "order-~d" (1+ i))))))
        (wait-until (lambda () (= 5 (length got))))
        (check (reverse got) '("order-1" "order-2" "order-3" "order-4" "order-5")
               "delivered in order, no poll")
        (sleep 1/5)
        (amqp:amqp-stop-consuming b)
        (check (queue-depth b q) 0 "messages left on the queue (all acked)")))
    (check (dispatch-threads) '() "dispatch threads after CLOSE")))

;;; 2. a failing handler ------------------------------------------------------

(defun demo-requeue ()
  (section "2. a failing handler: AMQP-HANDLER-WARNING, nack with requeue, redelivered"
    (with-backend (b)
      (let ((q (amqp:amqp-declare-queue b "" :exclusive t))
            (tries '()))
        (mq:subscribe b q (lambda (m)
                            (push (mq:mq-message-redelivered-p m) tries)
                            (unless (mq:mq-message-redelivered-p m)
                              (error "payment service down for ~a" (text m))))
                      :dispatch :manual)
        (mq:publish b q (mq:make-mq-message :payload "order-6"))
        (handler-bind ((amqp:amqp-handler-warning
                         (lambda (w)
                           (out "  warning: ~a~%" w)
                           (muffle-warning w))))
          (loop repeat 50 until (= 2 (length tries))
                do (amqp:amqp-process-events b :timeout 1/5)))
        (check (reverse tries) '(nil t) "redelivered-p on each try")
        (check (queue-depth b q) 0 "left on the queue after the second try")))))

;;; 3. :on-error :signal and a restart ----------------------------------------

(defun demo-signal ()
  (section "3. :on-error :signal: AMQP-HANDLER-ERROR, restart REJECT-DELIVERY"
    (with-backend (b)
      (let ((q (amqp:amqp-declare-queue b "" :exclusive t))
            (seen nil))
        (mq:subscribe b q (lambda (m) (parse-integer (text m)))
                      :dispatch :manual :on-error :signal)
        (mq:publish b q (mq:make-mq-message :payload "not a number"))
        (handler-bind ((amqp:amqp-handler-error
                         (lambda (e)
                           (setf seen e)
                           (out "  error: ~a~%  restarts: ~{~(~a~)~^, ~}~%" e
                                (loop for r in (compute-restarts e)
                                      for n = (restart-name r)
                                      when (member n '(amqp:requeue-delivery amqp:reject-delivery
                                                       amqp:skip-delivery))
                                        collect n))
                           (amqp:reject-delivery e))))
          (check (amqp:amqp-process-events b :timeout 2) 1 "dispatched"))
        (check (type-of (amqp:amqp-handler-error-cause seen)) 'parse-error
               "the cause" :test (lambda (a e) (subtypep a e)))
        (check (queue-depth b q) 0 "left on the queue (rejected, not requeued)")))))

;;; 4. unsubscribe ---------------------------------------------------------------

(defun demo-unsubscribe ()
  (section "4. amqp-unsubscribe: Basic.Cancel, the thread is joined, poll takes over"
    (with-backend (b)
      (let* ((q (amqp:amqp-declare-queue b "" :exclusive t))
             (calls 0)
             (sub (mq:subscribe b q (lambda (m) (declare (ignore m)) (incf calls)))))
        (check (length (dispatch-threads)) 1 "dispatch threads while subscribed")
        (amqp:amqp-unsubscribe b sub)
        (check (dispatch-threads) '() "dispatch threads after AMQP-UNSUBSCRIBE")
        (mq:publish b q (mq:make-mq-message :payload "order-7"))
        (let ((polled (mq:poll-messages b q :timeout 2)))
          (check (mapcar #'text polled) '("order-7") "POLL-MESSAGES after it")
          (mapc (lambda (m) (mq:ack b m)) polled))
        (check calls 0 "handler calls")))))

;;; 5. start-consuming on a worker ---------------------------------------------

(defun demo-start-consuming ()
  (section "5. amqp-start-consuming on a worker thread, amqp-stop-consuming from a handler"
    (with-backend (b)
      (let* ((q (amqp:amqp-declare-queue b "" :exclusive t))
             (got '()))
        (mq:subscribe b q (lambda (m)
                            (push (text m) got)
                            (when (string= "stop" (text m))
                              (amqp:amqp-stop-consuming b)))
                      :dispatch :manual)
        (dolist (p '("a" "b" "stop"))
          (mq:publish b q (mq:make-mq-message :payload p)))
        (let* ((worker (bt2:make-thread (lambda () (amqp:amqp-start-consuming b))
                                        :name "worker"))
               (count (bt2:join-thread worker)))
          (check count 3 "AMQP-START-CONSUMING returned after")
          (check (reverse got) '("a" "b" "stop") "handled"))))))

;;; Entry --------------------------------------------------------------------

(defun run-demos ()
  "Run the five sections against a scratch rabbitmq-server or DEMO_AMQP_URL.
→ T when every check passed (or the demo skipped)."
  (setf *checks* 0 *mismatches* 0 *failed-sections* '())
  (let* ((env (uiop:getenv "DEMO_AMQP_URL"))
         (binary (and (not (and env (plusp (length env))))
                      (or (uiop:getenv "RABBITMQ_SERVER") (on-path "rabbitmq-server"))))
         (broker nil))
    (cond
      ((and env (plusp (length env))) (setf *url* env))
      ((null binary)
       (out "SKIPPED: no rabbitmq-server on PATH and no DEMO_AMQP_URL~%")
       (return-from run-demos t))
      (t (setf broker (start-broker binary))))
    (unwind-protect
         (progn
           (out "mq-backend-amqp ~a against ~a~%"
                (asdf:component-version (asdf:find-system "mq-backend-amqp"))
                (if broker "a scratch rabbitmq-server" "DEMO_AMQP_URL"))
           (demo-push)
           (demo-requeue)
           (demo-signal)
           (demo-unsubscribe)
           (demo-start-consuming))
      (when broker (stop-broker broker)))
    (out "~&~%~d checks, ~d mismatches~@[, sections stopped: ~{~a~^; ~}~]~%"
         *checks* *mismatches* (reverse *failed-sections*))
    (and (zerop *mismatches*) (null *failed-sections*))))
