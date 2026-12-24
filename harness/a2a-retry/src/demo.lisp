;;;; harness-demos-a2a-retry: which A2A calls may be retried, how often, and
;;;; what is left of a handler that failed (a2a-protocol 0.6.0, a2a-protocol#23).
;;;;
;;;; No network: the "remote" side is a backend class whose transport is a
;;;; script of failures, the local side is the in-memory agent.

(in-package #:harness-demos-a2a-retry)

;;; Bookkeeping ---------------------------------------------------------------

(defvar *checks* 0)
(defvar *mismatches* 0)
(defvar *failed-sections* '())

(defun out (control &rest args)
  (apply #'format t control args))

(defun banner (title)
  (format t "~&~%~78,,,'=a~%== ~a~%~78,,,'=a~%" "" title ""))

(defun check (actual expected label &key (test #'equal))
  "Count one self-check; print it only when it fails. Returns ACTUAL."
  (incf *checks*)
  (unless (funcall test actual expected)
    (incf *mismatches*)
    (out "  !! MISMATCH ~a: got ~s, expected ~s~%" label actual expected))
  actual)

(defmacro section (title &body body)
  "Run BODY under a banner; an error ends this section only."
  `(progn
     (banner ,title)
     (handler-case (progn ,@body)
       (error (c)
         (push ,title *failed-sections*)
         (out "~&!! section stopped on an error: ~a~%   (~s)~%" c (type-of c))))
     (finish-output)))

(defun version-of (system)
  (asdf:component-version (asdf:find-system system)))

;;; A transport backend whose line is a script ---------------------------------

(defclass scripted-line (a2a:a2a-backend)
  ((script :initarg :script :accessor line-script
           :documentation "What each call meets, in order: :DOWN (the connection fails), :GONE (the agent answers task-not-found) or :OK. The last entry repeats.")
   (calls :initform 0 :accessor line-calls))
  (:documentation "Stands in for a2a-backend-jsonrpc and friends: a subclass of A2A-BACKEND, so its operations get the RETRY restart."))

(defmethod a2a:get-task ((line scripted-line) task-id &key history-length)
  (declare (ignore history-length))
  (let* ((script (line-script line))
         (step (nth (min (line-calls line) (1- (length script))) script)))
    (incf (line-calls line))
    (ecase step
      (:down (error 'a2a:a2a-transport-error :message "connection refused"))
      (:gone (a2a:signal-a2a-error :message "task not found"
                                   :code a2a:+a2a-error-task-not-found+))
      (:ok (a2a:make-a2a-task :id task-id :state :completed)))))

(defun line (&rest script)
  (make-instance 'scripted-line :script script))

(defun try-get (line)
  "GET-TASK under WITH-AUTO-RETRY: the task's state, or the type of the error that got through."
  (handler-case (a2a:a2a-task-state
                 (a2a:with-auto-retry (a2a:get-task line "t1")))
    (a2a:a2a-error (c) (type-of c))))

;;; Sections --------------------------------------------------------------------

(defun retry-offered-p (thunk)
  "Run THUNK, which signals an A2A error: was RETRY among the restarts?"
  (let ((offered :no-error))
    (handler-case
        (handler-bind ((a2a:a2a-error
                         (lambda (c)
                           (setf offered (and (find-restart 'a2a:retry c) t)))))
          (funcall thunk))
      (a2a:a2a-error () nil))
    offered))

(defun section-where-retry-is ()
  (let* ((runs 0)
         (agent (a2a:make-a2a-agent
                 :handler (lambda (agent message task &key)
                            (declare (ignore agent message task))
                            (incf runs)
                            (a2a:signal-a2a-error :message "cannot take this"))))
         (local (retry-offered-p
                 (lambda ()
                   (a2a:send-message agent (a2a:make-a2a-message :text "hi")))))
         (remote (retry-offered-p (lambda () (a2a:get-task (line :gone) "t1")))))
    (out "in-memory agent:   a2a-backend-retryable-p ~a, RETRY offered: ~a, handler ran ~a time(s)~%"
         (a2a:a2a-backend-retryable-p agent) local runs)
    (out "transport backend: a2a-backend-retryable-p ~a, RETRY offered: ~a~%"
         (a2a:a2a-backend-retryable-p (line :ok)) remote)
    (check local nil "no retry around the local agent")
    (check runs 1 "handler ran once")
    (check remote t "retry around a transport backend")
    ;; USE-VALUE stays on both.
    (let ((stand-in (handler-bind ((a2a:a2a-task-not-found
                                     (lambda (c) (use-value :not-there c))))
                      (a2a:get-task agent "no-such-task"))))
      (out "in-memory agent, unknown task: USE-VALUE still there -> ~s~%" stand-in)
      (check stand-in :not-there "use-value on the local agent"))))

(defun section-auto-retry ()
  (out "default policy: ~a attempts, delay ~a s, transport errors only~%"
       (a2a:a2a-retry-policy-max-attempts a2a:*a2a-retry-policy*)
       (a2a:a2a-retry-policy-delay a2a:*a2a-retry-policy*))
  (flet ((show (label line expected-result expected-calls)
           (let ((result (try-get line)))
             (out "  ~32a -> ~a after ~a call(s)~%" label result (line-calls line))
             (check result expected-result label)
             (check (line-calls line) expected-calls (format nil "~a: calls" label)))))
    (show "down, down, then up" (line :down :down :ok) :completed 3)
    (show "down for good" (line :down) 'a2a:a2a-transport-error 3)
    (show "task not found (an answer)" (line :gone) 'a2a:a2a-task-not-found 1))
  (let* ((waits '())
         (a2a:*a2a-retry-policy*
           (a2a:make-a2a-retry-policy
            :max-attempts 5
            :delay (lambda (attempt)
                     (let ((seconds (* 0.01 (expt 2 (1- attempt)))))
                       (push seconds waits)
                       seconds))))
         (line (line :down :down :down :down :ok))
         (result (try-get line)))
    (out "bound policy, 5 attempts, backoff: down x4, then up -> ~a after ~a calls; waited ~{~,2f~^, ~} s~%"
         result (line-calls line) (reverse waits))
    (check result :completed "backoff policy succeeds on the 5th call")
    (check (length waits) 4 "one wait per retry"))
  ;; The failure path: the policy gives up, the caller's own handler decides.
  (let* ((line (line :down))
         (result (handler-bind ((a2a:a2a-transport-error
                                  (lambda (c)
                                    ;; The policy's handler is the inner one: this runs once it declines.
                                    (out "  policy gave up on ~a (~a); caller invokes USE-VALUE~%"
                                         (type-of c) (a2a:a2a-error-message c))
                                    (use-value :offline c))))
                   (a2a:with-auto-retry (a2a:get-task line "t1")))))
    (out "  result: ~s after ~a calls~%" result (line-calls line))
    (check result :offline "use-value after the policy gave up")
    (check (line-calls line) 3 "three calls before giving up")))

(defun failing-agent (&rest options)
  (apply #'a2a:make-a2a-agent
         :handler (lambda (agent message task &key)
                    (declare (ignore agent task))
                    (error "no parser for ~s" (a2a:message-text message)))
         options))

(defun status-line (agent id)
  (let* ((status (a2a:a2a-task-status (a2a:get-task agent id)))
         (message (a2a:task-status-message status)))
    (format nil "~(~a~)~@[: ~a~]" (a2a:task-status-state status)
            (and message (a2a:message-text message)))))

(defun section-handler-errors ()
  (let ((expected "failed: no parser for \"x\""))
    ;; Blocking: the caller gets the error, the task says why.
    (let* ((agent (failing-agent))
           (message (a2a:make-a2a-message :text "x"))
           (seen (handler-case (a2a:send-message agent message)
                   (error (c) (type-of c))))
           (line (status-line agent (a2a:a2a-message-task-id message))))
      (out "blocking:   caller got ~a; task is ~a~%" seen line)
      (check line expected "blocking"))
    (let* ((agent (failing-agent))
           (message (a2a:make-a2a-message :text "x"))
           (seen (handler-case (a2a:stream-message agent message)
                   (error (c) (type-of c))))
           (line (status-line agent (a2a:a2a-message-task-id message))))
      (out "streaming:  caller got ~a; task is ~a~%" seen line)
      (check line expected "streaming"))
    ;; Background: nobody to tell, so a warning and the task.
    (let* ((agent (failing-agent :executor #'funcall))
           (warning nil)
           (snapshot (handler-bind ((warning (lambda (w)
                                               (setf warning (princ-to-string w))
                                               (muffle-warning w))))
                       (a2a:send-message agent (a2a:make-a2a-message :text "x")
                                         :blocking nil)))
           (line (status-line agent (a2a:a2a-task-id snapshot))))
      (out "background: caller got a ~(~a~) task; task is ~a~%"
           (a2a:a2a-task-state snapshot) line)
      (out "            warning: ~a~%" warning)
      (check line expected "background")
      (check (and warning (search "no parser" warning) t) t "background warns"))
    ;; USE-VALUE around the handler: a result in its place, the task not failed.
    (let* ((agent (failing-agent))
           (message (a2a:make-a2a-message :text "x"))
           (reply (handler-bind ((simple-error
                                   (lambda (c)
                                     (use-value (a2a:make-a2a-message
                                                 :role :agent :text "try plain text")
                                                c))))
                    (a2a:send-message agent message)))
           (line (status-line agent (a2a:a2a-message-task-id message))))
      (out "USE-VALUE around the handler: reply ~s; task is ~a~%"
           (a2a:message-text reply) line)
      (check (a2a:message-text reply) "try plain text" "replacement result")
      (check line "submitted" "a handled error does not fail the task"))))

(defun section-interactive-read ()
  (let* ((evaluated nil)
         (outcome
           (handler-case
               (handler-bind
                   ((a2a:a2a-task-not-found
                      (lambda (c)
                        (let ((*query-io* (make-two-way-stream
                                           (make-string-input-stream "#.(launch-missiles)")
                                           (make-broadcast-stream))))
                          (invoke-restart-interactively (find-restart 'use-value c))))))
                 (a2a:get-task (a2a:make-a2a-agent) "no-such-task"))
             (reader-error () :refused)
             (error (c) (setf evaluated t) (type-of c)))))
    (out "interactive USE-VALUE fed \"#.(launch-missiles)\": ~(~a~)~%" outcome)
    (check outcome :refused "#. is a reader error")
    (check evaluated nil "nothing was evaluated")))

;;; Entry -------------------------------------------------------------------------

(defun run-demos ()
  (setf *checks* 0 *mismatches* 0 *failed-sections* '())
  (out "a2a-protocol ~a (~a ~a)~%" (version-of "a2a-protocol")
       (lisp-implementation-type) (lisp-implementation-version))
  (section "1. RETRY is offered around a transport backend, not the in-memory agent"
    (section-where-retry-is))
  (section "2. with-auto-retry follows a policy and gives up"
    (section-auto-retry))
  (section "3. A handler's error stays on the failed task"
    (section-handler-errors))
  (section "4. The interactive USE-VALUE does not evaluate what it reads"
    (section-interactive-read))
  (banner "Summary")
  (out "~a checks, ~a mismatches~@[, sections stopped: ~{~a~^; ~}~]~%"
       *checks* *mismatches* (reverse *failed-sections*))
  (and (zerop *mismatches*) (null *failed-sections*)))
